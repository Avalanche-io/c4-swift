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
///
/// A folder either side gives as one line (its C4 ID, nothing listed under
/// it) is the same folder where both have it by one C4 ID: nothing inside it
/// is compared or reported. By two C4 IDs, what it holds is needed, and diff
/// throws `C4MError.unresolvedBase`, naming it. Through 1.0.28 it was taken
/// for an empty folder, and every file the other side listed there was
/// reported added or removed.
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
    let a = Input(lhs), b = Input(rhs)
    let whole = a.oneLine.union(b.oneLine).filter { a.entries[$0] != nil && b.entries[$0] != nil }
    for p in whole.sorted() where a.id(p) != b.id(p) {
        throw C4MError.unseenFolder(p.string, (a.oneLine.contains(p) ? a.id(p) : b.id(p))!, "diff(lhs:rhs:)")
    }
    let aMap = whole.isEmpty ? a.entries : a.entries.filter { !$0.key.isUnder(whole) }
    let bMap = whole.isEmpty ? b.entries : b.entries.filter { !$0.key.isUnder(whole) }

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
///
/// Every folder of the result states the size and C4 ID of what the result
/// holds. One whose C4 ID equals the same folder's in an input is unchanged
/// and keeps that input's time; any other takes the time of the call.
/// Through 1.0.28 a folder kept the last input's line, whatever it held.
///
/// A folder an input gives as one line (its C4 ID, nothing listed under it)
/// is listed from another input that lists it by that C4 ID. One no input
/// lists is carried as it stands where only one input has it, or all that
/// have it have it by one C4 ID. Otherwise what it holds is needed, and union
/// throws `C4MError.unresolvedBase`, naming it. Through 1.0.28 its files were
/// left out, silently.
public func union(_ manifests: Manifest...) throws -> Manifest {
    try union(manifests, now: Date())
}

/// union at a given time of the call (tests give it).
func union(_ manifests: [Manifest], now: Date) throws -> Manifest {
    for m in manifests { try m.requireWhole("union") }
    let inputs = shareListings(manifests).map { Input($0) }
    try requireSeen(inputs, "union", inAll: false)
    var seen: [ByteKey: Entry] = [:]
    for input in inputs {
        seen.merge(input.entries) { _, later in later }
    }
    var result = manifestFromPaths(seen, lists: manifests.map(\.rangeData))
    stateFolders(&result, inputs, now: now)
    return result
}

/// Return only entries whose paths exist in all manifests, each the first
/// manifest's. Paths are full paths compared as bytes, as in diff.
///
/// Every folder of the result states the size and C4 ID of what the result
/// holds, and one left with nothing is an empty folder. One whose C4 ID
/// equals the same folder's in an input is unchanged and keeps that input's
/// time; any other takes the time of the call. Through 1.0.28 a folder kept
/// the first input's line, so one left with nothing read as that input's
/// whole folder. A folder an input has with a null C4 ID and nothing listed
/// under it is one whose contents were never stated, and keeps that line.
///
/// A folder an input gives as one line (its C4 ID, nothing listed under it)
/// is listed from another input that lists it by that C4 ID. One every input
/// has, and none lists, is carried as it stands where all have it by one C4
/// ID. Otherwise what it holds is needed, and intersect throws
/// `C4MError.unresolvedBase`, naming it. Through 1.0.28 it was taken for an
/// empty folder.
public func intersect(_ manifests: Manifest...) throws -> Manifest {
    try intersect(manifests, now: Date())
}

/// intersect at a given time of the call (tests give it).
func intersect(_ manifests: [Manifest], now: Date) throws -> Manifest {
    for m in manifests { try m.requireWhole("intersect") }
    let inputs = shareListings(manifests).map { Input($0) }
    guard let first = inputs.first else { return Manifest() }
    try requireSeen(inputs, "intersect", inAll: true)

    var common = first.entries
    var unstated = Set<ByteKey>()
    for (p, entry) in first.entries {
        if inputs.contains(where: { $0.entries[p] == nil }) {
            common.removeValue(forKey: p)
        } else if entry.isDir, let input = inputs.first(where: { $0.id(p) == nil && !$0.listed.contains(p) }) {
            common[p] = input.entries[p]
            unstated.insert(p)
        }
    }
    var result = manifestFromPaths(common, lists: manifests.map(\.rangeData))
    stateFolders(&result, inputs, now: now, except: unstated)
    return result
}

