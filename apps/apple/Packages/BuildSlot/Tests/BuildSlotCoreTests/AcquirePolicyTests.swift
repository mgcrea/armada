import BuildSlotCore
import Foundation
import Testing

// What a shim does on each poll, from the queue it read, the settings and the memory pressure.
struct AcquirePolicyTests {
  private func state(holders: Int, free: [Int]) -> QueueState {
    QueueState(
      holders: (0..<holders).map { QueueEntry(slot: $0, record: record(pid: 100 + Int32($0))) },
      waiters: [], freeSlots: free)
  }

  private func decide(
    _ state: QueueState, rule: MemoryRule = .warning, pressure: MemoryPressure = .normal,
    slots: Int = 2, waitedForSlot: Double = 0, waitedForMemory: Double = 0, ahead: Int = 0,
    passedOver: Double = 0
  ) -> AcquireStep {
    var settings = BuildSlotSettings.defaults
    settings.memoryRule = rule
    settings.slots = slots
    return AcquirePolicy.decide(
      state: state, settings: settings, pressure: pressure, waitedForSlot: waitedForSlot,
      waitedForMemory: waitedForMemory, ahead: ahead, passedOver: passedOver)
  }

  @Test func takesFirstFree() {
    #expect(decide(state(holders: 1, free: [1])) == .take(slot: 1))
  }

  @Test func firstBuildIgnoresPressure() {
    #expect(decide(state(holders: 0, free: [0, 1]), pressure: .critical) == .take(slot: 0))
  }

  @Test func waitsOnMemoryWhileOthersBuild() {
    #expect(decide(state(holders: 1, free: [1]), pressure: .warning) == .waitForMemory(.warning))
  }

  // A slot locked by a holder whose record cannot be read is still another build running.
  @Test func unreadableHolderStillCountsForMemory() {
    #expect(decide(state(holders: 0, free: [1]), pressure: .warning) == .waitForMemory(.warning))
  }

  @Test func memoryCapRunsAnyway() {
    #expect(
      decide(state(holders: 1, free: [1]), pressure: .warning, waitedForMemory: 600)
        == .takeAnyway(slot: 1, reason: .memoryCap))
  }

  @Test func ruleCriticalIgnoresWarning() {
    #expect(
      decide(state(holders: 1, free: [1]), rule: .critical, pressure: .warning) == .take(slot: 1))
  }

  @Test func ruleOffIgnoresCritical() {
    #expect(decide(state(holders: 1, free: [1]), rule: .off, pressure: .critical) == .take(slot: 1))
  }

  @Test func waitsForSlot() {
    #expect(decide(state(holders: 2, free: [])) == .waitForSlot)
  }

  @Test func slotCapRunsAnyway() {
    #expect(
      decide(state(holders: 2, free: []), waitedForSlot: 1800)
        == .takeAnyway(slot: nil, reason: .slotCap))
  }

  // MARK: Turns

  @Test func leavesAFreeSlotToAnOlderWaiter() {
    #expect(decide(state(holders: 1, free: [1]), ahead: 1) == .waitForSlot)
  }

  @Test func takesASlotTheOlderWaitersDoNotNeed() {
    #expect(decide(state(holders: 0, free: [0, 1]), ahead: 1) == .take(slot: 0))
    #expect(decide(state(holders: 0, free: [0, 1]), ahead: 2) == .waitForSlot)
  }

  // One stopped waiter is skipped per grace, so the rest keep their order.
  @Test func aFreeSlotLeftStandingSkipsOneWaiterPerGrace() {
    let free = state(holders: 1, free: [1])
    #expect(decide(free, ahead: 1, passedOver: 2.9) == .waitForSlot)
    #expect(decide(free, ahead: 1, passedOver: 3) == .take(slot: 1))
    #expect(decide(free, ahead: 2, passedOver: 3) == .waitForSlot)
    #expect(decide(free, ahead: 2, passedOver: 6) == .take(slot: 1))
  }

  @Test func aClockJumpNeverTraps() {
    let free = state(holders: 1, free: [1])
    #expect(decide(free, ahead: 1, passedOver: -5) == .waitForSlot)
    #expect(decide(free, ahead: 1, passedOver: .infinity) == .take(slot: 1))
  }

  // Every waiter's memory allowance runs together, not one after another as each comes first.
  @Test func memoryHoldsEveryWaiterWhateverItsPlace() {
    let free = state(holders: 1, free: [1])
    #expect(decide(free, pressure: .warning, ahead: 3) == .waitForMemory(.warning))
    #expect(decide(free, pressure: .warning, waitedForMemory: 600, ahead: 3) == .waitForSlot)
  }

  @Test func slotCapTakesAFreeSlotOutOfTurn() {
    #expect(
      decide(state(holders: 1, free: [1]), waitedForSlot: 1800, ahead: 3)
        == .takeAnyway(slot: 1, reason: .slotCap))
  }

  @Test func theTurnClockRunsWhileTheSameWaitersLeaveASlot() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var clock = TurnClock()
    func poll(_ older: Set<Int32>, at seconds: Double, step: AcquireStep, free: Bool) -> Double {
      let now = start.addingTimeInterval(seconds)
      defer { clock.record(step, slotFree: free, now: now) }
      return clock.passedOver(by: older, now: now)
    }
    #expect(poll([1, 2], at: 0, step: .waitForSlot, free: true) == 0)
    #expect(poll([1, 2], at: 2, step: .waitForSlot, free: true) == 2)
    // 1 took a slot and gave it back between two polls: the slot reads free, but the queue moved.
    #expect(poll([2], at: 4, step: .waitForSlot, free: true) == 0)
    #expect(poll([2], at: 5, step: .waitForSlot, free: true) == 1)
    #expect(poll([2], at: 6, step: .waitForMemory(.warning), free: true) == 2)
    #expect(poll([2], at: 9, step: .waitForSlot, free: true) == 0)
    #expect(poll([2], at: 10, step: .waitForSlot, free: false) == 1)
    #expect(poll([2], at: 11, step: .waitForSlot, free: true) == 0)
  }

  @Test func aNewBuildIsBehindEveryWaiter() {
    let since = Date(timeIntervalSince1970: 1_800_000_000)
    let waiters = [(5, 0.0), (9, 10), (7, 10), (3, 20)].map { pid, offset in
      QueueEntry(
        slot: nil,
        record: record(pid: pid, startedAt: nil, waitingSince: since.addingTimeInterval(offset)))
    }
    let queue = QueueState(holders: [], waiters: waiters, freeSlots: [])
    #expect(queue.olderWaiters(than: nil) == [5, 9, 7, 3])
    // Within one second the lower pid is first, so two waiters never each see the other ahead.
    func older(than pid: Int32) -> Set<Int32> {
      let own = waiters.first { $0.record.pid == pid }!.record
      return QueueState(
        holders: [], waiters: waiters.filter { $0.record.pid != pid }, freeSlots: []
      ).olderWaiters(than: own)
    }
    #expect([5, 7, 9, 3].map(older) == [[], [5], [5, 7], [5, 7, 9]])
  }
}
