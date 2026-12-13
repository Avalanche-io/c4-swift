import Testing
import Foundation
@testable import C4M

/// The shared merge vector (MergeVector, copied byte-identical from c4
/// core's c4m/testdata/merge-vector): two inputs per case, and what core's
/// Merge gives with the merge's time at 2026-01-05T12:00:00Z. merge is held
/// to it byte for byte: merged.c4m, and the conflicts in conflicts.txt.
///
/// Through 1.0.26 merge kept only the newer of a file with two contents,
/// reported no file-and-folder clash, and left a folder it changed with one
/// input's size and C4 ID.
@Suite("Merge vector")
struct MergeVectorTests {
    static let cases = ["content", "flat-add", "folder-both-add", "kind-deep", "kind-dir-file", "kind-file-dir", "nested"]
    static let clock = Date(timeIntervalSince1970: 1_767_614_400) // 2026-01-05T12:00:00Z

    static func text(_ name: String, _ file: String, _ ext: String) throws -> String {
        let url = Bundle.module.url(forResource: file, withExtension: ext, subdirectory: "MergeVector/\(name)")!
        return try String(contentsOf: url, encoding: .utf8)
    }

    static func conflictLines(_ conflicts: [MergeConflict]) -> String {
        let lines = conflicts.map { c in
            "\(c.path) local=\(c.localEntry?.name ?? "-") remote=\(c.remoteEntry?.name ?? "-")"
        }.sorted()
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    @Test("core's merged.c4m and conflicts.txt, byte for byte", arguments: cases)
    func vector(_ name: String) throws {
        let local = try Manifest.unmarshal(try Self.text(name, "local", "c4m"))
        let remote = try Manifest.unmarshal(try Self.text(name, "remote", "c4m"))
        let r = merge(base: Manifest(), local: local, remote: remote, now: Self.clock)
        #expect(Self.conflictLines(r.conflicts) == (try Self.text(name, "conflicts", "txt")))
        #expect(r.merged.marshal() == (try Self.text(name, "merged", "c4m")))
    }

    /// A file whose C4 ID is null names no content, so two such files are
    /// the same change only when their lines are identical: a null is "not
    /// known", never "the same". Here both sides change a null-ID file's
    /// size from the base's; it is a conflict and both versions are kept.
    @Test("two null-ID files with different lines are a conflict, both kept")
    func nullIDFiles() throws {
        func side(_ size: Int64, _ t: TimeInterval) -> Manifest {
            var m = Manifest()
            m.addEntry(Entry(mode: .file644, timestamp: Date(timeIntervalSince1970: t), size: size, name: "a.txt", depth: 0))
            return m
        }
        let r = merge(base: side(10, 1_700_000_000), local: side(20, 1_700_000_100), remote: side(30, 1_700_000_200), now: Self.clock)
        #expect(r.conflicts.map { $0.path } == ["a.txt"])
        let sizes = Dictionary(uniqueKeysWithValues: r.merged.entries.map { ($0.name, $0.size) })
        #expect(sizes == ["a.txt": 30, "a.txt.conflict": 20])

        let same = merge(base: side(10, 1_700_000_000), local: side(20, 1_700_000_100), remote: side(20, 1_700_000_100), now: Self.clock)
        #expect(same.conflicts.isEmpty)
        #expect(same.merged.entries.map { $0.size } == [20])
    }
}
