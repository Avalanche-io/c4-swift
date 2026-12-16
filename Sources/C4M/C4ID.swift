import Foundation
import CryptoKit

/// The base-58 character set used by C4 (excludes 0, O, I, l to avoid confusion).
private let base58Charset: [Character] = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")
private let base58CharsetBytes: [UInt8] = Array("123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz".utf8)

/// Reverse lookup table: ASCII byte -> base-58 digit value (0xFF = invalid).
private let base58Lookup: [UInt8] = {
    var lut = [UInt8](repeating: 0xFF, count: 256)
    for (i, c) in base58CharsetBytes.enumerated() {
        lut[Int(c)] = UInt8(i)
    }
    return lut
}()

/// A C4 identifier: 90 characters, always starting with "c4", encoding a SHA-512 hash in base-58.
public struct C4ID: Sendable, Hashable, Codable, CustomStringConvertible {

    /// The raw 64-byte SHA-512 digest.
    public let digest: [UInt8]  // exactly 64 bytes

    /// The canonical 90-character string representation.
    public var description: String { string }

    /// True if every byte of the digest is zero (the void/nil ID).
    public var isNil: Bool { digest.allSatisfy { $0 == 0 } }

    /// The cached string representation.
    public let string: String

    // MARK: - Initialisers

    /// Create a C4ID from a raw 64-byte digest.
    public init(digest: [UInt8]) {
        precondition(digest.count == 64, "C4 digest must be exactly 64 bytes")
        self.digest = digest
        self.string = Self.encode(digest)
    }

    /// Parse a 90-character C4 ID string; nil for anything that is not a C4
    /// ID (see `parse(utf8:)`).
    public init?(_ string: String) {
        guard let id = try? Self.parse(string) else { return nil }
        self = id
    }

    /// Why text is not a C4 ID. A C4 ID is exactly 90 bytes, "c4" then 88
    /// base58 digits (left-padded with "1") naming a number below 2^512;
    /// anything else is refused, never truncated or wrapped. The checks are
    /// made in this order, and the first that fails is the one named.
    public enum ParseError: Error, Equatable, Sendable, CustomStringConvertible {
        /// The text is not 90 bytes long (its length in bytes).
        case length(Int)
        /// The first two bytes are not exactly "c4".
        case prefix
        /// The byte at this 0-based position is outside the base58 alphabet
        /// (the first such byte).
        case character(Int)
        /// The 88 digits name a number of 2^512 or more, which no 64-byte
        /// digest is.
        case range

        public var description: String {
            switch self {
            case .length(let n): return "c4: not a C4 ID: it is \(n) bytes long, and a C4 ID is 90"
            case .prefix: return "c4: not a C4 ID: it does not start with \"c4\""
            case .character(let i): return "c4: not a C4 ID: byte \(i) is not a base58 digit"
            case .range: return "c4: not a C4 ID: its digits name a number of 2^512 or more"
            }
        }
    }

    /// Parse C4 ID text, throwing `ParseError` naming why it is not one.
    public static func parse(_ string: String) throws -> C4ID {
        try parse(utf8: Array(string.utf8))
    }

    /// Parse C4 ID text given as bytes, throwing `ParseError` naming why it
    /// is not one. Every route by which this library reads C4 ID text (the
    /// initialiser, the c4m decoder's ID fields, bare lines and inline ID
    /// lists, and Codable) comes here.
    public static func parse(utf8 bytes: [UInt8]) throws -> C4ID {
        let digest = try decode(bytes)
        return C4ID(digest: digest, string: String(decoding: bytes, as: UTF8.self))
    }

    private init(digest: [UInt8], string: String) {
        self.digest = digest
        self.string = string
    }

    /// The nil (all-zero) C4 ID.
    public static let void = C4ID(digest: [UInt8](repeating: 0, count: 64))

    // MARK: - Identification

    /// Compute the C4 ID of the given data.
    public static func identify(data: Data) -> C4ID {
        let hash = SHA512.hash(data: data)
        return C4ID(digest: Array(hash))
    }

    /// Compute the C4 ID of the given string (UTF-8 encoded).
    public static func identify(string: String) -> C4ID {
        identify(data: Data(string.utf8))
    }

