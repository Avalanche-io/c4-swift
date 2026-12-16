import Foundation

/// Represents a complete C4 manifest.
public struct Manifest: Sendable, Codable {

    /// Format version (e.g. "1.0").
    public var version: String

    /// The ordered list of entries.
    public var entries: [Entry]

    /// Base manifest reference (from first-line bare C4 ID). When it is set,
    /// the manifest is a message fragment: `entries` are a patch over that
    /// base, not a tree, and every function that reads entries as a tree
    /// throws `C4MError.unresolvedBase` until the base is resolved.
    public var base: C4ID?

    /// Inline ID lists keyed by sequence C4 ID (bare concatenation).
    public var rangeData: [C4ID: String]

    /// The C4 ID of an empty listing: the ID of zero bytes. A directory with
    /// no listed children and this ID is known to be empty.
    static let emptyListingID = C4ID.identify(data: Data())

    public init(
        version: String = "1.0",
        entries: [Entry] = [],
        base: C4ID? = nil,
        rangeData: [C4ID: String] = [:]
    ) {
        self.version = version
        self.entries = entries
        self.base = base
        self.rangeData = rangeData
    }

    // MARK: - Entry Management

    /// Append an entry.
    public mutating func addEntry(_ entry: Entry) {
        entries.append(entry)
        invalidateIndex()
    }

    /// Remove an entry by value.
    public mutating func removeEntry(_ entry: Entry) {
        entries.removeAll { $0 == entry }
        invalidateIndex()
    }

    /// Look up an entry by full path (O(1) after index build). Throws
    /// `C4MError.unresolvedBase` for a message fragment, whose lines are a
    /// patch, not a tree.
    public func getEntry(path: String) throws -> Entry? {
        try requireWhole("getEntry(path:)")
        let idx = ensureIndex()
        return idx.byPath[ByteKey(path)]
    }

    /// Look up an entry by bare name. Throws `C4MError.unresolvedBase` for a message fragment.
    public func getByName(_ name: String) throws -> Entry? {
        try requireWhole("getByName")
        let idx = ensureIndex()
        return idx.byName[ByteKey(name)]
    }

    /// Return the full path of an entry. Throws `C4MError.unresolvedBase` for a message fragment.
    public func entryPath(_ entry: Entry) throws -> String? {
        try requireWhole("entryPath")
        let idx = ensureIndex()
        guard let i = idx.entryIndex[entry.indexKey] else { return nil }
        return idx.pathOf[entries[i].indexKeyAt(i)]
    }

    /// Return entries at a given depth. Throws `C4MError.unresolvedBase` for a message fragment.
    public func entriesAtDepth(_ depth: Int) throws -> [Entry] {
        try requireWhole("entriesAtDepth")
        return entries.filter { $0.depth == depth }
    }

    /// Return top-level (depth 0) entries. Throws `C4MError.unresolvedBase`
    /// for a message fragment.
    public var root: [Entry] {
        get throws {
            try requireWhole("root")
            return entries.filter { $0.depth == 0 }
        }
    }

    // MARK: - Navigation

    /// Return direct children of an entry. Throws `C4MError.unresolvedBase`
    /// for a message fragment.
    public func children(of entry: Entry) throws -> [Entry] {
        try requireWhole("children(of:)")
        if !entry.isDir { return [] }
        let idx = ensureIndex()
        guard let entryIdx = idx.entryIndex[entry.indexKey] else { return [] }
        guard let childIndices = idx.children[entryIdx] else { return [] }
        return childIndices.map { entries[$0] }
    }

    /// Return the parent directory of an entry. Throws `C4MError.unresolvedBase` for a message fragment.
    public func parent(of entry: Entry) throws -> Entry? {
        try requireWhole("parent(of:)")
        if entry.depth == 0 { return nil }
        let idx = ensureIndex()
        guard let entryIdx = idx.entryIndex[entry.indexKey] else { return nil }
        guard let parentIdx = idx.parent[entryIdx] else { return nil }
        return entries[parentIdx]
    }

    /// Return siblings (entries at the same depth with the same parent).
    /// Throws `C4MError.unresolvedBase` for a message fragment.
    public func siblings(of entry: Entry) throws -> [Entry] {
        try requireWhole("siblings(of:)")
        let idx = ensureIndex()
        guard let entryIdx = idx.entryIndex[entry.indexKey] else { return [] }
        let parentIdx = idx.parent[entryIdx]

        var siblings: [Entry] = []
        if let pIdx = parentIdx {
            if let childIndices = idx.children[pIdx] {
                for ci in childIndices {
                    if ci != entryIdx {
                        siblings.append(entries[ci])
                    }
                }
            }
        } else {
            // Root level
            for (i, e) in entries.enumerated() {
                if e.depth == 0 && i != entryIdx {
                    siblings.append(e)
                }
            }
        }
        return siblings
    }

