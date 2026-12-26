import AgentKit
import Foundation

/// One plan window as Codex reports it.
///
/// Kept beside its `window_minutes` rather than resolved to a name at parse time.
/// Codex's own field names are `primary` and `secondary`, which say nothing about
/// length; the minutes are what actually identify the window, and reading them
/// means a future third window or a changed duration shows up as itself instead of
/// being silently labelled "5 hours".
nonisolated struct CodexWindow: Sendable, Hashable {
  let usage: UsageWindow
  let minutes: Int

  /// Measured on this Mac: 300 and 10080, which are exactly Claude's two windows.
  var length: UsageWindowLength? {
    switch UsageWindow.CodexPeriod(minutes: minutes) {
    case .fiveHour: .fiveHour
    case .sevenDay: .sevenDay
    case nil: nil
    }
  }

  var title: String {
    switch length {
    case .fiveHour: "Session"
    case .sevenDay: "Weekly"
    case nil: "\(minutes) min"
    }
  }

  var subtitle: String {
    switch length {
    case .fiveHour: "5 hours"
    case .sevenDay: "7 days"
    case nil: "\(minutes) minutes"
    }
  }
}

/// The `rate_limits` object carried by every `token_count` event.
///
/// **This is the whole plan-limit story for Codex, and it has no cache file.**
/// Claude Code writes `cachedUsageUtilization` into a document Armada can read at
/// any time; Codex only ever states its limits inside a session log, as a side
/// effect of a turn. So the newest figures are as old as the last turn anyone ran
/// — which is why `observedAt` is not optional here and why the pane leads with it.
nonisolated struct CodexRateLimits: Sendable, Hashable {
  let primary: CodexWindow?
  let secondary: CodexWindow?

  /// `"plus"`, `"pro"`, … — nil on older events. The one piece of account identity
  /// Armada gets without going near `auth.json`.
  let planType: String?

  /// The timestamp of the event this came from, not the file's mtime.
  let observedAt: Date

  var isEmpty: Bool { primary == nil && secondary == nil }

  /// The window of a given length, found by its `window_minutes` rather than by
  /// whether Codex called it `primary` or `secondary`. Those two names say nothing
  /// about duration, and the minutes do.
  func window(_ length: UsageWindowLength) -> UsageWindow? {
    [primary, secondary].compactMap { $0 }.first { $0.length == length }?.usage
  }

  /// These figures in the shape the rest of the app already knows.
  ///
  /// **The reason the Usage pane needed almost no new code.** `WindowRow`,
  /// `WeeklyChart`, `StalenessBadge` and `UsageHistory` all take a `UsageSnapshot`,
  /// and none of them cares which vendor filled it in — so Codex gets the pace line,
  /// the projection, the rolled-window handling and the recorded week for free, and
  /// any later fix to those lands on both vendors at once.
  ///
  /// `limits` is empty on purpose: that array is Claude's per-model breakdown, and
  /// Codex publishes no equivalent. The pane falls back to the two flat windows,
  /// which is exactly the path it already had for a Claude cache without the array.
  var asSnapshot: UsageSnapshot {
    UsageSnapshot(
      fiveHour: window(.fiveHour),
      sevenDay: window(.sevenDay),
      limits: [],
      fetchedAt: observedAt,
      source: .sessionLog)
  }

  var planLabel: String? {
    guard let planType, !planType.isEmpty else { return nil }
    // "plus" → "Plus". Codex sends these lowercase.
    return planType.prefix(1).uppercased() + planType.dropFirst()
  }

  /// A reading with only a live refusal (`100%`, no `resetsAt`), for a Codex home whose
  /// newest rollouts refused before any `codex` `token_count` was recorded.
  static func refused(at refusalAt: Date) -> CodexRateLimits {
    CodexRateLimits(
      primary: CodexWindow(
        usage: UsageWindow(utilization: 100, resetsAt: nil, rejectedAt: refusalAt),
        minutes: 300),
      secondary: nil,
      planType: nil,
      observedAt: refusalAt)
  }

  /// Marks the active window exhausted when a `usage_limit_exceeded` refusal arrived after
  /// `observedAt` and before that window rolled over.
  func corrected(by refusalAt: Date?, now: Date = .now) -> CodexRateLimits {
    guard let refusalAt, refusalAt > observedAt,
      let length = refusedLength(at: refusalAt, now: now)
    else { return self }
    return CodexRateLimits(
      primary: primary.map { Self.rejectIfMatching($0, length: length, at: refusalAt) },
      secondary: secondary.map { Self.rejectIfMatching($0, length: length, at: refusalAt) },
      planType: planType,
      observedAt: observedAt)
  }

  /// A window that rolled over before the refusal, or has rolled since, is not the one refused:
  /// its reset has already given the quota back.
  private func refusedLength(at refusalAt: Date, now: Date) -> UsageWindowLength? {
    func isLive(_ length: UsageWindowLength) -> UsageWindow? {
      guard let w = window(length) else { return nil }
      if let resetsAt = w.resetsAt, resetsAt <= max(refusalAt, now) { return nil }
      return w
    }
    switch (isLive(.fiveHour), isLive(.sevenDay)) {
    case (let five?, let seven?):
      return seven.utilization > five.utilization ? .sevenDay : .fiveHour
    case (.some, .none):
      return .fiveHour
    case (.none, .some):
      return .sevenDay
    case (.none, .none):
      return nil
    }
  }

  private static func rejectIfMatching(
    _ window: CodexWindow, length: UsageWindowLength, at refusalAt: Date
  ) -> CodexWindow {
    guard window.length == length else { return window }
    return CodexWindow(
      usage: UsageWindow(
        utilization: 100, resetsAt: window.usage.resetsAt, rejectedAt: refusalAt),
      minutes: window.minutes)
  }
}

