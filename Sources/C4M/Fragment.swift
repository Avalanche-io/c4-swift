import Foundation

/// A c4m whose first line is a bare C4 ID is a fragment: a patch over the
/// base that line names. It describes no tree by itself: by the maintainer's
/// ruling of 2026-12-16 (the c4m specification, "First-Line Bare C4 ID
/// (External Base Reference)"), a fragment is made whole, its base chain
/// constructed in full, before anything applies it or reads it as a tree,
/// and one whose base chain can't be constructed is refused.
///
/// This port has no store to read a base from, so every function that reads
/// a manifest's entries as a tree (computeC4ID, canonical(), pathList,
/// root, getEntry(path:), getByName, entryPath, entriesAtDepth, children(of:),
/// parent(of:), siblings(of:), ancestors(of:), descendants(of:), diff, union,
/// intersect, subtract, merge, applyPatch, detectSequences) refuses a fragment with
/// `C4MError.unresolvedBase`, naming its base, through the one check below.
/// Reading, writing and carrying a fragment as it is (unmarshal, marshal,
/// the encoder, Codable, the `base` property) are not reading it as a tree,
/// and `validate` checks its lines and says it is a fragment. canonicalize,
/// sortEntries and ManifestBuilder(manifest:) work on the lines and keep the
/// base.
extension Manifest {
    /// Throws `C4MError.unresolvedBase` when the manifest is a fragment (its
    /// base is set and unresolved), naming the base and the operation;
    /// otherwise does nothing.
    func requireWhole(_ operation: String) throws {
        if let base { throw C4MError.unresolvedBase(base, operation: operation) }
    }
}

/// Throws unless `patch` may be applied to `base`: `base` must be whole, and
/// a patch that names its base (a fragment) must name `base`'s own state,
/// or it is refused as a checkpoint naming another state is.
func requirePatchApplies(_ patch: Manifest, to base: Manifest) throws {
    try base.requireWhole("applyPatch(base:patch:)")
    guard let named = patch.base else { return }
    let state = base.canonicalC4ID()
    if named != state { throw C4MError.patchIDMismatch(names: named, makes: state) }
}
