import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_wait

  /// One session's state as `armada_wait` compares it between snapshots.
  struct Watched: Equatable {
    let id: String
    let vendor: String
    let name: String
    let project: String
    let state: String
    let wantsAttention: Bool
    let waitingFor: String?
    /// When Claude Code last reported a status change. A session that asked for the person, was
    /// answered, and asked again between two snapshots keeps its state and moves this.
    let statusChangedAt: Date?
  }

  static func watched(_ snapshot: FleetSnapshot) -> [String: Watched] {
    var all: [String: Watched] = [:]
    for account in snapshot.claude {
      for session in account.sessions {
        all[session.id] = Watched(
          id: session.id, vendor: "claude", name: session.name, project: session.project,
          state: session.state, wantsAttention: session.wantsAttention,
          waitingFor: session.waitingFor, statusChangedAt: session.statusChangedAt)
      }
    }
    for account in snapshot.codex {
      for session in account.sessions where session.isLive && !session.isSubagent {
        all[session.id] = Watched(
          id: session.id, vendor: "codex", name: session.name, project: session.project,
          state: session.state, wantsAttention: false, waitingFor: nil, statusChangedAt: nil)
      }
    }
    for account in snapshot.grok {
      for session in account.sessions where session.isLive {
        all[session.id] = Watched(
          id: session.id, vendor: "grok", name: session.name, project: session.project,
          state: session.state, wantsAttention: false, waitingFor: nil, statusChangedAt: nil)
      }
    }
    for account in snapshot.antigravity {
      for session in account.sessions where session.isLive {
        all[session.id] = Watched(
          id: session.id, vendor: "antigravity", name: session.name, project: session.project,
          state: session.state, wantsAttention: false, waitingFor: nil, statusChangedAt: nil)
      }
    }
    return all
  }

  /// What moved between two snapshots, restricted to `ids` when there are some.
  ///
  /// **Attention means newly wanting the person**, not wanting them still. A supervisor calls
  /// this in a loop, and one that returned at once for a session already waiting would spin on
  /// it until the person answered.
  static func changes(
    from before: [String: Watched], to after: [String: Watched], ids: Set<String>?,
    attentionOnly: Bool
  ) -> [JSONValue] {
    var rows: [JSONValue] = []
    let keys = Set(before.keys).union(after.keys).filter { ids?.contains($0) ?? true }
    for id in keys.sorted() {
      let old = before[id]
      let new = after[id]
      if attentionOnly {
        guard let new, new.wantsAttention else { continue }
        if let old, old.wantsAttention, old.statusChangedAt == new.statusChangedAt { continue }
      } else {
        guard old?.state != new?.state || old?.statusChangedAt != new?.statusChangedAt else {
          continue
        }
      }
      guard let shown = new ?? old else { continue }
      rows.append(
        object([
          "id": .string(id), "vendor": .string(shown.vendor), "name": .string(shown.name),
          "project": .string(shown.project), "from": old.map { .string($0.state) } ?? .null,
          "to": new.map { .string($0.state) } ?? .string("gone"),
          "wantsAttention": .bool(new?.wantsAttention ?? false),
          "waitingFor": new?.waitingFor.map(JSONValue.string),
        ]))
    }
    return rows
  }

  static func add(wait table: inout ToolTable, source: any FleetSource, poll: Duration) {
    table.add(
      MCPTool(
        name: "armada_wait",
        title: "Wait for a change",
        description:
          "Block until a session newly wants the person (`until: attention`, the default) or "
          + "any session changes state, appears or ends (`until: change`), then return what "
          + "moved. Watches the sessions named, or every session. Returns `timedOut: true` "
          + "after `timeout_seconds` with nothing to report; call it again to keep watching.",
        properties: [
          "sessions": [
            "type": "array", "items": sessionArgument,
            "description": "Sessions to watch, as armada_get_fleet names them. Default: all.",
          ],
          "until": [
            "type": "string", "enum": ["attention", "change"],
            "description": "Default: attention.",
          ],
          "timeout_seconds": [
            "type": "integer", "minimum": 1, "maximum": .int(maxWaitSeconds),
            "description": .string("Default: \(defaultWaitSeconds)."),
          ],
        ],
        annotations: .readOnly)
    ) { arguments in
      let first = await source.snapshot()
      guard first.isEntitled else { return .failure(notEntitled) }

      let until = arguments["until"]?.stringValue ?? "attention"
      guard until == "attention" || until == "change" else {
        return .failure("`until` is attention or change, not \"\(until)\".")
      }
      let seconds = clamp(
        arguments["timeout_seconds"]?.intValue, defaultWaitSeconds, 1...maxWaitSeconds)

      // Anything but an array, read as "no names", would watch every session and could
      // answer with another session's change.
      if given(arguments["sessions"]), arguments["sessions"]?.arrayValue == nil {
        return .failure("`sessions` is an array of session ids, even for one session.")
      }
      var ids: Set<String>?
      if let named = arguments["sessions"]?.arrayValue, !named.isEmpty {
        var found: Set<String> = []
        for query in named {
          switch lookup(query, in: first) {
          case .refused(let refusal): return refusal
          case .claude(let session, _): found.insert(session.id)
          case .codex(let session, _): found.insert(session.id)
          case .grok(let session, _): found.insert(session.id)
          case .antigravity(let session, _): found.insert(session.id)
          }
        }
        ids = found
      }

      let baseline = watched(first)
      let clock = ContinuousClock()
      let deadline = clock.now + .seconds(seconds)
      var latest = first
      while clock.now < deadline {
        try? await Task.sleep(for: min(poll, deadline - clock.now))
        if Task.isCancelled { break }
        latest = await source.snapshot()
        let moved = changes(
          from: baseline, to: watched(latest), ids: ids, attentionOnly: until == "attention")
        if !moved.isEmpty {
          let verb =
            until == "attention" ? (moved.count == 1 ? "now wants" : "now want") : "changed"
          let lede =
            "\(plural(moved.count, "session")) \(verb)\(until == "attention" ? " the person" : "")."
          return envelope(
            ["changes": .array(moved), "timedOut": false], snapshot: latest, lede: lede)
        }
      }
      return envelope(
        ["changes": [], "timedOut": true], snapshot: latest,
        lede: "Nothing \(until == "attention" ? "newly wants the person" : "changed") in "
          + "\(seconds) seconds.")
    }
  }
}