    /// Return all ancestors from immediate parent to root. Throws `C4MError.unresolvedBase` for a message fragment.
    public func ancestors(of entry: Entry) throws -> [Entry] {
        try requireWhole("ancestors(of:)")
        if entry.depth == 0 { return [] }
        let idx = ensureIndex()
        var result: [Entry] = []
        guard var currentIdx = idx.entryIndex[entry.indexKey] else { return [] }
        while let pIdx = idx.parent[currentIdx] {
            result.append(entries[pIdx])
            currentIdx = pIdx
        }
        return result
    }

    /// Return all entries nested under this entry. Throws `C4MError.unresolvedBase` for a message fragment.
    public func descendants(of entry: Entry) throws -> [Entry] {
        try requireWhole("descendants(of:)")
        if !entry.isDir { return [] }
        let idx = ensureIndex()
        guard let entryIdx = idx.entryIndex[entry.indexKey] else { return [] }

        var result: [Entry] = []
        func collect(_ parentIndex: Int) {
            guard let childIndices = idx.children[parentIndex] else { return }
            for ci in childIndices {
                result.append(entries[ci])
                if entries[ci].isDir {
                    collect(ci)
                }
            }
        }
        collect(entryIdx)
        return result
    }

    // MARK: - Sorting

    /// Sort all entries: files before directories at same depth, natural sort within.
    public mutating func sortEntries() {
        sortSiblingsHierarchically()
        invalidateIndex()
    }

    // MARK: - Canonical Form

    /// Produce the canonical string for C4 ID computation.
    ///
    /// A manifest holding a name the format forbids, at any depth, has no
    /// canonical text: no conforming c4m spells it, and every decoder refuses
    /// such a line. It gives "", never text a reader would refuse, as in Go.
    ///
    /// A message fragment has no canonical form of its own (its lines are a
    /// patch over its base): it throws `C4MError.unresolvedBase`.
    public func canonical() throws -> String {
        try requireWhole("canonical()")
        return canonicalText()
    }

    /// canonical() for the library's own manifests, which never hold a base.
    func canonicalText() -> String {
        if entries.contains(where: { isPathName($0.name) }) { return "" }
        guard let minDepth = entries.map(\.depth).min() else { return "" }

        let topLevel = entries.filter { $0.depth == minDepth }
            .sorted { a, b in
                let aIsDir = a.name.hasSuffix("/")
                let bIsDir = b.name.hasSuffix("/")
                if aIsDir != bIsDir { return !aIsDir }
                return naturalLess(a.name, b.name)
            }

        var buf = ""
        for entry in topLevel {
            buf += entry.canonical
            buf += "\n"
        }
        return buf
    }

    /// Compute the C4 ID of this manifest's canonical form.
    ///
    /// A manifest holding a name the format forbids, at any depth, has no C4
    /// ID (no conforming c4m text exists to hash) and gets the nil ID, the
    /// format's "unavailable", as in Go.
    ///
    /// A fragment (a base set and unresolved) has no C4 ID of its own: it
    /// throws `C4MError.unresolvedBase`, naming the base. Through 1.0.27 it
    /// returned the ID of the fragment's own lines as if they were the tree.
    public func computeC4ID() throws -> C4ID {
        try requireWhole("computeC4ID")
        return canonicalC4ID()
    }

    /// computeC4ID for the library's own manifests, which never hold a base.
    func canonicalC4ID() -> C4ID {
        if entries.contains(where: { isPathName($0.name) }) {
            return C4ID(digest: [UInt8](repeating: 0, count: 64))
        }
        var copy = self
        copy.canonicalize()
        let text = copy.canonicalText()
        return C4ID.identify(string: text)
    }

    /// Propagate metadata from children to parents, modifying in place.
    /// Null values stay null. No default mode/size substitution.
    /// Nil-infectious: any null child -> parent is null. A childless
    /// directory gets size 0 only when its ID is the empty listing's; with
    /// any other ID (collapsed) or none (unread) its size stays null.
    public mutating func canonicalize() {
        propagateMetadata()
    }

    /// True if any entries have null metadata.
    public var hasNullValues: Bool { entries.contains { $0.hasNullValues } }

