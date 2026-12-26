import Testing
import Foundation
@testable import C4M

/// The shared vector for the folder lines of a patch (ChangedFolderVector,
/// copied byte-identical from the Go reference's
/// c4m/testdata/changed-folder-vector). A folder line a patch adds or changes,
/// with entries under it, states the size and C4 ID of what the folder holds
/// once the patch is applied. One that doesn't is refused, naming the folder,
/// and is never derived again. Through 1.0.28 such a patch was applied.
@Suite("Changed folder vector")
struct ChangedFolderVectorTests {
    static let cases = ["added-wrong-id", "added-wrong-size", "null-size", "right", "wrong-id", "wrong-id-below", "wrong-size"]

    static func file(_ name: String, _ file: String, _ ext: String) throws -> String? {
        guard let url = Bundle.module.url(forResource: file, withExtension: ext, subdirectory: "ChangedFolderVector/\(name)") else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// The text of the refusal, or nil when `call` gives a result or another error.
    static func refusal(_ call: () throws -> Void) -> String? {
        do { try call() } catch C4MError.invalidEntry(_, let text) { return text } catch {}
        return nil
    }

    @Test("a chain resolves to resolved.c4m, or is refused naming refused.txt's folder", arguments: cases)
    func vector(_ name: String) throws {
        let chain = try Self.file(name, "chain", "c4m")!
        if let folder = try Self.file(name, "refused", "txt") {
            let text = Self.refusal { _ = try Manifest.unmarshal(chain) }
            #expect(text?.hasPrefix("the folder \(folder.dropLast()) states ") == true, "\(text ?? "not refused")")
            return
        }
        #expect(try Manifest.unmarshal(chain).marshal() == Self.file(name, "resolved", "c4m"))
    }

    @Test("every case in the vector is run")
    func everyCase() throws {
        let root = try #require(Bundle.module.url(forResource: "ChangedFolderVector", withExtension: nil))
        let have = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0 != "README.md" }
        #expect(have.sorted() == Self.cases)
    }

    // MARK: - applyPatch

    /// A tree whose d/ holds the file a, and a patch that adds b to it, d/'s
    /// line stating both.
    static func treeAndPatch() -> (base: Manifest, patch: Manifest, after: Manifest) {
        func tree(_ names: [String]) -> Manifest {
            var m = Manifest(entries: [Entry(mode: .dir755, timestamp: Date(timeIntervalSince1970: 1_700_000_000), size: -1, name: "d/")])
            for n in names {
                m.addEntry(Entry(mode: .file644, timestamp: Date(timeIntervalSince1970: 1_700_000_000), size: 1, name: n, c4id: C4ID.identify(string: n), depth: 1))
            }
            deriveDirs(&m, [(0, nil)], now: nil)
            return m
        }
        let after = tree(["a", "b"])
        return (tree(["a"]), Manifest(entries: [after.entries[0], after.entries[2]]), after)
    }

    @Test("applyPatch refuses a changed folder line with a wrong size or C4 ID, naming the stated and the found")
    func applyRefuses() throws {
        let (base, patch, after) = Self.treeAndPatch()
        #expect(try applyPatch(base: base, patch: patch).marshal() == after.marshal())
        let line = after.entries[0], other = C4ID.identify(string: "another folder")

        var wrongSize = patch
        wrongSize.entries[0].size += 1
        let size = try #require(Self.refusal { _ = try applyPatch(base: base, patch: wrongSize) })
        #expect(size.hasPrefix("the folder d/ states size \(line.size + 1) ") && size.contains("gives size \(line.size) "), "\(size)")

        var wrongID = patch
        wrongID.entries[0].c4id = other
        let id = try #require(Self.refusal { _ = try applyPatch(base: base, patch: wrongID) })
        #expect(id.contains("C4 ID \(other.string);") && id.contains("C4 ID \(line.c4id!.string):"), "\(id)")
    }

    @Test("a folder line restated unchanged, and one with a null C4 ID, are not checked")
    func notChecked() throws {
        let (base, patch, _) = Self.treeAndPatch()
        var restated = patch
        restated.entries[0] = base.entries[0]
        #expect(try applyPatch(base: base, patch: restated).entries.map(\.name) == ["d/", "a", "b"])
        var null = patch
        null.entries[0].c4id = nil
        null.entries[0].size = 7
        #expect(try applyPatch(base: base, patch: null).entries.map(\.name) == ["d/", "a", "b"])
    }
}
