import Foundation

/// A numeric range within a sequence pattern.
public struct SequenceRange: Sendable, Hashable, Codable {
    public var start: Int
    public var end: Int
    public var step: Int

    public init(start: Int, end: Int, step: Int = 1) {
        self.start = start
        self.end = end
        self.step = step
    }
}

/// A file sequence pattern like "frame.[0001-0100].exr".
public struct Sequence: Sendable, Hashable, Codable {

    /// Text before the bracket range.
    public var prefix: String

    /// Text after the bracket range.
    public var suffix: String

    /// The numeric ranges.
    public var ranges: [SequenceRange]

    /// Number of digits for zero-padding.
    public var padding: Int

    public init(prefix: String, suffix: String, ranges: [SequenceRange], padding: Int) {
        self.prefix = prefix
        self.suffix = suffix
        self.ranges = ranges
        self.padding = padding
    }

    // MARK: - Expansion

    /// Return all filenames in the sequence.
    public func expand() -> [String] {
        var files: [String] = []
        for r in ranges {
            var i = r.start
            while i <= r.end {
                let numStr = String(format: "%0\(padding)d", i)
                files.append(prefix + numStr + suffix)
                i += r.step
            }
        }
        return files
    }

    /// Total number of files in the sequence.
    public var count: Int {
        ranges.reduce(0) { $0 + ($1.end - $1.start) / $1.step + 1 }
    }

    /// Check whether a frame number is contained in the sequence.
    public func contains(frame: Int) -> Bool {
        for r in ranges {
            if frame >= r.start && frame <= r.end && (frame - r.start) % r.step == 0 {
                return true
            }
        }
        return false
    }

    // MARK: - Parsing

    /// Regex matching sequence bracket notation.
    private static let sequencePattern = try! NSRegularExpression(pattern: #"\[([0-9,\-:]+)\]"#)

    /// Parse a pattern like "frame.[0001-0100].exr".
    public static func parse(_ pattern: String) throws -> Sequence {
        let nsRange = NSRange(pattern.startIndex ..< pattern.endIndex, in: pattern)
        guard let match = sequencePattern.firstMatch(in: pattern, range: nsRange) else {
            throw C4MError.invalidEntry(0, "no sequence pattern found in '\(pattern)'")
        }

        let fullRange = Range(match.range, in: pattern)!
        let specRange = Range(match.range(at: 1), in: pattern)!

        var prefix = String(pattern[pattern.startIndex ..< fullRange.lowerBound])
        let suffix = String(pattern[fullRange.upperBound ..< pattern.endIndex])

        // Handle backslash-space in prefix
        prefix = prefix.replacingOccurrences(of: "\\ ", with: " ")

        let spec = String(pattern[specRange])
        let parts = spec.split(separator: ",")

        var ranges: [SequenceRange] = []
        var pad = 0

        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespaces)

            // Check for step notation
            var mainPart = trimmed
            var step = 1
            if let colonIdx = trimmed.firstIndex(of: ":") {
                let stepStr = trimmed[trimmed.index(after: colonIdx)...]
                guard let s = Int(stepStr) else {
                    throw C4MError.invalidEntry(0, "invalid step value: \(stepStr)")
                }
                step = s
                mainPart = String(trimmed[trimmed.startIndex ..< colonIdx])
            }

            // Check for range
            if let dashIdx = mainPart.firstIndex(of: "-"), dashIdx != mainPart.startIndex {
                let startStr = String(mainPart[mainPart.startIndex ..< dashIdx])
                let endStr = String(mainPart[mainPart.index(after: dashIdx)...])

                if pad == 0 { pad = startStr.count }

                guard let start = Int(startStr), let end = Int(endStr) else {
                    throw C4MError.invalidEntry(0, "invalid range: \(mainPart)")
                }
                guard start <= end else {
                    throw C4MError.invalidEntry(0, "start \(start) > end \(end)")
                }
                ranges.append(SequenceRange(start: start, end: end, step: step))
            } else {
                // Single frame
                if pad == 0 { pad = mainPart.count }
                guard let frame = Int(mainPart) else {
                    throw C4MError.invalidEntry(0, "invalid frame number: \(mainPart)")
                }
                ranges.append(SequenceRange(start: frame, end: frame, step: 1))
            }
        }

        return Sequence(prefix: prefix, suffix: suffix, ranges: ranges, padding: pad)
    }
}

// MARK: - Detection

/// Check if a filename contains sequence bracket notation.
public func isSequencePattern(_ pattern: String) -> Bool {
    (try? Sequence.parse(pattern)) != nil
}

/// Convenience: expand a pattern to individual filenames.
public func expandSequencePattern(_ pattern: String) throws -> [String] {
    try Sequence.parse(pattern).expand()
}

