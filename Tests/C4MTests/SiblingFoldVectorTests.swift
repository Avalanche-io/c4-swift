import Testing
import Foundation
@testable import C4M

/// Frames fold only among the files of one folder. SiblingFoldVector/ holds
/// the Go reference's scans of trees whose frame names repeat across
/// folders (see its README.md): `c4 id` and `c4 id -S`.
///
/// Through 1.0.26 detectSequences grouped frames by depth and name, so
/// frames in sibling folders at one depth were pooled: a render split over
/// part1/ and part2/ became one range in part1/ with part2/ holding nothing,
/// and two shots numbered alike both took the second shot's frames, as the
/// Go reference's scanner did before its own fix.
@Suite("Sibling Fold Vector Conformance")
struct SiblingFoldVectorTests {

    static let cases = ["shots", "two", "split", "continuation", "deep", "samenumbers", "samecontent", "noframes"]

    static func text(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "c4m", subdirectory: "SiblingFoldVector"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Each entry's full path, in order, duplicates kept.
    static func paths(_ m: Manifest) -> [String] {
        var stack: [String] = []
        var out: [String] = []
        for e in m.entries {
            while stack.count > e.depth { stack.removeLast() }
            out.append(stack.joined() + e.name)
            if e.isDir { stack.append(e.name) }
        }
        return out
    }

    @Test("the fold puts every file and range where the Go reference's -S scan has it, with the same line", arguments: cases)
    func foldGroupsOnlySiblings(_ name: String) throws {
        let folded = try detectSequences(in: try Manifest.unmarshal(try Self.text("\(name).unfolded")))
        let scan = try Manifest.unmarshal(try Self.text(name))
        let got = Self.paths(folded), want = Self.paths(scan)
        try #require(got == want, "paths \(got), want \(want)")
        for (a, b) in zip(folded.entries, scan.entries) where !a.isDir {
            var x = a, y = b
            x.depth = 0
            y.depth = 0
            #expect(x.description == y.description, "\(a.name)")
        }
    }

    @Test("the fold of each tree's plain scan is the Go reference's -S scan, byte for byte", arguments: cases)
    func foldIsTheScan(_ name: String) throws {
        let folded = try detectSequences(in: try Manifest.unmarshal(try Self.text("\(name).unfolded")))
        #expect(try folded.marshal() == (try Self.text(name)))
    }

    @Test("a folder's frames listed before and after its subfolder fold as one range")
    func framesAroundASubfolder() throws {
        let t = Date(timeIntervalSince1970: 1_767_323_040)
        func file(_ n: String, _ d: Int) -> Entry {
            Entry(mode: FileMode(rawValue: 0o644), timestamp: t, size: Int64(n.utf8.count), name: n, c4id: C4ID.identify(string: n), depth: d)
        }
        var m = Manifest()
        m.addEntry(Entry(mode: FileMode(rawValue: 0x4000 | 0o755), timestamp: t, size: -1, name: "a/", depth: 0))
        m.addEntry(file("f.0001.exr", 1))
        m.addEntry(file("f.0002.exr", 1))
        m.addEntry(Entry(mode: FileMode(rawValue: 0x4000 | 0o755), timestamp: t, size: -1, name: "sub/", depth: 1))
        m.addEntry(file("g.txt", 2))
        m.addEntry(file("f.0003.exr", 1))
        let ranges = try detectSequences(in: m).entries.filter(\.isSequence)
        #expect(ranges.map(\.name) == ["f.[0001-0003].exr"])
        #expect(ranges.first?.depth == 1)
    }
}
