import Testing
import Foundation
@testable import C4M

// subtract gives the c4m of the filesystem holding what remains: every
// remaining entry and every folder above one, each the base's line. A
// folder's size and C4 ID are derived from what the result holds; a folder
// whose derived C4 ID equals the base's keeps its stated time, and any
// other takes the time of the call; a folder left with nothing is size 0
// with the empty listing's C4 ID. That is the rule of the Go reference's
// filters and c4 intersect.
//
// Through 1.0.26 subtract placed each remaining entry by its own path and
// added no folder above it, so removing a folder line while its children
// remained wrote them after another folder: they read back under it (a
// silent re-parent), or under no folder. Each test compares the paths
// meant with the paths the marshalled text reads back at.
@Suite("subtract keeps ancestors", .serialized)
struct SubtractAncestorsTests {
    static let clock = Date(timeIntervalSince1970: 1_797_069_600) // 2026-12-12T10:00:00Z

    static func base() throws -> Manifest {
        let url = Bundle.module.url(forResource: "base", withExtension: "c4m", subdirectory: "SubtractVector")!
        return try Manifest.unmarshal(try String(contentsOf: url, encoding: .utf8))
    }

    // A manifest of the base's entries at these paths (and the folders
    // above them, so each path is the base's).
    static func part(_ m: Manifest, _ keep: Set<String>) -> Manifest {
        var out = Manifest()
        var stack: [String] = []
        for e in m.entries {
            while stack.count > e.depth { stack.removeLast() }
            let p = stack.joined() + e.name
            if e.isDir { stack.append(e.name) }
            if keep.contains(p) || keep.contains(where: { $0.hasPrefix(p) && p.hasSuffix("/") }) {
                out.addEntry(e)
            }
        }
        return out
    }

    static func paths(_ m: Manifest) -> [String] {
        var out: [String] = []
        var stack: [String] = []
        for e in m.entries {
            while stack.count > e.depth { stack.removeLast() }
            out.append(stack.joined() + e.name)
            if e.isDir { stack.append(e.name) }
        }
        return out.sorted()
    }

    static func line(_ m: Manifest, _ path: String) -> Entry? {
        var stack: [String] = []
        for e in m.entries {
            while stack.count > e.depth { stack.removeLast() }
            if stack.joined() + e.name == path { return e }
            if e.isDir { stack.append(e.name) }
        }
        return nil
    }

    static func readsBackAsMeant(_ r: Manifest, _ meant: [String]) throws {
        #expect(paths(r) == meant.sorted())
        let back = try Manifest.unmarshal(r.marshal())
        #expect(paths(back) == meant.sorted(), "read back:\n\(r.marshal())")
    }

    // The call's time, 300 ms into a second (written as the whole second).
    static let now = clock.addingTimeInterval(0.3)

    @Test("removing two files: their folder is kept and re-derived at the time of the call")
    func removingFiles() throws {
        let base = try Self.base()
        let r = try subtract(Self.part(base, ["sub/gone.txt", "sub/mid.txt"]), from: base, now: Self.now)
        try Self.readsBackAsMeant(r, ["sub/", "sub/deep/", "sub/deep/leaf.txt", "top.txt"])
        // deep/ holds what it held: the base's line, time included.
        #expect(Self.line(r, "sub/deep/") == Self.line(base, "sub/deep/"))
        let sub = try #require(Self.line(r, "sub/"))
        let was = try #require(Self.line(base, "sub/"))
        #expect(sub.mode == was.mode)
        #expect(sub.c4id != was.c4id && sub.size != was.size)
        #expect(sub.timestamp == Self.clock)
        var listing = Manifest()
        var deep = try #require(Self.line(r, "sub/deep/"))
        deep.depth = 0
        listing.addEntry(deep)
        #expect(try sub.c4id == listing.computeC4ID())
        #expect(sub.size == deep.size + Int64(deep.canonical.utf8.count) + 1)
    }

    @Test("removing a folder's line while its children remain: they read back where they were")
    func removingAFolderLine() throws {
        // Through 1.0.26 this put gone.txt, mid.txt and deep/ under top-level
        // order after top.txt, and they read back under the wrong folder.
        // The line has a null C4 ID: one with sub/'s C4 ID and nothing
        // listed stands for the whole folder (ByReferenceVectorTests).
        let base = try Self.base()
        var remove = Manifest()
        var line = try #require(Self.line(base, "sub/"))
        line.c4id = nil
        remove.addEntry(line)
        let r = try subtract(remove, from: base, now: Self.now)
        try Self.readsBackAsMeant(r, Self.paths(base))
        // Every folder still holds what it held: each is the base's line.
        for p in Self.paths(base) { #expect(Self.line(r, p) == Self.line(base, p), "\(p)") }
    }

    @Test("removing a whole subtree removes the folder")
    func removingASubtree() throws {
        let base = try Self.base()
        let r = try subtract(Self.part(base, ["sub/gone.txt", "sub/mid.txt", "sub/deep/leaf.txt"]), from: base, now: Self.now)
        try Self.readsBackAsMeant(r, ["top.txt"])
    }

    @Test("removing a folder's only file, the folder named with it: both go, and its parent changes")
    func removingAFoldersOnlyFile() throws {
        // A nested path can only be named with the folders above it, so the
        // remove set holds sub/deep/ too; with nothing left in it, it goes.
        let base = try Self.base()
        let r = try subtract(Self.part(base, ["sub/deep/leaf.txt"]), from: base, now: Self.now)
        try Self.readsBackAsMeant(r, ["sub/", "sub/gone.txt", "sub/mid.txt", "top.txt"])
        let sub = try #require(Self.line(r, "sub/"))
        #expect(sub.c4id != Self.line(base, "sub/")?.c4id)
        #expect(sub.timestamp == Self.clock)
    }

    @Test("a folder changed above a changed folder is derived from that one's final line")
    func nestedChange() throws {
        // deep/ holds leaf.txt and other.txt; removing leaf.txt changes deep/
        // and so sub/, whose listing must read deep/'s final line.
        var base = try Self.base()
        let at = base.entries.firstIndex { $0.name == "leaf.txt" }!
        base.entries.insert(Entry(mode: .file644, timestamp: base.entries[at].timestamp, size: 2, name: "other.txt",
                                  c4id: C4ID.identify(string: "o\n"), depth: 2), at: at + 1)
        let r = try subtract(Self.part(base, ["sub/deep/leaf.txt"]), from: base, now: Self.now)
        try Self.readsBackAsMeant(r, ["sub/", "sub/deep/", "sub/deep/other.txt", "sub/gone.txt", "sub/mid.txt", "top.txt"])
        func listingID(_ folder: String) throws -> C4ID {
            var listing = Manifest()
            var stack: [String] = []
            for e in r.entries {
                while stack.count > e.depth { stack.removeLast() }
                if stack.joined() == folder {
                    var c = e
                    c.depth = 0
                    listing.addEntry(c)
                }
                if e.isDir { stack.append(e.name) }
            }
            return try listing.computeC4ID()
        }
        #expect(try Self.line(r, "sub/deep/")?.c4id == listingID("sub/deep/"))
        #expect(try Self.line(r, "sub/")?.c4id == listingID("sub/"))
        #expect(Self.line(r, "sub/deep/")?.timestamp == Self.clock)
    }

    @Test("removing nothing gives the base; the base is unchanged")
    func removingNothing() throws {
        let base = try Self.base()
        let before = base.marshal()
        let r = try subtract(Manifest(), from: base, now: Self.now)
        #expect(r.marshal() == before)
        #expect(base.marshal() == before)
    }
}
