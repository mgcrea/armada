import AgentKit
import ArmadaMCP
import BuildSlotCore
import Foundation

/// The one place the MCP server touches the fleet.
///
/// Tool calls arrive on the listener's connection threads, never on the main actor, and this
/// type is the entire main-actor surface they are allowed. The rule it exists to enforce is
/// Almanac's: **hop once, take an immutable snapshot, leave.** Everything below reads stored
/// properties the watchers have already filled in, with no `await` and no I/O inside the hop,
/// so an agent asking about the fleet costs the UI one pass over arrays it already holds.
///
/// **A value type with no state**, and `nonisolated`, rather than a main-actor class. Under
/// this target's default isolation a main-actor class conforming to `FleetSource` would get an
/// isolated conformance, which cannot be handed to the listener's threads at all. The hop is
/// spelled out instead, as `MainActor.run`, where a reader can see it.
nonisolated struct FleetBridge: FleetSource {

  func snapshot() async -> FleetSnapshot {
    await MainActor.run { Self.build(now: Date()) }
  }

  /// A second, deliberate hop: `SessionHostLookup` walks the process tree on a cache miss.
  func host(forClaudeSession id: String) async -> FleetSnapshot.Host? {
    await MainActor.run {
      for account in Accounts.shared.all {
        guard let session = account.sessions.sessions.first(where: { $0.id == id }) else {
          continue
        }
        return SessionHostLookup.host(for: session.registry).map {
          FleetSnapshot.Host(name: $0.name, bundleID: $0.bundleID, pid: $0.pid)
        }
      }
      return nil
    }
  }

  /// The queue as `BuildSlotMonitor` last published it. Reading the lock files here would put
  /// disk work on an agent's call and a second reader beside the monitor's poll.
  func buildSlots() async -> BuildSlotsSnapshot {
    await MainActor.run { Self.buildSlots(now: Date()) }
  }

  @MainActor
  static func buildSlots(now: Date) -> BuildSlotsSnapshot {
    let monitor = BuildSlotMonitor.shared
    let settings = BuildSlots.shared.settings
    func entry(_ entry: MonitoredEntry) -> BuildSlotsSnapshot.Entry {
      let record = entry.record
      // A record carries the date of its own state; the other is only a fallback for one
      // written mid-move, and `now` for one carrying neither.
      let since =
        entry.isHolding
        ? record.startedAt ?? record.waitingSince : record.waitingSince ?? record.startedAt
      return BuildSlotsSnapshot.Entry(
        slot: entry.slot, pid: record.pid, label: record.label, cwd: record.cwd,
        tool: record.tool, argv: record.argv, since: since ?? now,
        waitsOnMemory: entry.waitsOnMemory,
        session: entry.session.map { .init(id: $0.id, vendor: $0.vendor, title: $0.title) })
    }
    return BuildSlotsSnapshot(
      enabled: BuildSlots.shared.isEnabled, slots: settings.slots,
      memoryRule: settings.memoryRule.rawValue, memoryPressure: monitor.pressure.word,
      holders: monitor.holders.map(entry), waiters: monitor.waiters.map(entry))
  }

  @MainActor
  static func build(now: Date) -> FleetSnapshot {
    FleetSnapshot(
      takenAt: now,
      isEntitled: EntitlementMonitor.shared.current.isEntitled,
      claude: Accounts.shared.all.map { claude($0, now: now) },
      codex: CodexAccounts.shared.all.map { codex($0, now: now) },
      grok: GrokAccounts.shared.all.map { grok($0, now: now) },
      antigravity: AntigravityAccounts.shared.all.map { antigravity($0, now: now) })
  }

  // MARK: - Claude Code

  @MainActor
  private static func claude(_ account: Account, now: Date) -> FleetSnapshot.ClaudeAccount {
    FleetSnapshot.ClaudeAccount(
      id: account.id,
      name: account.displayName,
      plan: account.planLabel,
      modelID: account.modelID,
      // Corrected by a live refusal exactly as the popover and the Usage pane correct it,
      // through the same function, so the agent is never told a number the meter disowns.
      usage: account.usage.map { usage($0, correctedBy: account.quotaHit, now: now) },
      usageUnavailable: account.usageUnavailable?.rawValue,
      quotaHit: account.quotaHit.map(quotaHit),
      sessions: account.sessions.sessions.map { session($0, in: account) })
  }

  @MainActor
  private static func session(_ session: Session, in account: Account)
    -> FleetSnapshot.ClaudeSession
  {
    // The same resolution `ContextSection` draws, so the percentage an agent quotes is the
    // one on screen, and `limitNote` is the tooltip that says when the size was assumed.
    let window = session.context.map {
      ContextWindow.resolve(
        sessionModelID: session.sessionModelID, accountModelID: account.modelID,
        messageModelID: $0.modelID, observedTotal: $0.total)
    }
    let context: FleetSnapshot.Context? =
      if let reading = session.context, let window {
        Self.context(
          reading, limit: window.limit, note: window.source.explanation,
          compacted: session.hasCompactedSinceBaseline)
      } else {
        nil
      }

    return FleetSnapshot.ClaudeSession(
      id: session.id,
      pid: session.registry.pid,
      name: session.displayName,
      title: session.title,
      project: session.registry.projectName,
      cwd: session.registry.cwd,
      state: session.state.rawValue,
      stateLabel: session.state.label,
      stateIsInferred: session.state.isBestEffort,
      wantsAttention: session.wantsAttention,
      waitingFor: session.waitingFor,
      startedAt: session.registry.startedAtDate,
      lastActivity: session.lastActivity,
      statusChangedAt: session.registry.statusUpdatedAt.map {
        Date(timeIntervalSince1970: Double($0) / 1000)
      },
      model: window?.displayModelID ?? session.context?.modelID,
      context: context,
      quotaHit: session.quotaHit.map(quotaHit),
      transcriptPath: session.transcript?.path(percentEncoded: false))
  }

  // MARK: - Codex

  @MainActor
  private static func codex(_ account: CodexAccount, now: Date) -> FleetSnapshot.CodexAccount {
    FleetSnapshot.CodexAccount(
      id: account.id,
      name: account.displayName,
      plan: account.planLabel,
      usage: account.usage.map { usage($0.asSnapshot, correctedBy: nil, now: now) },
      sessions: account.sessions.sessions.map(codexSession))
  }

  @MainActor
  private static func codexSession(_ session: CodexSession) -> FleetSnapshot.CodexSession {
    let context: FleetSnapshot.Context? =
      if let reading = session.context, let limit = session.contextLimit {
        Self.context(
          reading, limit: limit,
          note: "Codex records the window size in its session log, so this is measured.",
          compacted: false)
      } else {
        nil
      }
    return FleetSnapshot.CodexSession(
      id: session.id,
      name: session.displayName,
      title: session.title,
      project: session.meta.projectName,
      cwd: session.meta.cwd,
      state: session.state.rawValue,
      stateLabel: session.state.label,
      isLive: session.state.isLive,
      isSubagent: session.isSubagent,
      kind: session.kindLabel,
      startedAt: session.meta.startedAt,
      lastActivity: session.lastActivity,
      model: session.meta.model,
      context: context,
      totalTokens: session.totalTokens,
      rolloutPath: session.rollout.path(percentEncoded: false))
  }

  // MARK: - Grok Build

  @MainActor
  private static func grok(_ account: GrokAccount, now: Date) -> FleetSnapshot.GrokAccount {
    FleetSnapshot.GrokAccount(
      id: account.id,
      name: account.displayName,
      plan: account.planLabel,
      usage: account.usage.map { usage($0.asSnapshot, correctedBy: nil, now: now) },
      sessions: account.sessions.sessions.map(grokSession))
  }

  @MainActor
  private static func grokSession(_ session: GrokSession) -> FleetSnapshot.GrokSession {
    // Grok measures its own context in `signals.json` and splits nothing out, so the cache
    // fields are zero rather than guessed.
    let context = session.context.map {
      FleetSnapshot.Context(
        total: $0.used, limit: $0.window,
        limitNote: "Grok Build records the window size and its use, so this is measured.",
        cacheRead: 0, cacheCreation: 0, freshInput: 0, output: 0, at: session.lastEventAt,
        hasCompacted: false)
    }
    // The watcher can only guess at a headless session from how recently it wrote, and lets it
    // go after a quiet spell; a turn Armada is running is working for as long as its process is,
    // so the close, message and wait tools see what Armada knows.
    let state: GrokSessionState =
      GrokHeadless.shared.isRunning(session.id) ? .working : session.state
    return FleetSnapshot.GrokSession(
      id: session.id,
      pid: session.pid,
      name: session.displayName,
      title: session.summary.title,
      project: session.summary.projectName,
      cwd: session.summary.cwd,
      state: state.rawValue,
      stateLabel: state.label,
      isLive: state.isLive,
      isHeadless: session.isHeadless,
      startedAt: session.summary.createdAt,
      lastActivity: session.lastEventAt ?? session.summary.updatedAt,
      model: session.summary.model,
      context: context,
      totalTokens: session.usage?.totalTokens,
      costUSD: session.usage?.costUSD,
      updatesPath: session.directory.appending(path: "updates.jsonl").path(percentEncoded: false))
  }

  // MARK: - Antigravity CLI

  @MainActor
  private static func antigravity(_ account: AntigravityAccount, now: Date)
    -> FleetSnapshot.AntigravityAccount
  {
    FleetSnapshot.AntigravityAccount(
      id: account.id, name: account.displayName, plan: account.planLabel,
      usage: account.usage.map { antigravityUsage($0, now: now) },
      sessions: account.sessions.sessions.map(antigravitySession))
  }

  private static func antigravityUsage(_ limits: AntigravityFiles.Limits, now: Date)
    -> FleetSnapshot.Usage
  {
    let main = usage(limits.asSnapshot, correctedBy: nil, now: now)
    return FleetSnapshot.Usage(
      fiveHour: main.fiveHour, sevenDay: main.sevenDay,
      limits: limits.otherBuckets.map {
        FleetSnapshot.Limit(
          title: $0.title, subtitle: $0.subtitle, percent: $0.utilization, resetsAt: $0.resetsAt,
          isActive: false)
      },
      fetchedAt: main.fetchedAt, source: main.source)
  }

  @MainActor
  private static func antigravitySession(_ session: AntigravitySession)
    -> FleetSnapshot.AntigravitySession
  {
    FleetSnapshot.AntigravitySession(
      id: session.id,
      pid: session.pid,
      name: session.displayName,
      title: session.summary?.title,
      project: session.projectName,
      cwd: session.cwd,
      state: session.state.rawValue,
      stateLabel: session.state.label,
      isLive: session.state.isLive,
      startedAt: session.holder?.startedAt,
      lastActivity: session.lastActivity,
      model: session.model,
      // Nothing read yet is no figure, not zero: an unprompted conversation has no transcript.
      totalTokens: session.transcriptSize > 0 ? session.totalTokens : nil,
      // From the watcher's last read, so the hop does no I/O: a transcript it found has a size.
      transcriptPath: session.transcriptSize > 0
        ? session.transcriptURL.path(percentEncoded: false) : nil)
  }

  // MARK: - Shared

  private static func usage(_ snapshot: UsageSnapshot, correctedBy hit: QuotaHit?, now: Date)
    -> FleetSnapshot.Usage
  {
    FleetSnapshot.Usage(
      fiveHour: snapshot.window(.fiveHour, correctedBy: hit, now: now).map(window),
      sevenDay: snapshot.window(.sevenDay, correctedBy: hit, now: now).map(window),
      limits: snapshot.limits.map {
        FleetSnapshot.Limit(
          title: $0.title, subtitle: $0.subtitle, percent: $0.percent, resetsAt: $0.resetsAt,
          isActive: $0.isActive)
      },
      fetchedAt: snapshot.fetchedAt,
      source: source(snapshot.source))
  }

  private static func window(_ window: UsageWindow) -> FleetSnapshot.Window {
    FleetSnapshot.Window(
      utilization: window.utilization, resetsAt: window.resetsAt, refusedAt: window.rejectedAt)
  }

  private static func source(_ source: UsageSnapshot.Source) -> String {
    switch source {
    // Grok Build's and Antigravity CLI's figures are asked for directly too, and `live` is the
    // documented value.
    case .live, .grok, .antigravity: "live"
    case .cache: "cache"
    case .sessionLog: "sessionLog"
    }
  }

  private static func quotaHit(_ hit: QuotaHit) -> FleetSnapshot.QuotaHit {
    FleetSnapshot.QuotaHit(
      at: hit.at, resetsAt: hit.resetsAt,
      window: hit.length.map { $0 == .fiveHour ? "fiveHour" : "sevenDay" })
  }

  private static func context(
    _ reading: ContextReading, limit: Int, note: String, compacted: Bool
  ) -> FleetSnapshot.Context {
    FleetSnapshot.Context(
      total: reading.total, limit: limit, limitNote: note, cacheRead: reading.cacheRead,
      cacheCreation: reading.cacheCreation, freshInput: reading.freshInput,
      output: reading.output, at: reading.at, hasCompacted: compacted)
  }
}
