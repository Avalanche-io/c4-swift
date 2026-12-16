import Testing
import Foundation
@testable import C4M

/// Cross-implementation chain-base vector: a chain over an external base.
///
/// The fixtures under ChainBaseVector/ are byte-identical copies of the Go
/// reference's c4m/testdata/chain-base-vector/ (see its README.md). This
/// port has no store-backed resolver, so it is held to the rows that need
/// none: a plain decoder gives d1.c4m's one section with its base named, and
/// refuses chain2.c4m, naming the base. Each section is a patch over the
/// state the ones before it made, starting from the base; applying them to
/// each other without it is not that. Through 1.0.26 `unmarshal` returned
/// chain2 as a.txt and b.txt with the base set and no in.txt, without an
/// error.
@Suite("Chain Base Vector Conformance")
struct ChainBaseVectorTests {

    private static func fixture(_ name: String, _ ext: String) throws -> String {
        let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "ChainBaseVector")!
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func baseID() throws -> String {
        try fixture("base-id", "txt").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @Test("one section over a base keeps its base")
    func oneSectionKeepsBase() throws {
        let m = try Manifest.unmarshal(try Self.fixture("d1", "c4m"))
        #expect(m.base?.string == (try Self.baseID()))
        #expect(m.entries.map(\.name) == ["a.txt"])
    }

    @Test("two sections over a base are refused, naming it")
    func twoSectionsRefused() throws {
        let base = try Self.baseID()
        let text = try Self.fixture("chain2", "c4m")
        for input in [{ try Manifest.unmarshal(text) }, { try Manifest.unmarshal(Data(text.utf8)) }] {
            do {
                let m = try input()
                Issue.record("expected a refusal naming the base, got \(m.entries.map(\.name))")
            } catch {
                #expect("\(error)".contains(base), "\(error)")
            }
        }
    }

    @Test("a chain with no base still resolves")
    func chainWithoutBaseResolves() throws {
        // base.c4m's tree followed by d1.c4m: the base ID is no longer the
        // first line, so it is a checkpoint, and the chain resolves to d1's
        // state.
        let text = try Self.fixture("base", "c4m") + (try Self.fixture("d1", "c4m"))
        let m = try Manifest.unmarshal(text)
        #expect(m.base == nil)
        #expect(try m.getEntry(path: "in.txt") != nil)
        #expect(try m.getEntry(path: "a.txt") != nil)
        #expect(m.entries.count == 2)
        #expect(try m.computeC4ID().string == (try Self.fixture("d1-root-id", "txt"))
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
