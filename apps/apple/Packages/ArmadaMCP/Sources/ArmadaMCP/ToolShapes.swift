import Foundation
import MCPKit

extension Tools {
  // MARK: - Shapes

  static let notEntitled =
    "Armada has no licence and no trial running, so its watchers are stopped and it holds "
    + "nothing. Empty lists here are not an empty fleet."

  /// Every answer carries when it was taken and whether Armada was watching at all.
  static func envelope(_ payload: JSONValue, snapshot: FleetSnapshot, lede: String) -> ToolResult {
    envelope(payload, takenAt: snapshot.takenAt, isEntitled: snapshot.isEntitled, lede: lede)
  }

  static func envelope(_ payload: JSONValue, takenAt: Date, isEntitled: Bool, lede: String)
    -> ToolResult
  {
    var body = payload.merging([
      "takenAt": isoValue(takenAt),
      "watching": .bool(isEntitled),
    ])
    var text = lede
    if !isEntitled {
      body = body.merging(["notWatching": .string(notEntitled)])
      text = "\(notEntitled)\n\n\(lede)"
    }
    return .answer(text, body)
  }

  static func row(_ session: FleetSnapshot.ClaudeSession, account: FleetSnapshot.ClaudeAccount)
    -> JSONValue
  {
    object([
      "id": .string(session.id), "vendor": "claude", "account": .string(account.name),
      "name": .string(session.name), "project": .string(session.project),
      "state": .string(session.state),
      "stateIsInferred": session.stateIsInferred ? .bool(true) : .none,
      "waitingFor": session.waitingFor.map(JSONValue.string),
      "lastActivity": session.lastActivity.map(isoValue),
      "contextPercent": session.context.map { .int($0.percent) },
      "model": session.model.map(JSONValue.string),
    ])
  }

  static func row(_ session: FleetSnapshot.CodexSession, account: FleetSnapshot.CodexAccount)
    -> JSONValue
  {
    object([
      "id": .string(session.id), "vendor": "codex", "account": .string(account.name),
      "name": .string(session.name), "project": .string(session.project),
      "state": .string(session.state),
      "subagent": session.isSubagent ? .bool(true) : .none,
      "lastActivity": session.lastActivity.map(isoValue),
      "contextPercent": session.context.map { .int($0.percent) },
      "model": session.model.map(JSONValue.string),
    ])
  }

  static func row(_ session: FleetSnapshot.GrokSession, account: FleetSnapshot.GrokAccount)
    -> JSONValue
  {
    object([
      "id": .string(session.id), "vendor": "grok", "account": .string(account.name),
      "name": .string(session.name), "project": .string(session.project),
      "state": .string(session.state),
      "headless": session.isHeadless ? .bool(true) : .none,
      "lastActivity": session.lastActivity.map(isoValue),
      "contextPercent": session.context.map { .int($0.percent) },
      "model": session.model.map(JSONValue.string),
    ])
  }

  static func detail(_ session: FleetSnapshot.GrokSession, account: FleetSnapshot.GrokAccount)
    -> JSONValue
  {
    object([
      "id": .string(session.id), "vendor": "grok", "pid": session.pid.map { .int(Int($0)) },
      "name": .string(session.name), "title": session.title.map(JSONValue.string),
      "project": .string(session.project), "cwd": .string(session.cwd),
      "state": .string(session.state), "stateLabel": .string(session.stateLabel),
      "live": .bool(session.isLive), "headless": .bool(session.isHeadless),
      "startedAt": session.startedAt.map(isoValue),
      "lastActivity": session.lastActivity.map(isoValue),
      "model": session.model.map(JSONValue.string),
      "context": session.context.map(context),
      "totalTokens": session.totalTokens.map { .int($0) },
      "costUSD": session.costUSD.map { .double($0) },
      "updatesPath": .string(session.updatesPath),
      "account": object([
        "id": .string(account.id), "name": .string(account.name),
        "plan": account.plan.map(JSONValue.string),
      ]),
    ])
  }

  static func row(
    _ session: FleetSnapshot.AntigravitySession, account: FleetSnapshot.AntigravityAccount
  ) -> JSONValue {
    object([
      "id": .string(session.id), "vendor": "antigravity", "account": .string(account.name),
      "name": .string(session.name), "project": .string(session.project),
      "state": .string(session.state),
      "lastActivity": session.lastActivity.map(isoValue),
      "model": session.model.map(JSONValue.string),
    ])
  }

  static func detail(
    _ session: FleetSnapshot.AntigravitySession, account: FleetSnapshot.AntigravityAccount
  ) -> JSONValue {
    object([
      "id": .string(session.id), "vendor": "antigravity",
      "pid": session.pid.map { .int(Int($0)) },
      "name": .string(session.name), "title": session.title.map(JSONValue.string),
      "project": .string(session.project), "cwd": .string(session.cwd),
      "state": .string(session.state), "stateLabel": .string(session.stateLabel),
      "live": .bool(session.isLive),
      "startedAt": session.startedAt.map(isoValue),
      "lastActivity": session.lastActivity.map(isoValue),
      "model": session.model.map(JSONValue.string),
      "totalTokens": session.totalTokens.map { .int($0) },
      "transcriptPath": session.transcriptPath.map(JSONValue.string),
      "account": object(["id": .string(account.id), "name": .string(account.name)]),
    ])
  }

