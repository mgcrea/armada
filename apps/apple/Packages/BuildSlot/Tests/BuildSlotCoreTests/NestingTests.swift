import BuildSlotCore
import Testing

// When a shim skips the queue because the build it is part of already holds a slot. The paths
// are made up; `roots` stands in for the disk's `.git` lookup.
struct NestingTests {
  private func holder(cwd: String) -> SlotRecord {
    var holder = record(pid: 500)
    holder.cwd = cwd
    return holder
  }

  private func passes(
    environment: [String: String] = [:], ancestors: [Int32] = [600, 1], cwd: String = "/x",
    holders: [SlotRecord] = [], roots: [String: String] = [:]
  ) -> Bool {
    Nesting.passesThrough(
      environment: environment, ancestors: ancestors, cwd: cwd, holders: holders,
      workingTreeRoot: { roots[$0] })
  }

  private let testHost = ["XCTestConfigurationFilePath": ""]

  @Test func holderEnvAncestor() {
    #expect(passes(environment: ["ARMADA_BUILDSLOT_HOLDER": "500"], ancestors: [600, 500, 1]))
  }

  @Test func holderEnvNotAncestor() {
    #expect(!passes(environment: ["ARMADA_BUILDSLOT_HOLDER": "500"], ancestors: [600, 1]))
  }

  @Test func holderEnvGarbage() {
    #expect(!passes(environment: ["ARMADA_BUILDSLOT_HOLDER": "x"], ancestors: [600, 1]))
  }

  /// A build step or a test can start its tool with an environment of its own.
  @Test func holderAncestorWithoutEnv() {
    #expect(passes(ancestors: [600, 500], holders: [holder(cwd: "/r")]))
  }

  /// A sandbox may hide the ancestors; the pid of a build holding a slot is proof enough.
  @Test func holderEnvNamesHolder() {
    #expect(
      passes(
        environment: ["ARMADA_BUILDSLOT_HOLDER": "500"], ancestors: [],
        holders: [holder(cwd: "/r")]))
  }

  /// `make test-app & make test`: a package's build beside the app's, in one worktree.
  @Test func separateBuildInHoldersTreeQueues() {
    let roots = ["/r/apps/apple/Packages/K": "/r", "/r/apps/apple": "/r"]
    for cwd in ["/r/apps/apple", "/r/apps/apple/Packages/K"] {
      #expect(!passes(cwd: cwd, holders: [holder(cwd: "/r/apps/apple")], roots: roots))
    }
  }

  @Test func testHostBelowHolder() {
    #expect(
      passes(
        environment: testHost,
        cwd: "/r/apps/apple/Packages/K", holders: [holder(cwd: "/r/apps/apple")],
        roots: ["/r/apps/apple/Packages/K": "/r", "/r/apps/apple": "/r"]))
  }

  @Test func testHostAtHolder() {
    #expect(
      passes(
        environment: testHost, cwd: "/r", holders: [holder(cwd: "/r")], roots: ["/r": "/r"]))
  }

  @Test func testHostStopsAtNestedGit() {
    #expect(
      !passes(
        environment: testHost,
        cwd: "/r/.claude/worktrees/x", holders: [holder(cwd: "/r")],
        roots: ["/r": "/r", "/r/.claude/worktrees/x": "/r/.claude/worktrees/x"]))
  }

  @Test func outsideAnyTreeQueues() {
    #expect(!passes(environment: testHost, cwd: "/t/fixture", holders: [holder(cwd: "/t")]))
  }

  @Test func siblingFolderQueues() {
    #expect(
      !passes(
        environment: testHost,
        cwd: "/r/Packages/B", holders: [holder(cwd: "/r/Packages/A")],
        roots: ["/r/Packages/A": "/r", "/r/Packages/B": "/r"]))
  }

  @Test func prefixIsByComponent() {
    #expect(
      !passes(
        environment: testHost,
        cwd: "/r/apple", holders: [holder(cwd: "/r/app")],
        roots: ["/r/app": "/r", "/r/apple": "/r"]))
  }
}