    /// The C4 ID of exactly these bytes.
    ///
    /// Through 1.0.26 this re-rendered anything that parsed as c4m to its
    /// canonical text first, so the ID named other bytes. A file's C4 ID
    /// summons exactly that file, and c4m text is no exception (the C4 rule
    /// of 2026-11-03). Kept on this line for code built against 1.0.26.
    @available(*, deprecated, message: "This is identify(data:) since 1.0.27 and is to be removed in a later release. For the ID of the description a c4m text holds use Manifest.unmarshal(data).computeC4ID().")
    public static func identifyC4mAware(data: Data) -> C4ID {
        identify(data: data)
    }

    /// Compute the C4 ID of the file at the given URL: the ID of its bytes,
    /// whatever its name or content. A file's C4 ID summons exactly that
    /// file, and c4m text is no exception (the C4 rule of 2026-11-03).
    /// Through 1.0.26 a `.c4m` file, or any file whose bytes looked like
    /// c4m, was identified by its re-rendered canonical text. The ID of the
    /// description a c4m file holds is `Manifest.unmarshal(data).computeC4ID()`.
    public static func identify(url: URL) async throws -> C4ID {
        identify(data: try Data(contentsOf: url))
    }

    // MARK: - Codable

    public init(from decoder: Swift.Decoder) throws {
        let container = try decoder.singleValueContainer()
        let s = try container.decode(String.self)
        if s.isEmpty {
            self = .void
            return
        }
        do { self = try C4ID.parse(s) } catch {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid C4 ID: \(s): \(error)")
        }
    }

    public func encode(to encoder: Swift.Encoder) throws {
        var container = encoder.singleValueContainer()
        if isNil {
            try container.encode("")
        } else {
            try container.encode(string)
        }
    }

    // MARK: - Base-58 Encoding / Decoding

    /// Encode 64 bytes as a 90-character C4 ID string (c4 prefix + 88 base-58 digits).
    private static func encode(_ bytes: [UInt8]) -> String {
        // Convert bytes to a big integer
        var num = [UInt32]() // big-endian limbs, base 2^32
        for b in bytes {
            // multiply existing number by 256 and add byte
            var carry = UInt64(b)
            for i in (0 ..< num.count).reversed() {
                let product = UInt64(num[i]) * 256 + carry
                num[i] = UInt32(product & 0xFFFF_FFFF)
                carry = product >> 32
            }
            if carry > 0 {
                num.insert(UInt32(carry), at: 0)
            }
        }

        // Repeatedly divide by 58 to get base-58 digits (least significant first)
        var encoded = [UInt8](repeating: base58CharsetBytes[0], count: 90) // fill with '1'
        encoded[0] = UInt8(ascii: "c")
        encoded[1] = UInt8(ascii: "4")

        var pos = 89
        while !num.isEmpty && pos > 1 {
            var remainder = UInt64(0)
            var newNum = [UInt32]()
            for limb in num {
                let acc = remainder << 32 | UInt64(limb)
                let q = acc / 58
                remainder = acc % 58
                if !newNum.isEmpty || q > 0 {
                    newNum.append(UInt32(q))
                }
            }
            encoded[pos] = base58CharsetBytes[Int(remainder)]
            pos -= 1
            num = newNum
        }

        return String(bytes: encoded, encoding: .ascii)!
    }

    /// The digits of the largest C4 ID, 2^512 - 1 (64 bytes of 0xff):
    /// "c467rpwLCuS5DGA8KGZXKsVQ7dnPb9goRLoKfgGbLfQg9WoLUgNY77E2jT11fem3coV9nAkguBACzrU1iyZM4B8roQ",
    /// as alphabet values, from this library's own encoder.
    static let largestDigits: [UInt8] = Array(encode([UInt8](repeating: 0xFF, count: 64)).utf8.dropFirst(2)).map { base58Lookup[Int($0)] }

