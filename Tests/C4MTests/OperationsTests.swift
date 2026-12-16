import Testing
import Foundation
@testable import C4M

@Suite("Operations Tests")
struct OperationsTests {

    private func makeManifest(_ names: [String]) -> Manifest {
        var m = Manifest()
        for name in names {
            m.addEntry(Entry(mode: .file644, size: 100, name: name))
        }
        return m
    }

    @Test("Diff: identify additions")
    func diffAdditions() throws {
        let a = makeManifest(["file1.txt"])
        let b = makeManifest(["file1.txt", "file2.txt"])

        let result = try diff(lhs: a, rhs: b)
        #expect(result.added.entries.count == 1)
        #expect(result.added.entries[0].name == "file2.txt")
        #expect(result.removed.entries.isEmpty)
    }

    @Test("Diff: identify removals")
    func diffRemovals() throws {
        let a = makeManifest(["file1.txt", "file2.txt"])
        let b = makeManifest(["file1.txt"])

        let result = try diff(lhs: a, rhs: b)
        #expect(result.removed.entries.count == 1)
        #expect(result.removed.entries[0].name == "file2.txt")
    }

    @Test("Diff: identify modifications")
    func diffModifications() throws {
        var a = Manifest()
        a.addEntry(Entry(mode: .file644, size: 100, name: "file.txt"))

        var b = Manifest()
        b.addEntry(Entry(mode: .file644, size: 200, name: "file.txt"))

        let result = try diff(lhs: a, rhs: b)
        #expect(result.modified.entries.count == 1)
    }

    @Test("Diff: identify same entries")
    func diffSame() throws {
        let id = C4ID.identify(string: "content")
        var a = Manifest()
        a.addEntry(Entry(mode: .file644, size: 100, name: "file.txt", c4id: id))

        var b = Manifest()
        b.addEntry(Entry(mode: .file644, size: 100, name: "file.txt", c4id: id))

        let result = try diff(lhs: a, rhs: b)
        #expect(result.same.entries.count == 1)
        #expect(result.isEmpty)
    }

    @Test("Diff: empty manifests")
    func diffEmpty() throws {
        let result = try diff(lhs: Manifest(), rhs: Manifest())
        #expect(result.isEmpty)
    }

    @Test("Union combines entries")
    func unionCombines() throws {
        let a = makeManifest(["file1.txt"])
        let b = makeManifest(["file2.txt"])

        let result = try union(a, b)
        #expect(result.entries.count == 2)
    }

    @Test("Union deduplicates by name")
    func unionDeduplicates() throws {
        let a = makeManifest(["file1.txt"])
        let b = makeManifest(["file1.txt", "file2.txt"])

        let result = try union(a, b)
        #expect(result.entries.count == 2)
    }

    @Test("Intersect finds common entries")
    func intersectCommon() throws {
        let a = makeManifest(["file1.txt", "file2.txt"])
        let b = makeManifest(["file2.txt", "file3.txt"])

        let result = try intersect(a, b)
        #expect(result.entries.count == 1)
        #expect(result.entries[0].name == "file2.txt")
    }

    @Test("Intersect with disjoint sets")
    func intersectDisjoint() throws {
        let a = makeManifest(["file1.txt"])
        let b = makeManifest(["file2.txt"])

        let result = try intersect(a, b)
        #expect(result.entries.isEmpty)
    }

    @Test("Subtract removes entries")
    func subtractRemoves() throws {
        let base = makeManifest(["file1.txt", "file2.txt", "file3.txt"])
        let remove = makeManifest(["file2.txt"])

        let result = try subtract(remove, from: base)
        #expect(result.entries.count == 2)
        #expect(!result.entries.contains { $0.name == "file2.txt" })
    }

    @Test("Subtract with no overlap")
    func subtractNoOverlap() throws {
        let base = makeManifest(["file1.txt"])
        let remove = makeManifest(["file2.txt"])

        let result = try subtract(remove, from: base)
        #expect(result.entries.count == 1)
    }

    // A base tree: a.txt, docs/ holding readme.md.
    private func makeTree() -> Manifest {
        var m = Manifest()
        m.addEntry(Entry(mode: .file644, size: 3, name: "a.txt"))
        m.addEntry(Entry(mode: .dir755, size: 10, name: "docs/"))
        m.addEntry(Entry(mode: .file644, size: 6, name: "readme.md", depth: 1))
        return m
    }

    @Test("ApplyPatch: a directory restated identically with a child under it is deepened, not removed")
    func applyPatchDeepensRestatedDirectory() throws {
        let base = makeTree()
        var patch = Manifest()
        patch.addEntry(Entry(mode: .dir755, size: 10, name: "docs/"))
        patch.addEntry(Entry(mode: .file644, size: 5, name: "guide.md", depth: 1))

        let result = try applyPatch(base: base, patch: patch)
        #expect(result.entries.map { $0.name }.sorted() == ["a.txt", "docs/", "guide.md", "readme.md"])
    }

    @Test("ApplyPatch: a directory restated alone is removed together with its descendants")
    func applyPatchRemovesDirectoryWithDescendants() throws {
        let base = makeTree()
        var patch = Manifest()
        patch.addEntry(Entry(mode: .dir755, size: 10, name: "docs/"))

        let result = try applyPatch(base: base, patch: patch)
        #expect(result.entries.map { $0.name } == ["a.txt"])
    }
}
