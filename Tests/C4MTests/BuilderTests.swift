import Testing
import Foundation
@testable import C4M

@Suite("Builder Tests")
struct BuilderTests {

    @Test("Build simple manifest with files")
    func buildSimple() {
        let m = ManifestBuilder()
            .addFile("file1.txt", size: 100)
            .addFile("file2.txt", size: 200)
            .build()

        #expect(m.entries.count == 2)
        #expect(m.entries[0].name == "file1.txt")
        #expect(m.entries[1].name == "file2.txt")
    }

    @Test("Build manifest with directory and children")
    func buildWithDirectory() {
        let m = ManifestBuilder()
            .addFile("root.txt")
            .addDir("src/")
                .addFile("main.swift", size: 500)
                .addFile("utils.swift", size: 300)
            .end()
            .build()

        #expect(m.entries.count == 4)
    }

    @Test("Build manifest with nested directories")
    func buildNested() {
        let m = ManifestBuilder()
            .addDir("src/")
                .addDir("lib/")
                    .addFile("core.swift")
                .endDir()
                .addFile("app.swift")
            .end()
            .build()

        #expect(m.entries.count == 4)
        let srcEntry = m.entries.first { $0.name == "src/" }
        let libEntry = m.entries.first { $0.name == "lib/" }
        let coreEntry = m.entries.first { $0.name == "core.swift" }
        #expect(srcEntry?.depth == 0)
        #expect(libEntry?.depth == 1)
        #expect(coreEntry?.depth == 2)
    }

    @Test("Build manifest with base ID")
    func buildWithBase() {
        let baseID = C4ID.identify(string: "base")
        let m = ManifestBuilder()
            .withBaseID(baseID)
            .addFile("file.txt", size: 100)
            .build()

        #expect(m.base == baseID)
    }

    @Test("Build manifest with C4 IDs")
    func buildWithC4IDs() {
        let id = C4ID.identify(string: "content")
        let m = ManifestBuilder()
            .addFile("file.txt", size: 100, c4id: id)
            .build()

        #expect(m.entries[0].c4id == id)
    }

    @Test("DirBuilder ensures trailing slash")
    func dirTrailingSlash() {
        let m = ManifestBuilder()
            .addDir("notrailingslash")
                .addFile("child.txt")
            .end()
            .build()

        let dir = m.entries.first { $0.isDir }
        #expect(dir?.name == "notrailingslash/")
    }

    @Test("Build from existing manifest")
    func buildFromExisting() {
        var existing = Manifest()
        existing.addEntry(Entry(mode: .file644, name: "existing.txt"))

        let m = ManifestBuilder(manifest: existing)
            .addFile("new.txt")
            .build()

        #expect(m.entries.count == 2)
    }

    // MARK: - A folder's size (S108)

    // B: the core `c4 id` scan of a real tree (one.txt "ONE", two.txt "2",
    // sub/new.txt "n", sub/s.txt "s", every time 2026-01-02T09:04:00Z).
    static let bText = """
    -rw-r--r-- 2026-01-02T09:04:00Z 3 one.txt c454gVToL3YWZDPqy8ExXWuuXtYf37xyjPxmdEdctpNj2YzhPkwjq1xFCSPSJd5tjB93rdmsBvoDQofN71sjepHR1Z
    -rw-r--r-- 2026-01-02T09:04:00Z 1 two.txt c42J2Htcb9fK4NRfP9JuZ3Qjrrf53kbi9rXXnswKMFAqo7mYdZMva1am9HfKREgyaYUYxa2Xrk7dcUU71bgLrFiPDV
    drwxr-xr-x 2026-01-02T09:04:00Z 266 sub/ c45zaR4gzcZTro4z8ex4NvYKTmGhvqPvEVezP95TS18JAaPLFbjJY3uBthpXDbnHDkSK1QiCekZdTLcZUtoPeiJvFY
      -rw-r--r-- 2026-01-02T09:04:00Z 1 new.txt c43uf3jS3VszdicjDJA3pQUnt2vMk4W5avYquV42FDjVQa4Aif9qm7BZBELr6z52BkeM1AuW7PaHZSZmSPEJYxGkxU
      -rw-r--r-- 2026-01-02T09:04:00Z 1 s.txt c41tAS4tnm2db6KMW39oBi6wCcKHVGKwe5PenHsAcLwPNhhTtrgEnNhGALqYp5u1cLVxtcnMyvevt9woZGscdDQx9E

    """
    static let t = Date(timeIntervalSince1970: 1767344640)  // 2026-01-02T09:04:00Z
    static func id(_ s: String) -> C4ID { C4ID(s)! }

