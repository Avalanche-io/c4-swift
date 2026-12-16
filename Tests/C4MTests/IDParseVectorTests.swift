import Testing
import Foundation
@testable import C4M

/// The shared C4 ID parse vector (IDParseVector/, a byte-for-byte copy of
/// the suite's): every line through the one parser, `C4ID.parse(utf8:)`.
@Suite("ID Parse Vector Conformance")
struct IDParseVectorTests {

    struct Case {
        let line: Int
        let input: [UInt8]
        let expected: String
    }

    static func cases() throws -> [Case] {
        let url = Bundle.module.url(forResource: "cases", withExtension: "tsv", subdirectory: "IDParseVector")!
        let text = try String(contentsOf: url, encoding: .utf8)
        var out: [Case] = []
        for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            try #require(fields.count == 2, "line \(i + 1)")
            out.append(Case(line: i + 1, input: try hex(String(fields[0])), expected: String(fields[1])))
        }
        return out
    }

    static func hex(_ s: String) throws -> [UInt8] {
        let b = Array(s.utf8)
        try #require(b.count % 2 == 0)
        return try stride(from: 0, to: b.count, by: 2).map { i in
            try #require(UInt8(String(decoding: b[i ..< i + 2], as: UTF8.self), radix: 16))
        }
    }

    static func kind(_ e: C4ID.ParseError) -> String {
        switch e {
        case .length: return "length"
        case .prefix: return "prefix"
        case .character(let i): return "character \(i)"
        case .range: return "range"
        }
    }

    @Test("the vector holds its 117 cases")
    func count() throws {
        let all = try Self.cases()
        #expect(all.count == 117)
        #expect(all.filter { $0.expected.hasPrefix("ok ") }.count == 43)
    }

    @Test("every case parses to its digest, or is refused naming its kind")
    func everyCase() throws {
        for c in try Self.cases() {
            do {
                let id = try C4ID.parse(utf8: c.input)
                let digest = id.digest.map { String(format: "%02x", $0) }.joined()
                #expect(c.expected == "ok " + digest, "line \(c.line)")
                // A valid ID spells itself back, byte for byte.
                #expect(Array(id.string.utf8) == c.input, "line \(c.line)")
                #expect(C4ID(digest: id.digest).string == id.string, "line \(c.line)")
            } catch let e as C4ID.ParseError {
                #expect(c.expected == "refuse " + Self.kind(e), "line \(c.line): \(e)")
            }
        }
    }

    @Test("the String routes agree with the byte parser on every case that is UTF-8")
    func stringRoutesAgree() throws {
        for c in try Self.cases() {
            guard let s = String(validating: c.input, as: UTF8.self) else { continue }
            let ok = c.expected.hasPrefix("ok ")
            #expect((C4ID(s) != nil) == ok, "line \(c.line)")
            #expect(((try? C4ID.parse(s)) != nil) == ok, "line \(c.line)")
            // Codable: a JSON string holding the text. (The empty string is
            // the nil ID by this library's JSON convention.)
            if !s.isEmpty {
                let json = try JSONEncoder().encode([s])
                #expect(((try? JSONDecoder().decode([C4ID].self, from: json)) != nil) == ok, "line \(c.line)")
            }
        }
    }

    /// In a c4m, ID text that starts "c4" is read as an ID field (at the end
    /// of an entry) or a bare line, and goes through the parser: refused,
    /// naming the line and the kind. Text that doesn't start "c4" isn't read
    /// as an ID at all (it is refused as a damaged line, naming the line).
    @Test("in a c4m, an ID field or a bare line that is not a C4 ID is refused naming the line and the kind")
    func c4mRoutesRefuse() throws {
        for c in try Self.cases() where !c.expected.hasPrefix("ok ") {
            guard let s = String(validating: c.input, as: UTF8.self),
                  s.count == s.utf8.count, !s.contains(where: { $0.isNewline || $0 == " " || $0 == "\t" }),
                  c.input.count == 90
            else { continue }
            let kind = String(c.expected.dropFirst("refuse ".count))
            var texts = ["-rw-r--r-- 2026-01-02T09:04:00Z 1 a.txt \(s)\n"]
            if kind != "prefix" { texts.append("\(s)\n-rw-r--r-- 2026-01-02T09:04:00Z 1 a.txt -\n") }
            for text in texts {
                do {
                    _ = try Manifest.unmarshal(text)
                    Issue.record("line \(c.line): a c4m holding \(s) was read")
                } catch {
                    #expect("\(error)".contains("line 1"), "line \(c.line): \(error)")
                    if kind != "prefix" {
                        #expect("\(error)".contains(Self.message(kind)), "line \(c.line): \(error)")
                    }
                }
            }
        }
    }

    /// The ParseError message for a kind, as the vector spells the kind.
    static func message(_ kind: String) -> String {
        if kind == "length" { return "bytes long, and a C4 ID is 90" }
        if kind == "prefix" { return C4ID.ParseError.prefix.description }
        if kind == "range" { return C4ID.ParseError.range.description }
        let n = Int(kind.dropFirst("character ".count))!
        return C4ID.ParseError.character(n).description
    }
}
