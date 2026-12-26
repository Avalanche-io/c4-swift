import Testing
import Foundation
@testable import C4M

// A c4m can give a folder as one line: its C4 ID, with nothing listed under
// it. What it holds is not in the c4m, and this library reads no store, so an
// operation that makes a tree throws where its answer depends on it, naming
// the folder, and carries the line where it doesn't. Through 1.0.28 every
// one of them took such a folder for an empty one.
@Suite("A folder given as one line")
struct ByReferenceVectorTests {
    typealias Fixture = SubtractAncestorsTests

    /// The path of the folder the refusal names, or nil when `call` gives a
    /// result or another error.
    static func refused(_ call: () throws -> Void) -> String? {
        do { try call() } catch let error as C4MError {
            guard case .unresolvedBase(let id, let operation) = error,
                  let mark = operation.range(of: ": the folder ") else { return nil }
            let path = String(operation[mark.upperBound...])
            let text = "\(error)"
            #expect(text.contains(id.string) && text.contains("the folder \(path) ") && !text.contains("fragment"), "\(text)")
            return path
        } catch {}
        return nil
    }

    // MARK: - merge: the shared vector, byte for byte from the Go reference

    static let cases = ["a-folder-down", "base-both-changed", "base-changed-side", "base-listed-local-same", "base-listed-remote-same",
                        "base-local-unchanged", "base-local-unchanged-emptied", "base-remote-unchanged", "base-remote-unchanged-emptied",
                        "base-removed", "base-removed-listed", "both", "emptied-by-both", "emptied-one-line-other", "local", "one-side-only", "remote", "same-both", "same-local", "same-remote"]

    static func file(_ name: String, _ file: String, _ ext: String) throws -> String? {
        guard let url = Bundle.module.url(forResource: file, withExtension: ext, subdirectory: "ByReferenceVector/\(name)") else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("merge gives merged.c4m byte for byte, or refuses naming refused.txt's folder", arguments: cases)
    func vector(_ name: String) throws {
        let base = try Self.file(name, "base", "c4m").map { try Manifest.unmarshal($0) } ?? Manifest()
        let local = try Manifest.unmarshal(try Self.file(name, "local", "c4m")!)
        let remote = try Manifest.unmarshal(try Self.file(name, "remote", "c4m")!)
        if let folder = try Self.file(name, "refused", "txt") {
            let got = Self.refused { _ = try merge(base: base, local: local, remote: remote, now: MergeVectorTests.clock) }
            #expect(got.map { $0 + "\n" } == folder)
            return
        }
        let r = try merge(base: base, local: local, remote: remote, now: MergeVectorTests.clock)
        #expect(r.conflicts.isEmpty)
        #expect(try r.merged.marshal() == Self.file(name, "merged", "c4m"))
    }

    @Test("every case in the vector is run")
    func everyCase() throws {
        let root = try #require(Bundle.module.url(forResource: "ByReferenceVector", withExtension: nil))
        let have = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0 != "README.md" }
        #expect(have.sorted() == Self.cases)
    }

    // MARK: - merge: an unchanged folder keeps its input's time

    @Test("a folder unchanged from either side keeps that side's time, a null one included")
    func unchangedFolderKeepsItsTime() throws {
        let less = try Self.changed(at: Self.later)
        for time in [Self.later, Date(timeIntervalSince1970: 0)] {
            var more = try Fixture.base()
            let sub = try #require(more.entries.firstIndex { $0.name == "sub/" })
            more.entries[sub].timestamp = time
            for (l, r) in [(less, more), (more, less)] {
                #expect(try merge(base: Manifest(), local: l, remote: r, now: MergeVectorTests.clock).merged.marshal() == more.marshal())
            }
        }
    }

    // MARK: - Trees for the set operations, from the subtract vector's base:
    // top.txt, and sub/ holding gone.txt, mid.txt and deep/leaf.txt

