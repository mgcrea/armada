import Foundation

/// What a shim does after one read of the queue.
public enum AcquireStep: Equatable, Sendable {
  case take(slot: Int)
  case waitForSlot
  case waitForMemory(MemoryPressure)
  /// A cap ran out. `slot` is nil when every slot is still busy: the build runs without a lock.
  case takeAnyway(slot: Int?, reason: AnywayReason)
}

public enum AnywayReason: Equatable, Sendable {
  case memoryCap, slotCap
}

public enum AcquirePolicy {
  /// The memory rule only holds a build back while a slot is free and another build holds one:
  /// with nothing building, waiting cannot relieve the pressure, so the first build always
  /// starts. A slot below the count that is neither free nor readable as a holder (its record
  /// torn or unreadable) still counts as another build. Both caps exist so that chronic
  /// pressure or a hung holder never blocks forever.
  ///
  /// Slots go to the builds that have waited longest: one with `ahead` older waiters leaves
  /// them a free slot each. `passedOver` is how long free slots have stood untaken meanwhile, and
  /// each `turnGrace` of it discounts one waiter, so a stopped process at the head costs the
  /// rest a few seconds, not the queue. Memory is asked first: under pressure every waiter's
  /// allowance runs at once, whatever its place.
  public static func decide(
    state: QueueState, settings: BuildSlotSettings, pressure: MemoryPressure,
    waitedForSlot: TimeInterval, waitedForMemory: TimeInterval, ahead: Int = 0,
    passedOver: TimeInterval = 0
  ) -> AcquireStep {
    guard let slot = state.freeSlots.first else {
      return waitedForSlot < TimeInterval(settings.slotWaitCapSeconds)
        ? .waitForSlot : .takeAnyway(slot: nil, reason: .slotCap)
    }
    let anotherHeld = !state.holders.isEmpty || state.freeSlots.count < settings.slots
    let memoryBlocks = anotherHeld && pressure.blocks(under: settings.memoryRule)
    if memoryBlocks, waitedForMemory < TimeInterval(settings.memoryWaitCapSeconds) {
      return .waitForMemory(pressure)
    }
    let skipped = Int(min(max(0, passedOver), 86_400) / turnGrace)
    guard state.freeSlots.count + skipped > ahead else {
      return waitedForSlot < TimeInterval(settings.slotWaitCapSeconds)
        ? .waitForSlot : .takeAnyway(slot: slot, reason: .slotCap)
    }
    return memoryBlocks ? .takeAnyway(slot: slot, reason: .memoryCap) : .take(slot: slot)
  }

  /// Six of the shims' polls: long enough that a waiter on a busy Mac still takes its turn.
  public static let turnGrace: TimeInterval = 3
}

/// How long free slots have stood untaken by the same older waiters. It starts again when one of
/// them leaves: the queue is moving, even if the slot was taken and freed between two polls. And
/// it stops under memory pressure, which is why nobody takes a slot then.
public struct TurnClock: Sendable {
  private var older: Set<Int32> = []
  private var since: Date?

  public init() {}

  /// The `passedOver` to decide with, for the older waiters this poll read.
  public mutating func passedOver(by older: Set<Int32>, now: Date) -> TimeInterval {
    if older != self.older {
      self.older = older
      since = nil
    }
    return since.map(now.timeIntervalSince) ?? 0
  }

  /// What the poll decided, and whether a slot was free when it did.
  public mutating func record(_ step: AcquireStep, slotFree: Bool, now: Date) {
    since = step == .waitForSlot && slotFree ? since ?? now : nil
  }
}
