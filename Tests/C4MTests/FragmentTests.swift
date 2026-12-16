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

    // MARK: - The one check

    @Test("the check refuses a fragment, naming its base, the operation and the word fragment")
    func checkRefusesFragment() throws {
        let base = try Self.baseID()
        for m in [try Self.fragment(), try Manifest.unmarshal(Data(try Self.fixture("d1", "c4m").utf8))] {
            #expect(m.base?.string == base)
            do {
                try m.requireWhole("computeC4ID")
                Issue.record("a fragment passed the check")
            } catch {
                let text = "\(error)"
                #expect(text.contains(base), "\(text)")
                #expect(text.contains("computeC4ID"), "\(text)")
                #expect(text.contains("fragment"), "\(text)")
            }
        }
    }

    @Test("the check passes a whole c4m and a fragment's resolution")
    func checkPassesWhole() throws {
        try Self.whole().requireWhole("computeC4ID")
        // base.c4m followed by d1.c4m: the base line is a checkpoint there,
        // and the chain resolves to a whole tree.
        let chain = try Manifest.unmarshal(try Self.fixture("base", "c4m") + (try Self.fixture("d1", "c4m")))
        try chain.requireWhole("computeC4ID")
    }

    @Test("a fragment applies onto the state it names, and onto no other")
    func patchAppliesOnlyToItsBase() throws {
        let fragment = try Self.fragment()
        let whole = try Self.whole()
        try requirePatchApplies(fragment, to: whole)

        // Another state: base.c4m with d1 applied (base.c4m + d1.c4m).
        let other = try Manifest.unmarshal(try Self.fixture("base", "c4m") + (try Self.fixture("d1", "c4m")))
        do {
            try requirePatchApplies(fragment, to: other)
            Issue.record("a fragment was let onto a state it doesn't name")
        } catch {
            let text = "\(error)"
            #expect(text.contains(try Self.baseID()), "\(text)")
            #expect(text.contains(other.computeC4ID().string), "\(text)")
        }

        // A plain patch section, naming no base, is not checked here.
        var plain = fragment
        plain.base = nil
        try requirePatchApplies(plain, to: other)
    }

    @Test("a fragment is never the base a patch is applied to")
    func fragmentIsNoBase() throws {
        var plain = try Self.fragment()
        plain.base = nil
        do {
            try requirePatchApplies(plain, to: try Self.fragment())
            Issue.record("a fragment was taken as a patch's base")
        } catch {
            #expect("\(error)".contains(try Self.baseID()), "\(error)")
        }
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