    static let later = Date(timeIntervalSince1970: 1_797_000_000)

    /// m with every folder's size and C4 ID derived, and its time as stated.
    static func derived(_ m: Manifest) -> Manifest {
        var out = m
        deriveDirs(&out, m.entries.indices.filter { m.entries[$0].isDir }.map { ($0, m.entries[$0].c4id) }, now: nil)
        return out
    }

    /// The base with sub/gone.txt taken out, sub/ another folder.
    static func changed(at time: Date) throws -> Manifest {
        try subtract(Fixture.part(try Fixture.base(), ["sub/gone.txt"]), from: try Fixture.base(), now: time)
    }

    /// m with nothing listed under the folder at path.
    static func oneLine(_ m: Manifest, _ path: String = "sub/") -> Manifest {
        Manifest(entries: zip(orderedPaths(m), m.entries).filter { $0.0 == path || !$0.0.hasPrefix(path) }.map(\.1))
    }

    static func orderedPaths(_ m: Manifest) -> [String] {
        var stack: [String] = []
        return m.entries.map { e in
            while stack.count > e.depth { stack.removeLast() }
            if e.isDir { stack.append(e.name) }
            return e.isDir ? stack.joined() : stack.joined() + e.name
        }
    }

    /// m's top-level files alone.
    static func filesOnly(_ m: Manifest) -> Manifest { Manifest(entries: m.entries.filter { $0.depth == 0 && !$0.isDir }) }

    // MARK: - union

