# c4-swift

[![Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](./LICENSE)
[![Swift 6.0+](https://img.shields.io/badge/swift-6.0+-F05138.svg)](https://swift.org)
[![CI](https://github.com/Avalanche-io/c4-swift/actions/workflows/ci.yml/badge.svg)](https://github.com/Avalanche-io/c4-swift/actions/workflows/ci.yml)
[![Platforms](https://img.shields.io/badge/platforms-macOS%20|%20iOS%20|%20tvOS%20|%20watchOS%20|%20visionOS-lightgrey.svg)](#compatibility)

Swift-native [C4](https://github.com/Avalanche-io/c4) content identification for Apple platforms. Zero dependencies. `Sendable` throughout. Built on CryptoKit.

```swift
import C4M

// Identify any content -- same bytes always produce the same 90-character ID
let id = C4ID.identify(string: "hello world")
// c41yP4cqy7jmaRDzC2bmcGNZkuQb3VdftMk6YH7ynQ2Qw4zktKsyA9fk52xghNQNAdkpF9iFmFkKh2bNVG4kDWhsok

// Parse a c4m file describing a delivery
let manifest = try Manifest.unmarshal(c4mText)
for entry in manifest.entries {
    print("\(entry.name) \(entry.size) bytes \(entry.c4id?.string ?? "-")")
}

// Diff two snapshots to find what changed
let changes = try diff(lhs: lastWeek, rhs: today)
print("+\(changes.added.entries.count) -\(changes.removed.entries.count) ~\(changes.modified.entries.count)")
```

## Install

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Avalanche-io/c4-swift.git", from: "1.0.10"),
]
```

Then add the dependency to your target:

```swift
.target(name: "YourTarget", dependencies: [
    .product(name: "C4", package: "c4-swift"),
]),
```

Import the module:

```swift
import C4M
```

## What is C4?

C4 IDs are universally unique, unforgeable identifiers derived from content using SHA-512. They are standardized as [SMPTE ST 2114:2017](https://ieeexplore.ieee.org/document/7971777). Same content always produces the same 90-character ID, regardless of filename, location, or time.

```swift
let id = C4ID.identify(data: fileData)
// c45xZeXwMSpqXjpDumcHMA6mhoAmGHkUo7r9WmN2UgSEQzj9KjgseaQdkEJ11fGb5S1WEENcV3q8RFWwEeVpC7Fjk2
```

## C4M Format

A **c4m file** is a human-readable text file that describes a filesystem. It captures file names, sizes, permissions, timestamps, and C4 IDs in a format you can read, edit, diff, and email.

```
-rw-r--r-- 2025-06-15T12:00:00Z      3 README.md   c45xZeXwMSpq...
drwxr-xr-x 2025-06-15T12:00:00Z    139 src/        -
  -rw-r--r-- 2025-06-15T12:00:00Z    3 main.swift  c45KgBYEvEE7...
```

A 2 KB c4m file can describe an 8 TB project. Compare two c4m files to find exactly which frames changed across a delivery -- in seconds, not hours.

## API

### C4ID

Content identification built on SHA-512 and base-58 encoding.

```swift
// Identify content
let fromBytes = C4ID.identify(data: Data("hello world".utf8))
let fromString = C4ID.identify(string: "hello world")
let fromFile = try await C4ID.identify(url: URL(fileURLWithPath: "README.md"))

// Parse a C4 ID string
if let id = C4ID("c41yP4cqy7jmaRDzC2bmcGNZkuQb3VdftMk6YH7ynQ2Qw4zktKsyA9fk52xghNQNAdkpF9iFmFkKh2bNVG4kDWhsok") {
    print(id.string)    // 90-character string representation
    print(id.digest)    // raw 64-byte SHA-512 digest
    print(id.isNil)     // false (true only for the all-zero void ID)
}

// The void (nil) ID
let void = C4ID.void   // all-zero digest

// C4IDs are Comparable, Hashable, Codable, and CustomStringConvertible
let sorted = [fromBytes, fromString, fromFile].sorted()
let lookup: [C4ID: String] = [fromFile: "README.md"]
let json = try JSONEncoder().encode(fromFile)
```

### Manifest

Parse, encode, query, and compute the identity of c4m files.

```swift
// Parse from string or data
let c4mData = try Data(contentsOf: URL(fileURLWithPath: "project.c4m"))
let manifest = try Manifest.unmarshal(c4mData)
let sameManifest = try Manifest.unmarshal(String(decoding: c4mData, as: UTF8.self))

// Encode to c4m text
let text = manifest.marshal()          // standard c4m text format
let pretty = manifest.marshalPretty()  // aligned columns, comma-separated sizes

// Compute the C4 ID of the manifest itself (throws for a message fragment,
// a c4m that opens with a bare C4 ID, naming the base it needs)
let manifestID = try manifest.computeC4ID()

// Sort entries (files before directories, natural sort within each level)
var m = manifest
m.sortEntries()

// Canonicalize (derive null folder sizes from children; a folder's time is its own)
m.canonicalize()

// Validate for structural correctness
try manifest.validate()  // throws on duplicate paths, traversal attacks, etc.;
                         // for a message fragment it returns a note saying so

// Query
let readme = try manifest.getEntry(path: "src/README.md")
let byName = try manifest.getByName("README.md")
let topLevel = try manifest.root
let atDepth2 = try manifest.entriesAtDepth(2)
let names = try manifest.pathList      // entry names (not full paths), sorted
```

### Entry

Each entry in a manifest represents a file, directory, symlink, or sequence.

```swift
let entry = Entry(
    mode: .file644,
    timestamp: Date(),
    size: 4096,
    name: "render.exr",
    c4id: someID
)

// Properties
entry.isDir          // true if directory (mode or trailing slash)
entry.isSymlink      // true if symbolic link
entry.isFlowLinked   // true if flow link declared
entry.isSequence     // true if sequence notation
entry.hasNullValues  // true if any metadata is null/unspecified
entry.depth          // nesting level (0 = top level)

// Formatting
entry.canonical      // canonical single-line representation
entry.format(indentWidth: 2, displayFormat: true)  // human-readable with indentation
```

### FileMode

Unix file mode (type + permission bits) with parsing and formatting.

```swift
// Common presets
FileMode.file644      // -rw-r--r--
FileMode.file755      // -rwxr-xr-x
FileMode.dir755       // drwxr-xr-x
FileMode.symlink777   // lrwxrwxrwx
FileMode.null         // unspecified

// Parse from string
let mode = FileMode(string: "-rw-r--r--")
let dir  = FileMode(string: "drwxr-xr-x")

// Queries
mode?.isDir           // false
mode?.isRegular       // true
mode?.isSymlink       // false
mode?.permissions     // 0o644
mode?.description     // "-rw-r--r--"
```

### Builder

Fluent API for constructing manifests programmatically.

```swift
let manifest = ManifestBuilder()
    .addFile("README.md", mode: .file644, size: 1024, c4id: readmeID)
    .addFile("Makefile", mode: .file644, size: 256)
    .addDir("src")
        .addFile("main.swift", mode: .file644, size: 500)
        .addFile("utils.swift", mode: .file644, size: 300)
        .addDir("internal")
            .addFile("helper.swift", size: 128)
        .endDir()
    .end()
    .addDir("tests")
        .addFile("test_main.swift", size: 400)
    .end()
    .build()
```

The builder automatically handles directory naming (appends `/` if missing) and nesting depth. `DirBuilder.addDir()` returns a nested `DirBuilder`; call `.endDir()` to return to the parent directory or `.end()` to return to the root `ManifestBuilder`.

### Diff / Union / Intersect / Subtract

Set operations on manifests.

```swift
// Diff: compare two manifests
let result = try diff(lhs: oldManifest, rhs: newManifest)
result.added      // entries only in rhs
result.removed    // entries only in lhs
result.modified   // same path, different content or metadata
result.same       // identical entries
result.isEmpty    // true if no differences

// Union: combine manifests, keeping the latest version of each path
let combined = try union(manifest1, manifest2, manifest3)

// Intersect: entries whose paths exist in all manifests
let common = try intersect(manifest1, manifest2)

// Subtract: remove entries by path
let trimmed = try subtract(removals, from: base)
```

Every folder in the result of `union`, `intersect` and `subtract` states the size and C4 ID of what the result holds. A folder unchanged from an input keeps its time, and any other takes the time of the call.

A c4m can give a folder as one line: its C4 ID, with nothing listed under it. Where another input lists that folder by the same C4 ID, these functions and `merge` use that listing. Otherwise they, `diff` and `applyPatch` take the folder whole where the answer doesn't depend on what it holds, and throw `C4MError.unresolvedBase`, naming the folder, where it does. In `subtract`, a folder both sides have by one C4 ID is removed with everything in it.

### Three-Way Merge

Merge diverged manifest states against a common ancestor.

```swift
let result = try merge(base: ancestor, local: myChanges, remote: theirChanges)

// The merged manifest
let merged = result.merged

// Any conflicts that could not be auto-resolved
for conflict in result.conflicts {
    print("Conflict at \(conflict.path)")
    print("  base:   \(conflict.baseEntry?.name ?? "nil")")
    print("  local:  \(conflict.localEntry?.name ?? "nil")")
    print("  remote: \(conflict.remoteEntry?.name ?? "nil")")
}
```

The merge follows the Go reference's `c4m.Merge`. Unchanged entries pass through and single-side changes win. When both sides change a file differently, the conflict is reported and both versions are kept: the newer under the name, the other as `NAME.conflict`. A file on one side and a folder of the same name on the other is reported as a conflict on that name, with both kept, so resolve every conflict before using the result. A file whose C4 ID is null is the same change as another only when their lines are identical. Every folder the merge changes states the size and C4 ID of what the result holds, and the time of the merge; a folder unchanged from any input keeps that input's time. Where the answer depends on what a folder given as one line holds, `merge` throws `C4MError.unresolvedBase`, naming the folder.

### Patch Chains

C4m files can contain version histories as patch chains. Each patch section is separated by a bare C4 ID checkpoint that must match the accumulated state.

A c4m that opens with a bare C4 ID is a message fragment: a patch over the base that line names, and it describes no tree by itself. It must be made whole (its base chain constructed) before it is applied or read as a tree. This library has no store to read a base from, so it reads, writes and carries a fragment as it is (`unmarshal` keeps the base line as `base`, `marshal` writes it back first), and every function that reads entries as a tree (`computeC4ID`, `canonical()`, `pathList`, `root`, `getEntry(path:)`, `getByName`, `entryPath`, `entriesAtDepth`, `children(of:)`, `parent(of:)`, `siblings(of:)`, `ancestors(of:)`, `descendants(of:)`, `diff`, `union`, `intersect`, `subtract`, `merge`, `applyPatch`, `detectSequences`) refuses one with `C4MError.unresolvedBase`, naming the base. `applyPatch(base:patch:)` applies a fragment to the state its first line names, and refuses any other with `C4MError.patchIDMismatch`, naming both C4 IDs.

```swift
// Parse a c4m file with embedded patches (decoded automatically)
let manifest = try Manifest.unmarshal(chainedC4MText)

// Apply a patch to a base manifest (a fragment only to the state it names)
let updated = try applyPatch(base: original, patch: changes)
```

Patch semantics: an entry identical to the base means removal, except a directory restated with entries under it, which is deepened; a new entry means addition; a different entry at the same path means modification. A folder line the patch adds or changes, with entries under it, must state the size and C4 ID of what the folder holds once the patch is applied, or the patch is refused with `C4MError.invalidEntry`.

### SafeName

Universal Filename Encoding for safe representation of any filesystem name.

```swift
// Encode a raw filename to safe representation
let tabs = safeName("file\twith\ttabs.txt")     // "file\\twith\\ttabs.txt"
let nulls = safeName("file\0with\0nulls.txt")   // "file\\0with\\0nulls.txt"

// Decode back to original
let raw = unsafeName(tabs)                        // original bytes restored
```

Three-tier encoding:
- **Tier 1**: Printable UTF-8 passes through unchanged (printable is pinned to Unicode 17.0.0, from the shared `printable-17.0.0.txt`, never the runtime's tables)
- **Tier 2**: Backslash escapes for common control characters (`\0`, `\t`, `\n`, `\r`, `\\`)
- **Tier 3**: Braille-encoded byte sequences delimited by the currency sign for all other non-printable bytes

### Sequences

Detect and work with numbered file sequences (common in VFX/animation pipelines).

```swift
// Parse a sequence pattern
let seq = try Sequence.parse("frame.[0001-0100].exr")
seq.prefix    // "frame."
seq.suffix    // ".exr"
seq.padding   // 4
seq.count     // 100

// Expand to individual filenames
let files = seq.expand()   // ["frame.0001.exr", "frame.0002.exr", ..., "frame.0100.exr"]

// Check if a frame is in the sequence
seq.contains(frame: 50)    // true
seq.contains(frame: 200)   // false

// Ranges with step notation
let stepped = try Sequence.parse("render.[0001-0100:2].exr")  // every other frame

// Detect sequences in a manifest (collapse numbered runs into sequence entries).
// A range's C4 ID is the ID of its frames' IDs, carried in collapsed.rangeData;
// frames without a C4 ID are not folded. A range's size is its frames' sizes
// plus its ID list (count × 90 bytes), and a null frame size makes it null.
// Frames fold only among the files of one folder, never across folders.
// Each folder above a range it folds lists the range, so it is a different
// folder: its size and C4 ID follow the folded listing, as `c4 id -S` gives
// them, and its time stays its own. Other folders keep their lines.
// Every operation (union, merge, diff, applyPatch, a resolved chain) carries
// the list of each range it outputs, and drops the list of a range it removes.
let collapsed = try detectSequences(in: manifest, minLength: 3)

// Utility functions
isSequencePattern("frame.[0001-0100].exr")    // true
let names = try expandSequencePattern("shot.[001-010].dpx")
```

### Tree Navigation

Navigate the manifest's hierarchical structure.

```swift
let manifest = try Manifest.unmarshal(text)

if let srcDir = try manifest.getByName("src/") {
    // Direct children
    let files = try manifest.children(of: srcDir)

    // Parent directory
    let parent = try manifest.parent(of: srcDir)

    // Sibling entries (same level, same parent)
    let siblings = try manifest.siblings(of: srcDir)

    // All ancestors from immediate parent to root
    let ancestors = try manifest.ancestors(of: someDeepEntry)

    // All entries nested under a directory (recursive)
    let allFiles = try manifest.descendants(of: srcDir)
}

// Entries at a specific depth
let topLevel = try manifest.entriesAtDepth(0)
let nested = try manifest.entriesAtDepth(2)
```

### Flow Links and Hard Links

C4m entries can declare flow links (directional sync relationships) and hard links.

```swift
// Flow link directions
FlowDirection.outbound       // -> content here propagates there
FlowDirection.inbound        // <- content there propagates here
FlowDirection.bidirectional  // <> bidirectional sync

// Check entries
entry.isFlowLinked           // true if any flow direction is set
entry.flowDirection          // the FlowDirection enum value
entry.flowTarget             // e.g. "studio:inbox/"

// Hard links
entry.hardLink               // 0=none, -1=ungrouped (->), >0=group number (->N)
```

## Sendable and Concurrency

All public types conform to `Sendable` and are safe for use with Swift 6 strict concurrency:

- `C4ID`, `Entry`, `FileMode`, `Sequence`, `SequenceRange`, `FlowDirection` -- value types, fully `Sendable`
- `Manifest` -- value type, fully `Sendable`
- `Encoder`, `Decoder` -- value types, fully `Sendable`
- `ManifestBuilder`, `DirBuilder` -- reference types, `@unchecked Sendable`
- `DiffResult`, `MergeResult`, `MergeConflict` -- value types, fully `Sendable`
- `C4MError` -- enum, fully `Sendable`

The async `C4ID.identify(url:)` method integrates naturally with structured concurrency.

## Works With

c4-swift is part of the [C4 ecosystem](https://github.com/Avalanche-io/c4):

- **[c4](https://github.com/Avalanche-io/c4)** -- Go CLI and library for identification and content storage
- **[c4py](https://github.com/Avalanche-io/c4py)** -- Pure Python C4 implementation
- **[c4sh](https://github.com/Avalanche-io/c4sh)** -- Shell integration for c4m files
- **[c4git](https://github.com/Avalanche-io/c4git)** -- Git clean/smudge filter for large media assets
- **c4d** -- C4 daemon for peer-to-peer content distribution

All implementations produce identical C4 IDs for the same content. A c4m file generated by the Go CLI, parsed by Python, and verified by Swift will agree on every ID.

## Compatibility

Cross-language test vectors ensure c4-swift produces byte-identical output to the [Go reference implementation](https://github.com/Avalanche-io/c4). The test suite covers:

- C4 ID computation and base-58 encoding/decoding
- C4m parsing and encoding round-trips
- Natural sort order
- Sequence detection and expansion
- Diff, union, intersect, subtract, and three-way merge
- Patch chain application
- SafeName encoding/decoding


**Requirements**: Swift 6.0+, macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+

**Dependencies**: None. Uses only Foundation and CryptoKit (both ship with every Apple platform).

## License

Apache 2.0 -- see [LICENSE](./LICENSE).
