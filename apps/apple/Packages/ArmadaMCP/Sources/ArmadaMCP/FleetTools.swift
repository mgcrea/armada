import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_needs_attention

  static func add(needsAttention table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_needs_attention",
        title: "What needs me",
        description:
          "The Claude Code sessions that want the person right now, most urgent first: those "
          + "stopped and waiting (with what they are waiting for), then those probably blocked "
          + "on a tool. The same rule that rings Armada's menu bar icon. An empty list means "
          + "nothing is waiting.",
        annotations: .readOnly)
    ) { _ in
      let snapshot = await source.snapshot()
      var found: [(session: FleetSnapshot.ClaudeSession, account: FleetSnapshot.ClaudeAccount)] =
        []
      for account in snapshot.claude {
        for session in account.sessions where session.wantsAttention {
          found.append((session, account))
        }
      }
      found.sort { byUrgency($0.session.rank, $0.session, $1.session.rank, $1.session) }

      let rows: [JSONValue] = found.map { session, account in
        object([
          "id": .string(session.id),
          "account": .string(account.name),
          "name": .string(session.name),
          "project": .string(session.project),
          "cwd": .string(session.cwd),
          "state": .string(session.state),
          "stateLabel": .string(session.stateLabel),
          "stateIsInferred": .bool(session.stateIsInferred),
          "waitingFor": session.waitingFor.map(JSONValue.string),
          "waitingSince": session.state == "waiting"
            ? session.statusChangedAt.map(isoValue) : .none,
          "lastActivity": session.lastActivity.map(isoValue),
        ])
      }
      let openCodex = snapshot.codex.reduce(0) { $0 + $1.sessions.count { $0.isLive } }
      let openGrok = snapshot.grok.reduce(0) { $0 + $1.sessions.count { $0.isLive } }
      let openAntigravity = snapshot.antigravity.reduce(0) {
        $0 + $1.sessions.count { $0.isLive }
      }

      let lede: String
      if found.isEmpty {
        lede = "Nothing is waiting on you."
      } else {
        let named = found.prefix(5).map { session, _ in
          let reason =
            session.waitingFor
            ?? (session.stateIsInferred ? "probably running a tool" : session.stateLabel)
          return "\(session.name) (\(reason))"
        }
        let more = found.count > 5 ? ", and \(found.count - 5) more" : ""
        lede =
          "\(plural(found.count, "session")) \(found.count == 1 ? "wants" : "want") you: "
          + named.joined(separator: ", ") + more + "."
      }
      return envelope(
        [
          "sessions": .array(rows),
          "rule": .string(
            "Claude Code sessions reporting waiting, then sessions inferred to be running a "
              + "tool. Most recent first within each."),
          "codex": [
            "excluded": true,
            "openSessions": .int(openCodex),
            "reason": .string(
              "Codex does not report a session waiting on the person. Its awaitingInput means "
                + "open and not busy, so every open Codex thread would qualify."),
          ],
          "grok": [
            "excluded": true,
            "openSessions": .int(openGrok),
            "reason": .string(
              "Armada does not read a Grok Build session waiting on a permission yet. Its "
                + "awaitingInput means open and not busy, as Codex's does."),
          ],
          "antigravity": [
            "excluded": true,
            "openSessions": .int(openAntigravity),
            "reason": .string(
              "Armada does not read an Antigravity session waiting on a permission yet. Its "
                + "awaitingInput means open and not busy, as Codex's does."),
          ],
        ], snapshot: snapshot, lede: lede)
    }
  }

  // MARK: - armada_get_fleet

  static func add(fleet table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_get_fleet",
        title: "Fleet overview",
        description:
          "Every account and session Armada is watching, across Claude Code, Codex, Grok Build "
          + "and Antigravity: each "
          + "session's state, how full its context is and when it last moved, ordered by what "
          + "wants the person first, then by recency. Use the ids with the other tools.",
        properties: [
          "vendor": [
            "type": "string", "enum": .array(vendors.map(JSONValue.string)),
            "description": "Only this vendor. Default all.",
          ],
          "include_idle": [
            "type": "boolean", "description": "Include idle Claude Code sessions. Default true.",
          ],
          "include_ended": [
            "type": "boolean",
            "description":
              "Include Codex, Grok Build and Antigravity sessions that ended. Default false.",
          ],
          "include_subagents": [
            "type": "boolean", "description": "Include Codex subagents. Default false.",
          ],
        ],
        annotations: .readOnly)
    ) { arguments in
      let vendor = arguments["vendor"]?.stringValue
      if let vendor, !vendors.contains(vendor) {
        return .failure("`vendor` is claude, codex, grok or antigravity, not \"\(vendor)\".")
      }
      let snapshot = await source.snapshot()
      let slots = buildSlotFields(await source.buildSlots())
      let includeIdle = arguments["include_idle"]?.boolValue ?? true
      let includeEnded = arguments["include_ended"]?.boolValue ?? false
      let includeSubagents = arguments["include_subagents"]?.boolValue ?? false

      var accounts: [JSONValue] = []
      var rows: [(rank: Int, activity: Date, id: String, json: JSONValue)] = []
      var waiting = 0
      var runningTool = 0
      var working = 0

      if vendor == nil || vendor == "claude" {
        for account in snapshot.claude {
          accounts.append(
            object([
              "id": .string(account.id), "vendor": "claude", "name": .string(account.name),
              "plan": account.plan.map(JSONValue.string),
              "model": account.modelID.map(JSONValue.string),
              "sessionCounts": counts(account.sessions.map(\.state)),
            ]))
          for session in account.sessions where includeIdle || session.state != "idle" {
            rows.append(
              (
                session.rank, session.lastActivity ?? .distantPast, session.id,
                row(session, account: account)
              ))
            switch session.state {
            case "waiting": waiting += 1
            case "runningTool": runningTool += 1
            case "working": working += 1
            default: break
            }
          }
        }
      }
      if vendor == nil || vendor == "codex" {
        for account in snapshot.codex {
          let visible = account.sessions.filter {
            (includeEnded || $0.isLive) && (includeSubagents || !$0.isSubagent)
          }
          accounts.append(
            object([
              "id": .string(account.id), "vendor": "codex", "name": .string(account.name),
              "plan": account.plan.map(JSONValue.string),
              "sessionCounts": counts(visible.map(\.state)),
            ]))
          for session in visible {
            rows.append(
              (
                session.rank, session.lastActivity ?? .distantPast, session.id,
                row(session, account: account)
              ))
            if session.state == "working" { working += 1 }
          }
        }
      }
      if vendor == nil || vendor == "grok" {
        for account in snapshot.grok {
          let visible = account.sessions.filter { includeEnded || $0.isLive }
          accounts.append(
            object([
              "id": .string(account.id), "vendor": "grok", "name": .string(account.name),
              "plan": account.plan.map(JSONValue.string),
              "sessionCounts": counts(visible.map(\.state)),
            ]))
          for session in visible {
            rows.append(
              (
                session.rank, session.lastActivity ?? .distantPast, session.id,
                row(session, account: account)
              ))
            if session.state == "working" { working += 1 }
          }
        }
      }
      if vendor == nil || vendor == "antigravity" {
        for account in snapshot.antigravity {
          let visible = account.sessions.filter { includeEnded || $0.isLive }
          accounts.append(
            object([
              "id": .string(account.id), "vendor": "antigravity", "name": .string(account.name),
              "plan": account.plan.map(JSONValue.string),
              "sessionCounts": counts(visible.map(\.state)),
            ]))
          for session in visible {
            rows.append(
              (
                session.rank, session.lastActivity ?? .distantPast, session.id,
                row(session, account: account)
              ))
            if session.state == "working" { working += 1 }
          }
        }
      }
      rows.sort { ($0.rank, $1.activity, $1.id) < ($1.rank, $0.activity, $0.id) }

      var parts: [String] = []
      if waiting > 0 { parts.append("\(waiting) waiting for you") }
      if runningTool > 0 { parts.append("\(runningTool) probably running a tool") }
      if working > 0 { parts.append("\(working) working") }
      let lede =
        "\(plural(accounts.count, "account")), \(plural(rows.count, "session"))"
        + (parts.isEmpty ? "." : ": " + parts.joined(separator: ", ") + ".")

      let sessions = rows.map { row in
        slots[row.id].map { row.json.merging(["buildSlot": $0]) } ?? row.json
      }
      return envelope(
        ["accounts": .array(accounts), "sessions": .array(sessions)],
        snapshot: snapshot, lede: lede)
    }
  }

  // MARK: - armada_get_session

  static func add(session table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_get_session",
        title: "One session",
        description:
          "Everything Armada knows about one session: state and what it is waiting for, "
          + "project and folder, model, context occupancy with its cache split, a rate-limit "
          + "refusal if it hit one, the application hosting it, and its transcript path.",
        properties: ["session": sessionArgument],
        required: ["session"],
        annotations: .readOnly)
    ) { arguments in
      let snapshot = await source.snapshot()
      let slots = buildSlotFields(await source.buildSlots())
      func answer(_ id: String, _ detail: JSONValue, lede: String) -> ToolResult {
        let session = slots[id].map { detail.merging(["buildSlot": $0]) } ?? detail
        return envelope(["session": session], snapshot: snapshot, lede: lede)
      }
      switch lookup(arguments["session"], in: snapshot) {
      case .refused(let refusal):
        return refusal
      case .claude(let session, let account):
        let host = await source.host(forClaudeSession: session.id)
        var lede = "\(session.name), in \(session.project): \(session.stateLabel)"
        if let waitingFor = session.waitingFor { lede += " (\(waitingFor))" }
        if session.stateIsInferred { lede += ", inferred" }
        return answer(
          session.id, detail(session, account: account, host: host), lede: lede + ".")
      case .codex(let session, let account):
        return answer(
          session.id, detail(session, account: account),
          lede: "\(session.name), in \(session.project): \(session.stateLabel).")
      case .grok(let session, let account):
        return answer(
          session.id, detail(session, account: account),
          lede: "\(session.name), in \(session.project): \(session.stateLabel).")
      case .antigravity(let session, let account):
        return answer(
          session.id, detail(session, account: account),
          lede: "\(session.name), in \(session.project): \(session.stateLabel).")
      }
    }
  }

  // MARK: - armada_get_build_slots

  static func add(buildSlots table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_get_build_slots",
        title: "Build slots",
        description:
          "The machine-wide build queue: how many builds and test runs may run at once, the "
          + "memory rule, the Mac's memory pressure now, and who holds each slot and who waits, "
          + "with the session behind each when Armada can tell. `swift build`, `swift test` and "
          + "`xcodebuild` builds and tests wait for a slot when the person turned Build Slots "
          + "on. Check this before starting a long build or test suite; when every slot is "
          + "busy, do other work first.",
        properties: [:],
        annotations: .readOnly)
    ) { _ in
      let snapshot = await source.buildSlots()
      let lede =
        snapshot.enabled
        ? "\(snapshot.holders.count) of \(snapshot.slots) slots busy, "
          + "\(snapshot.waiters.count) waiting; memory pressure \(snapshot.memoryPressure)."
        : "Build slots off."
      // Not `envelope`: the queue is not behind the licence, so "not watching" would be untrue,
      // and the monitor's last read has no single instant to stamp.
      return .answer(
        lede,
        [
          "enabled": .bool(snapshot.enabled), "slots": .int(snapshot.slots),
          "memoryRule": .string(snapshot.memoryRule),
          "memoryPressure": .string(snapshot.memoryPressure),
          "holders": .array(snapshot.holders.map(buildSlotEntry)),
          "waiters": .array(snapshot.waiters.map(buildSlotEntry)),
        ])
    }
  }

  static func buildSlotEntry(_ entry: BuildSlotsSnapshot.Entry) -> JSONValue {
    object([
      "slot": entry.slot.map { .int($0) }, "pid": .int(Int(entry.pid)),
      "label": .string(entry.label), "cwd": .string(entry.cwd), "tool": .string(entry.tool),
      "argv": .array(entry.argv.map(JSONValue.string)), "since": isoValue(entry.since),
      "waitsOnMemory": .bool(entry.waitsOnMemory),
      "session": entry.session.map { session in
        object([
          "id": .string(session.id), "vendor": .string(session.vendor),
          "title": .string(session.title),
        ])
      },
    ])
  }

  /// Session id → the `buildSlot` field its row carries. A session both holding and waiting
  /// (a second build started beside the first) shows the slot it holds.
  static func buildSlotFields(_ snapshot: BuildSlotsSnapshot) -> [String: JSONValue] {
    var fields: [String: JSONValue] = [:]
    for (state, entries) in [("holding", snapshot.holders), ("waiting", snapshot.waiters)] {
      for entry in entries {
        guard let id = entry.session?.id, fields[id] == nil else { continue }
        fields[id] = [
          "state": .string(state), "since": isoValue(entry.since), "tool": .string(entry.tool),
        ]
      }
    }
    return fields
  }
}
