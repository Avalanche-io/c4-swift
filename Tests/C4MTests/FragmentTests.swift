import Testing
import Foundation
@testable import C4M

/// A c4m whose first line is a bare C4 ID is a fragment, a patch over that
/// base, and describes no tree by itself (the maintainer, 2026-12-16). The
/// fixtures are core's chain-base vector (ChainBaseVector/): base.c4m is a
/// tree, d1.c4m a fragment over it whose base line is base.c4m's C4 ID.
@Suite("Fragments")
struct FragmentTests {

    private static func fixture(_ name: String, _ ext: String) throws -> String {
        let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "ChainBaseVector")!
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func baseID() throws -> String {
        try fixture("base-id", "txt").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fragment() throws -> Manifest {
        try Manifest.unmarshal(try fixture("d1", "c4m"))
    }

    private static func whole() throws -> Manifest {
        try Manifest.unmarshal(try fixture("base", "c4m"))
    }

    // MARK: - Every function that reads entries as a tree refuses a fragment

    /// Runs `call` and checks it throws `C4MError.unresolvedBase`, naming the
    /// fragment's base, the operation and the word "fragment".
    private static func expectRefused(_ operation: String, _ call: () throws -> Void,
                                      sourceLocation: SourceLocation = #_sourceLocation) throws {
        let base = try baseID()
        do {
            try call()
            Issue.record("\(operation) took a fragment as a tree", sourceLocation: sourceLocation)
        } catch let C4MError.unresolvedBase(named, op) {
            #expect(named.string == base, sourceLocation: sourceLocation)
            #expect(op.hasPrefix(operation), "\(op)", sourceLocation: sourceLocation)
            let text = "\(C4MError.unresolvedBase(named, operation: op))"
            #expect(text.contains(base) && text.contains("fragment"), "\(text)", sourceLocation: sourceLocation)
        } catch {
            Issue.record("\(operation): expected unresolvedBase, got \(error)", sourceLocation: sourceLocation)
        }
    }

    @Test("each tree-reading function and reader refuses a fragment, in every argument position, naming its base")
    func entryPointsRefuse() throws {
        let f = try Self.fragment()
        let w = try Self.whole()
        try Self.expectRefused("computeC4ID") { _ = try f.computeC4ID() }
        try Self.expectRefused("diff") { _ = try diff(lhs: f, rhs: w) }
        try Self.expectRefused("diff") { _ = try diff(lhs: w, rhs: f) }
        try Self.expectRefused("union") { _ = try union(w, f) }
        try Self.expectRefused("union") { _ = try union(f) }
        try Self.expectRefused("intersect") { _ = try intersect(f, w) }
        try Self.expectRefused("intersect") { _ = try intersect(w, f) }
        try Self.expectRefused("subtract") { _ = try subtract(f, from: w) }
        try Self.expectRefused("subtract") { _ = try subtract(w, from: f) }
        try Self.expectRefused("merge") { _ = try merge(base: f, local: w, remote: w) }
        try Self.expectRefused("merge") { _ = try merge(base: w, local: f, remote: w) }
        try Self.expectRefused("merge") { _ = try merge(base: w, local: w, remote: f) }
        try Self.expectRefused("applyPatch") { _ = try applyPatch(base: f, patch: w) }
        try Self.expectRefused("detectSequences") { _ = try detectSequences(in: f) }
        try Self.expectRefused("canonical()") { _ = try f.canonical() }
        try Self.expectRefused("pathList") { _ = try f.pathList }
        try Self.expectRefused("root") { _ = try f.root }
        try Self.expectRefused("getEntry") { _ = try f.getEntry(path: "a.txt") }
        try Self.expectRefused("children") { _ = try f.children(of: f.entries[0]) }
        try Self.expectRefused("getByName") { _ = try f.getByName("a.txt") }
        try Self.expectRefused("entryPath") { _ = try f.entryPath(f.entries[0]) }
        try Self.expectRefused("entriesAtDepth") { _ = try f.entriesAtDepth(0) }
        try Self.expectRefused("parent") { _ = try f.parent(of: f.entries[0]) }
        try Self.expectRefused("siblings") { _ = try f.siblings(of: f.entries[0]) }
        try Self.expectRefused("ancestors") { _ = try f.ancestors(of: f.entries[0]) }
        try Self.expectRefused("descendants") { _ = try f.descendants(of: f.entries[0]) }
    }

    @Test("the same functions give their results for whole c4m files, as before")
    func wholeStillWorks() throws {
        let w = try Self.whole()
        // base.c4m followed by d1.c4m: the base line is a checkpoint there,
        // and the chain resolves to a whole tree.
        let chain = try Manifest.unmarshal(try Self.fixture("base", "c4m") + (try Self.fixture("d1", "c4m")))
        #expect(chain.base == nil)
        #expect(try w.computeC4ID().string == (try Self.baseID()))
        #expect(try chain.computeC4ID().string == (try Self.fixture("d1-root-id", "txt").trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(try diff(lhs: w, rhs: chain).added.entries.map(\.name) == ["a.txt"])
        #expect(try union(w, chain).entries.count == 2)
        #expect(try intersect(w, chain).entries.map(\.name) == ["in.txt"])
        #expect(try subtract(w, from: chain).entries.map(\.name) == ["a.txt"])
        #expect(try merge(base: w, local: chain, remote: w).merged.entries.count == 2)
        #expect(try detectSequences(in: chain).entries.count == 2)
        #expect(try chain.canonical().split(separator: "\n").count == 2)
        #expect(try chain.pathList == ["a.txt", "in.txt"])
        #expect(try chain.root.count == 2)
        #expect(try chain.getEntry(path: "a.txt") != nil)
        #expect(try chain.children(of: chain.entries[0]).isEmpty)
        let a = try #require(try chain.getByName("a.txt"))
        #expect(try chain.entryPath(a) == "a.txt")
        #expect(try chain.entriesAtDepth(0).count == 2)
        #expect(try chain.parent(of: a) == nil)
        #expect(try chain.siblings(of: a).map(\.name) == ["in.txt"])
        #expect(try chain.ancestors(of: a).isEmpty)
        #expect(try chain.descendants(of: a).isEmpty)
    }

    @Test("a fragment applies onto the state it names, giving the resolved tree")
    func fragmentAppliesOntoItsBase() throws {
        let r = try applyPatch(base: try Self.whole(), patch: try Self.fragment())
        #expect(r.base == nil)
        #expect(try r.computeC4ID().string == (try Self.fixture("d1-root-id", "txt").trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    @Test("a fragment put onto another state is refused, naming both C4 IDs")
    func fragmentOntoAnotherState() throws {
        let other = try Manifest.unmarshal(try Self.fixture("base", "c4m") + (try Self.fixture("d1", "c4m")))
        do {
            _ = try applyPatch(base: other, patch: try Self.fragment())
            Issue.record("a fragment was applied to a state it doesn't name")
        } catch let C4MError.patchIDMismatch(names, makes) {
            #expect(names.string == (try Self.baseID()))
            #expect(try makes == other.computeC4ID())
        }
        // A plain patch section names no base and is applied as before.
        var plain = try Self.fragment()
        plain.base = nil
        #expect(try applyPatch(base: try Self.whole(), patch: plain).getEntry(path: "a.txt") != nil)
    }

    @Test("validate checks a fragment's lines and says it is a fragment, naming its base")
    func validateSaysFragment() throws {
        let note = try Self.fragment().validate()
        #expect(note?.contains("fragment") == true, "\(String(describing: note))")
        #expect(note?.contains(try Self.baseID()) == true, "\(String(describing: note))")
        #expect(try Self.whole().validate() == nil)
    }

    // MARK: - Writing a fragment keeps it a fragment

    @Test("marshal and the encoder write the base line first, byte for byte as read")
    func marshalKeepsBaseLine() throws {
        let text = try Self.fixture("d1", "c4m")
        let m = try Self.fragment()
        #expect(m.marshal() == text)
        #expect(Encoder().encode(m) == text)
        #expect(m.marshal().split(separator: "\n").first.map(String.init) == (try Self.baseID()))
    }

    @Test("a written fragment reads back as the same fragment, plain and pretty")
    func roundTrip() throws {
        let m = try Self.fragment()
        for text in [m.marshal(), m.marshalPretty(), Encoder(pretty: true).encode(m)] {
            #expect(text.split(separator: "\n").first.map(String.init) == (try Self.baseID()), "\(text)")
            let back = try Manifest.unmarshal(text)
            #expect(back.base == m.base)
            #expect(back.entries.map(\.name) == m.entries.map(\.name))
        }
    }

    @Test("a whole c4m is written with no base line, as before")
    func wholeHasNoBaseLine() throws {
        let text = try Self.fixture("base", "c4m")
        #expect(try Self.whole().marshal() == text)
    }

    @Test("Codable keeps a fragment's base")
    func codableKeepsBase() throws {
        let m = try Self.fragment()
        let back = try JSONDecoder().decode(Manifest.self, from: try JSONEncoder().encode(m))
        #expect(back.base == m.base)
        #expect(back.marshal() == m.marshal())
    }
}
