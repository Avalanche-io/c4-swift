import Foundation

/// Result of comparing two manifests. Each part is the set of entries in
/// that category, each at its depth in its own manifest, with none of the
/// folders above it: a set of differences, not a c4m to write.
public struct DiffResult: Sendable {
    /// Entries present only in the right-hand manifest.
    public var added: Manifest
    /// Entries present only in the left-hand manifest.
    public var removed: Manifest
    /// Entries present in both but with different content or metadata.
    public var modified: Manifest
    /// Entries identical in both.
    public var same: Manifest

    /// True if there are no differences.
    public var isEmpty: Bool {
        added.entries.isEmpty && removed.entries.isEmpty && modified.entries.isEmpty
    }
}

/// Compare two manifests and return adds, removes, modifications, and identical entries.
public func diff(lhs: Manifest, rhs: Manifest) throws -> DiffResult {
    try lhs.requireWhole("diff(lhs:rhs:)")
    try rhs.requireWhole("diff(lhs:rhs:)")
    var result = DiffResult(
        added: Manifest(),
        removed: Manifest(),
        modified: Manifest(),
        same: Manifest()
    )

    // Keyed by full path, as bytes: never by bare name (same-named entries
    // in different folders are different entries) and never by String
    // (whose equality makes the NFC and NFD spellings one name). Through
    // 1.0.25 this keyed by bare name, so a change to a/x.txt beside b/x.txt
    // was reported as "x.txt same".
    let aMap = entryPaths(lhs.entries)
    let bMap = entryPaths(rhs.entries)

    for (name, entryA) in aMap {
        if let entryB = bMap[name] {
            if entriesEqual(entryA, entryB) {
                result.same.addEntry(entryA)
            } else {
                result.modified.addEntry(entryB)
            }
        } else {
            result.removed.addEntry(entryA)
        }
    }

    for (name, entryB) in bMap {
        if aMap[name] == nil {
            result.added.addEntry(entryB)
        }
    }

    result.added.sortEntries()
    result.removed.sortEntries()
    result.modified.sortEntries()
    result.same.sortEntries()

    // Each part carries the list of every range it holds (c4 #159).
    let lists = [rhs.rangeData, lhs.rangeData]
    result.added.rangeData = rangeData(for: result.added.entries, from: lists)
    result.removed.rangeData = rangeData(for: result.removed.entries, from: lists)
    result.modified.rangeData = rangeData(for: result.modified.entries, from: lists)
    result.same.rangeData = rangeData(for: result.same.entries, from: lists)

    return result
}

/// Combine multiple manifests, keeping the latest version of each path.
/// Paths are full paths compared as bytes, as in diff.
public func union(_ manifests: Manifest...) throws -> Manifest {
    for m in manifests { try m.requireWhole("union") }
    var seen: [ByteKey: Entry] = [:]
    for m in manifests {
        for (path, entry) in entryPaths(m.entries) {
            seen[path] = entry
        }
    }
    return manifestFromPaths(seen, lists: manifests.map(\.rangeData))
}

/// Return only entries whose paths exist in all manifests.
/// Paths are full paths compared as bytes, as in diff.
public func intersect(_ manifests: Manifest...) throws -> Manifest {
    for m in manifests { try m.requireWhole("intersect") }
    guard let first = manifests.first else { return Manifest() }

    var common = entryPaths(first.entries)
    for m in manifests.dropFirst() {
        let current = entryPaths(m.entries)
        for key in common.keys where current[key] == nil {
            common.removeValue(forKey: key)
        }
    }
    return manifestFromPaths(common, lists: manifests.map(\.rangeData))
}

/// The c4m of the filesystem holding what remains of `base` once the
/// entries of `remove` are taken out: every remaining entry and every
/// folder above one (a folder named in `remove` stays while anything under
/// it remains). Paths are full paths compared as bytes, as in diff. See
/// `keepWithAncestors` for what it states.
///
/// Through 1.0.26 it placed each remaining entry by its own path and added
/// no folder above it, so removing a folder's line while its children
/// remained wrote them where they read back under another folder, or under
/// none.
public func subtract(_ remove: Manifest, from base: Manifest) throws -> Manifest {
    try subtract(remove, from: base, now: Date())
}

