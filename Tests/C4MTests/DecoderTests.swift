import Testing
import Foundation
@testable import C4M

@Suite("Decoder Tests")
struct DecoderTests {

    @Test("Parse basic entry")
    func parseBasic() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries.count == 1)
        #expect(m.entries[0].name == "file.txt")
        #expect(m.entries[0].size == 100)
        #expect(m.entries[0].mode == FileMode(string: "-rw-r--r--"))
    }

    @Test("Parse empty input")
    func parseEmpty() throws {
        let m = try Manifest.unmarshal("")
        #expect(m.entries.isEmpty)
    }

    @Test("Parse multiple entries")
    func parseMultiple() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file1.txt -
        -rw-r--r-- 2024-01-01T00:00:00Z 200 file2.txt -
        drwxr-xr-x 2024-01-01T00:00:00Z 0 dir/ -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries.count == 3)
    }

    @Test("Parse directory entry")
    func parseDirectory() throws {
        let input = """
        drwxr-xr-x 2024-01-01T00:00:00Z 4096 src/ -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].isDir)
        #expect(m.entries[0].name == "src/")
    }

    @Test("Parse symlink entry")
    func parseSymlink() throws {
        let input = """
        lrwxrwxrwx 2024-01-01T00:00:00Z 0 link -> target -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].isSymlink)
        #expect(m.entries[0].name == "link")
        #expect(m.entries[0].target == "target")
    }

    @Test("Parse symlink to absolute path")
    func parseSymlinkAbsolute() throws {
        let input = """
        lrwxrwxrwx 2024-01-01T00:00:00Z 0 link -> /absolute/path/target -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].target == "/absolute/path/target")
    }

    @Test("Parse backslash-escaped filename with spaces")
    func parseEscapedFilename() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 2048 my\\ file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].name == "my file.txt")
    }

    @Test("Parse indented entry")
    func parseIndented() throws {
        let input = "drwxr-xr-x 2024-01-01T00:00:00Z 0 dir/ -\n  -rw-r--r-- 2024-01-01T00:00:00Z 512 nested.txt -"
        let m = try Manifest.unmarshal(input)
        #expect(m.entries.count == 2)
        #expect(m.entries[1].depth == 1)
        #expect(m.entries[1].name == "nested.txt")
    }

    @Test("Bare C4 ID on first line sets base")
    func parseBase() throws {
        let id = C4ID.identify(string: "base manifest")
        let input = """
        \(id.string)
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.base != nil)
        #expect(m.base == id)
    }

    @Test("External base reference defers verification of the checkpoint after its section")
    func externalBaseDefersCheckpoint() throws {
        // A first-line external base, one section, then a checkpoint. The
        // checkpoint is bogus and can never match a base-less state, but
        // verification is deferred to the resolver that fetches the base, so
        // decode succeeds and keeps the base.
        let baseID = C4ID.identify(string: "external base manifest")
        let bogus1 = C4ID.identify(string: "bogus checkpoint one")
        let input = """
        \(baseID.string)
        -rw-r--r-- 2024-01-01T00:00:00Z 100 a.txt -
        \(bogus1.string)
        """

        let m = try Manifest.unmarshal(input)
        #expect(m.entries.count == 1)
        #expect(m.base == baseID)
    }

    @Test("External base reference with two sections is refused, naming the base")
    func externalBaseTwoSectionsRefused() throws {
        // The appended-diff shape: a first-line external base and TWO
        // sections. Until 1.0.27 this decoded to both sections applied to
        // each other without the base (a.txt and b.txt, the base's entries
        // missing), deferring both checkpoints. Each section is a patch over
        // the state the ones before it made, starting from the base, so it
        // is refused naming the base, as core release/1.0.27's Decode
        // refuses it. The shared ChainBaseVector pins the same rule.
        let baseID = C4ID.identify(string: "external base manifest")
        let bogus1 = C4ID.identify(string: "bogus checkpoint one")
        let bogus2 = C4ID.identify(string: "bogus checkpoint two")
        let input = """
        \(baseID.string)
        -rw-r--r-- 2024-01-01T00:00:00Z 100 a.txt -
        \(bogus1.string)
        -rw-r--r-- 2024-01-01T00:00:00Z 200 b.txt -
        \(bogus2.string)
        """

        do {
            let m = try Manifest.unmarshal(input)
            Issue.record("expected a refusal naming the base, got \(m.entries.map(\.name))")
        } catch {
            #expect("\(error)".contains(baseID.string), "\(error)")
        }
    }

    @Test("Directive lines rejected")
    func directiveRejected() {
        #expect(throws: C4MError.self) {
            try Manifest.unmarshal("@c4m 1.0\n-rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -")
        }
    }

    @Test("Parse null mode (single dash)")
    func parseNullMode() throws {
        let input = """
        - 2024-01-01T00:00:00Z 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].mode.isNull)
    }

    @Test("Parse null timestamp (dash)")
    func parseNullTimestamp() throws {
        let input = """
        -rw-r--r-- - 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].timestamp == Entry.nullTimestamp)
    }

    @Test("Parse null size (dash)")
    func parseNullSize() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z - file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].size == -1)
    }

    @Test("Parse entry with C4 ID")
    func parseWithC4ID() throws {
        let id = C4ID.identify(string: "test content")
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt \(id.string)
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].c4id == id)
    }

    @Test("Parse entry with null C4 ID dash")
    func parseNullC4ID() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].c4id == nil)
    }

    @Test("Parse entry with size containing commas")
    func parseSizeWithCommas() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 1,234,567 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].size == 1234567)
    }

    @Test("Parse timestamp with timezone offset")
    func parseTimezoneOffset() throws {
        let input = """
        -rw-r--r-- 2024-01-01T10:30:00-07:00 100 file.txt -
        """
        let m = try Manifest.unmarshal(input)
        let expected = Date(timeIntervalSince1970: 1704130200)
        #expect(abs(m.entries[0].timestamp.timeIntervalSince(expected)) < 1)
    }

    @Test("Sequence notation detected")
    func sequenceDetected() throws {
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 10000 frame.[0001-0100].exr -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].isSequence)
        #expect(m.entries[0].pattern == "frame.[0001-0100].exr")
    }

    @Test("Symlink with escaped target containing spaces")
    func symlinkEscapedTarget() throws {
        let input = """
        lrwxrwxrwx 2024-01-01T00:00:00Z 0 link -> target\\ with\\ spaces -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].target == "target with spaces")
    }

    @Test("Parse hard link ungrouped")
    func parseHardLinkUngrouped() throws {
        let id = C4ID.identify(string: "content")
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -> \(id.string)
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].hardLink == -1)
        #expect(m.entries[0].c4id == id)
    }

    @Test("Parse hard link group")
    func parseHardLinkGroup() throws {
        let id = C4ID.identify(string: "content")
        let input = """
        -rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt ->2 \(id.string)
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].hardLink == 2)
    }

    @Test("Parse flow link outbound")
    func parseFlowOutbound() throws {
        let input = """
        drwxr-xr-x 2024-01-01T00:00:00Z 4096 outbox/ -> studio:inbox/ -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].flowDirection == .outbound)
        #expect(m.entries[0].flowTarget == "studio:inbox/")
    }

    @Test("Parse flow link inbound")
    func parseFlowInbound() throws {
        let input = """
        drwxr-xr-x 2024-01-01T00:00:00Z 4096 inbox/ <- nas:renders/ -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].flowDirection == .inbound)
        #expect(m.entries[0].flowTarget == "nas:renders/")
    }

    @Test("Parse flow link bidirectional")
    func parseFlowBidirectional() throws {
        let input = """
        drwxr-xr-x 2024-01-01T00:00:00Z 4096 shared/ <> peer:shared/ -
        """
        let m = try Manifest.unmarshal(input)
        #expect(m.entries[0].flowDirection == .bidirectional)
        #expect(m.entries[0].flowTarget == "peer:shared/")
    }

    @Test("CR character rejected")
    func crRejected() {
        #expect(throws: C4MError.self) {
            try Manifest.unmarshal("-rw-r--r-- 2024-01-01T00:00:00Z 100 file.txt -\r\n")
        }
    }

    /// A CRLF copy of a c4m, a whole one and a fragment, built here so the
    /// test is the same on every platform: refused as core refuses it,
    /// "line N: CR (0x0D) not allowed — c4m requires LF-only line endings",
    /// naming the first line that holds a CR, read as text or as bytes.
    @Test("a CRLF c4m, whole or a fragment, is refused naming the line, as core refuses it")
    func crlfRefusedNamingLine() throws {
        let whole = """
        -rw-r--r-- 2026-01-02T09:04:00Z 1 one.txt c42ZSsinWuCTCSqcTTmHSrf28yQhuW9hF95Vi8kNXtJcW4PDeBvRoNdygT3YQTmSGvzFiEBsAqqTWYGehMX5dx1FvZ
        -rw-r--r-- 2026-01-02T09:04:00Z 1 two.txt c42J2Htcb9fK4NRfP9JuZ3Qjrrf53kbi9rXXnswKMFAqo7mYdZMva1am9HfKREgyaYUYxa2Xrk7dcUU71bgLrFiPDV

        """
        let fragment = try Manifest.unmarshal(whole).computeC4ID().string + "\n" + """
        -rw-r--r-- 2026-01-02T09:04:00Z 1 new.txt c43uf3jS3VszdicjDJA3pQUnt2vMk4W5avYquV42FDjVQa4Aif9qm7BZBELr6z52BkeM1AuW7PaHZSZmSPEJYxGkxU

        """
        for lf in [whole, fragment] {
            let crlf = lf.replacingOccurrences(of: "\n", with: "\r\n")
            // A CR on the second line only: the refusal names line 2.
            var lines = lf.components(separatedBy: "\n")
            lines[1] += "\r"
            let second = lines.joined(separator: "\n")
            for (text, line) in [(crlf, 1), (second, 2)] {
                for read in [{ try Manifest.unmarshal(text) }, { try Manifest.unmarshal(Data(text.utf8)) }] {
                    do {
                        let m = try read()
                        Issue.record("a c4m holding CR was read: \(m.entries.count) entries")
                    } catch {
                        #expect("\(error)" == "c4m: line \(line): CR (0x0D) not allowed — c4m requires LF-only line endings")
                    }
                }
            }
        }
    }
}