/// The c4m of the filesystem holding what remains of `base` once the
/// entries of `remove` are taken out: every remaining entry and every
/// folder above one (a folder named in `remove` stays while anything under
/// it remains). Paths are full paths compared as bytes, as in diff. See
/// `keepWithAncestors` for what it states.
///
/// A folder given as one line (its C4 ID, nothing listed under it) stands
/// for all it holds. `base`'s is carried whole when `remove` doesn't have
/// it. One both have by one C4 ID is removed with everything in it. By two
/// C4 IDs, or when either lists only part of a folder the other gives as one
/// line, what it holds is needed, and subtract throws
/// `C4MError.unresolvedBase`, naming it. Through 1.0.28 `base`'s came out as
/// an empty folder, and `remove`'s removed nothing inside it.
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
    let shared = shareListings([base, remove])
    let base = shared[0], taken = Input(shared[1])
    try requireSeen([Input(base), taken], "subtract", inAll: true)
    return keepWithAncestors(base, now: now) { key, _ in taken.entries[key] == nil }
}

/// The c4m of the filesystem holding exactly the entries of `base` that
/// `keep` selects (given each entry's full path, as bytes) and every folder
/// above one, each base's line:
///
/// - a file, link or range keeps its line as stated, nulls included, and a
///   kept range its ID list;
/// - a folder keeps its mode; its size and C4 ID are derived from what the
///   result holds, never copied. Its C4 ID is that of its listing, so a
///   folder left with nothing is size 0 with the empty listing's C4 ID. One
///   base carries by reference is kept as base's line, whole;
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
        if e.isDir && !carriedByRef(base.entries, i) { dirs.append((result.entries.count, e.c4id)) }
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
/// timeOf, given a changed folder's index and derived C4 ID, may give the
/// time it takes in place of now: merge finds there the input it is
/// unchanged from.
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
                timeOf: (Int, C4ID?) -> Date? = { _, _ in nil },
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
        if let t = callTime, id != d.statedID { result.entries[i].timestamp = timeOf(i, id) ?? t }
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
/// (deriveDirs). A folder whose derived C4 ID equals the same folder's in an
/// input is unchanged and keeps that input's time, a null one included. One
/// the merge leaves with nothing in it is an empty folder; through 1.0.28 it
/// kept its line, and so read as the folder it had been.
///
/// A folder carried by reference (its line and C4 ID, nothing listed under
/// it) is listed from another input that lists it by that C4 ID. One no
/// input lists keeps its line where the answer doesn't depend on what it holds.
/// Where it does, merge throws `C4MError.unresolvedBase`, naming the folder:
/// this library reads no store. Give it descriptions that list the folder
/// (c4 cat -r). Through 1.0.28 such a folder was taken for an empty one and
/// its files were left out, and a folder unchanged from the remote side
/// alone took the time of the merge.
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
    let inputs = shareListings([base, local, remote]).map { Input($0) }
    try requireSeenInMerge(base: inputs[0], local: inputs[1], remote: inputs[2])
    let baseMap = inputs[0].entries
    let localMap = inputs[1].entries
    let remoteMap = inputs[2].entries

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
    stateFolders(&result, [inputs[1], inputs[2], inputs[0]], now: now)
    return MergeResult(merged: result, conflicts: conflicts)
}

/// Throws when merging some folder needs what one carried by reference
/// holds, naming the first such folder. As the reference's unseenInMerge.
private func requireSeenInMerge(base: Input, local: Input, remote: Input) throws {
    let folders = base.oneLine.union(local.oneLine).union(remote.oneLine)
    for p in folders.sorted() where needsListing(p, base: base, local: local, remote: remote) {
        let id = [base, local, remote].first { $0.oneLine.contains(p) }!.entries[p]!.c4id!
        throw C4MError.unseenFolder(p.string, id, "merge")
    }
}