  static func detail(
    _ session: FleetSnapshot.ClaudeSession, account: FleetSnapshot.ClaudeAccount,
    host: FleetSnapshot.Host?
  ) -> JSONValue {
    object([
      "id": .string(session.id), "vendor": "claude", "pid": .int(Int(session.pid)),
      "name": .string(session.name), "title": session.title.map(JSONValue.string),
      "project": .string(session.project), "cwd": .string(session.cwd),
      "state": .string(session.state), "stateLabel": .string(session.stateLabel),
      "stateIsInferred": .bool(session.stateIsInferred),
      "wantsAttention": .bool(session.wantsAttention),
      "waitingFor": session.waitingFor.map(JSONValue.string),
      "statusChangedAt": session.statusChangedAt.map(isoValue),
      "startedAt": session.startedAt.map(isoValue),
      "lastActivity": session.lastActivity.map(isoValue),
      "model": session.model.map(JSONValue.string),
      "context": session.context.map(context),
      "quotaHit": session.quotaHit.map { quotaHit($0, now: nil) },
      "transcriptPath": session.transcriptPath.map(JSONValue.string),
      "account": object([
        "id": .string(account.id), "name": .string(account.name),
        "plan": account.plan.map(JSONValue.string),
      ]),
      "host": host.map { host in
        object([
          "name": .string(host.name), "bundleID": host.bundleID.map(JSONValue.string),
          "pid": .int(Int(host.pid)),
        ])
      },
    ])
  }

  static func detail(_ session: FleetSnapshot.CodexSession, account: FleetSnapshot.CodexAccount)
    -> JSONValue
  {
    object([
      "id": .string(session.id), "vendor": "codex",
      "name": .string(session.name), "title": session.title.map(JSONValue.string),
      "project": .string(session.project), "cwd": .string(session.cwd),
      "state": .string(session.state), "stateLabel": .string(session.stateLabel),
      "live": .bool(session.isLive), "subagent": .bool(session.isSubagent),
      "kind": session.kind.map(JSONValue.string),
      "startedAt": session.startedAt.map(isoValue),
      "lastActivity": session.lastActivity.map(isoValue),
      "model": session.model.map(JSONValue.string),
      "context": session.context.map(context),
      "totalTokens": session.totalTokens.map { .int($0) },
      "rolloutPath": .string(session.rolloutPath),
      "account": object([
        "id": .string(account.id), "name": .string(account.name),
        "plan": account.plan.map(JSONValue.string),
      ]),
    ])
  }

  static func context(_ context: FleetSnapshot.Context) -> JSONValue {
    object([
      "total": .int(context.total), "limit": .int(context.limit),
      "percent": .int(context.percent), "limitNote": .string(context.limitNote),
      "cacheRead": .int(context.cacheRead), "cacheCreation": .int(context.cacheCreation),
      "freshInput": .int(context.freshInput), "output": .int(context.output),
      "at": context.at.map(isoValue),
      "compactedRecently": context.hasCompacted ? .bool(true) : .none,
    ])
  }

  // MARK: - Small things

  /// An object with the absent fields left out rather than sent as null. A null in these
  /// answers means something (usage not read yet), so it is reserved for that.
  static func object(_ fields: [String: JSONValue?]) -> JSONValue {
    .object(fields.compactMapValues { $0 })
  }

  static func isoValue(_ date: Date) -> JSONValue {
    .string(date.formatted(.iso8601))
  }

  static func counts(_ states: [String]) -> JSONValue {
    var tally: [String: JSONValue] = [:]
    for state in states { tally[state] = .int((tally[state]?.intValue ?? 0) + 1) }
    return .object(tally)
  }

  static func byUrgency(
    _ leftRank: Int, _ left: FleetSnapshot.ClaudeSession, _ rightRank: Int,
    _ right: FleetSnapshot.ClaudeSession
  ) -> Bool {
    if leftRank != rightRank { return leftRank < rightRank }
    let leftActivity = left.lastActivity ?? .distantPast
    let rightActivity = right.lastActivity ?? .distantPast
    if leftActivity != rightActivity { return leftActivity > rightActivity }
    return left.id > right.id
  }

  /// Whether an argument was given. An explicit `null`, which some clients send for an
  /// optional field they leave unset, is not: MCPKit hands it over as `.null`, which an
  /// `== nil` comparison reads as present.
  static func given(_ value: JSONValue?) -> Bool {
    guard let value else { return false }
    return value != .null
  }

  static func clamp(_ value: Int?, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
    min(max(value ?? fallback, range.lowerBound), range.upperBound)
  }

  static func plural(_ count: Int, _ word: String) -> String {
    "\(count) \(word)\(count == 1 ? "" : "s")"
  }

  /// "45m", "2h 10m", "3d 4h" — the two-unit countdown the app's own meters show.
  static func duration(from now: Date, to then: Date) -> String {
    let seconds = max(0, Int(then.timeIntervalSince(now)))
    let days = seconds / 86_400
    let hours = seconds % 86_400 / 3_600
    let minutes = seconds % 3_600 / 60
    if days > 0 { return "\(days)d \(hours)h" }
    if hours > 0 { return "\(hours)h \(minutes)m" }
    return "\(max(minutes, 1))m"
  }
}
