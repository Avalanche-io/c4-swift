import Testing
import Foundation
@testable import C4M

/// A folder's time is its own: a null folder time stays null.
/// FolderTimeVector/ is what c4 core's `c4 id` writes (release/1.0.27) for a
/// tree whose folders are dated inside the epoch second over dated files,
/// with core's description ID; its README states what every implementation
/// MUST do. Through 1.0.26 c4-swift filled a null folder time with the
/// newest time among its children, so computeC4ID gave another ID than
/// core's.
struct FolderTimeVectorTests {
    private static func text(_ name: String, _ ext: String) throws -> String {
        let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "FolderTimeVector")!
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("computeC4ID is core's")
    func rootID() throws {
        let m = try Manifest.unmarshal(try Self.text("tree", "c4m"))
        let want = try Self.text("root-id", "txt").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(try m.computeC4ID().string == want)
    }

    @Test("canonicalize keeps every null folder time null")
    func canonicalizeKeepsNull() throws {
        var m = try Manifest.unmarshal(try Self.text("tree", "c4m"))
        m.canonicalize()
        let folders = m.entries.filter { $0.isDir }
        #expect(folders.map { $0.name } == ["sub/", "deep/"])
        for e in folders {
            #expect(Entry.timestampIsNull(e.timestamp), "\(e.name) took \(e.timestamp) from its children")
        }
    }

    @Test("unmarshal then marshal is core's bytes")
    func roundTrip() throws {
        let text = try Self.text("tree", "c4m")
        #expect(try Manifest.unmarshal(text).marshal() == text)
    }
}