    /// Validate the manifest for basic correctness. A fragment's lines are
    /// checked as any section's are, and it is not refused; what is returned
    /// says it is a fragment, naming its base (nil for a whole c4m). Through
    /// 1.0.27 a fragment passed with nothing said.
    @discardableResult
    public func validate() throws -> String? {
        if version.isEmpty { throw C4MError.invalidEntry(0, "missing version") }

        var seen = Set<ByteKey>()
        var dirStack: [String] = []

        for e in entries {
            if e.name.isEmpty { throw C4MError.invalidEntry(0, "empty name") }
            if isPathName(e.name) {
                throw C4MError.pathTraversal(e.name)
            }

            // Build full path
            if e.depth < dirStack.count {
                dirStack = Array(dirStack.prefix(e.depth))
            }
            let fullPath: String
            if !dirStack.isEmpty {
                fullPath = dirStack.joined() + e.name
            } else {
                fullPath = e.name
            }
            if seen.contains(ByteKey(fullPath)) { throw C4MError.duplicatePath(fullPath) }
            seen.insert(ByteKey(fullPath))

            if e.isDir {
                while dirStack.count <= e.depth {
                    dirStack.append("")
                }
                dirStack[e.depth] = e.name
            }
        }
        if let base {
            return "fragment: a patch over \(base.string); it describes no tree until that base is resolved"
        }
        return nil
    }

    /// The entries' names, sorted: each entry's bare name, not its full path
    /// (as Go's `PathList`), so a name used in two folders appears twice.
    /// Throws `C4MError.unresolvedBase` for a message fragment.
    public var pathList: [String] {
        get throws {
            try requireWhole("pathList")
            return entries.map(\.name).sorted()
        }
    }

    // MARK: - Hierarchical Sort

    private mutating func sortSiblingsHierarchically() {
        guard !entries.isEmpty else { return }

        var result: [Entry] = []
        result.reserveCapacity(entries.count)
        var used = [Bool](repeating: false, count: entries.count)

        func processLevel(parentIdx: Int, parentDepth: Int) {
            let childDepth = parentDepth + 1
            let startIdx = parentIdx == -1 ? 0 : parentIdx + 1
            let effectiveChildDepth = parentIdx == -1 ? 0 : childDepth

            var children: [(entry: Entry, index: Int)] = []
            for i in startIdx ..< entries.count {
                if used[i] { continue }
                if entries[i].depth < effectiveChildDepth { break }
                if entries[i].depth > effectiveChildDepth { continue }
                children.append((entries[i], i))
            }

            // Dedup by name, keeping last occurrence. A name is its bytes:
            // keyed by String, the NFC and NFD spellings of one name were
            // taken for one and the earlier was dropped (unicode-name vector).
            var seenNames: [ByteKey: Int] = [:]
            var deduped: [(entry: Entry, index: Int)] = []
            for child in children {
                if let idx = seenNames[ByteKey(child.entry.name)] {
                    used[deduped[idx].index] = true
                    deduped[idx] = child
                } else {
                    seenNames[ByteKey(child.entry.name)] = deduped.count
                    deduped.append(child)
                }
            }
            children = deduped

            children.sort { a, b in
                if a.entry.isDir != b.entry.isDir { return !a.entry.isDir }
                return naturalLess(a.entry.name, b.entry.name)
            }

            for child in children {
                used[child.index] = true
                result.append(child.entry)
                if child.entry.isDir {
                    processLevel(parentIdx: child.index, parentDepth: child.entry.depth)
                }
            }
        }

        processLevel(parentIdx: -1, parentDepth: -1)

        // Append orphaned entries
        for (i, e) in entries.enumerated() where !used[i] {
            result.append(e)
        }

        entries = result
    }

    // MARK: - Metadata Propagation

    /// Resolves each null directory size from the directory's children,
    /// deepest first. A directory's timestamp is never touched: it is the
    /// directory's own modification time, never derived from its contents,
    /// so a null one stays null (the maintainer, 2026-11-24; c4 core #226).
    /// Through 1.0.26 a null directory timestamp was filled with the newest
    /// time among its children.
    private mutating func propagateMetadata() {
        for i in stride(from: entries.count - 1, through: 0, by: -1) {
            if !entries[i].isDir { continue }

            let childIndices = directChildren(of: i)

            // A directory with no listed children is empty (size 0) only
            // when its ID says so: an empty listing hashes to the
            // empty-content ID. A childless directory with no ID is one
            // nobody read (a hand-written line, or another tool's output):
            // its size stays null, because 0 beside no ID would claim a
            // known empty. A childless directory with any other ID is
            // collapsed: its listing lives under that ID, not here, so its
            // size cannot be derived and stays null. Through 1.0.26 every
            // childless directory gave 0, an invented value computeC4ID then
            // hashed (childless-dir vector).
            if childIndices.isEmpty && entries[i].size < 0 {
                if entries[i].c4id == Manifest.emptyListingID {
                    entries[i].size = 0
                }
                continue
            }

            // Derive size (nil-infectious)
            if entries[i].size < 0 {
                entries[i].size = calculateDirectorySize(childIndices)
            }
        }
    }