/// What the head of a rollout says about the session.
nonisolated struct CodexSessionMeta: Sendable, Hashable {
  /// **From `payload.id`, not `payload.session_id`.**
  ///
  /// Those two are the same string on every ordinary thread and *different* on a
  /// spawned one: measured on this Mac, all four `guardian_review` rollouts carry
  /// their own uuid in `id` and their **parent's** uuid in `session_id`, matching
  /// `parent_thread_id` exactly. Reading `session_id` therefore gives a subagent
  /// the identity of the thread that spawned it.
  ///
  /// This is not a cosmetic mix-up. It cost three wrong rows here: SwiftUI's
  /// `List` keys on `Identifiable`, so a subagent sharing its parent's id made the
  /// parent render the child's project and lose its title. The filename's uuid is
  /// `id`, and so is the lock file's name, so the filename is what Armada keys on
  /// and this field only has to agree with it.
  let sessionId: String
  let cwd: String
  let startedAt: Date?
  let originator: String?
  let cliVersion: String?

  /// `"user"`, `"automation"`, `"guardian_review"`. What kind of thing started this.
  let threadSource: String?

  /// Set on a subagent's rollout, naming the session that spawned it. On this Mac
  /// every `guardian_review` thread carries one and every top-level thread has
  /// null, so this is what separates the two without pattern-matching on names.
  let parentThreadId: String?

  /// From the first `turn_context`, which is a few lines further in. Optional: it
  /// is a nicety for the inspector, not something the list depends on.
  let model: String?

  var projectName: String {
    let name = (cwd as NSString).lastPathComponent
    return name.isEmpty ? cwd : name
  }
}