/// subtract at a given time of the call (tests give it).
func subtract(_ remove: Manifest, from base: Manifest, now: Date) throws -> Manifest {
    try remove.requireWhole("subtract")
    try base.requireWhole("subtract")
    let removePaths = Set(entryPaths(remove.entries).keys)
    return keepWithAncestors(base, now: now) { key, _ in !removePaths.contains(key) }
}

/// The c4m of the filesystem holding exactly the entries of `base` that
/// `keep` selects (given each entry's full path, as bytes) and every folder
/// above one, each base's line:
///
/// - a file, link or range keeps its line as stated, nulls included, and a
///   kept range its ID list;
/// - a folder keeps its mode; its size and C4 ID are derived from what the
///   result holds, never copied. Its C4 ID is that of its listing (no folder
///   in the result is carried by reference), so a folder left with nothing
///   is size 0 with the empty listing's C4 ID;
/// - a folder whose derived C4 ID equals base's for it is unchanged and
///   keeps its stated time, a null one included; any other takes `now`, in
///   whole seconds. No time is derived from contents.
///
/// It is the rule of the Go reference's filters and c4 intersect.
func keepWithAncestors(_ base: Manifest, now: Date, keep: (ByteKey, Entry) -> Bool) -> Manifest {
    var paths: [String] = []
    var stack: [String] = []
    var present = Set<ByteKey>()
    for e in base.entries {
        while stack.count > e.depth { stack.removeLast() }
        let p = stack.joined() + e.name
        paths.append(p)
        if e.isDir { stack.append(e.name) }
        if !keep(ByteKey(p), e) { continue }
        var q = p
        while !q.isEmpty && !present.contains(ByteKey(q)) {
            present.insert(ByteKey(q))
            q = parentPath(q)
        }
    }
    var result = Manifest()
    if present.isEmpty { return result }
    var dirs: [(index: Int, statedID: C4ID?)] = []
    for (i, e) in base.entries.enumerated() where present.contains(ByteKey(paths[i])) {
        if e.isDir { dirs.append((result.entries.count, e.c4id)) }
        result.addEntry(e)
    }
    deriveDirs(&result, dirs, now: now)
    result.rangeData = rangeData(for: result.entries, from: [base.rangeData])
    return result
}

/// Gives each folder in dirs (an index into result, with the C4 ID its line
/// stated) the size and C4 ID derived from what result holds under it: its
/// C4 ID is that of its one-level listing, its size calculateDirectorySize's.
/// A folder whose derived C4 ID equals its stated one is unchanged and keeps
/// its stated time, a null one included; any other takes now, in whole
/// seconds. No time is derived from contents. It is the one derivation
/// keepWithAncestors, merge and detectSequences share, as the Go
/// reference's deriveDirs.
///
/// With now nil every folder keeps its stated time: folding a range makes
/// a different listing of the same folder on disk, whose time is its own
/// (the Go reference's c4 id -S scans it), so detectSequences passes nil.
///
/// keep names, by index, the fields a folder's line states and keeps
/// (ManifestBuilder.build()): a kept size or C4 ID is left as it is, and a
/// folder with nothing listed that keeps a C4 ID other than the empty
/// listing's is carried by reference, so its size, if derived, is null.
func deriveDirs(_ result: inout Manifest, _ dirs: [(index: Int, statedID: C4ID?)], now: Date?,
                keep: [Int: (size: Bool, id: Bool)] = [:]) {
    let callTime = now.map { Date(timeIntervalSince1970: floor($0.timeIntervalSince1970)) }
    // Deepest first, so each listing is read with its children's final
    // lines; a folder's time doesn't enter its own C4 ID, only its parent's,
    // so it is set once its C4 ID is known.
    for d in dirs.sorted(by: { result.entries[$0.index].depth > result.entries[$1.index].depth }) {
        let i = d.index
        let depth = result.entries[i].depth
        var kids: [Int] = []
        var j = i + 1
        while j < result.entries.count && result.entries[j].depth > depth {
            if result.entries[j].depth == depth + 1 { kids.append(j) }
            j += 1
        }
        var listing = Manifest()
        var scope = Manifest()
        scope.addEntry(result.entries[i])
        for k in kids {
            var child = result.entries[k]
            child.depth = 0
            listing.addEntry(child)
            scope.addEntry(child)
        }
        let kept = keep[i] ?? (size: false, id: false)
        let id = kept.id ? result.entries[i].c4id : listing.canonicalC4ID()
        result.entries[i].c4id = id
        if !kept.size {
            if kids.isEmpty {
                result.entries[i].size = kept.id && id != Manifest.emptyListingID ? -1 : 0
            } else {
                result.entries[i].size = scope.calculateDirectorySize(Array(1...kids.count))
            }
        }
        if let t = callTime, id != d.statedID { result.entries[i].timestamp = t }
    }
}