    @Test("union carries a one-line folder whole where one input has it, or all by one C4 ID")
    func unionCarries() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole), files = Self.filesOnly(whole)
        #expect(try union(one).marshal() == one.marshal())
        #expect(try union(files, one).marshal() == one.marshal())
        #expect(try union(one, files).marshal() == one.marshal())
        #expect(try union(one, one).marshal() == one.marshal())
        #expect(try union(whole, one).marshal() == whole.marshal())
        #expect(try union(one, whole).marshal() == whole.marshal())
    }

    @Test("union refuses a one-line folder another input has by another C4 ID")
    func unionRefuses() throws {
        let whole = try Fixture.base(), other = try Self.changed(at: Self.later)
        #expect(Self.refused { _ = try union(Self.oneLine(whole), other) } == "sub/")
        #expect(Self.refused { _ = try union(other, Self.oneLine(whole)) } == "sub/")
        #expect(Self.refused { _ = try union(Self.oneLine(whole), Self.oneLine(other)) } == "sub/")
        #expect(Self.refused { _ = try union(Self.filesOnly(whole), Self.oneLine(whole), other) } == "sub/")
        // One folder down, by its full path.
        let (deepOne, deepOther) = try Self.deepDiffers()
        #expect(Self.refused { _ = try union(deepOne, deepOther) } == "sub/deep/")
    }

    /// The base with sub/deep/ as one line, and a tree whose sub/deep/ is
    /// another folder, listed.
    static func deepDiffers() throws -> (Manifest, Manifest) {
        let whole = try Fixture.base()
        var other = whole
        let leaf = try #require(other.entries.firstIndex { $0.name == "leaf.txt" })
        other.entries[leaf].name = "leaf2.txt"
        return (oneLine(whole, "sub/deep/"), derived(other))
    }

    // MARK: - intersect

    @Test("intersect takes a one-line folder whole by one C4 ID, listed where an input lists it")
    func intersectCarries() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole), files = Self.filesOnly(whole)
        #expect(try intersect(one, one).marshal() == one.marshal())
        #expect(try intersect(whole, one).marshal() == whole.marshal())
        #expect(try intersect(one, whole).marshal() == whole.marshal())
        #expect(try intersect(one, whole, one).marshal() == whole.marshal())
        // A folder some input lacks is in no result, whatever it holds.
        #expect(try intersect(one, files).marshal() == files.marshal())
        #expect(try intersect(files, one, Self.oneLine(try Self.changed(at: Self.later))).marshal() == files.marshal())
    }

    @Test("intersect refuses a one-line folder another input has by another C4 ID")
    func intersectRefuses() throws {
        let whole = try Fixture.base(), other = try Self.changed(at: Self.later)
        #expect(Self.refused { _ = try intersect(Self.oneLine(whole), other) } == "sub/")
        #expect(Self.refused { _ = try intersect(other, Self.oneLine(whole)) } == "sub/")
        #expect(Self.refused { _ = try intersect(Self.oneLine(whole), Self.oneLine(other)) } == "sub/")
        let (deepOne, deepOther) = try Self.deepDiffers()
        #expect(Self.refused { _ = try intersect(deepOther, deepOne) } == "sub/deep/")
    }

    // MARK: - subtract

    @Test("subtract keeps base's one-line folder as stated when remove doesn't have it")
    func subtractCarries() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole)
        #expect(try subtract(Manifest(), from: one, now: Self.later).marshal() == one.marshal())
        let r = try subtract(Self.filesOnly(whole), from: one, now: Self.later)
        #expect(r.entries == one.entries.filter(\.isDir))
        // A one-line folder below a changed one is that one's child as stated.
        let deepOne = Self.oneLine(whole, "sub/deep/")
        let changed = try subtract(Fixture.part(whole, ["sub/gone.txt"]), from: deepOne, now: Self.later)
        #expect(changed.marshal() == Self.oneLine(try Self.changed(at: Self.later), "sub/deep/").marshal())
        // One that only remove has is nothing to base.
        #expect(try subtract(one, from: Manifest(entries: whole.entries.filter { $0.name == "top.txt" })).entries.isEmpty)
    }

    @Test("subtract removes a folder both have by one C4 ID with everything in it, whichever gives it as one line")
    func subtractRemovesWhole() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole), files = Self.filesOnly(whole)
        let folder = Manifest(entries: one.entries.filter(\.isDir))
        let listed = Manifest(entries: whole.entries.filter { $0.name != "top.txt" })
        #expect(try subtract(folder, from: whole, now: Self.later).marshal() == files.marshal())
        #expect(try subtract(folder, from: one, now: Self.later).marshal() == files.marshal())
        #expect(try subtract(listed, from: one, now: Self.later).marshal() == files.marshal())
    }

    @Test("subtract refuses where what is left of a one-line folder can't be known")
    func subtractRefuses() throws {
        let whole = try Fixture.base(), other = try Self.changed(at: Self.later)
        #expect(Self.refused { _ = try subtract(Self.oneLine(whole), from: other) } == "sub/")
        #expect(Self.refused { _ = try subtract(other, from: Self.oneLine(whole)) } == "sub/")
        #expect(Self.refused { _ = try subtract(Self.oneLine(other), from: Self.oneLine(whole)) } == "sub/")
        // Part of the folder, its line stating the C4 ID of the whole: at the
        // folder itself, and one folder down.
        for path in ["sub/gone.txt", "sub/deep/leaf.txt"] {
            let part = Fixture.part(whole, [path])
            #expect(Self.refused { _ = try subtract(part, from: Self.oneLine(whole)) } == "sub/", "\(path)")
            #expect(Self.refused { _ = try subtract(Self.oneLine(whole), from: part) } == "sub/", "\(path)")
            #expect(Self.refused { _ = try union(part, Self.oneLine(whole)) } == "sub/", "\(path)")
            #expect(Self.refused { _ = try intersect(part, Self.oneLine(whole)) } == "sub/", "\(path)")
            #expect(Self.refused { _ = try merge(base: Manifest(), local: part, remote: Self.oneLine(whole)) } == "sub/", "\(path)")
        }
        // The folder's own listing in full, and part of the one below it.
        var more = whole
        let leaf = try #require(more.entries.firstIndex { $0.name == "leaf.txt" })
        var second = more.entries[leaf]
        second.name = "leaf2.txt"
        more.entries.insert(second, at: leaf + 1)
        more = Self.derived(more)
        let part = Manifest(entries: more.entries.filter { $0.name != "leaf2.txt" })
        #expect(Self.refused { _ = try subtract(part, from: Self.oneLine(more)) } == "sub/deep/")
        let (deepOne, deepOther) = try Self.deepDiffers()
        #expect(Self.refused { _ = try subtract(deepOther, from: deepOne) } == "sub/deep/")
    }

    // MARK: - A listing shared between inputs

    @Test("a folder one input lists answers for another's one line, when a third differs")
    func thirdInputDiffers() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole), other = try Self.changed(at: Self.later)
        #expect(try union([one, other, whole], now: Self.now).marshal() == union([whole, other, whole], now: Self.now).marshal())
        #expect(try intersect([one, other, whole], now: Self.now).marshal() == intersect([whole, other, whole], now: Self.now).marshal())
    }

    @Test("where one input lists a folder in part, another's full listing answers")
    func partAndFull() throws {
        let whole = try Fixture.base(), part = Fixture.part(whole, ["sub/gone.txt"]), one = Self.oneLine(whole)
        for (b, l) in [(whole, part), (part, whole)] {
            #expect(Self.refused { _ = try merge(base: b, local: l, remote: one) } == nil)
            #expect(try union([b, l, one], now: Self.now).marshal() == whole.marshal())
            #expect(try intersect([b, l, one], now: Self.now).entries.map(\.name) == ["sub/", "gone.txt"])
        }
    }

    /// The base with sub/deep/'s C4 ID and size null, and sub/ stating the
    /// listing that says so.
    static func unstated() throws -> Manifest {
        var m = try Fixture.base()
        for i in m.entries.indices where m.entries[i].name == "deep/" { m.entries[i].c4id = nil; m.entries[i].size = -1 }
        let kids = Manifest(entries: m.entries.filter { $0.depth == 1 })
        for i in m.entries.indices where m.entries[i].name == "sub/" { m.entries[i].c4id = kids.canonicalC4ID(); m.entries[i].size = -1 }
        return m
    }

    @Test("a listing naming a folder with a null C4 ID is not shared: refused where it matters, never a file lost")
    func unstatedFolderInListing() throws {
        let whole = try Self.unstated(), one = Self.oneLine(whole)
        // The same listing, with nothing known of what deep/ holds.
        let bare = Self.oneLine(whole, "sub/deep/")
        for (l, r) in [(one, whole), (whole, one)] {
            #expect(Self.refused { _ = try merge(base: whole, local: l, remote: r) } == "sub/")
            #expect(Self.refused { _ = try merge(base: bare, local: l, remote: r) } == "sub/")
            #expect(Self.refused { _ = try intersect(l, r) } == "sub/")
            #expect(Self.refused { _ = try subtract(l, from: r) } == "sub/")
            #expect(Fixture.paths(try merge(base: Manifest(), local: l, remote: r).merged) == Fixture.paths(whole))
            #expect(Fixture.paths(try union(l, r)) == Fixture.paths(whole))
        }
        #expect(Fixture.paths(try union(bare, one, whole)) == Fixture.paths(whole))
    }

    // MARK: - union and intersect state what the result holds

    static let now = SubtractAncestorsTests.now

    /// The base with only these paths, every folder derived.
    static func holding(_ paths: Set<String>) throws -> Manifest { derived(Fixture.part(try Fixture.base(), paths)) }

    @Test("union: a changed folder is derived and takes the call's time; one an input has keeps that input's")
    func unionStates() throws {
        let whole = try Fixture.base()
        let a = try Self.holding(["sub/gone.txt", "top.txt"]), b = try Self.holding(["sub/mid.txt", "sub/deep/leaf.txt"])
        let r = try union([a, b], now: Self.now)
        #expect(Fixture.paths(r) == Fixture.paths(whole))
        #expect(Fixture.line(r, "sub/")?.c4id == Fixture.line(whole, "sub/")?.c4id)
        #expect(Fixture.line(r, "sub/")?.size == Fixture.line(whole, "sub/")?.size)
        #expect(Fixture.line(r, "sub/")?.timestamp == Fixture.clock)
        #expect(Fixture.line(r, "sub/deep/") == Fixture.line(whole, "sub/deep/"))
        for inputs in [[whole, a], [a, whole]] { #expect(try union(inputs, now: Self.now).marshal() == whole.marshal()) }
    }

    @Test("intersect: a changed folder is derived, one left with nothing is empty, one an input has keeps that input's time")
    func intersectStates() throws {
        let whole = try Fixture.base()
        let a = try Self.holding(["sub/gone.txt", "sub/mid.txt"]), b = try Self.holding(["sub/mid.txt", "sub/deep/leaf.txt"])
        let r = try intersect([a, b], now: Self.now)
        #expect(Fixture.paths(r) == ["sub/", "sub/mid.txt"])
        let want = Fixture.line(try Self.holding(["sub/mid.txt"]), "sub/")
        #expect(Fixture.line(r, "sub/")?.c4id == want?.c4id && Fixture.line(r, "sub/")?.size == want?.size)
        #expect(Fixture.line(r, "sub/")?.timestamp == Fixture.clock)

        let empty = try #require(try intersect([try Self.holding(["sub/gone.txt"]), b], now: Self.now).entries.first)
        #expect(empty.name == "sub/" && empty.c4id == Manifest.emptyListingID && empty.size == 0 && empty.timestamp == Fixture.clock)

        for inputs in [[whole, a], [a, whole]] { #expect(try intersect(inputs, now: Self.now).marshal() == a.marshal()) }
    }

    @Test("intersect keeps the null line of a folder whose contents an input never stated")
    func intersectUnstated() throws {
        let whole = try Fixture.base()
        var bare = Self.oneLine(whole)
        let i = try #require(bare.entries.firstIndex { $0.isDir })
        bare.entries[i].c4id = nil
        bare.entries[i].size = -1
        for inputs in [[bare, whole], [whole, bare]] { #expect(try intersect(inputs, now: Self.now).marshal() == bare.marshal()) }
    }

    // MARK: - diff

    @Test("diff: one C4 ID is one folder, whichever form, and nothing inside it is reported")
    func diffSameFolder() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole)
        for (l, r) in [(whole, one), (one, whole), (one, one)] {
            let d = try diff(lhs: l, rhs: r)
            #expect(d.isEmpty)
            #expect(d.same.entries.map(\.name) == ["top.txt", "sub/"])
        }
        #expect(try diff(lhs: Self.filesOnly(whole), rhs: one).added.entries.map(\.name) == ["sub/"])
        #expect(try diff(lhs: one, rhs: Self.filesOnly(whole)).removed.entries.map(\.name) == ["sub/"])
    }

    @Test("diff refuses a one-line folder the other side has by another C4 ID")
    func diffRefuses() throws {
        let whole = try Fixture.base(), other = try Self.changed(at: Self.later)
        for (l, r) in [(Self.oneLine(whole), other), (other, Self.oneLine(whole)), (Self.oneLine(whole), Self.oneLine(other))] {
            #expect(Self.refused { _ = try diff(lhs: l, rhs: r) } == "sub/")
        }
        let (deepOne, deepOther) = try Self.deepDiffers()
        #expect(Self.refused { _ = try diff(lhs: deepOne, rhs: deepOther) } == "sub/deep/")
    }

    // MARK: - applyPatch

    /// sub/'s line as `m` has it, and one new file listed under it.
    static func addition(to m: Manifest) throws -> Manifest {
        var file = m.entries[0]
        file.name = "new.txt"
        file.depth = 1
        return Manifest(entries: [try #require(m.entries.first { $0.isDir }), file])
    }

    @Test("applyPatch, and a chain, refuse a patch that lists something under a one-line folder")
    func patchUnderOneLine() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole)
        let restated = try Self.addition(to: one), changed = Self.derived(restated)
        for patch in [restated, changed] {
            #expect(Self.refused { _ = try applyPatch(base: one, patch: patch) } == "sub/")
            let chain = one.marshal() + (try one.computeC4ID().string) + "\n" + patch.marshal()
            #expect(Self.refused { _ = try Manifest.unmarshal(chain) } == "sub/")
        }
        // The folder listed: the patch adds to it.
        #expect(try applyPatch(base: whole, patch: restated).entries.count == whole.entries.count + 1)
    }

    @Test("applyPatch removes, replaces and adds a one-line folder whole")
    func patchOneLineWhole() throws {
        let whole = try Fixture.base(), one = Self.oneLine(whole), other = Self.oneLine(try Self.changed(at: Self.later))
        let line = Manifest(entries: one.entries.filter(\.isDir)), otherLine = Manifest(entries: other.entries.filter(\.isDir))
        #expect(try applyPatch(base: one, patch: line).marshal() == Self.filesOnly(whole).marshal())
        #expect(try applyPatch(base: one, patch: otherLine).marshal() == other.marshal())
        #expect(try applyPatch(base: Self.filesOnly(whole), patch: line).marshal() == one.marshal())
        // Onto the folder listed, another folder's one line would sit over
        // children it doesn't name.
        #expect { _ = try applyPatch(base: whole, patch: otherLine) } throws: { error in
            guard case C4MError.invalidEntry(_, let text) = error else { return false }
            return text.contains("sub/")
        }
    }

    // MARK: - Every way three inputs can hold one folder

    /// Not at all, empty, or with any of two files, straight in it or a
    /// folder down, each listed or given as one line: merge refuses, or its
    /// result describes what the merge of the listed inputs describes. Inputs
    /// that are all listed never refuse. As the Go reference's
    /// TestMergeRefusesOrAgreesWithTheListedInputs, which refuses as many.
    /// union, intersect, subtract and diff are held to the same.
    @Test("each operation refuses, or agrees with itself on the listed inputs")
    func refusesOrAgrees() throws {
        var contents: [C4ID: [Entry]] = [:] // a folder's C4 ID -> what is under it, from depth 0
        func whole(_ m: Manifest) -> Manifest {
            Manifest(entries: m.entries.indices.flatMap { i -> [Entry] in
                let e = m.entries[i]
                let oneLine = e.isDir && e.c4id != Manifest.emptyListingID && (i + 1 == m.entries.count || m.entries[i + 1].depth <= e.depth)
                return [e] + (oneLine ? contents[e.c4id!]! : []).map { var k = $0; k.depth += e.depth + 1; return k }
            })
        }
        // Each path m describes, a one-line folder's included, and each file's C4 ID.
        func describes(_ m: Manifest) -> [String] {
            let all = whole(m)
            return zip(Self.orderedPaths(all), all.entries).map { $0 + ($1.isDir ? "" : " \($1.c4id!.string)") }
        }
        func states(deep: Bool) -> [(m: Manifest, listed: Bool)] {
            var out = [(m: Manifest(), listed: true)]
            for files in [[], ["a"], ["b"], ["a", "b"]] {
                var m = Manifest(entries: [Entry(mode: .dir755, timestamp: Self.later, size: -1, name: "d/")])
                if deep { m.addEntry(Entry(mode: .dir755, timestamp: Self.later, size: -1, name: "x/", depth: 1)) }
                let depth = m.entries.count
                for f in files {
                    m.addEntry(Entry(mode: .file644, timestamp: Self.later, size: 1, name: f, c4id: C4ID.identify(string: f), depth: depth))
                }
                m = Self.derived(m)
                out.append((m, true))
                for (i, e) in m.entries.enumerated() where e.isDir {
                    contents[e.c4id!] = m.entries[(i + 1)...].map { var c = $0; c.depth -= e.depth + 1; return c }
                }
                for cut in 0..<depth { // one line at d/, and at d/x/
                    let one = Manifest(entries: m.entries.filter { $0.depth <= cut })
                    if one.entries.count < m.entries.count { out.append((one, false)) }
                }
            }
            return out
        }
        /// What one of the other operations gives, nil where it refuses.
        func outcome(_ op: ([Manifest]) throws -> [String], _ inputs: [Manifest]) throws -> [String]? {
            do { return try op(inputs) } catch C4MError.unresolvedBase { return nil }
        }
        let others: [(name: String, inputs: Int, op: ([Manifest]) throws -> [String])] = [
            ("union", 3, { describes(try union($0, now: Self.now)) }),
            ("intersect", 3, { describes(try intersect($0, now: Self.now)) }),
            ("subtract", 2, { describes(try subtract($0[0], from: $0[1], now: Self.now)) }),
            ("diff", 2, { [String(try diff(lhs: $0[0], rhs: $0[1]).isEmpty)] }),
        ]
        var answered: [String: Int] = [:]
        var ran = 0, refused = 0
        for deep in [false, true] {
            let all = states(deep: deep)
            for b in [(m: Manifest(), listed: true)] + all {
                for l in all {
                    for r in all {
                        for other in others where other.inputs == 3 || b.m.entries.isEmpty {
                            let inputs = [l, r, b].prefix(other.inputs)
                            let got = try outcome(other.op, inputs.map(\.m)), want = try outcome(other.op, inputs.map { whole($0.m) })
                            #expect(want != nil && (got == want || got == nil && !inputs.allSatisfy(\.listed)),
                                    "\(other.name) of:\n\(inputs.map { $0.m.marshal() }.joined(separator: "--\n"))")
                            if got != nil && !inputs.allSatisfy(\.listed) { answered[other.name, default: 0] += 1 }
                        }
                        let want = try merge(base: whole(b.m), local: whole(l.m), remote: whole(r.m), now: Self.now)
                        ran += 1
                        do {
                            let got = try merge(base: b.m, local: l.m, remote: r.m, now: Self.now)
                            if got.conflicts.count != want.conflicts.count || describes(got.merged) != describes(want.merged) {
                                Issue.record("base:\n\(b.m.marshal())local:\n\(l.m.marshal())remote:\n\(r.m.marshal())merged:\n\(got.merged.marshal())want:\n\(want.merged.marshal())")
                                return
                            }
                        } catch C4MError.unresolvedBase {
                            refused += 1
                            #expect(!(b.listed && l.listed && r.listed))
                        }
                    }
                }
            }
        }
        #expect(answered.count == others.count, "\(answered)")
        #expect(ran == 2448 && refused == 1554, "\(ran) merges, \(refused) refused")
    }

    // MARK: - Not a one-line folder

    @Test("an empty folder, and one with a null C4 ID, are not in the way")
    func notOneLine() throws {
        let whole = try Fixture.base()
        for id in [Manifest.emptyListingID, nil] {
            var bare = Self.oneLine(whole)
            let i = try #require(bare.entries.firstIndex { $0.isDir })
            bare.entries[i].c4id = id
            bare.entries[i].size = id == nil ? -1 : 0
            #expect(Self.refused { _ = try union(bare, whole) } == nil)
            #expect(Self.refused { _ = try intersect(bare, whole) } == nil)
            #expect(Self.refused { _ = try subtract(bare, from: whole) } == nil)
            #expect(Self.refused { _ = try merge(base: Manifest(), local: bare, remote: whole) } == nil)
        }
    }
}