    @Test("a folder added without a size has the size of what is under it, as core's scan gives it")
    func folderSizeDerived() throws {
        let m = ManifestBuilder()
            .addFile("one.txt", timestamp: Self.t, size: 3, c4id: Self.id("c454gVToL3YWZDPqy8ExXWuuXtYf37xyjPxmdEdctpNj2YzhPkwjq1xFCSPSJd5tjB93rdmsBvoDQofN71sjepHR1Z"))
            .addFile("two.txt", timestamp: Self.t, size: 1, c4id: Self.id("c42J2Htcb9fK4NRfP9JuZ3Qjrrf53kbi9rXXnswKMFAqo7mYdZMva1am9HfKREgyaYUYxa2Xrk7dcUU71bgLrFiPDV"))
            .addDir("sub", timestamp: Self.t, c4id: Self.id("c45zaR4gzcZTro4z8ex4NvYKTmGhvqPvEVezP95TS18JAaPLFbjJY3uBthpXDbnHDkSK1QiCekZdTLcZUtoPeiJvFY"))
                .addFile("new.txt", timestamp: Self.t, size: 1, c4id: Self.id("c43uf3jS3VszdicjDJA3pQUnt2vMk4W5avYquV42FDjVQa4Aif9qm7BZBELr6z52BkeM1AuW7PaHZSZmSPEJYxGkxU"))
                .addFile("s.txt", timestamp: Self.t, size: 1, c4id: Self.id("c41tAS4tnm2db6KMW39oBi6wCcKHVGKwe5PenHsAcLwPNhhTtrgEnNhGALqYp5u1cLVxtcnMyvevt9woZGscdDQx9E"))
            .end()
            .build()
        #expect(try m.getEntry(path: "sub/")?.size == 266)
        #expect(m.marshal() == Self.bText)
        #expect(try m.computeC4ID() == (try Manifest.unmarshal(Self.bText).computeC4ID()))
    }

    @Test("a nested folder's size counts the folder under it")
    func nestedFolderSize() throws {
        let m = ManifestBuilder()
            .addDir("a")
                .addDir("b")
                    .addFile("f.txt", size: 5)
                .endDir()
            .end()
            .build()
        // The same tree with the folder sizes left null, derived the way the
        // library derives a null folder size everywhere else.
        var same = ManifestBuilder().addDir("a", size: -1).addDir("b", size: -1).addFile("f.txt", size: 5).end().build()
        same.canonicalize()
        let b = try #require(m.getEntry(path: "a/b/")?.size)
        let a = try #require(m.getEntry(path: "a/")?.size)
        #expect(b > 5)
        #expect(a > b)
        #expect(try b == same.getEntry(path: "a/b/")?.size)
        #expect(try a == same.getEntry(path: "a/")?.size)
    }

    @Test("a null size under a folder leaves the folder's size null, never 0")
    func nullChildLeavesNull() throws {
        let m = ManifestBuilder()
            .addDir("a")
                .addFile("known.txt", size: 5)
                .addFile("unknown.txt", size: -1)
            .end()
            .addDir("b")
                .addDir("c")
                    .addFile("unknown.txt", size: -1)
                .endDir()
            .end()
            .build()
        #expect(try m.getEntry(path: "a/")?.size == -1)
        #expect(try m.getEntry(path: "b/c/")?.size == -1)
        #expect(try m.getEntry(path: "b/")?.size == -1)
    }

    @Test("an empty folder is 0; one carried by reference stays null; a stated size is kept")
    func emptyReferenceStated() throws {
        let elsewhere = C4ID.identify(string: "a listing held elsewhere")
        let m = ManifestBuilder()
            .addDir("empty").end()
            .addDir("byref", c4id: elsewhere).end()
            .addDir("stated", size: 42)
                .addFile("f.txt", size: 5)
            .end()
            .build()
        #expect(try m.getEntry(path: "empty/")?.size == 0)
        #expect(try m.getEntry(path: "byref/")?.size == -1)
        #expect(try m.getEntry(path: "stated/")?.size == 42)
    }
}