/// The full path of p's parent folder ("a/b/" for "a/b/c" and for
/// "a/b/c/"), or "" at the root.
private func parentPath(_ p: String) -> String {
    let clean = p.hasSuffix("/") ? String(p.dropLast()) : p
    guard let idx = clean.lastIndex(of: "/") else { return "" }
    return String(clean[...idx])
}

/// A manifest of the entries at these full paths, each named and placed by
/// its path, carrying the ID list, from lists, of every range it holds.
private func manifestFromPaths(_ paths: [ByteKey: Entry], lists: [[C4ID: String]]) -> Manifest {
    var result = Manifest()
    for p in paths.keys.sorted() {
        var entry = paths[p]!
        entry.name = pathEntryName(p.string)
        entry.depth = pathToDepth(p.string)
        result.addEntry(entry)
    }
    result.sortEntries()
    result.rangeData = rangeData(for: result.entries, from: lists)
    return result
}

// MARK: - Range Data

/// The ID lists, taken from lists, of the folded ranges among entries: one
/// per range whose list some input carries, and nothing else. A list no
/// input carries stays absent; none is invented. Lists are keyed by their
/// own C4 ID, so the same key in two inputs is the same list.
///
/// Every operation that writes a manifest from manifests sets its output's
/// range data with this, so the output carries the list of every range it
/// holds and no list for a range it does not, as it carries a
/// subdirectory's entries (c4 #159; ruled 2026-11-13 by the maintainer: "it
/// is an error to drop the frame IDs in any context"). Through 2026-11-16 diff,
/// union, intersect, subtract and merge dropped every list, and applyPatch
/// kept the list of a range the patch removed (shared range-data vector).
func rangeData(for entries: [Entry], from lists: [[C4ID: String]]) -> [C4ID: String] {
    var out: [C4ID: String] = [:]
    for e in entries where e.isSequence {
        guard let id = e.c4id, !id.isNil else { continue }
        for l in lists {
            if let list = l[id] {
                out[id] = list
                break
            }
        }
    }
    return out
}

// MARK: - Three-Way Merge

/// A conflict from a three-way merge.
public struct MergeConflict: Sendable {
    /// Full path of the conflicting entry.
    public var path: String
    /// Entry in the base manifest (nil if added).
    public var baseEntry: Entry?
    /// Entry in the local manifest (nil if deleted).
    public var localEntry: Entry?
    /// Entry in the remote manifest (nil if deleted).
    public var remoteEntry: Entry?
}

/// Result of a three-way merge.
public struct MergeResult: Sendable {
    /// The merged manifest.
    public var merged: Manifest
    /// Conflicts that could not be auto-resolved.
    public var conflicts: [MergeConflict]
}

