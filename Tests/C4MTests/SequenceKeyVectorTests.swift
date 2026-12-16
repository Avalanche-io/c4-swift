import Testing
import Foundation
@testable import C4M

/// Each field of the key frames are grouped by keeps its frames apart.
/// SequenceKeyVector/ holds the Go reference's scans of one folder per field
/// (see its README.md): `c4 id` and `c4 id -S`.
///
/// Through 1.0.26 the key joined its fields with "|" and none was quoted,
/// so `f|0001x` (prefix `f|`, suffix `x`) and `f0001|x` (prefix `f`, suffix
/// `|x`) had one key: `f|0001x`, `f|0002x` and `f0003|x` folded into a range
/// naming two files that don't exist.
@Suite("Sequence Key Vector Conformance")
struct SequenceKeyVectorTests {

    static let cases = ["pipe", "pipeshort", "suffixes", "widths"]

    static func text(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "c4m", subdirectory: "SequenceKeyVector"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("the fold of each folder's plain scan is the Go reference's -S scan, byte for byte", arguments: cases)
    func foldIsTheScan(_ name: String) throws {
        let folded = try detectSequences(in: try Manifest.unmarshal(try Self.text("\(name).unfolded")))
        #expect(try folded.marshal() == (try Self.text(name)))
    }

    @Test("every range names only files the folder holds", arguments: cases)
    func rangesNameOnlyFilesThatExist(_ name: String) throws {
        let plain = try Manifest.unmarshal(try Self.text("\(name).unfolded"))
        let held = Set(plain.entries.map(\.name))
        let folded = try detectSequences(in: plain)
        var named: [String] = []
        for e in folded.entries {
            guard e.isSequence else {
                named.append(e.name)
                continue
            }
            named += try expandSequencePattern(e.name)
        }
        #expect(Set(named) == held, "named \(named.sorted()), held \(held.sorted())")
        #expect(named.count == held.count, "a file is named twice: \(named.sorted())")
    }
}
