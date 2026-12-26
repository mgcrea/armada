import Foundation

/// Whether a shim is part of a build that already holds a slot, so it must not queue behind its
/// own parent. The caller walks the process tree, resolves symlinks in the paths and looks for
/// `.git` on disk; this decides from what it found.
public enum Nesting {
  public static let holderVariable = "ARMADA_BUILDSLOT_HOLDER"

  /// What XCTest sets in a test host, and a tool the test starts inherits.
  public static let testHostVariable = "XCTestConfigurationFilePath"

  /// Each way through needs a sign that the shim descends from a build, never only that it
  /// shares a folder with one: `make test-app & make test` in one worktree are two builds.
  ///
  /// Ancestry: one of our ancestors holds a slot, or is the pid in the environment, which a
  /// build running without a slot sets too. The pid may also name a build holding a slot now, for
  /// a sandbox that hides our ancestors: only what a build started inherits its pid. A process
  /// that outlives its build could match a later holder given the same pid, and one build would
  /// then run beside it, which is cheaper than a nested one waiting for its parent.
  ///
  /// Test host: `xcodebuild test` starts it through launchd, so it has neither the variable nor
  /// the ancestor. A shim run from one passes at or below a holder's cwd, in its working tree.
  /// Nothing says which holder started the host, so any there will do.
  public static func passesThrough(
    environment: [String: String], ancestors: [Int32], cwd: String, holders: [SlotRecord],
    workingTreeRoot: (String) -> String?
  ) -> Bool {
    if holders.contains(where: { ancestors.contains($0.pid) }) { return true }
    if let value = environment[holderVariable], let pid = Int32(value),
      ancestors.contains(pid) || holders.contains(where: { $0.pid == pid })
    {
      return true
    }
    guard environment[testHostVariable] != nil else { return false }
    let holdersAbove = holders.filter { isAtOrBelow(cwd, $0.cwd) }
    guard !holdersAbove.isEmpty, let root = workingTreeRoot(cwd) else { return false }
    return holdersAbove.contains { workingTreeRoot($0.cwd) == root }
  }

  /// By whole components: `/r/apple` is not below `/r/app`.
  private static func isAtOrBelow(_ path: String, _ ancestor: String) -> Bool {
    if path == ancestor { return true }
    let prefix = ancestor.hasSuffix("/") ? ancestor : ancestor + "/"
    return path.hasPrefix(prefix)
  }
}