/// Perform a three-way merge of manifests, as the Go reference's c4m.Merge.
/// base is the common ancestor. local and remote are the diverged states.
///
/// Every path is taken from the side that changed it relative to base; the
/// same change on both sides is taken once. A file with two contents is a
/// conflict: the newer entry keeps the name and the other is kept as
/// NAME.conflict. A file on one side and a folder of the same name on the
/// other is a conflict on that name, both entries kept as they are; the
/// result then names both, which no folder can hold, so resolve every
/// conflict before using it. Every folder the merge changes has the size
/// and C4 ID derived from what the result holds and the time of the merge
/// (deriveDirs); a folder it doesn't change, and one carried by reference
/// (no children listed), keep their lines.
///
/// Through 1.0.26 merge kept only the newer of a file with two contents,
/// reported no file-and-folder clash, took two files whose C4 IDs are null
/// for the same change, and left a folder it changed with one input's size
/// and C4 ID.
public func merge(base: Manifest, local: Manifest, remote: Manifest) throws -> MergeResult {
    try merge(base: base, local: local, remote: remote, now: Date())
}

/// merge at a given time of the merge (tests give it).
func merge(base: Manifest, local: Manifest, remote: Manifest, now: Date) throws -> MergeResult {
    for m in [base, local, remote] { try m.requireWhole("merge") }
    let baseMap = entryPaths(base.entries)
    let localMap = entryPaths(local.entries)
    let remoteMap = entryPaths(remote.entries)

    // Collect all unique paths
    var allPaths = Set<ByteKey>()
    for p in baseMap.keys { allPaths.insert(p) }
    for p in localMap.keys { allPaths.insert(p) }
    for p in remoteMap.keys { allPaths.insert(p) }

    var merged: [ByteKey: Entry] = [:]
    var conflicts: [MergeConflict] = []

    // A conflict keeps both versions: the newer under the name, the other
    // under NAME.conflict; one side missing keeps the other.
    func conflict(_ p: ByteKey, _ b: Entry?, _ l: Entry?, _ r: Entry?) {
        conflicts.append(MergeConflict(path: p.string, baseEntry: b, localEntry: l, remoteEntry: r))
        guard let l = l else { merged[p] = r!; return }
        guard let r = r else { merged[p] = l; return }
        let (winner, loser) = r.timestamp > l.timestamp ? (r, l) : (l, r)
        merged[p] = winner
        merged[ByteKey(conflictName(p.string))] = loser
    }

    for p in allPaths.sorted() {
        let b = baseMap[p]
        let l = localMap[p]
        let r = remoteMap[p]

        if b == nil && l != nil && r == nil {
            merged[p] = l!
        } else if b == nil && l == nil && r != nil {
            merged[p] = r!
        } else if b == nil && l != nil && r != nil {
            if mergeEqual(l!, r!) {
                merged[p] = l!
            } else {
                conflict(p, nil, l, r)
            }
        } else if b != nil && l != nil && r != nil {
            let lChanged = !mergeEqual(b!, l!)
            let rChanged = !mergeEqual(b!, r!)
            if !lChanged && !rChanged {
                merged[p] = b!
            } else if lChanged && !rChanged {
                merged[p] = l!
            } else if !lChanged && rChanged {
                merged[p] = r!
            } else if mergeEqual(l!, r!) {
                merged[p] = l!
            } else {
                conflict(p, b, l, r)
            }
        } else if b != nil && l != nil && r == nil {
            if !mergeEqual(b!, l!) { conflict(p, b, l, nil) } // modified here, removed there
        } else if b != nil && l == nil && r != nil {
            if !mergeEqual(b!, r!) { conflict(p, b, nil, r) }
        }
        // Both deleted: agreement, omit from result
    }

    reportKindClashes(&conflicts, merged: merged, local: localMap, remote: remoteMap)
    ensureFolders(&merged)

    var result = manifestFromPaths(merged, lists: [local.rangeData, remote.rangeData, base.rangeData])
    // Every folder with children listed is derived; one carried by
    // reference keeps its line, as in the reference.
    var dirs: [(index: Int, statedID: C4ID?)] = []
    for (i, e) in result.entries.enumerated() where e.isDir {
        if i + 1 < result.entries.count && result.entries[i + 1].depth > e.depth {
            dirs.append((i, e.c4id))
        }
    }
    deriveDirs(&result, dirs, now: now)
    return MergeResult(merged: result, conflicts: conflicts)
}

