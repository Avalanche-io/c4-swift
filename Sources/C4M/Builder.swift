import Foundation

/// Fluent API for constructing C4M manifests programmatically.
public final class ManifestBuilder: @unchecked Sendable {

    private var manifest: Manifest

    /// The default `size` of `addDir`: the folder's size is derived at
    /// `build()` from what is under it (see `build()`).
    @usableFromInline static let derivedSize: Int64 = .min

    /// Indices of the folders whose size `build()` derives.
    private var derived: [Int] = []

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
        c4id: C4ID? = nil
    ) -> DirBuilder {
        appendDir(name, mode: mode, timestamp: timestamp, size: size, c4id: c4id, depth: 0)
        return DirBuilder(root: self, parentDepth: 0)
    }

    // MARK: - Build

    /// Construct the manifest. A folder added without a `size` has the size
    /// of what is under it, as the format defines a folder's size (its
    /// descendants' sizes plus the bytes of its listing and of every listing
    /// beneath it), derived here; it is null when something under it has a
    /// null size. A folder with nothing under it is empty, size 0, unless its
    /// `c4id` names another listing (the folder carried by reference), whose
    /// size is not known here and stays null. A stated `size` is kept as
    /// stated. Through 1.0.27 a folder added without a size was written 0,
    /// whatever it held.
    public func build() -> Manifest {
        var m = manifest
        m.deriveFolderSizes(at: derived)
        return m
    }

    // MARK: - Internal

    fileprivate func appendEntry(_ entry: Entry) {
        manifest.addEntry(entry)
    }

    fileprivate func appendDir(_ name: String, mode: FileMode, timestamp: Date, size: Int64, c4id: C4ID?, depth: Int) {
        let derive = size == ManifestBuilder.derivedSize
        if derive { derived.append(manifest.entries.count) }
        manifest.addEntry(Entry(
            mode: mode,
            timestamp: timestamp,
            size: derive ? -1 : size,
            name: name.hasSuffix("/") ? name : name + "/",
            c4id: c4id,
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
        c4id: C4ID? = nil
    ) -> DirBuilder {
        root.appendDir(name, mode: mode, timestamp: timestamp, size: size, c4id: c4id, depth: parentDepth + 1)
        return DirBuilder(root: root, parentDepth: parentDepth + 1, parent: self)
    }

    /// Finish this directory and return to the parent ManifestBuilder.
    public func end() -> ManifestBuilder { root }

    /// Finish this subdirectory and return to the parent DirBuilder.
    public func endDir() -> DirBuilder { parent ?? self }
}