/// Whether merging the folder at p needs the listing of one that is carried
/// by reference. shareListings has run, so no input lists in full a folder
/// that another carries by the same C4 ID. It does not where:
/// - only one side has the folder and the base doesn't: its line is kept;
/// - the base doesn't have it, and both sides have the same folder by C4 ID,
///   which one of them lists: what it lists is the result;
/// - every input that has it carries the same folder, by C4 ID: its line is
///   kept, or it is gone where one side removed it;
/// - the base and one side carry the same folder and the other side's is
///   listed: that side's folder is the result, whole.
///
/// As the reference's needsListing.
private func needsListing(_ p: ByteKey, base: Input, local: Input, remote: Input) -> Bool {
    let having = [base, local, remote].filter { $0.entries[p] != nil }
    if !having.contains(where: { $0.oneLine.contains(p) }) { return false }
    if base.entries[p] == nil && having.count == 1 { return false }
    if having.allSatisfy({ $0.oneLine.contains(p) }) { return !haveOneID(having, p) }
    if base.entries[p] == nil {
        return !haveOneID(having, p) || !(local.oneLine.contains(p) ? remote : local).listsInFull(p)
    }
    if having.count == 3 && base.oneLine.contains(p) {
        if local.oneLine.contains(p) { return base.id(p) != local.id(p) }
        if remote.oneLine.contains(p) { return base.id(p) != remote.id(p) }
    }
    return true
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
///
/// A folder the base gives as one line (its C4 ID, nothing listed under it)
/// can be removed or replaced whole. A patch that lists something under it
/// applies to its listing, which is not here: that throws
/// `C4MError.unresolvedBase`, naming the folder, and so does decoding a chain
/// that holds one. Through 1.0.28 the result's folder held what the patch
/// listed and nothing else. A patch that restates a folder the base lists by
/// another C4 ID with nothing under it throws `C4MError.invalidEntry`: the
/// base's children would sit under a line that doesn't name them.
///
/// A folder line the patch adds or changes, with something listed under it
/// and a C4 ID, must state the C4 ID and, when not null, the size of what the
/// folder holds once the whole patch is applied. One that doesn't throws
/// `C4MError.invalidEntry`, naming the folder and both values, and so does
/// decoding a chain that holds it; neither value is derived again to fit. A
/// line restated unchanged is not checked. Through 1.0.28 such a patch was
/// applied, and the result's folder kept the wrong line.
public func applyPatch(base: Manifest, patch: Manifest) throws -> Manifest {
    try requirePatchApplies(patch, to: base)
    let state = Input(base)
    var resultMap = state.entries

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
    if let p = deepened.intersection(state.oneLine).min() {
        throw C4MError.unseenFolder(p.string, state.id(p)!, "applyPatch(base:patch:)")
    }
    for p in patchMap.keys.sorted() where state.listed.contains(p) && !deepened.contains(p) {
        guard let was = state.id(p), let now = patchMap[p]?.c4id, !now.isNil, now != was else { continue }
        throw C4MError.invalidEntry(0, "\(p.string) is restated by the C4 ID \(now.string) with nothing listed under it, "
            + "where the state lists the children of \(was.string); list the children that change")
    }

    // Folder lines the patch adds or changes, with something under them.
    let changed = deepened.filter { path in
        guard let line = patchMap[path], let id = line.c4id, !id.isNil else { return false }
        return state.entries[path].map { !entriesIdentical($0, line) } ?? true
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
    let result = manifestFromPaths(resultMap, lists: [patch.rangeData, base.rangeData])
    try requireStated(changed, in: result)
    return result
}

/// Throws for the first of these folders of m whose line doesn't state what m
/// lists under it: its C4 ID is that of its one-level listing, and its size,
/// when not null, is the one its contents give (a null size among them gives
/// none). m is not changed. As the reference's checkRestated.
private func requireStated(_ folders: Set<ByteKey>, in m: Manifest) throws {
    if folders.isEmpty { return }
    for (i, path) in fullPaths(m.entries).enumerated() where folders.contains(path) {
        let line = m.entries[i]
        let id = Manifest(entries: children(m.entries, i)).canonicalC4ID()
        var size = line.size
        if size >= 0 {
            var scope = Manifest(entries: [line] + m.entries[(i + 1)...].prefix { $0.depth > line.depth })
            scope.entries[0].size = -1
            scope.canonicalize()
            size = scope.entries[0].size
        }
        if id == line.c4id && size == line.size { continue }
        func text(_ n: Int64) -> String { n < 0 ? "-" : String(n) }
        throw C4MError.invalidEntry(0, "the folder \(path.string) states size \(text(line.size)) and C4 ID \(line.c4id!.string); "
            + "what it holds after the patch gives size \(text(size)) and C4 ID \(id.string): "
            + "its line is not the folder it lists, so the patch is refused")
    }
}

// MARK: - Folders Given as One Line

/// Whether entries[i] is a folder carried by reference, given as one line: a
/// C4 ID other than the empty listing's, and nothing listed under it. What
/// it holds is not in the manifest. A folder with a null C4 ID is not one.
private func carriedByRef(_ entries: [Entry], _ i: Int) -> Bool {
    let e = entries[i]
    guard e.isDir, let id = e.c4id, !id.isNil, id != Manifest.emptyListingID else { return false }
    return i + 1 >= entries.count || entries[i + 1].depth <= e.depth
}

/// One manifest of an operation: its entries by full path, the folders it
/// carries by reference, and the folders it lists something under.
private struct Input {
    var entries: [ByteKey: Entry] = [:]
    var oneLine = Set<ByteKey>()
    var listed = Set<ByteKey>()
    private let manifest: Manifest
    private var index: [ByteKey: Int] = [:] // where each listed folder is

    init(_ m: Manifest) {
        manifest = m
        for (i, path) in fullPaths(m.entries).enumerated() {
            entries[path] = m.entries[i]
            if carriedByRef(m.entries, i) {
                oneLine.insert(path)
            } else if m.entries[i].isDir && !children(m.entries, i).isEmpty {
                listed.insert(path)
                index[path] = i
            }
        }
    }

    /// The C4 ID the entry at p states, nil for a null one or no entry.
    func id(_ p: ByteKey) -> C4ID? { entries[p]?.c4id.flatMap { $0.isNil ? nil : $0 } }

    /// Whether the input lists the folder at p, and what it lists there is
    /// the listing its C4 ID names.
    func listsInFull(_ p: ByteKey) -> Bool {
        index[p].map { areListing(children(manifest.entries, $0), of: id(p)) } ?? false
    }
}

/// What is listed directly under entries[i], a folder.
private func children(_ entries: [Entry], _ i: Int) -> [Entry] {
    let depth = entries[i].depth
    return entries[(i + 1)...].prefix { $0.depth > depth }.filter { $0.depth == depth + 1 }
}

/// Whether every input here, each holding the folder p, has it by one C4 ID.
private func haveOneID(_ inputs: [Input], _ p: ByteKey) -> Bool {
    inputs.allSatisfy { $0.id(p) == inputs[0].id(p) }
}

/// Throws for the first folder some input carries by reference, naming it,
/// unless every input that has it carries it so by one C4 ID: then it is one
/// folder whatever it holds. shareListings has run. With inAll (what is in
/// every input is asked), a folder some input lacks is passed over. Without
/// (what is in any), one C4 ID that others list in full will do too: a
/// listing left unshared has a folder in it whose contents were never
/// stated, and what they list there is what is known.
private func requireSeen(_ inputs: [Input], _ operation: String, inAll: Bool) throws {
    for p in inputs.reduce(into: Set<ByteKey>(), { $0.formUnion($1.oneLine) }).sorted() {
        let having = inputs.filter { $0.entries[p] != nil }
        if inAll && having.count < inputs.count { continue }
        if haveOneID(having, p) && having.allSatisfy({ $0.oneLine.contains(p) || !inAll && $0.listsInFull(p) }) { continue }
        throw C4MError.unseenFolder(p.string, having.first { $0.oneLine.contains(p) }!.id(p)!, operation)
    }
}

/// The manifests, each folder one of them carries by reference listed from
/// another that lists the folder at the same path with the same C4 ID: one
/// C4 ID is one listing. The children are checked against it before they are
/// used, so a folder listed in part, or edited, under its old C4 ID answers
/// for no other; nor does one whose listing doesn't state what every folder
/// in it holds. As the reference's shareListings.
private func shareListings(_ manifests: [Manifest]) -> [Manifest] {
    var out = manifests
    while true {
        let paths = out.map { fullPaths($0.entries) }
        var wanted: [ByteKey: Set<C4ID>] = [:]
        for (m, paths) in zip(out, paths) {
            for i in m.entries.indices where carriedByRef(m.entries, i) {
                wanted[paths[i], default: []].insert(m.entries[i].c4id!)
            }
        }
        var found: [ByteKey: [C4ID: [Entry]]] = [:]
        for (m, paths) in zip(out, paths) where !wanted.isEmpty {
            for i in m.entries.indices {
                guard let id = m.entries[i].c4id, wanted[paths[i]]?.contains(id) == true, found[paths[i]]?[id] == nil else { continue }
                let kids = children(m.entries, i)
                if statesAll(kids) && areListing(kids, of: id) {
                    found[paths[i], default: [:]][id] = kids
                }
            }
        }
        if found.isEmpty { return out }
        for (k, paths) in paths.enumerated() {
            let entries = out[k].entries
            out[k].entries = entries.indices.flatMap { i in
                carriedByRef(entries, i) ? [entries[i]] + (found[paths[i]]?[entries[i].c4id!] ?? []) : [entries[i]]
            }
        }
    }
}

/// Whether entries, one folder's children, are the listing with this C4 ID.
private func areListing(_ entries: [Entry], of id: C4ID?) -> Bool {
    !entries.isEmpty && Manifest(entries: entries).canonicalC4ID() == id
}

/// Whether entries, one folder's children, name every folder among them by a
/// C4 ID. Where one is null, what that folder holds was never stated, so two
/// inputs with this listing can still differ in it.
private func statesAll(_ entries: [Entry]) -> Bool {
    !entries.contains { $0.isDir && ($0.c4id?.isNil ?? true) }
}

/// Gives every folder of result that lists something, or that the operation
/// left with nothing, the size and C4 ID of what the result holds under it
/// (deriveDirs). One whose derived C4 ID equals the same folder's in an input
/// is that folder, unchanged, and keeps its time, a null one included: the
/// line it was made from is asked first, then the inputs in the order given.
/// Any other takes now.
///
/// A folder with nothing listed keeps its line where every input that has it
/// gives it so, by one C4 ID, or one of them by a null one (what it holds was
/// never stated); so does one named in except. As the reference's
/// deriveMergedDirs and carriedWhole.
private func stateFolders(_ result: inout Manifest, _ inputs: [Input], now: Date, except: Set<ByteKey> = []) {
    let paths = fullPaths(result.entries)
    var dirs: [(index: Int, statedID: C4ID?)] = []
    for (i, e) in result.entries.enumerated() where e.isDir && !except.contains(paths[i]) {
        if children(result.entries, i).isEmpty {
            let having = inputs.filter { $0.entries[paths[i]] != nil }
            if !having.contains(where: { $0.listed.contains(paths[i]) })
                && (haveOneID(having, paths[i]) || having.contains { $0.id(paths[i]) == nil }) { continue }
        }
        dirs.append((i, e.c4id))
    }
    deriveDirs(&result, dirs, now: now, timeOf: { i, id in
        inputs.first { $0.id(paths[i]) == id }?.entries[paths[i]]?.timestamp
    })
}

private extension ByteKey {
    /// Whether the entry lies in one of these folders, at any depth.
    func isUnder(_ folders: Set<ByteKey>) -> Bool {
        bytes.indices.dropLast().contains { bytes[$0] == 0x2F && folders.contains(ByteKey(bytes: Array(bytes[...$0]))) }
    }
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
    for (path, e) in zip(fullPaths(entries), entries) { result[path] = e }
    return result
}

/// Each entry's full path, in the entries' order.
private func fullPaths(_ entries: [Entry]) -> [ByteKey] {
    var result: [ByteKey] = []
    var stack: [String] = []

    for e in entries {
        while stack.count > e.depth {
            stack.removeLast()
        }

        result.append(ByteKey(stack.joined() + e.name))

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
