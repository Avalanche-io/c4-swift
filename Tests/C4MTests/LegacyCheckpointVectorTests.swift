import Testing
import Foundation
@testable import C4M

/// A patch section's opening bare C4 ID is a checkpoint: it names the state
/// the sections before it make, and a chain whose checkpoint names another
/// state is refused. This port has refused it since before 1.0.26; these
/// tests pin it to the Go reference.
///
/// The fixtures under LegacyCheckpointVector/ are byte-identical copies of
/// the Go reference's c4m/testdata/legacy-checkpoint/ (see its README.md).
@Suite("Legacy Checkpoint Vector Conformance")
struct LegacyCheckpointVectorTests {

    private static func fixture(_ name: String) throws -> String {
        let url = Bundle.module.url(forResource: name, withExtension: "c4m", subdirectory: "LegacyCheckpointVector")!
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func state(_ files: [(String, String)]) -> Manifest {
        var m = Manifest()
        for (name, body) in files {
            m.addEntry(Entry(mode: .file644, timestamp: Date(timeIntervalSince1970: 1_767_323_040),
                             size: Int64(body.utf8.count), name: name, c4id: C4ID.identify(string: body)))
        }
        m.sortEntries()
        return m
    }

    /// The error a chain gives each way it can be read, or nil for a read
    /// that accepted it.
    private static func refusals(_ text: String) -> [String?] {
        [{ try Manifest.unmarshal(text) }, { try Manifest.unmarshal(Data(text.utf8)) }].map { read in
            do {
                _ = try read()
                return nil
            } catch {
                return "\(error)"
            }
        }
    }

    @Test("the chain 1.0.26 wrote over a null-time folder is refused")
    func legacyRefused() throws {
        for err in Self.refusals(try Self.fixture("refused-1.0.26-diffs")) {
            #expect(err?.contains("patch ID does not match prior content") == true, "\(String(describing: err))")
        }
    }

    @Test("the same chain written by 1.0.27 resolves")
    func currentResolves() throws {
        let text = try Self.fixture("resolves-1.0.27")
        #expect(Self.refusals(text) == [nil, nil])
        #expect(try Manifest.unmarshal(text).entries.map(\.name).sorted() == ["a.txt", "b.txt", "c.txt", "x/", "y/", "z.txt"])
    }

    // A patch made for state a (a's C4 ID, then the file it adds) put after
    // state y, which a is not: `cat y.c4m d.c4m`.
    @Test("a patch made for one state put after another is refused")
    func wrongStateRefused() throws {
        let a = Self.state([("f", "f\n")])
        let y = Self.state([("f", "f\n"), ("j", "j\n")])
        let patch = Self.state([("k", "k\n")])
        let bad = try y.marshal() + a.computeC4ID().string + "\n" + patch.marshal()
        for err in Self.refusals(bad) {
            #expect(err?.contains("patch ID does not match prior content") == true, "\(String(describing: err))")
        }
    }

    @Test("a chain made correctly still resolves")
    func rightStateResolves() throws {
        let a = Self.state([("f", "f\n")])
        let b = Self.state([("f", "f\n"), ("k", "k\n")])
        let good = try a.marshal() + a.computeC4ID().string + "\n" + Self.state([("k", "k\n")]).marshal()
        #expect(Self.refusals(good) == [nil, nil])
        #expect(try Manifest.unmarshal(good).computeC4ID() == b.computeC4ID())
    }

    // Two bare C4 IDs in a row (the closing ID of one diff and the opening
    // ID of the next) name one state; two that differ can't both name it.
    @Test("two bare C4 IDs in a row naming two states are refused")
    func twoInARowRefused() throws {
        let a = Self.state([("f", "f\n")])
        let y = Self.state([("f", "f\n"), ("j", "j\n")])
        for ids in [[a, y], [y, a]] {
            let text = try a.marshal() + ids.map { try $0.computeC4ID().string + "\n" }.joined() + Self.state([("k", "k\n")]).marshal()
            for err in Self.refusals(text) {
                #expect(err?.contains("patch ID does not match prior content") == true, "\(String(describing: err))")
            }
        }
    }

    // The refusal's exact text: it names the C4 ID on the checkpoint's line
    // and the state the sections before it make, as the Go reference does
    // ("it names X; the sections before it make Y"). Through 1.0.27 it named
    // neither. Pinned so a change to it is deliberate.
    @Test("the refusal's message")
    func refusalMessage() throws {
        let a = Self.state([("f", "f\n")])
        let y = Self.state([("f", "f\n"), ("j", "j\n")])
        let bad = try y.marshal() + a.computeC4ID().string + "\n" + Self.state([("k", "k\n")]).marshal()
        let want = try "c4m: patch ID does not match prior content: it names \(a.computeC4ID().string); the sections before it make \(y.computeC4ID().string)"
        #expect(Self.refusals(bad) == [want, want])
        do {
            _ = try Manifest.unmarshal(bad)
            Issue.record("expected a refusal")
        } catch let C4MError.patchIDMismatch(names, makes) {
            #expect(try names == a.computeC4ID())
            #expect(try makes == y.computeC4ID())
        }
    }
}