    /// Derive the size of each folder at `indices` from what is under it,
    /// deepest first, for ManifestBuilder.build(): a folder with children
    /// gets calculateDirectorySize (null when a child's size is null); a
    /// folder with none is empty (0) unless its C4 ID names another listing,
    /// when it stays null.
    mutating func deriveFolderSizes(at indices: [Int]) {
        for i in indices.sorted(by: >) {
            let kids = directChildren(of: i)
            if kids.isEmpty {
                if entries[i].c4id == nil || entries[i].c4id == Manifest.emptyListingID { entries[i].size = 0 }
                continue
            }
            entries[i].size = calculateDirectorySize(kids)
        }
        invalidateIndex()
    }

    private func directChildren(of parentIndex: Int) -> [Int] {
        let parentDepth = entries[parentIndex].depth
        var result: [Int] = []
        for j in (parentIndex + 1) ..< entries.count {
            if entries[j].depth == parentDepth + 1 {
                result.append(j)
            } else if entries[j].depth <= parentDepth {
                break
            }
        }
        return result
    }

    /// Nil-infectious: any child with null size -> parent is null.
    /// Includes the byte length of the directory's canonical c4m content.
    func calculateDirectorySize(_ indices: [Int]) -> Int64 {
        var total: Int64 = 0
        for idx in indices {
            if entries[idx].size < 0 { return -1 }
            total += entries[idx].size
        }
        // Add the byte length of the canonical c4m content for this directory
        for idx in indices {
            let line = entries[idx].canonical
            total += Int64(line.utf8.count) + 1 // +1 for '\n'
        }
        return total
    }

    // MARK: - Tree Index

    /// Key type for entries in the index (using array position).
    private struct TreeIndex {
        var byPath: [ByteKey: Entry]
        var byName: [ByteKey: Entry]
        var pathOf: [ByteKey: String]      // indexKey -> fullPath
        var entryIndex: [ByteKey: Int]     // indexKey -> entries array index
        var children: [Int: [Int]]         // parent index -> child indices
        var parent: [Int: Int]             // child index -> parent index
    }

    // We use a computed index key that combines index + name for uniqueness
    // This is necessary because Entry is a value type.
    private func ensureIndex() -> TreeIndex {
        var idx = TreeIndex(
            byPath: [:],
            byName: [:],
            pathOf: [:],
            entryIndex: [:],
            children: [:],
            parent: [:]
        )

        // Build entry index mapping
        for (i, e) in entries.enumerated() {
            idx.entryIndex[e.indexKeyAt(i)] = i
            idx.entryIndex[e.indexKey] = i
            idx.byName[ByteKey(e.name)] = e
        }

        // Build parent-child relationships
        for (i, e) in entries.enumerated() {
            if e.depth == 0 { continue }
            for j in stride(from: i - 1, through: 0, by: -1) {
                let candidate = entries[j]
                if candidate.depth == e.depth - 1 && candidate.isDir {
                    idx.parent[i] = j
                    idx.children[j, default: []].append(i)
                    break
                }
                if candidate.depth < e.depth - 1 { break }
            }
        }

        // Build paths
        for (i, e) in entries.enumerated() {
            var parts: [String] = []
            var current = i
            parts.append(e.name)
            while let pIdx = idx.parent[current] {
                parts.insert(entries[pIdx].name, at: 0)
                current = pIdx
            }
            let fullPath = parts.joined()
            idx.byPath[ByteKey(fullPath)] = e
            idx.pathOf[e.indexKeyAt(i)] = fullPath
        }

        return idx
    }

    private mutating func invalidateIndex() {
        // Value type - index is always rebuilt on access
    }
}

// MARK: - Path Validation

/// True if `name` is a path, not a bare entry name. Only "/" separates paths
/// in c4m, and a name may end in "/" only as a directory's marker: a name
/// holding any other "/", and ".", "..", "./", "../", "/" and "", are path
/// components (SPECIFICATION.md "Invalid names"; the shared name-rule
/// vector). A backslash is a literal name character, never a separator.
/// Go: c4m.isPathName.
func isPathName(_ name: String) -> Bool {
    if name.isEmpty { return true }
    let base = name.hasSuffix("/") ? String(name.dropLast()) : name
    return base.isEmpty || base == "." || base == ".." || base.contains("/") || base.contains("\0")
}

// MARK: - Entry Index Key

extension Entry {
    /// A stable key for value-type entries in the tree index.
    var indexKey: ByteKey {
        ByteKey("\(depth):\(name):\(mode.rawValue):\(size)")
    }

    /// A key incorporating the array position for guaranteed uniqueness.
    func indexKeyAt(_ index: Int) -> ByteKey {
        ByteKey("\(index):\(depth):\(name)")
    }
}
