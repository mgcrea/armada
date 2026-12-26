import CoreServices
import Foundation

/// The C callback. A file-level `nonisolated func` for the same reason
/// `sessionEventCallback` is one: under `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`
/// a closure written here is main-actor isolated and will not convert to a C
/// function pointer.
private nonisolated func codexEventCallback(
  _ stream: ConstFSEventStreamRef,
  _ info: UnsafeMutableRawPointer?,
  _ count: Int,
  _ paths: UnsafeMutableRawPointer,
  _ flags: UnsafePointer<FSEventStreamEventFlags>,
  _ ids: UnsafePointer<FSEventStreamEventId>
) {
  guard let info else { return }
  let watcher = Unmanaged<CodexWatcher>.fromOpaque(info).takeUnretainedValue()
  Task { @MainActor in watcher.scheduleScan() }
}

/// One rollout, as a background scan sees it.
nonisolated struct CodexScanEntry: Sendable {
  let sessionId: String
  let rollout: URL
  let size: UInt64
  let modified: Date
  let locked: Bool
  /// Nil when the file has not changed since the last scan and the caller already
  /// holds a parsed copy.
  let meta: CodexSessionMeta?
  let tail: CodexRolloutTail?
}

nonisolated struct CodexScan: Sendable {
  let entries: [CodexScanEntry]
  let titles: [String: String]
  /// The newest rate limits seen in anything this scan actually read.
  let rateLimits: CodexRateLimits?
  /// The newest `usage_limit_exceeded` refusal seen in anything this scan actually read.
  let refusalAt: Date?
  /// The title index's modification date as of the last time it was read.
  let titleIndexStamp: Date?
}

/// What a background scan needs to know about a session the watcher already holds.
nonisolated struct CodexKnownSession: Sendable {
  let size: UInt64
  let hasTitle: Bool
}

/// Every recent Codex session, kept current from the filesystem.
///
/// The Claude side's `SessionWatcher` can rebuild its whole list from one
/// directory listing, because `sessions/<pid>.json` is a registry. There is no
/// registry here, so this composes three sources: the rollout files under
/// `sessions/YYYY/MM/DD` for what exists, `thread-writer-locks/` for what is live,
/// and `session_index.jsonl` for names.
///
/// **The list is "recent", not "live", and that is a real difference from the
/// Claude pane.** A `codex exec` run exits when its turn ends, so a list of only
/// live sessions would be empty almost all the time and would never show the
/// automation runs that account for most of this machine's Codex usage. So
/// sessions stay in the list for `recentWindow` after their last event, marked
/// `ended`.
@MainActor
@Observable
final class CodexWatcher {
  /// How long a finished session stays in the list. Long enough to cover a working
  /// morning, short enough that the pane is about today.
  ///
  /// `nonisolated`, like `daysBack`: `scan` reads both and runs off the main actor.
  nonisolated static let recentWindow: TimeInterval = 12 * 3600

  /// How many day directories back to look. Covers `recentWindow` with room for a
  /// session that started days ago and is still running — an hour of clock skew or
  /// a long weekend session should not make a live row vanish.
  nonisolated static let daysBack = 7

  /// A floor under the watch. FSEvents covers every write, but a lock disappearing
  /// when a process is killed is the kind of thing worth sweeping for.
  static let sweepInterval: TimeInterval = 5

  private(set) var sessions: [CodexSession] = []
  private(set) var rateLimits: CodexRateLimits?
  private(set) var refusalAt: Date?
  private(set) var didScan = false

  let home: CodexHome

  private var byId: [String: CodexSession] = [:]
  private var stream: FSEventStreamRef?
  private var timer: DispatchSourceTimer?
  private var isScanning = false
  /// Bumped by `stop()`, so a scan already running when it was called is not applied.
  private var generation = 0
  private var wantsAnotherScan = false
  /// See `scan`, where this decides whether the title index is worth re-reading.
  private var titleIndexStamp: Date?

  private let queue = DispatchQueue(label: "io.mgcrea.armada.codex")

  init(home: CodexHome) {
    self.home = home
  }

  var liveSessions: [CodexSession] { sessions.filter { $0.state.isLive } }
  var workingCount: Int { sessions.count { $0.state == .working } }
  var awaitingInputCount: Int { sessions.count { $0.state == .awaitingInput } }

