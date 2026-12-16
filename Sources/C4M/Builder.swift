import Foundation

/// Fluent API for constructing C4M manifests programmatically.
public final class ManifestBuilder: @unchecked Sendable {

    private var manifest: Manifest

    /// The default `size` of `addDir`: the folder's size is derived at
    /// `build()` from what is under it (see `build()`).
    @usableFromInline static let derivedSize: Int64 = .min

    /// The default `c4id` of `addDir`, telling "not stated" apart from a
    /// stated nil: the folder's C4 ID is derived at `build()`. It is the C4
    /// ID of this fixed text, and is never written.
    @usableFromInline static let derivedID = C4ID.identify(string: "c4-swift ManifestBuilder: a folder's C4 ID, derived at build()")

    /// The folders `build()` derives a field of: index, and which fields
    /// the caller stated.
    private var derived: [(index: Int, keepSize: Bool, keepID: Bool)] = []

    public init() {
        self.manifest = Manifest()
    }

    public init(manifest: Manifest) {
        self.manifest = manifest
    }

    // MARK: - Configuration

    /// Set the base manifest ID, which makes what is built a message
    /// fragment: a patch over that base, not a tree.
    @discardableResult
    public func withBaseID(_ id: C4ID) -> ManifestBuilder {
        manifest.base = id
        return self
    }

    // MARK: - Adding Entries

    /// Add a file at the root level.
    @discardableResult
    public func addFile(
        _ name: String,
        mode: FileMode = .file644,
        timestamp: Date = Date(timeIntervalSince1970: 0),
        size: Int64 = 0,
        c4id: C4ID? = nil
    ) -> ManifestBuilder {
        manifest.addEntry(Entry(
            mode: mode,
            timestamp: timestamp,
            size: size,
            name: name,
            c4id: c4id,
            depth: 0
        ))
        return self
    }

    /// Add a directory at the root level and return a DirBuilder for adding children.
    public func addDir(
        _ name: String,
        mode: FileMode = .dir755,
        timestamp: Date = Date(timeIntervalSince1970: 0),
        size: Int64 = ManifestBuilder.derivedSize,
        c4id: C4ID? = ManifestBuilder.derivedID
    ) -> DirBuilder {
        appendDir(name, mode: mode, timestamp: timestamp, size: size, c4id: c4id, depth: 0)
        return DirBuilder(root: self, parentDepth: 0)
    }

    // MARK: - Build

    /// Construct the manifest. Each field of a folder stands alone: a `size`
    /// or `c4id` the caller stated is kept as stated, nil included, and one
    /// not stated is derived here from what is listed under the folder, as
    /// the format defines them and as core's normaliser derives them: the C4
    /// ID is that of the folder's one-level listing, the size its
    /// descendants' sizes plus the bytes of its listing and of every listing
    /// beneath it, deepest first, so each C4 ID is known before its parent's
    /// size counts it. A size is null when something under the folder has a
    /// null size. An empty folder is size 0 with the empty listing's C4 ID.
    /// A folder with nothing listed and a stated C4 ID is carried by
    /// reference: the C4 ID is kept, and its size, unless stated, is 0 only
    /// when that C4 ID is the empty listing's, otherwise null.
    ///
    /// A message fragment (`withBaseID`) is a patch, not a tree: nothing is
    /// derived, and a field not stated is null.
    ///
    /// Through 1.0.27 a folder added without a size was written 0, whatever
    /// it held, and without a C4 ID was written with none.
    public func build() -> Manifest {
        var m = manifest
        guard m.base == nil else { return m }
        var keep: [Int: (size: Bool, id: Bool)] = [:]
        for d in derived { keep[d.index] = (d.keepSize, d.keepID) }
        deriveDirs(&m, derived.map { (index: $0.index, statedID: m.entries[$0.index].c4id) }, now: nil, keep: keep)
        return m
    }

    // MARK: - Internal

    fileprivate func appendEntry(_ entry: Entry) {
        manifest.addEntry(entry)
    }

    fileprivate func appendDir(_ name: String, mode: FileMode, timestamp: Date, size: Int64, c4id: C4ID?, depth: Int) {
        let keepSize = size != ManifestBuilder.derivedSize
        let keepID = c4id != ManifestBuilder.derivedID
        if !keepSize || !keepID {
            derived.append((index: manifest.entries.count, keepSize: keepSize, keepID: keepID))
        }
        manifest.addEntry(Entry(
            mode: mode,
            timestamp: timestamp,
            size: keepSize ? size : -1,
            name: name.hasSuffix("/") ? name : name + "/",
            c4id: keepID ? c4id : nil,
            depth: depth
        ))
    }
}

/// Fluent builder for directory contents.
public final class DirBuilder: @unchecked Sendable {

    private let root: ManifestBuilder
    private let parentDepth: Int
    private var parent: DirBuilder?

    init(root: ManifestBuilder, parentDepth: Int, parent: DirBuilder? = nil) {
        self.root = root
        self.parentDepth = parentDepth
        self.parent = parent
    }

    /// Add a file as a child of this directory.
    @discardableResult
    public func addFile(
        _ name: String,
        mode: FileMode = .file644,
        timestamp: Date = Date(timeIntervalSince1970: 0),
        size: Int64 = 0,
        c4id: C4ID? = nil
    ) -> DirBuilder {
        root.appendEntry(Entry(
            mode: mode,
            timestamp: timestamp,
            size: size,
            name: name,
            c4id: c4id,
            depth: parentDepth + 1
        ))
        return self
    }

    /// Add a subdirectory and return a builder for it.
    public func addDir(
        _ name: String,
        mode: FileMode = .dir755,
        timestamp: Date = Date(timeIntervalSince1970: 0),
        size: Int64 = ManifestBuilder.derivedSize,
        c4id: C4ID? = ManifestBuilder.derivedID
    ) -> DirBuilder {
        root.appendDir(name, mode: mode, timestamp: timestamp, size: size, c4id: c4id, depth: parentDepth + 1)
        return DirBuilder(root: root, parentDepth: parentDepth + 1, parent: self)
    }

    /// Finish this directory and return to the parent ManifestBuilder.
    public func end() -> ManifestBuilder { root }

    /// Finish this subdirectory and return to the parent DirBuilder.
    public func endDir() -> DirBuilder { parent ?? self }
}
