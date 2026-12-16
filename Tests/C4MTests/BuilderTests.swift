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

    // MARK: - A folder's size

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

    /// A folder inside a folder, nothing stated on either: the text the
    /// builder writes is core's `c4 id` normaliser's text for the same tree,
    /// byte for byte (taken from core's normaliser on 1.0.28). Each folder's
    /// C4 ID is derived before its parent's size, which counts the child's
    /// line, C4 ID included: through 1.0.27 lib/ was written with no C4 ID
    /// and src/ 89 bytes short (1252, where core derives 1341).
    @Test("a folder inside a folder gets its C4 ID before its parent's size, as core's normaliser derives them")
    func nestedFolderSizeAndID() throws {
        let t = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01T00:00:00Z
        func id(_ s: String) -> C4ID { C4ID.identify(string: s) }
        let m = ManifestBuilder()
            .addFile("root.txt", timestamp: t, size: 9, c4id: id("root file"))
            .addDir("src/", timestamp: t)
                .addFile("a.swift", timestamp: t, size: 500, c4id: id("a"))
                .addFile("b.swift", timestamp: t, size: 300, c4id: id("b"))
                .addDir("lib/", timestamp: t)
                    .addFile("core.swift", timestamp: t, size: 3, c4id: id("core"))
                .endDir()
            .end()
            .build()
        #expect(m.marshal() == """
        -rw-r--r-- 2026-01-01T00:00:00Z 9 root.txt c432e6bR6xzQxuRiXSf5Q1W3GERz4t5st8dZJAybzfJRhgxTs8iPVTgk9ua8iwKh6fMQ9msHfqE2RKWsQTbG9Joanx
        drwxr-xr-x 2026-01-01T00:00:00Z 1341 src/ c41srnzSRisLvyfNBvDrfg8fbRUFfmdkVkX8G3wrQUgf3mJVxm19qMCCdYHSDrk99qjDWz3GZiwXzES1rQ676uN3B7
          -rw-r--r-- 2026-01-01T00:00:00Z 500 a.swift c41dF3bGD8iqVcrJJQpS6fEsVgg9iKeNHGCCEhK2C2cGYRm2dx8xeFU1wKbkBsCWdefaz82KeyfbBf8Pfkpm4C56cc
          -rw-r--r-- 2026-01-01T00:00:00Z 300 b.swift c42eZGVoPnaooPQKkZQFrwnTKhsHwi8GZftxNyzKBfx3dZJm5Zzuy6JbTA2eZDLdL8PCPQ51f3SvLLBA7V3fjLZ8Nm
          drwxr-xr-x 2026-01-01T00:00:00Z 139 lib/ c41axaVnK8PGEKP8A4VKRD8d5RibC7otpqwfk5Ts2obnp3bQeW5zYDARc2VKV5LdwCVh4Sz3Y61HYKXAWHKrjoZHRq
            -rw-r--r-- 2026-01-01T00:00:00Z 3 core.swift c45T6BpS92PhkCPKj5ETtKyZyseJ8TGoS6XRBGKKp6oumFdNhhRDTKLWtPwgmA89ghCt629RGEPCXweREs81MQ2rXP

        """)
    }

    @Test("a stated size is kept, null included, and the C4 ID not stated is still derived")
    func statedSizeKeptIDDerived() throws {
        let f = C4ID.identify(string: "f")
        let m = ManifestBuilder()
            .addDir("snapshots/", size: -1)
                .addFile("000.json", size: 8, c4id: f)
            .end()
            .addDir("plain/")
                .addFile("000.json", size: 8, c4id: f)
            .end()
            .addDir("stated/", size: 7, c4id: f)
                .addFile("x.txt", size: 1, c4id: f)
            .end()
            .build()
        let snapshots = try #require(try m.getEntry(path: "snapshots/"))
        let plain = try #require(try m.getEntry(path: "plain/"))
        #expect(snapshots.size == -1)
        #expect(snapshots.c4id != nil)
        #expect(snapshots.c4id == plain.c4id)
        #expect(plain.size > 8)
        #expect(try m.getEntry(path: "stated/")?.size == 7)
        #expect(try m.getEntry(path: "stated/")?.c4id == f)
    }

    @Test("a stated null size under a folder leaves that folder's derived size null")
    func statedNullChildSize() throws {
        let f = C4ID.identify(string: "f")
        let m = ManifestBuilder()
            .addDir("a/")
                .addDir("b/", size: -1)
                    .addFile("x.txt", size: 1, c4id: f)
                .endDir()
            .end()
            .build()
        #expect(try m.getEntry(path: "a/b/")?.size == -1)
        #expect(try m.getEntry(path: "a/")?.size == -1)
        #expect(try m.getEntry(path: "a/")?.c4id != nil)
    }

    @Test("a C4 ID stated, null included, is kept while the size is derived")
    func statedIDKept() throws {
        let f = C4ID.identify(string: "f")
        let m = ManifestBuilder()
            .addDir("nullid/", c4id: nil)
                .addFile("x.txt", size: 1, c4id: f)
            .end()
            .addDir("named/", c4id: f)
                .addFile("x.txt", size: 1, c4id: f)
            .end()
            .build()
        let a = try #require(try m.getEntry(path: "nullid/"))
        let b = try #require(try m.getEntry(path: "named/"))
        #expect(a.c4id == nil)
        #expect(b.c4id == f)
        #expect(a.size > 1)
        #expect(b.size == a.size)
    }

    @Test("an empty folder is size 0 with the empty listing's C4 ID; one carried by reference keeps its C4 ID")
    func emptyAndByReference() throws {
        let elsewhere = C4ID.identify(string: "a listing held elsewhere")
        let m = ManifestBuilder()
            .addDir("empty/").end()
            .addDir("byref/", c4id: elsewhere).end()
            .addDir("emptyref/", c4id: C4ID.identify(data: Data())).end()
            .addDir("nullref/", c4id: nil).end()
            .build()
        #expect(try m.getEntry(path: "empty/")?.size == 0)
        #expect(try m.getEntry(path: "empty/")?.c4id == C4ID.identify(data: Data()))
        #expect(try m.getEntry(path: "byref/")?.size == -1)
        #expect(try m.getEntry(path: "byref/")?.c4id == elsewhere)
        #expect(try m.getEntry(path: "emptyref/")?.size == 0)
        #expect(try m.getEntry(path: "nullref/")?.size == -1)
        #expect(try m.getEntry(path: "nullref/")?.c4id == nil)
    }

    @Test("a fragment's folders are not derived: what is unstated is null")
    func fragmentNotDerived() throws {
        let m = ManifestBuilder()
            .withBaseID(C4ID.identify(string: "base"))
            .addDir("sub/")
                .addFile("new.txt", size: 1, c4id: C4ID.identify(string: "n"))
            .end()
            .build()
        let sub = try #require(m.entries.first { $0.name == "sub/" })
        #expect(sub.size == -1)
        #expect(sub.c4id == nil)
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