private func conflictName(_ p: String) -> String {
    p.hasSuffix("/") ? String(p.dropLast()) + ".conflict/" : p + ".conflict"
}

/// Reports each name the merge holds both as a file (p) and as a folder
/// (p/), one from each side, as a conflict on p, both entries kept as they
/// are. Where p already has a conflict it is completed rather than a second
/// one recorded. As the reference's reportKindClashes.
private func reportKindClashes(_ conflicts: inout [MergeConflict], merged: [ByteKey: Entry], local: [ByteKey: Entry], remote: [ByteKey: Entry]) {
    let names = merged.keys.filter { !$0.string.hasSuffix("/") && merged[ByteKey($0.string + "/")] != nil }.sorted()
    for key in names {
        let p = key.string
        let dir = ByteKey(p + "/")
        let lf = local[key] != nil, ld = local[dir] != nil, rf = remote[key] != nil, rd = remote[dir] != nil
        let l: Entry, r: Entry
        if lf && !ld && rd && !rf { l = local[key]!; r = remote[dir]! }
        else if ld && !lf && rf && !rd { l = local[dir]!; r = remote[key]! }
        else { continue }
        if let i = conflicts.firstIndex(where: { $0.path == p || $0.path == p + "/" }) {
            conflicts[i].path = p
            if conflicts[i].localEntry == nil { conflicts[i].localEntry = l }
            if conflicts[i].remoteEntry == nil { conflicts[i].remoteEntry = r }
        } else {
            conflicts.append(MergeConflict(path: p, baseEntry: nil, localEntry: l, remoteEntry: r))
        }
    }
}

/// Adds a folder line for every folder the merged paths imply and none of
/// the inputs stated; deriveDirs then states it.
private func ensureFolders(_ merged: inout [ByteKey: Entry]) {
    for key in Array(merged.keys) {
        let parts = (key.string.hasSuffix("/") ? String(key.string.dropLast()) : key.string).split(separator: "/", omittingEmptySubsequences: false)
        if parts.count < 2 { continue }
        for i in 1..<parts.count {
            let dir = ByteKey(parts[0..<i].joined(separator: "/") + "/")
            if merged[dir] == nil {
                merged[dir] = Entry(mode: .dir755, timestamp: Date(timeIntervalSince1970: 0), size: -1, name: String(parts[i - 1]) + "/", depth: i - 1)
            }
        }
    }
}

// MARK: - Patch Application

/// Apply a patch to a base manifest. A patch whose `base` is set (a message
/// fragment) applies only to the state its base line names: onto any other
/// it throws `C4MError.patchIDMismatch`, naming both C4 IDs. A `base` that is
/// itself a fragment throws `C4MError.unresolvedBase`.
/// Patch semantics: new entry = addition; different = modification; an
/// identical restatement with no children under it = removal of the entry
/// and everything beneath it; an identical directory restated with children
/// under it = deepening (the directory is unchanged and the children are
/// merged). Erratum 2026-07-31, SPECIFICATION.md "Patch Entry Semantics":
/// a section that declares children is not removing their parent.
/// Breadth-first discovery learns a directory's children before anything
/// about the directory itself, so its line is necessarily restated
/// unchanged. To remove a subtree, restate the directory alone.
public func applyPatch(base: Manifest, patch: Manifest) throws -> Manifest {
    try requirePatchApplies(patch, to: base)
    let baseMap = entryPaths(base.entries)
    var resultMap = baseMap

    let patchMap = entryPaths(patch.entries)

    // Directories the patch lists children under. Computed up front so the
    // outcome does not depend on dictionary iteration order.
    var deepened = Set<ByteKey>()
    for path in patchMap.keys {
        var parent = path.isDirPath ? Array(path.bytes.dropLast()) : path.bytes
        while let idx = parent.lastIndex(of: 0x2F) {
            parent = Array(parent[..<idx])
            deepened.insert(ByteKey(bytes: parent + [0x2F]))
        }
    }

    for (path, patchEntry) in patchMap {
        guard let baseEntry = resultMap[path] else {
            // Addition
            resultMap[path] = patchEntry
            continue
        }
        if !entriesIdentical(baseEntry, patchEntry) {
            // Modification = replace
            resultMap[path] = patchEntry
            continue
        }
        if patchEntry.isDir && deepened.contains(path) {
            // Deepening: the directory stays, its children are merged
            continue
        }
        // Exact duplicate = removal, with everything beneath it
        resultMap.removeValue(forKey: path)
        if path.isDirPath {
            for key in resultMap.keys where key.hasPrefix(path) {
                resultMap.removeValue(forKey: key)
            }
        }
    }

    // The result carries the list of every range it holds, from the patch
    // or the base; a range the patch removed takes its list with it.
    return manifestFromPaths(resultMap, lists: [patch.rangeData, base.rangeData])
}

