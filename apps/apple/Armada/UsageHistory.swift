import AgentKit
import Foundation
import os

// `UsageSample` lives in UsageChartSeries.swift and the files in UsageHistoryStore.swift, which
// the unit checks compile without this one.

/// The recorded history of every account's windows.
///
/// **The first thing Armada writes.** Everything the forecast does works from a
/// single snapshot, so this is not needed to answer "when do I hit the wall" — it is
/// here to draw the week rather than assert it, which is the difference between a
/// claim and evidence.
///
/// `~/.claude` is never touched. The file lives under `AppInfo.supportDirectory`,
/// which is keyed by bundle id so a dev build cannot pollute an installed copy's
/// history.
@MainActor
@Observable
final class UsageHistory {
  static let shared = UsageHistory()

  /// Samples per `Account.id`, oldest first.
  private(set) var samples: [String: [UsageSample]] = [:]

  /// **Thirty days, on disk too.** The weekly window is seven days, so a month
  /// covers four cycles — enough to see a pattern, and a hard ceiling on a file that
  /// otherwise grows for the life of the install. Five busy accounts came to 79,000
  /// samples on 2027-01-01.
  static let retention: TimeInterval = 30 * 24 * 60 * 60

  /// What is kept in memory and by a fold: a day short of `retention`, because what a fold
  /// keeps stays on disk until the next one.
  private static let kept = retention - UsageHistoryStore.foldInterval

  /// Nil only when there is no Application Support folder to write in.
  @ObservationIgnored private let store: UsageHistoryStore?

  /// When the journal was last folded into the whole file, and the readings in it since. Nil
  /// until `load`: a fold before it would write over the month it has not read yet.
  @ObservationIgnored private var lastFold: (at: Date, readings: Int)?

  init(folder: URL? = AppInfo.supportDirectory) {
    store = folder.map(UsageHistoryStore.init)
  }

  var fileURL: URL? { store?.fileURL }

  var totalSampleCount: Int { samples.values.reduce(0) { $0 + $1.count } }

  private static let logger = Logger(subsystem: "io.mgcrea.armada", category: "usage-history")

  /// Read the saved history.
  ///
  /// **A file this build cannot read is moved aside, never overwritten**, as `ProjectStore`
  /// does with projects.json. When even the move fails, the store writes nothing for the rest
  /// of the session. See `StoreFile`.
  func load(now: Date = .now) {
    guard let store else { return }
    let loaded = store.load(now: now)
    for aside in loaded.setAside {
      Self.logger.error(
        "usage history unreadable, moved aside to \(aside.lastPathComponent, privacy: .public)")
    }
    if let unreadable = loaded.unreadable {
      Self.logger.error("\(unreadable.localizedDescription, privacy: .public)")
    }
    samples = loaded.samples
    let before = totalSampleCount
    prune(now: now)
    lastFold = (now, 0)
    if totalSampleCount < before || (loaded.wantsFold && before > 0) {
      store.fold(samples)
    } else if before == 0 {
      // Due at once, so a fresh install has its whole file from the first reading.
      lastFold = (.distantPast, 0)
    }
  }

  private func prune(now: Date) {
    let cutoff = now.addingTimeInterval(-Self.kept)
    samples = samples.mapValues { $0.filter { $0.t > cutoff } }.filter { !$0.value.isEmpty }
  }

  /// Record a snapshot, if it is one that has not been seen.
  ///
  /// **Deduped on `fetchedAt`, and that is the whole design.** The poll in `Accounts`
  /// runs every 30 seconds, and the FSEvents watch fires more often than that again,
  /// while the cache they read moves on its own much slower schedule. Measured here
  /// on 2026-09-11: both `.claude.json` files were rewritten repeatedly across eight
  /// minutes of continuous Claude Code use, and `fetchedAtMs` did not move once. So
  /// without this the file would record the same reading hundreds of times a day and
  /// the chart would be a flat line made of duplicates.
  func record(_ snapshot: UsageSnapshot, for accountID: String, now: Date = .now) {
    guard let fetchedAt = snapshot.fetchedAt else { return }

    // **Normalised to the whole second before anything compares it.** The live value
    // comes from `fetchedAtMs` and carries milliseconds; the encoder writes ISO-8601
    // to the second and throws them away. Without this the reading loaded back from
    // disk is a fraction of a second behind the identical live one, the comparison
    // below never matches, and every launch silently appends a duplicate — which is
    // exactly what the first run of this did.
    let stamp = Date(timeIntervalSince1970: fetchedAt.timeIntervalSince1970.rounded(.down))

    var existing = samples[accountID] ?? []
    // Compare against the newest rather than scanning: samples arrive in order, and
    // the only duplicate that can occur is the one just seen.
    if let last = existing.last, last.t >= stamp { return }
    let sample = UsageSample(
      t: stamp, h: snapshot.fiveHour?.utilization, w: snapshot.sevenDay?.utilization)
    existing.append(sample)
    samples[accountID] = existing
    save(sample, for: accountID, now: now)
  }

  /// Samples at or after `start`, for drawing one window's cycle.
  func samples(for accountID: String, since start: Date) -> [UsageSample] {
    (samples[accountID] ?? []).filter { $0.t >= start }
  }

  func clear() {
    samples = [:]
    if lastFold != nil { lastFold = (.distantPast, 0) }
    if store?.clear() == false {
      Self.logger.error("the recorded history could not be deleted")
    }
  }

  /// Wait until everything recorded is on disk.
  func drain() { store?.drain() }

  /// One line in the journal, and the whole file once in `foldEvery` readings or a day.
  private func save(_ sample: UsageSample, for accountID: String, now: Date) {
    guard let store else { return }
    // Journalled even when a fold follows, which keeps it if the fold fails.
    store.append(sample, for: accountID)
    guard let last = lastFold else { return }
    guard
      last.readings + 1 >= UsageHistoryStore.foldEvery
        || now.timeIntervalSince(last.at) >= UsageHistoryStore.foldInterval
    else {
      lastFold = (last.at, last.readings + 1)
      return
    }
    lastFold = (now, 0)
    prune(now: now)
    store.fold(samples)
  }
}

#if DEBUG
  extension UsageHistory {
    /// A capture's history, never loaded and never written. See `DemoSeed`.
    func demoInstall(_ samples: [String: [UsageSample]]) { self.samples = samples }
  }
#endif
