import Foundation

/// A c4m whose first line is a bare C4 ID is a fragment: a patch over the
/// base that line names. It describes no tree by itself. The maintainer,
/// 2026-12-16: "a c4m that has a base must be made whole to be applyable at
/// all. It is simply an incomplete c4m if the base chain cannot be fully
/// constructed", and "One should never think of a c4m with a base complete.
/// It is a message fragment."
///
/// This port has no store to read a base from, so every function that reads
/// a manifest's entries as a tree refuses a fragment, naming its base,
/// through the one check below. Reading, writing and carrying a fragment as
/// it is (unmarshal, marshal, the encoder, Codable, the `base` property) are
/// not reading it as a tree.
struct UnresolvedBaseError: Error, Sendable, CustomStringConvertible {
    /// The base the fragment names.
    let base: C4ID
    /// What was asked of it.
    let operation: String
    /// The state the fragment was applied to, when that is not its base.
    var given: C4ID? = nil

    var description: String {
        if let given {
            return "c4m: \(operation): the fragment is a patch over \(base.string), "
                + "and the state it was given is \(given.string)"
        }
        return "c4m: unresolved external base \(base.string): \(operation) needs a whole c4m, "
            + "and this one is a fragment, a patch over that base; resolve the base first"
    }
}

extension Manifest {
    /// Throws when the manifest is a fragment (its base is set and
    /// unresolved), naming the base and the operation; otherwise does
    /// nothing.
    func requireWhole(_ operation: String) throws {
        if let base { throw UnresolvedBaseError(base: base, operation: operation) }
    }
}

/// Throws unless `patch` may be applied to `base`: `base` must be whole, and
/// a patch that names its base (a fragment) must name `base`'s own state.
func requirePatchApplies(_ patch: Manifest, to base: Manifest) throws {
    try base.requireWhole("applyPatch's base")
    guard let named = patch.base else { return }
    let state = base.computeC4ID()
    if named != state {
        throw UnresolvedBaseError(base: named, operation: "applyPatch", given: state)
    }
}
