import Testing
import Foundation
@testable import C4M

/// A symbolic link is never folded into a range. LinkFoldVector/ holds the
/// Go reference's scans of folders holding numbered links (see its
/// README.md): `c4 id` and `c4 id -S`.
///
/// Through 1.0.26 detectSequences grouped links with files of the same
/// pattern: three files f.0001-0003.exr beside three links f.0004-0006.exr
/// folded into one range of regular files, f.[0001-0006].exr, so expanding
/// it turned the links into files. Here a link always stays its own line,
/// with its own target. This differs from the Go reference's `-S` scan on
/// purpose: the Go reference writes a range of links with one range
/// expression for the targets (`-> f.[0001-0001].exr`, or `-> ...`), which
/// can't be expanded one target per link, and its own patch refuses it.
@Suite("Link Fold Vector")
struct LinkFoldVectorTests {

    static func manifest(_ name: String) throws -> Manifest {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "c4m", subdirectory: "LinkFoldVector"))
        return try Manifest.unmarshal(try String(contentsOf: url, encoding: .utf8))
    }

    @Test("files fold as the Go reference folds them, and the links beside them stay plain lines")
    func filesFoldLinksStay() throws {
        let plain = try Self.manifest("fileslinks.unfolded")
        let scan = try Self.manifest("fileslinks")
        let folded = try detectSequences(in: plain)
        let links = plain.entries.filter(\.isSymlink)
        try #require(links.count == 3)
        try #require(folded.entries.count == 4, "\(folded.entries.map(\.description))")
        // the files' range is the Go reference's line, with its list
        #expect(folded.entries[0].description == scan.entries[0].description)
        let id = try #require(folded.entries[0].c4id)
        #expect(folded.rangeData[id] == scan.rangeData[id])
        // each link is its own line, as scanned, target included
        #expect(folded.entries[1...].map(\.description) == links.map(\.description))
        #expect(folded.entries[1...].allSatisfy { $0.isSymlink && !$0.isSequence })
    }

    @Test("links alone never fold: the fold leaves the listing byte for byte as scanned")
    func linksAloneStay() throws {
        let url = try #require(Bundle.module.url(forResource: "linksonly.unfolded", withExtension: "c4m", subdirectory: "LinkFoldVector"))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(try detectSequences(in: try Manifest.unmarshal(text)).marshal() == text)
    }
}
