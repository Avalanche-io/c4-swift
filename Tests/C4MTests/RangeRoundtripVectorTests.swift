import Testing
import Foundation
@testable import C4M

/// Cross-implementation vector: a folded range round-trips.
/// RangeRoundtripVector/ is a byte-identical copy of the Go reference repo's
/// c4m/testdata/range-roundtrip-vector/ at c4 release/1.0.27 04a6517 (see
/// its README.md); RangeRoundtripUnfolded/ holds the Go reference's scans
/// of the same trees without sequence detection (see its README.md).
///
/// This port has no scanner and no materialiser, so the vector's rule is
/// checked where this port meets it: its sequence detection, given the Go
/// reference's unfolded scan of a tree, writes the Go reference's folded scan
/// (`c4 id -S`) byte for byte, and each folded file re-encodes to itself.
///
/// A folder above a range lists the range, not its frames, so it is a
/// different folder (ruled 2026-11-13 by the maintainer: "A folded sequence
/// is a different thing then the original listing"): its size and C4 ID are
/// the folded listing's, and its time is its own. Through 1.0.26 every folder
/// kept the unfolded size and C4 ID (down1's shot/ read 441 against the Go
/// reference's 445), so any tree with a range below its root had another
/// description ID.
@Suite("Range Roundtrip Vector Conformance")
struct RangeRoundtripVectorTests {

    static let cases = ["one", "down1", "down2", "two", "beside", "gaps", "unpadded", "mixed", "nulltime"]

    private static func text(_ name: String, _ dir: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "c4m", subdirectory: dir))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("detectSequences on the Go reference's unfolded scan writes its folded scan byte for byte", arguments: cases)
    func foldWritesTheVector(_ name: String) throws {
        let unfolded = try Manifest.unmarshal(try Self.text("\(name).unfolded", "RangeRoundtripUnfolded"))
        let folded = try detectSequences(in: unfolded)
        #expect(try folded.marshal() == (try Self.text(name, "RangeRoundtripVector")))
    }

    @Test("each case's folded description re-encodes to itself", arguments: cases)
    func roundTrip(_ name: String) throws {
        let text = try Self.text(name, "RangeRoundtripVector")
        #expect(try Manifest.unmarshal(text).marshal() == text)
    }

    @Test("folding gives each case the description ID in ids.txt", arguments: cases)
    func descriptionID(_ name: String) throws {
        let url = try #require(Bundle.module.url(forResource: "ids", withExtension: "txt", subdirectory: "RangeRoundtripVector"))
        let ids = try String(contentsOf: url, encoding: .utf8)
        let rows = ids.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: "\t").map(String.init) }
        let want = try #require(rows.first { $0.first == name }?.last)
        let folded = try detectSequences(in: try Manifest.unmarshal(try Self.text("\(name).unfolded", "RangeRoundtripUnfolded")))
        #expect(try folded.computeC4ID().string == want)
    }

    @Test("a folder above a range keeps its own time; only its size and C4 ID follow the folded listing")
    func folderAboveARangeKeepsItsTime() throws {
        let unfolded = try Manifest.unmarshal(try Self.text("down2.unfolded", "RangeRoundtripUnfolded"))
        let folded = try detectSequences(in: unfolded)
        for (a, b) in zip(unfolded.entries.filter(\.isDir), folded.entries.filter(\.isDir)) {
            #expect(a.name == b.name)
            #expect(a.timestamp == b.timestamp, "\(a.name) time")
            #expect(a.c4id != b.c4id, "\(a.name) C4 ID")
        }
    }

    @Test("a folder with no range made under it keeps its stated line, before or after the range's folder")
    func folderWithoutARangeKeepsItsLine() throws {
        var m = try Manifest.unmarshal(try Self.text("down2.unfolded", "RangeRoundtripUnfolded"))
        let seq = try #require(m.entries.firstIndex { $0.name == "seq/" })
        let readme = try #require(m.entries.first { $0.name == "readme.txt" })
        var child = readme
        child.depth = 1
        // Each stated with a size its children don't give, so a derivation shows.
        let before = Entry(mode: m.entries[seq].mode, timestamp: m.entries[seq].timestamp, size: 12345, name: "aa/", c4id: readme.c4id, depth: 0)
        let after = Entry(mode: m.entries[seq].mode, timestamp: m.entries[seq].timestamp, size: 54321, name: "zz/", c4id: readme.c4id, depth: 0)
        m.entries.insert(contentsOf: [before, child], at: seq)
        m.addEntry(after)
        m.addEntry(child)
        let folded = try detectSequences(in: m)
        #expect(folded.entries.first { $0.name == "aa/" } == before)
        #expect(folded.entries.first { $0.name == "zz/" } == after)
        #expect(folded.entries.first { $0.name == "seq/" }?.size == 581)
    }
}