/// Detect and collapse numbered file runs into sequence entries.
/// Maintains the original entry order so depth-based hierarchy is preserved.
public func detectSequences(in manifest: Manifest, minLength: Int = 3) throws -> Manifest {
    try manifest.requireWhole("detectSequences")
    let effectiveMin = max(2, minLength)
    let framePattern = try! NSRegularExpression(pattern: #"^(.*?)(\d+)(.*)$"#)

    struct FrameInfo {
        var key: ByteKey
        var frameNum: Int
    }

    struct GroupInfo {
        var prefix: String
        var suffix: String
        var padding: Int
        var depth: Int
        var frames: [(frameNum: Int, index: Int)]
    }

    // First pass: identify groups by scanning entries in order.
    // Use depth in the key so files at different depths aren't merged.
    var groups: [ByteKey: GroupInfo] = [:]  // keyed as bytes: NFC and NFD prefixes are two
    var entryFrame: [Int: FrameInfo] = [:]  // entry index -> frame info

    // Frames fold only among the files of one folder: the key holds the
    // path of the folders enclosing the entry. Through 1.0.26 it held the
    // depth alone, so frames in sibling folders at one depth were pooled
    // (a render split over part1/ and part2/ became one range in part1/,
    // and two shots numbered alike lost their frames to each other).
    var enclosing: [String] = []
    for (idx, entry) in manifest.entries.enumerated() {
        while enclosing.count > entry.depth { enclosing.removeLast() }
        if entry.isDir {
            enclosing.append(entry.name)
            continue
        }
        // A symbolic link is never a frame: it stays a line of its own, with
        // its own target. Through 1.0.26 links were grouped with files of the
        // same pattern, and three files beside three links folded into one
        // range of regular files, so expanding it turned the links into
        // files. The Go reference folds links into a range whose targets are
        // one range expression, which can't be expanded one target per link;
        // how a range of links is written is held for the maintainer.
        if entry.isSequence || entry.isSymlink { continue }

        let nsRange = NSRange(entry.name.startIndex ..< entry.name.endIndex, in: entry.name)
        guard let match = framePattern.firstMatch(in: entry.name, range: nsRange) else { continue }

        let prefixRange = Range(match.range(at: 1), in: entry.name)!
        let numRange = Range(match.range(at: 2), in: entry.name)!
        let suffixRange = Range(match.range(at: 3), in: entry.name)!

        let prefix = String(entry.name[prefixRange])
        let numStr = String(entry.name[numRange])
        let suffix = String(entry.name[suffixRange])

        guard let frameNum = Int(numStr) else { continue }

        // Every string field carries its byte length, so no two field tuples
        // share a key. Through 1.0.26 the fields were joined bare, and
        // "f|" + "x" and "f" + "|x" made one group: f|0001x, f|0002x and
        // f0003|x folded into a range naming two files that don't exist.
        func field(_ s: String) -> String { "\(s.utf8.count):\(s)" }
        let key = ByteKey("\(field(enclosing.joined()))|\(entry.depth)|\(field(prefix))|\(field(suffix))|\(numStr.count)")
        entryFrame[idx] = FrameInfo(key: key, frameNum: frameNum)

        if groups[key] == nil {
            groups[key] = GroupInfo(prefix: prefix, suffix: suffix, padding: numStr.count, depth: entry.depth, frames: [])
        }
        groups[key]!.frames.append((frameNum, idx))
    }

    // Build replacement map: for groups that qualify, determine which entries
    // to skip and where to insert the sequence entry (at the first member).
    var skipIndices: Set<Int> = []
    var insertAt: [Int: Entry] = [:]  // entry index -> sequence entry to insert
    var rangeData: [C4ID: String] = [:]  // sequence ID -> its frames' ID list

    for (_, group) in groups {
        if group.frames.count < effectiveMin { continue }

        let sortedFrames = group.frames.sorted { $0.frameNum < $1.frameNum }
        let frameNums = sortedFrames.map(\.frameNum)
        let ranges = findRanges(frameNums)

        // Build a lookup from frameNum to original entry index
        var frameToIdx: [Int: Int] = [:]
        for f in sortedFrames { frameToIdx[f.frameNum] = f.index }

        for r in ranges {
            let indicesInRange = (r.start ... r.end).compactMap { frameToIdx[$0] }
            if r.count >= effectiveMin {
                let pattern = "\(group.prefix)[\(String(format: "%0\(group.padding)d", r.start))-\(String(format: "%0\(group.padding)d", r.end))]\(group.suffix)"

                var totalSize: Int64 = 0
                var nullSize = false
                var latestTime = Date.distantPast
                // The range's identity is the ordered list of its frames'
                // C4 IDs, bare-concatenated. SPECIFICATION.md, "Media File
                // Sequences": "Sequences with any null (uncomputed) member C4
                // IDs cannot be folded", as in c4 core.
                var idList = ""
                var hasNilID = false
                for idx in indicesInRange {
                    let entry = manifest.entries[idx]
                    let id = entry.c4id ?? .void
                    if id.isNil { hasNilID = true }
                    idList += id.string
                    // A frame whose size is unknown makes the total unknown,
                    // as a null child does a directory's size. Through
                    // 2026-11-13 its -1 was added in, so the range claimed a
                    // known, wrong size (c4 #155; decided 2026-11-13 by the
                    // release lead; reversible). On 1.0.x a null size is a
                    // negative one: the rule that a 0 beside a C4 ID other
                    // than the empty content's is null (c4 #68) is not on
                    // this line.
                    if entry.size < 0 {
                        nullSize = true
                    } else {
                        totalSize += entry.size
                    }
                    if entry.timestamp > latestTime { latestTime = entry.timestamp }
                }
                if hasNilID { continue }
                // A range's size is the size of every frame and of its ID
                // list, the bare concatenation of member C4 IDs (90 bytes
                // each, no separator), as a directory's size counts its
                // listing (c4 #161; ruled 2026-11-13 by the maintainer: "The
                // size is the size of every frame and the frame id list.").
                // The frames' total is the size less count × 90. A null
                // frame size still makes the whole size null.
                if nullSize {
                    totalSize = -1
                } else {
                    totalSize += Int64(idList.utf8.count)
                }
                let seqID = C4ID.identify(string: idList)
                rangeData[seqID] = idList

                let firstEntry = manifest.entries[indicesInRange.min()!]
                let seqEntry = Entry(
                    mode: firstEntry.mode,
                    timestamp: latestTime,
                    size: totalSize,
                    name: pattern,
                    c4id: seqID,
                    depth: group.depth,
                    isSequence: true,
                    pattern: pattern
                )

                // Insert sequence entry at the position of the first member
                let firstIdx = indicesInRange.min()!
                insertAt[firstIdx] = seqEntry
                for idx in indicesInRange { skipIndices.insert(idx) }
            }
        }
    }

    // Second pass: emit entries in original order, replacing sequences in-place.
    // Entry is a value type, so every entry passed through is a copy: the
    // result shares nothing with the input (c4 #162 needs no port here).
    //
    // Every folder above a range this fold made lists the range, not its
    // frames, so it is a different folder (ruled 2026-11-13 by the
    // maintainer: "A folded sequence is a different thing then the original
    // listing"): its size and C4 ID are derived from the folded listing, and
    // its time stays its own, as the Go reference's c4 id -S scans it. A
    // folder with no range made under it keeps its line. Through 1.0.26 every
    // folder kept the unfolded input's size and C4 ID, so a tree with a range
    // below its root had a description ID the Go reference never gives.
    var result = Manifest(version: manifest.version, rangeData: rangeData)
    var open: [(index: Int, statedID: C4ID?)] = []  // folders enclosing the next entry, outermost first
    var changed = Set<Int>()  // result indices of folders above a range made here
    var dirs: [(index: Int, statedID: C4ID?)] = []
    for (idx, entry) in manifest.entries.enumerated() {
        while open.count > entry.depth { open.removeLast() }
        if let seqEntry = insertAt[idx] {
            result.addEntry(seqEntry)
            for d in open where changed.insert(d.index).inserted { dirs.append(d) }
        }
        if skipIndices.contains(idx) { continue }
        if entry.isDir { open.append((result.entries.count, entry.c4id)) }
        result.addEntry(entry)
    }
    deriveDirs(&result, dirs, now: nil)
    // The lists of the ranges this fold made, and of the ranges the input
    // already held, which pass through unchanged (c4 #159). Through
    // 2026-11-16 an already-folded range lost its list here.
    result.rangeData = C4M.rangeData(for: result.entries, from: [rangeData, manifest.rangeData])
    return result
}

// MARK: - Range Finding

private struct FrameRange {
    var start: Int
    var end: Int
    var count: Int
}

private func findRanges(_ frames: [Int]) -> [FrameRange] {
    guard !frames.isEmpty else { return [] }

    var ranges: [FrameRange] = []
    var start = frames[0]
    var end = frames[0]
    var count = 1

    for i in 1 ..< frames.count {
        if frames[i] == end + 1 {
            end = frames[i]
            count += 1
        } else {
            ranges.append(FrameRange(start: start, end: end, count: count))
            start = frames[i]
            end = frames[i]
            count = 1
        }
    }

    ranges.append(FrameRange(start: start, end: end, count: count))
    return ranges
}