  func start() {
    guard stream == nil else { return }
    scheduleScan()

    var context = FSEventStreamContext(
      version: 0,
      info: Unmanaged.passUnretained(self).toOpaque(),
      retain: nil,
      release: nil,
      copyDescription: nil
    )
    let flags = UInt32(
      kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        | kFSEventStreamCreateFlagNoDefer)
    // The sessions tree and the locks directory. Not the home itself: `~/.codex`
    // holds four SQLite databases with their WAL files, and watching it would fire
    // this scan continuously while the ChatGPT app is running.
    let watched =
      [
        home.sessionsDir.path(percentEncoded: false),
        home.locksDir.path(percentEncoded: false),
      ] as CFArray

    guard
      let created = FSEventStreamCreate(
        kCFAllocatorDefault, codexEventCallback, &context, watched,
        FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags)
    else { return }

    FSEventStreamSetDispatchQueue(created, queue)
    FSEventStreamStart(created)
    stream = created

    let tick = DispatchSource.makeTimerSource(queue: .main)
    tick.schedule(deadline: .now() + Self.sweepInterval, repeating: Self.sweepInterval)
    tick.setEventHandler { MainActor.assumeIsolated { self.scheduleScan() } }
    tick.resume()
    timer = tick
  }

  /// Tear the watch down, as `SessionWatcher.stop()` does and for its reason: the
  /// stream's context holds this watcher unretained.
  ///
  /// A scan already running off the main actor holds the watcher strongly and will
  /// still land in `apply`. Bumping `generation` is what makes `apply` drop it rather
  /// than rebuild sessions and record their usage on a watcher nothing is showing any
  /// more, and clearing `wantsAnotherScan` is what stops it chaining another behind it.
  func stop() {
    if let stream {
      FSEventStreamStop(stream)
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
      self.stream = nil
    }
    timer?.cancel()
    timer = nil
    wantsAnotherScan = false
    generation += 1
    titleIndexStamp = nil
    byId = [:]
    sessions = []
    rateLimits = nil
    refusalAt = nil
  }

  /// Coalesce: a burst of writes during a turn is one scan, and a scan that
  /// arrives while one is running sets a flag rather than piling up.
  func scheduleScan() {
    // A capture's sessions are seeded in memory and its home does not exist, so a scan
    // would find nothing and replace them with it. The menu bar panel asks for one on
    // every appearance.
    guard !ScreenshotMode.isEnabled else { return }
    guard !isScanning else {
      wantsAnotherScan = true
      return
    }
    isScanning = true

    let home = self.home
    let known = byId.mapValues {
      CodexKnownSession(size: $0.tailScannedSize, hasTitle: $0.title != nil)
    }
    let titleIndexStamp = self.titleIndexStamp
    let generation = self.generation

    Task.detached(priority: .utility) {
      let scan = CodexWatcher.scan(home: home, known: known, titleIndexStamp: titleIndexStamp)
      await MainActor.run { self.apply(scan, generation: generation) }
    }
  }