/// What the tail says about where the session got to.
nonisolated struct CodexRolloutTail: Sendable {
  /// The payload type of the newest event — `task_complete` when the turn is done.
  let lastEventType: String?
  let lastEventAt: Date?
  let rateLimits: CodexRateLimits?
  /// Timestamp of the newest `usage_limit_exceeded` refusal in the tail, if any.
  let refusalAt: Date?
  let totalTokens: Int?

  /// The newest request's prompt, and the window Codex says it was measured against.
  /// Both out of the same `token_count` event the rate limits came from — see
  /// `CodexContext`.
  let context: ContextReading?
  let contextLimit: Int?

  /// How fast the window is filling, from the readings in this same tail. Nil when
  /// the tail holds fewer than two, which is the ordinary case for a young session.
  let growth: ContextGrowth?

  /// Whether a turn appears to be in flight.
  ///
  /// Everything except `task_complete` counts, including a rollout that so far has
  /// only a `session_meta` line: a session that has started and not finished a turn
  /// is running one. This is *not* the guess `TranscriptTitle.isAwaitingToolResult`
  /// has to make on the Claude side — Codex writes both edges of a turn explicitly,
  /// so there is nothing to infer.
  var isTurnRunning: Bool { lastEventType != "task_complete" }
}

/// Reading a Codex rollout without reading a Codex rollout.
///
/// Same discipline as `TranscriptTitle`, for the same reason: rollouts on this Mac
/// run to 2MB and there are 418 of them. Everything works from a bounded head read
/// and a bounded tail read.
///
/// `nonisolated` is load-bearing under `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`:
/// without it these would be main-actor isolated, and `CodexWatcher.scan`, which runs
/// detached, could not call them. The keyword does not keep the I/O off the main
/// thread by itself; `scan` running detached is what does that.
nonisolated enum CodexRollout {
  /// The first line alone is ~22KB, because `session_meta` embeds the full system
  /// prompt in `base_instructions.text` (18KB of it). 64KB covers that line plus
  /// the handful after it, which is where `turn_context` sits (line 6 on this Mac).
  static let headBytes = 64 * 1024

  /// Measured across this Mac's rollouts: the last 64KB contained between 1 and 6
  /// `token_count` events in every one of them, so the tail always answers both
  /// questions asked of it. Unlike the Claude side's 64KB tail, which finds what it
  /// is looking for 16% of the time, this needs no full-scan fallback — Codex emits
  /// a `token_count` after every turn rather than once early on.
  static let tailBytes = 64 * 1024

  /// `rollout-2026-09-11T07-01-34-<uuid>.jsonl` → the uuid.
  ///
  /// The filename is the cheap path to a session id: matching a lock file to a
  /// rollout needs no read at all.
  static func sessionId(fromFilename name: String) -> String? {
    guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") else { return nil }
    let stem = name.dropFirst("rollout-".count).dropLast(".jsonl".count)
    // The timestamp prefix is fixed-width (`2026-09-11T07-01-34`), and the uuid is
    // the 36 characters after it.
    guard stem.count > 36 else { return nil }
    let id = String(stem.suffix(36))
    return id.count == 36 && id.contains("-") ? id : nil
  }

  /// When a session started, from its id: Codex's thread ids are UUIDv7, whose first 48 bits
  /// are a millisecond timestamp. Nil for any other id.
  static func startDate(ofSession id: String) -> Date? {
    guard let uuid = UUID(uuidString: id)?.uuid, uuid.6 >> 4 == 7 else { return nil }
    let milliseconds = [uuid.0, uuid.1, uuid.2, uuid.3, uuid.4, uuid.5]
      .reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
  }

  static func meta(at url: URL) -> CodexSessionMeta? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let head = try? handle.read(upToCount: headBytes) else { return nil }

    // A read that filled `headBytes` without ending on a newline stopped part-way
    // through a line, and dropping that one costs nothing: what is wanted sits in the
    // first few. **Only then.** A read that came up short reached the end of the file,
    // so its last line is whole, and a young rollout can be little more than its
    // `session_meta` and one `turn_context` — dropping the last line there threw away
    // the model, or the session itself.
    var lines = head.split(separator: 0x0A, omittingEmptySubsequences: true)
    if head.count == headBytes, head.last != 0x0A, !lines.isEmpty { lines.removeLast() }

    var meta: CodexSessionMeta?
    var model: String?

    for line in lines {
      guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
        let type = object["type"] as? String,
        let payload = object["payload"] as? [String: Any]
      else { continue }

      switch type {
      case "session_meta":
        // `id` first. See `CodexSessionMeta.sessionId` for why the order matters.
        guard let sessionId = payload["id"] as? String ?? payload["session_id"] as? String
        else { continue }
        meta = CodexSessionMeta(
          sessionId: sessionId,
          cwd: payload["cwd"] as? String ?? "",
          startedAt: (payload["timestamp"] as? String).flatMap(UsageSnapshot.parseTimestamp)
            ?? (object["timestamp"] as? String).flatMap(UsageSnapshot.parseTimestamp),
          originator: payload["originator"] as? String,
          cliVersion: payload["cli_version"] as? String,
          threadSource: payload["thread_source"] as? String,
          parentThreadId: payload["parent_thread_id"] as? String,
          model: nil
        )
      case "turn_context":
        // Only the first one; a later turn can change the model and the head read
        // cannot see later turns anyway.
        if model == nil { model = payload["model"] as? String }
      default:
        continue
      }
    }

    guard let meta else { return nil }
    guard let model else { return meta }
    return CodexSessionMeta(
      sessionId: meta.sessionId, cwd: meta.cwd, startedAt: meta.startedAt,
      originator: meta.originator, cliVersion: meta.cliVersion,
      threadSource: meta.threadSource, parentThreadId: meta.parentThreadId, model: model)
  }

  static func tail(at url: URL) -> CodexRolloutTail? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let size = try? handle.seekToEnd() else { return nil }
    let start = size > UInt64(tailBytes) ? size - UInt64(tailBytes) : 0
    try? handle.seek(toOffset: start)
    guard let chunk = try? handle.readToEnd() else { return nil }

    var lastEventType: String?
    var lastEventAt: Date?
    var rateLimits: CodexRateLimits?
    var refusalAt: Date?
    var totalTokens: Int?

    // A tail read starts mid-line unless it started at byte zero.
    for line in JSONLines.newestFirst(chunk, droppingFirstLine: start > 0) {
      guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
      else { continue }
      let payload = object["payload"] as? [String: Any]
      let at = (object["timestamp"] as? String).flatMap(UsageSnapshot.parseTimestamp)

      if lastEventType == nil {
        lastEventType = payload?["type"] as? String ?? object["type"] as? String
        lastEventAt = at
      }

      if refusalAt == nil, isUsageLimitRefusal(object: object, payload: payload) {
        refusalAt = at ?? lastEventAt ?? .now
      }

      if rateLimits == nil, payload?["type"] as? String == "token_count" {
        rateLimits = limits(payload?["rate_limits"], observedAt: at ?? lastEventAt ?? .now)
        let info = payload?["info"] as? [String: Any]
        // Cumulative across the whole session, not the current context — the two live
        // side by side in `info` and only one of them is the window's occupancy. See
        // `CodexContext`.
        let usage = info?["total_token_usage"] as? [String: Any]
        // The newest one that has it: the loop goes on to an older event for its limits.
        if totalTokens == nil { totalTokens = usage?["total_tokens"] as? Int }
      }

      if lastEventType != nil, rateLimits != nil { break }
    }

    // From the same buffer, never a second read. `CodexContext` walks it again rather
    // than folding into the loop above: that loop stops at the newest `token_count`,
    // and the growth series needs every one of them.
    let newest = CodexContext.newestReading(inChunk: chunk, droppingFirstLine: start > 0)
    let series = CodexContext.series(inChunk: chunk, droppingFirstLine: start > 0)

    guard lastEventType != nil || rateLimits != nil || refusalAt != nil else { return nil }
    return CodexRolloutTail(
      lastEventType: lastEventType, lastEventAt: lastEventAt, rateLimits: rateLimits,
      refusalAt: refusalAt, totalTokens: totalTokens, context: newest?.reading,
      contextLimit: newest?.limit, growth: ContextGrowth(series: series))
  }

  private static func isUsageLimitRefusal(
    object: [String: Any], payload: [String: Any]?
  ) -> Bool {
    guard object["type"] as? String == "event_msg", let payload else { return false }
    let type = payload["type"] as? String
    if type == "task_complete",
      let error = payload["error"] as? [String: Any],
      error["codex_error_info"] as? String == "usage_limit_exceeded"
    {
      return true
    }
    if type == "error" {
      if payload["codex_error_info"] as? String == "usage_limit_exceeded" { return true }
      if let error = payload["error"] as? [String: Any],
        error["codex_error_info"] as? String == "usage_limit_exceeded"
      {
        return true
      }
    }
    return false
  }

  /// Decoded as narrowly as the Claude side decodes its cache, and for the same
  /// reason: the live object also carries `credits`, `individual_limit`,
  /// `spend_control_reached` and `limit_name`, none of which this reads. An unrelated
  /// key changing shape cannot break it.
  private static func limits(_ value: Any?, observedAt: Date) -> CodexRateLimits? {
    guard let object = value as? [String: Any] else { return nil }
    let reached = object["rate_limit_reached_type"] as? String
    var primary = window(
      object["primary"], key: "primary", reached: reached, observedAt: observedAt)
    var secondary = window(
      object["secondary"], key: "secondary", reached: reached, observedAt: observedAt)
    if reached == "rate_limit_reached",
      primary?.usage.rejectedAt == nil, secondary?.usage.rejectedAt == nil
    {
      if primary?.usage.utilization == 100 {
        primary = primary.map { markRejected($0, at: observedAt) }
      }
      if secondary?.usage.utilization == 100 {
        secondary = secondary.map { markRejected($0, at: observedAt) }
      }
      if primary?.usage.rejectedAt == nil, secondary?.usage.rejectedAt == nil {
        switch (primary, secondary) {
        case (let p?, let s?):
          if s.usage.utilization > p.usage.utilization {
            secondary = markRejected(s, at: observedAt)
          } else {
            primary = markRejected(p, at: observedAt)
          }
        case (let p?, .none): primary = markRejected(p, at: observedAt)
        case (.none, let s?): secondary = markRejected(s, at: observedAt)
        case (.none, .none): break
        }
      }
    }
    let limits = CodexRateLimits(
      primary: primary,
      secondary: secondary,
      planType: object["plan_type"] as? String,
      observedAt: observedAt
    )
    return limits.isEmpty ? nil : limits
  }

  private static func markRejected(_ window: CodexWindow, at observedAt: Date) -> CodexWindow {
    CodexWindow(
      usage: UsageWindow(
        utilization: 100, resetsAt: window.usage.resetsAt, rejectedAt: observedAt),
      minutes: window.minutes)
  }

  /// **`resets_at` here is epoch seconds, an integer.** The Claude side's
  /// `resets_at` is an ISO 8601 string with six fractional digits that needs
  /// `.withFractionalSeconds` to parse at all. Same field name, same meaning,
  /// entirely different type — sharing a parser between the two would be a bug
  /// waiting for whichever vendor changes first.
  ///
  /// `used_percent` is a `Double` (`61.0`), unlike Claude's `Int`. Read as a
  /// `Double` and rounded here rather than cast, because a JSON `61.0` is not an
  /// `Int` to `JSONSerialization` and the cast would quietly produce nil.
  private static func window(
    _ value: Any?, key: String, reached: String?, observedAt: Date
  ) -> CodexWindow? {
    guard let object = value as? [String: Any],
      let percent = object["used_percent"] as? Double,
      let minutes = object["window_minutes"] as? Int
    else { return nil }
    guard
      let usage = UsageWindow.codex(
        percent: percent, resetEpoch: object["resets_at"] as? Double, key: key,
        reached: reached, minutes: minutes)
    else { return nil }
    let base = CodexWindow(usage: usage, minutes: minutes)
    return usage.isRejected ? markRejected(base, at: observedAt) : base
  }
}