// MARK: - Internal Helpers

// Times compare at the format's resolution, the second a c4m line carries,
// as Go's entriesEqual and entriesIdentical do. Through 1.0.26 they compared
// Dates, so a caller-built entry with a fractional time, diffed against the
// same tree loaded from its c4m, was reported modified; a patch written
// from that diff restated it, and its line, once encoded, was the base's
// own, so applying the patch removed the unchanged entry.
private func entriesEqual(_ a: Entry, _ b: Entry) -> Bool {
    guard sameBytes(a.name, b.name) else { return false }

    if let aID = a.c4id, let bID = b.c4id, !aID.isNil && !bID.isNil {
        return aID == bID && a.mode == b.mode
    }

    return a.mode == b.mode &&
           a.size == b.size &&
           Entry.sameSecond(a.timestamp, b.timestamp) &&
           sameBytes(a.target, b.target)
}

private func entriesIdentical(_ a: Entry, _ b: Entry) -> Bool {
    sameBytes(a.name, b.name) &&
    a.mode == b.mode &&
    a.size == b.size &&
    Entry.sameSecond(a.timestamp, b.timestamp) &&
    sameBytes(a.target, b.target) &&
    a.c4id == b.c4id &&
    a.hardLink == b.hardLink &&
    a.flowDirection == b.flowDirection &&
    sameBytes(a.flowTarget, b.flowTarget)
}

private func mergeEqual(_ a: Entry, _ b: Entry) -> Bool {
    if a.isDir != b.isDir { return false }
    if a.isDir {
        return a.flowDirection == b.flowDirection && sameBytes(a.flowTarget, b.flowTarget)
    }
    if a.isSymlink || b.isSymlink {
        return a.isSymlink == b.isSymlink && sameBytes(a.target, b.target)
    }
    // A file whose C4 ID is null names no content, so two such files are the
    // same change only when their lines are identical: a null is "not
    // known", never "the same". The reference compares C4 IDs alone.
    guard let ai = a.c4id, let bi = b.c4id, !ai.isNil, !bi.isNil else {
        return a.canonical == b.canonical
    }
    return ai == bi
}

/// Build full paths from flat entry list.
private func entryPaths(_ entries: [Entry]) -> [ByteKey: Entry] {
    var result: [ByteKey: Entry] = [:]
    var stack: [String] = []

    for e in entries {
        while stack.count > e.depth {
            stack.removeLast()
        }

        let fullPath = stack.joined() + e.name
        result[ByteKey(fullPath)] = e

        if e.isDir {
            stack.append(e.name)
        }
    }

    return result
}

/// Return the last component of a full path.
private func pathEntryName(_ fullPath: String) -> String {
    let isDir = fullPath.hasSuffix("/")
    let clean = isDir ? String(fullPath.dropLast()) : fullPath
    if let idx = clean.lastIndex(of: "/") {
        let name = String(clean[clean.index(after: idx)...])
        return isDir ? name + "/" : name
    }
    return isDir ? clean + "/" : fullPath
}

/// Return the depth of an entry given its full path.
private func pathToDepth(_ fullPath: String) -> Int {
    let clean = fullPath.hasSuffix("/") ? String(fullPath.dropLast()) : fullPath
    return clean.filter { $0 == "/" }.count
}