  /// The filesystem work, off the main actor.
  ///
  /// Bounded three ways, because this runs on every filesystem event in a busy
  /// directory: only the last `daysBack` day directories are listed, with those that locked
  /// and already listed sessions started in, only files touched
  /// inside `recentWindow` (or holding a lock) are considered at all, and a file
  /// whose size has not changed since the last scan is not opened.
  nonisolated static func scan(
    home: CodexHome, known: [String: CodexKnownSession], titleIndexStamp: Date?
  ) -> CodexScan {
    let fileManager = FileManager.default
    let locked = CodexLocks.liveSessionIDs(in: home.locksDir)
    let cutoff = Date.now.addingTimeInterval(-recentWindow)
    var entries: [CodexScanEntry] = []
    var newest: CodexRateLimits?
    var newestRefusal: Date?
    /// The most recently written rollout in the whole tree, in scope or not, and
    /// whether this pass already read it. See the fallback below the loop.
    var newestRollout: (url: URL, modified: Date, read: Bool)?

    // The known ones too, so a session that has just been closed still shows as ended.
    for day in home.dayDirectories(back: daysBack, holding: locked.union(known.keys)) {
      let names =
        (try? fileManager.contentsOfDirectory(atPath: day.path(percentEncoded: false))) ?? []
      for name in names {
        guard let sessionId = CodexRollout.sessionId(fromFilename: name) else { continue }
        let url = day.appending(path: name, directoryHint: .notDirectory)
        let attributes =
          (try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false))) ?? [:]
        let size = (attributes[.size] as? UInt64) ?? 0
        let modified = (attributes[.modificationDate] as? Date) ?? .distantPast

        let isNewest = modified > (newestRollout?.modified ?? .distantPast)

        // A locked session stays in scope however old its file is: a session that
        // has been sitting open since yesterday is exactly the one worth showing.
        guard modified > cutoff || locked.contains(sessionId) else {
          if isNewest { newestRollout = (url, modified, false) }
          continue
        }

        let cached = known[sessionId]
        let unchanged = cached?.size == size
        // The meta is the rollout's first line, which never changes, and a session already
        // held keeps the copy it was built with: only a new one needs it read.
        let meta = cached == nil ? CodexRollout.meta(at: url) : nil
        let tail = unchanged ? nil : CodexRollout.tail(at: url)
        if isNewest { newestRollout = (url, modified, tail != nil) }

        if let limits = tail?.rateLimits,
          limits.observedAt > (newest?.observedAt ?? .distantPast)
        {
          newest = limits
        }
        if let hit = tail?.refusalAt, hit > (newestRefusal ?? .distantPast) {
          newestRefusal = hit
        }

        entries.append(
          CodexScanEntry(
            sessionId: sessionId, rollout: url, size: size, modified: modified,
            locked: locked.contains(sessionId), meta: meta, tail: tail))
      }
    }

    // **The plan limits are not a property of the recent sessions.** They are the
    // account's, and the newest figures that exist are in the newest rollout —
    // which is often not one this scan looked at, because the session list is
    // scoped to `recentWindow` and to locked sessions. Found on 2026-09-12: with
    // nothing run for 17 hours, the only rollout in scope was an idle session's,
    // whose last `token_count` was a day older than the newest one on disk, so the
    // pane quietly showed the wrong window as current.
    //
    // One extra bounded tail read, and only when the newest rollout was not already
    // read for its own row.
    if let candidate = newestRollout, !candidate.read,
      let tail = CodexRollout.tail(at: candidate.url)
    {
      if let limits = tail.rateLimits,
        limits.observedAt > (newest?.observedAt ?? .distantPast)
      {
        newest = limits
      }
      if let hit = tail.refusalAt, hit > (newestRefusal ?? .distantPast) {
        newestRefusal = hit
      }
    }

    // Only when something is untitled: the index is 104KB and re-reading it on
    // every write of every rollout would be the most expensive thing here.
    //
    // **Untitled, not merely new.** Codex names a thread some time after its rollout
    // starts, so reading only for sessions seen for the first time left every one
    // named a moment later untitled for as long as it stayed listed. And a
    // `guardian_review` subagent is never named at all, so for an untitled session
    // that is already known the index is re-read only once it has changed since the
    // last read; otherwise one listed subagent would put this read on every pass.
    let indexModified =
      (try? fileManager.attributesOfItem(atPath: home.sessionIndex.path(percentEncoded: false)))?[
        .modificationDate] as? Date
    let hasNew = entries.contains { known[$0.sessionId] == nil }
    let hasUntitled = entries.contains { known[$0.sessionId]?.hasTitle == false }
    let needsTitles = hasNew || (hasUntitled && indexModified != titleIndexStamp)
    let titles = needsTitles ? CodexTitleIndex.read(home.sessionIndex) : [:]

    return CodexScan(
      entries: entries, titles: titles, rateLimits: newest, refusalAt: newestRefusal,
      titleIndexStamp: needsTitles ? indexModified : titleIndexStamp)
  }

  private func apply(_ scan: CodexScan, generation: Int) {
    // A scan started before `stop()` lands on a watcher nothing shows any more, and what
    // it read would still be recorded as activity and usage.
    guard generation == self.generation else { return scanFinished() }
    var next: [String: CodexSession] = [:]
    // A tail is only read from a rollout that changed, so this is "something was written".
    if scan.entries.contains(where: { $0.tail != nil }) { UsageIndex.shared.noteActivity() }

    for entry in scan.entries {
      let session: CodexSession
      if let existing = byId[entry.sessionId] {
        session = existing
      } else if let meta = entry.meta {
        session = CodexSession(id: entry.sessionId, meta: meta, rollout: entry.rollout)
      } else {
        // No cached session and the file did not parse — a rollout being written
        // as it was read, most likely. It comes back on the next event.
        continue
      }

      if let tail = entry.tail {
        session.lastEventAt = tail.lastEventAt ?? session.lastEventAt
        session.totalTokens = tail.totalTokens ?? session.totalTokens
        // Held, never cleared. A tail with no `token_count` in it means this pass
        // learned nothing about the context, not that the context went away.
        session.context = tail.context ?? session.context
        session.contextLimit = tail.contextLimit ?? session.contextLimit
        session.growth = tail.growth ?? session.growth
        session.state = Self.state(locked: entry.locked, tail: tail)
      } else {
        // Nothing was read this pass; only liveness can have changed.
        session.state = Self.state(locked: entry.locked, running: session.state == .working)
      }
      session.tailScannedSize = entry.size
      if session.title == nil, let title = scan.titles[entry.sessionId] {
        session.title = title
      }
      // Once per session, and only for one that has actually reported a context:
      // without a `context` there is nothing for a baseline to split.
      if !session.didScanBaseline, session.context != nil {
        session.didScanBaseline = true
        scanBaselineInBackground(sessionId: session.id, rollout: session.rollout)
      }
      next[entry.sessionId] = session
    }

    byId = next
    sessions = next.values.sorted {
      ($0.lastEventAt ?? $0.meta.startedAt ?? .distantPast, $0.id)
        > ($1.lastEventAt ?? $1.meta.startedAt ?? .distantPast, $1.id)
    }
    if let limits = scan.rateLimits, limits.observedAt > (rateLimits?.observedAt ?? .distantPast) {
      rateLimits = limits
      // Recorded here for the same reason `Account.refreshConfig` does it: this is
      // the one place a reading Armada has not seen before exists. The store dedupes
      // on the timestamp, so the 5-second sweep costs nothing — a Codex reading only
      // changes when a turn writes a new `token_count`.
      UsageHistory.shared.record(limits.asSnapshot, for: home.id)
    }
    if let hit = scan.refusalAt, hit > (refusalAt ?? .distantPast) {
      refusalAt = hit
    }
    titleIndexStamp = scan.titleIndexStamp
    didScan = true
    scanFinished()
  }

  /// The end of a scan, whether or not it was applied: the next one may start, and one
  /// asked for meanwhile does.
  private func scanFinished() {
    isScanning = false
    if wantsAnotherScan {
      wantsAnotherScan = false
      scheduleScan()
    }
  }

  /// The opening reading, off the main actor.
  ///
  /// Modelled on `SessionWatcher.deepScanInBackground`, including why it is keyed by
  /// id rather than capturing the session: the answer is applied to whichever session
  /// still holds that id when it lands, and dropped if the session went away while the
  /// read was running.
  ///
  /// It reads up to 1MB where the tail reads 64KB, because Codex's first
  /// `token_count` is a long way in — 332KB into the one 13.7MB rollout measured. Once
  /// per session, and nothing can change the answer afterwards.
  private func scanBaselineInBackground(sessionId: String, rollout: URL) {
    Task.detached(priority: .utility) { [weak self] in
      guard let baseline = CodexContext.baseline(at: rollout) else { return }
      await MainActor.run {
        guard let self, let session = self.byId[sessionId], session.baseline == nil else { return }
        session.baseline = baseline
      }
    }
  }

  private static func state(locked: Bool, tail: CodexRolloutTail) -> CodexSessionState {
    state(locked: locked, running: tail.isTurnRunning)
  }

  private static func state(locked: Bool, running: Bool) -> CodexSessionState {
    guard locked else { return .ended }
    return running ? .working : .awaitingInput
  }
}

#if DEBUG
  extension CodexWatcher {
    /// A capture's sessions and limits, never read from a rollout. See `DemoSeed`.
    func demoInstall(_ sessions: [CodexSession], rateLimits: CodexRateLimits) {
      self.sessions = sessions
      self.rateLimits = rateLimits
      didScan = true
    }
  }
#endif