    /// Decode 90 bytes of C4 ID text to the 64-byte digest, checking length,
    /// then prefix, then each digit, then range, and throwing the first fault.
    /// Through 1.0.27 a value of 2^512 or more (88 base58 digits reach
    /// 58^88 - 1) was accepted and kept its low 64 bytes, so "c467rp…roR",
    /// 2^512, read as the nil ID, where the Go reference kept the high bytes.
    private static func decode(_ bytes: [UInt8]) throws -> [UInt8] {
        guard bytes.count == 90 else { throw ParseError.length(bytes.count) }
        guard bytes[0] == UInt8(ascii: "c"), bytes[1] == UInt8(ascii: "4") else { throw ParseError.prefix }
        for i in 2 ..< 90 where base58Lookup[Int(bytes[i])] == 0xFF { throw ParseError.character(i) }
        // The width is fixed, so a value of 2^512 or more is exactly digits
        // that compare above the largest C4 ID's, digit by digit in the
        // alphabet's order: the text is refused before it is decoded.
        for i in 2 ..< 90 {
            let d = base58Lookup[Int(bytes[i])], m = largestDigits[i - 2]
            if d < m { break }
            if d > m { throw ParseError.range }
        }

        // Convert base-58 digits (positions 2..89) to a big integer
        var num = [UInt32]() // big-endian limbs, base 2^32
        for i in 2 ..< 90 {
            let digit = base58Lookup[Int(bytes[i])]

            // multiply existing number by 58 and add digit
            var carry = UInt64(digit)
            for j in (0 ..< num.count).reversed() {
                let product = UInt64(num[j]) * 58 + carry
                num[j] = UInt32(product & 0xFFFF_FFFF)
                carry = product >> 32
            }
            if carry > 0 {
                num.insert(UInt32(carry), at: 0)
            }
        }

        // Convert big integer to 64 bytes (big-endian)
        var result = [UInt8](repeating: 0, count: 64)
        var idx = 63
        for limb in num.reversed() {
            var v = limb
            for _ in 0 ..< 4 {
                if idx < 0 { break }
                result[idx] = UInt8(v & 0xFF)
                v >>= 8
                idx -= 1
            }
        }

        return result
    }

    // MARK: - Sum and Tree

    /// Compute the order-independent sum of two C4 IDs.
    ///
    /// The two digests are sorted so the smaller comes first, concatenated
    /// into 128 bytes, and SHA-512 hashed to produce a new C4 ID.
    /// If the two IDs are identical, the ID is returned as-is.
    public func sum(_ other: C4ID) -> C4ID {
        if self == other { return self }
        let (a, b) = digest.lexicographicallyPrecedes(other.digest)
            ? (digest, other.digest)
            : (other.digest, digest)
        let hash = SHA512.hash(data: a + b)
        return C4ID(digest: Array(hash))
    }

    /// Compute the tree ID of an array of C4 IDs.
    ///
    /// The algorithm sorts the IDs by raw digest bytes, deduplicates them,
    /// then builds a binary tree bottom-up: adjacent pairs are summed
    /// (order-independent) and an odd trailing ID carries forward.
    /// Returns the single root ID. Returns `C4ID.void` for an empty array.
    public static func treeID(from ids: [C4ID]) -> C4ID {
        if ids.isEmpty { return .void }

        // Sort by digest bytes
        var sorted = ids.sorted()

        // Deduplicate
        if sorted.count > 1 {
            var j = 1
            for i in 1..<sorted.count {
                if sorted[i] != sorted[j - 1] {
                    sorted[j] = sorted[i]
                    j += 1
                }
            }
            sorted = Array(sorted.prefix(j))
        }

        if sorted.count == 1 { return sorted[0] }

        // Build tree bottom-up
        var level = sorted
        while level.count > 1 {
            var next: [C4ID] = []
            var i = 0
            while i + 1 < level.count {
                next.append(level[i].sum(level[i + 1]))
                i += 2
            }
            if i < level.count {
                // Odd one out carries forward
                next.append(level[i])
            }
            level = next
        }
        return level[0]
    }
}

// MARK: - Comparable

extension C4ID: Comparable {
    public static func < (lhs: C4ID, rhs: C4ID) -> Bool {
        lhs.digest.lexicographicallyPrecedes(rhs.digest)
    }
}
