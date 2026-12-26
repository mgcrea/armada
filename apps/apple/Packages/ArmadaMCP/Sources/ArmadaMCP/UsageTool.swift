import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_get_usage

  static func add(usage table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_get_usage",
        title: "Plan limits",
        description:
          "Each account's 5-hour and 7-day windows: how much is used, when each resets, how "
          + "old the figure is and where it came from, plus Claude Code's per-model windows and "
          + "Antigravity's partner models. "
          + "Accounts share nothing, so never add two together.",
        properties: [
          "account": [
            "type": "string",
            "description": "An account id or name from armada_get_fleet. Default every account.",
          ]
        ],
        annotations: .readOnly)
    ) { arguments in
      let snapshot = await source.snapshot()
      let now = snapshot.takenAt
      let query = arguments["account"]?.stringValue?.lowercased()
      func matches(_ id: String, _ name: String) -> Bool {
        query == nil || id.lowercased() == query || name.lowercased() == query
      }

      var entries: [JSONValue] = []
      var lines: [String] = []
      for account in snapshot.claude where matches(account.id, account.name) {
        entries.append(
          object([
            "id": .string(account.id), "vendor": "claude", "name": .string(account.name),
            "plan": account.plan.map(JSONValue.string),
            "usage": usage(account.usage, now: now),
            "usageUnavailable": account.usageUnavailable.map(JSONValue.string),
            "quotaHit": account.quotaHit.map { quotaHit($0, now: now) },
          ]))
        let line =
          account.usageUnavailable.map(unavailableLine) ?? usageLine(account.usage, now: now)
        lines.append("\(account.name): \(line)")
      }
      for account in snapshot.codex where matches(account.id, account.name) {
        entries.append(
          object([
            "id": .string(account.id), "vendor": "codex", "name": .string(account.name),
            "plan": account.plan.map(JSONValue.string),
            "usage": usage(account.usage, now: now),
          ]))
        lines.append("\(account.name) (Codex): \(usageLine(account.usage, now: now))")
      }
      for account in snapshot.grok where matches(account.id, account.name) {
        entries.append(
          object([
            "id": .string(account.id), "vendor": "grok", "name": .string(account.name),
            "plan": account.plan.map(JSONValue.string),
            "usage": usage(account.usage, now: now),
          ]))
        lines.append("\(account.name) (Grok Build): \(usageLine(account.usage, now: now))")
      }
      for account in snapshot.antigravity where matches(account.id, account.name) {
        entries.append(
          object([
            "id": .string(account.id), "vendor": "antigravity", "name": .string(account.name),
            "plan": account.plan.map(JSONValue.string),
            "usage": usage(account.usage, now: now),
          ]))
        lines.append("\(account.name) (Gemini models): \(usageLine(account.usage, now: now))")
      }

      if let query, entries.isEmpty {
        let known =
          (snapshot.claude.map(\.name) + snapshot.codex.map(\.name)
          + snapshot.grok.map(\.name) + snapshot.antigravity.map(\.name))
          .joined(separator: ", ")
        return .failure(
          "No account matches \"\(query)\". "
            + (known.isEmpty ? "Armada is watching no accounts." : "Accounts: \(known)."))
      }
      return envelope(
        [
          "accounts": .array(entries),
          "sources": [
            "live": .string(
              "Asked of the account a moment ago: by Claude Code, by Grok Build for its weekly "
                + "allowance, or by Antigravity CLI."),
            "cache": .string(
              "Copied down by Claude Code whenever it last refreshed. Mind the age."),
            "sessionLog": .string(
              "From Codex's newest session log: correct when written, until the window resets."),
          ],
        ], snapshot: snapshot,
        lede: lines.isEmpty ? "No accounts." : lines.joined(separator: "\n"))
    }
  }

  static func usage(_ usage: FleetSnapshot.Usage?, now: Date) -> JSONValue {
    guard let usage else { return .null }
    return object([
      "source": .string(usage.source),
      "fetchedAt": usage.fetchedAt.map(isoValue),
      "ageSeconds": usage.fetchedAt.map { .int(max(0, Int(now.timeIntervalSince($0)))) },
      "fiveHour": usage.fiveHour.map { window($0, now: now) },
      "sevenDay": usage.sevenDay.map { window($0, now: now) },
      "limits": usage.limits.isEmpty
        ? .none
        : .array(
          usage.limits.map { limit in
            object([
              "title": .string(limit.title), "window": .string(limit.subtitle),
              "percent": .int(limit.percent), "resetsAt": limit.resetsAt.map(isoValue),
              "active": limit.isActive ? .bool(true) : .none,
            ])
          }),
    ])
  }

  static func window(_ window: FleetSnapshot.Window, now: Date) -> JSONValue {
    let rolled = window.resetsAt.map { $0 < now } ?? false
    return object([
      "utilization": .int(window.utilization),
      "resetsAt": window.resetsAt.map(isoValue),
      "resetsIn": rolled ? .none : window.resetsAt.map { .string(duration(from: now, to: $0)) },
      "refusedAt": window.refusedAt.map(isoValue),
      "rolledOver": rolled
        ? .string("This window has reset since the figure was taken; it no longer applies.")
        : .none,
    ])
  }

  static func quotaHit(_ hit: FleetSnapshot.QuotaHit, now: Date?) -> JSONValue {
    object([
      "at": isoValue(hit.at), "resetsAt": isoValue(hit.resetsAt),
      "window": hit.window.map(JSONValue.string),
      "live": now.map { .bool(hit.resetsAt > $0) },
    ])
  }

  /// The lede's words for an account that reports no limits, by `usageUnavailable`.
  static func unavailableLine(_ reason: String) -> String {
    switch reason {
    case "token": "no limits: signed in with a token, which cannot report them"
    case "apiKey": "no limits: billed by API usage"
    case "signedOut": "not signed in"
    default: "no limits reported"
    }
  }

  static func usageLine(_ usage: FleetSnapshot.Usage?, now: Date) -> String {
    guard let usage else { return "not read yet" }
    func part(_ label: String, _ window: FleetSnapshot.Window?) -> String? {
      guard let window else { return nil }
      if let resetsAt = window.resetsAt, resetsAt < now { return "\(label) reset since" }
      let reset = window.resetsAt.map { ", resets in \(duration(from: now, to: $0))" } ?? ""
      return "\(label) \(window.utilization)%\(reset)"
    }
    let parts = [part("5h", usage.fiveHour), part("7d", usage.sevenDay)].compactMap { $0 }
    return parts.isEmpty ? "no windows reported" : parts.joined(separator: "; ")
  }
}
