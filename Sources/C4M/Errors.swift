import Foundation

/// Errors that can occur during C4M parsing and validation.
public enum C4MError: Error, Sendable, CustomStringConvertible {
    case invalidEntry(Int, String)
    case duplicatePath(String)
    case pathTraversal(String)
    case notSupported(String)
    /// A checkpoint names a state other than the one the sections before it
    /// make: `names` is the C4 ID on its line, `makes` the state's. Through
    /// 1.0.27 the case carried neither.
    case patchIDMismatch(names: C4ID, makes: C4ID)
    /// Retired by the 2026-07-13 chain-grammar erratum (a bare C4 ID at
    /// EOF and consecutive checkpoints are legal); reserved for API stability.
    case emptyPatch
    case invalidFlowTarget(String)
    /// The manifest is a fragment: its first line names a base (a bare C4
    /// ID) and it holds only a patch over that base, so it describes no tree
    /// until the base is resolved. `operation` is what needed a whole c4m.
    /// Since 1.0.28.
    case unresolvedBase(C4ID, operation: String)

    public var description: String {
        switch self {
        case .invalidEntry(let line, let msg): return "c4m: line \(line): \(msg)"
        case .duplicatePath(let p): return "c4m: duplicate path: \(p)"
        case .pathTraversal(let p): return "c4m: path traversal: \(p)"
        case .notSupported(let f): return "c4m: not supported: \(f)"
        case .patchIDMismatch(let names, let makes):
            return "c4m: patch ID does not match prior content: it names \(names.string); the sections before it make \(makes.string)"
        case .emptyPatch: return "c4m: empty patch section"
        case .invalidFlowTarget(let t): return "c4m: invalid flow target: \(t)"
        case .unresolvedBase(let base, let operation):
            return "c4m: unresolved external base \(base.string): \(operation) needs a whole c4m, "
                + "and this one is a fragment, a patch over that base; resolve the base first"
        }
    }
}
