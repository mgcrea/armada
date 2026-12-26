import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_close_session

  /// The Claude Code states a session is busy in: closing one stops a turn mid-edit.
  public static let busyStates: Set<String> = ["working", "runningTool"]

  static func add(
    closeSession table: inout ToolTable, source: any FleetSource, closer: any SessionCloser
  ) {
    table.add(
      MCPTool(
        name: "armada_close_session",
        title: "Close a session",
        description:
          "End a Claude Code session's process, as quitting it would: the transcript stays and "
          + "the session can be resumed later. A session that is working or probably running a "
          + "tool is refused unless `force` is true, because closing it stops that work "
          + "mid-turn. An open Antigravity session is closed the same way, and a working one "
          + "only with `force`. A headless Grok Build turn Armada started is stopped the same "
          + "way, always with `force`. Codex sessions, and Grok Build sessions in a terminal, "
          + "cannot be closed. The session leaves armada_get_fleet within a few seconds.",
        properties: [
          "session": sessionArgument,
          "force": [
            "type": "boolean",
            "description": "Close it even while it is busy. Default false.",
          ],
        ],
        required: ["session"],
        gate: .requiresWrites,
        annotations: .mutating(destructive: true, idempotent: false, openWorld: false))
    ) { arguments in
      let snapshot = await source.snapshot()
      guard snapshot.isEntitled else { return .failure(notEntitled) }
      let force = arguments["force"]?.boolValue ?? false

      let sessionID: String
      let vendor: String
      switch lookup(arguments["session"], in: snapshot) {
      case .refused(let refusal):
        return refusal
      case .codex(let codex, _):
        return .failure(
          "\(codex.name) is a Codex session, and Armada cannot close one: Codex keeps no record "
            + "of which process a session runs in, and one process often holds several.")
      case .grok(let grok, _):
        // A headless turn is a process Armada may own; a TUI session is not.
        guard grok.isHeadless else {
          return .failure(
            "\(grok.name) is a Grok Build session, and Armada does not close one yet: how Grok "
              + "Build answers a signal has not been measured. Ask the person to quit it with "
              + "/exit.")
        }
        guard grok.isLive else {
          return .failure(
            "\(grok.name)'s headless turn has already ended. There is nothing to stop.")
        }
        guard force else {
          return .failure(
            "\(grok.name) is in the middle of a headless turn, so stopping it ends that work "
              + "mid-turn. Ask the person, then pass `force: true` to stop it anyway.")
        }
        (sessionID, vendor) = (grok.id, "grok")
      case .antigravity(let session, _):
        guard session.isLive else {
          return .failure(
            "\(session.name) has already ended: no Antigravity process holds it. There is "
              + "nothing to close.")
        }
        if session.state == "working", !force {
          return .failure(
            "\(session.name) is working, so closing it would stop that work mid-turn. Ask the "
              + "person, then pass `force: true` to close it anyway.")
        }
        (sessionID, vendor) = (session.id, "antigravity")
      case .claude(let session, _):
        if busyStates.contains(session.state), !force {
          let doing = session.stateIsInferred ? "probably running a tool" : "working"
          return .failure(
            "\(session.name) is \(doing), so closing it would stop that work mid-turn. Ask the "
              + "person, then pass `force: true` to close it anyway.")
        }
        (sessionID, vendor) = (session.id, "claude")
      }

      switch await closer.closeSession(
        CloseSessionRequest(sessionID: sessionID, force: force, vendor: vendor))
      {
      case .refused(let message):
        return .failure(message)
      case .closed(let closed):
        let how = closed.killed ? "It ignored the request to quit and was killed" : "It quit"
        let lede =
          closed.exited
          ? "Closed \(closed.name) in \(closed.project). \(how); its transcript is kept."
          : "Asked \(closed.name) in \(closed.project) to quit and then killed it, but its "
            + "process has not exited yet."
        return envelope(
          [
            "closed": [
              "id": .string(sessionID), "name": .string(closed.name),
              "project": .string(closed.project), "state": .string(closed.state),
              "killed": .bool(closed.killed), "exited": .bool(closed.exited),
            ]
          ], snapshot: snapshot, lede: lede)
      }
    }
  }

  // MARK: - armada_send_message

  static func add(
    sendMessage table: inout ToolTable, source: any FleetSource, sender: any MessageSender
  ) {
    table.add(
      MCPTool(
        name: "armada_send_message",
        title: "Message a session",
        description:
          "Put a message in front of a running Claude Code session or open Codex thread. An idle "
          + "one starts a turn on it within seconds; a busy one reads it when its turn ends. The "
          + "session sees it labelled as coming from a supervisor agent through Armada, not from "
          + "the person. Needs Settings ▸ MCP Server to deliver messages. A headless Grok Build "
          + "session whose turn has ended gets the message as its next headless turn. Grok Build "
          + "sessions in a terminal, Antigravity sessions, closed Codex threads and Codex "
          + "subagents cannot be reached.",
        properties: [
          "session": sessionArgument,
          "text": [
            "type": "string", "maxLength": .int(maxMessageCharacters),
            "description": "The message, as plain text.",
          ],
        ],
        required: ["session", "text"],
        gate: .requiresWrites,
        annotations: .mutating(destructive: false, idempotent: false, openWorld: false))
    ) { arguments in
      let snapshot = await source.snapshot()
      guard snapshot.isEntitled else { return .failure(notEntitled) }

      guard let text = arguments["text"]?.stringValue else {
        return .failure("Pass `text`: the message to send.")
      }
      if let refusal = messageRefusal(text) { return .failure(refusal) }

      let sessionID: String
      let vendor: SendMessageRequest.Vendor
      switch lookup(arguments["session"], in: snapshot) {
      case .refused(let refusal):
        return refusal
      case .codex(let codex, _):
        // `codex queue` holds a message until a client has the thread open, and a client that
        // opens it runs the message straight away (measured, docs/codex-sessions.md). So one
        // sent to a closed thread would fire whenever someone next resumed it, days later.
        guard codex.isLive else {
          return .failure(
            "\(codex.name) has ended. Armada messages only an open Codex thread: a message to a "
              + "closed one would run whenever the thread is next opened.")
        }
        guard !codex.isSubagent else {
          return .failure(
            "\(codex.name) is a Codex subagent, which its parent thread drives. Message the "
              + "parent instead.")
        }
        (sessionID, vendor) = (codex.id, .codex)
      case .grok(let grok, _):
        // A headless session has no process between turns, so its next message is its next
        // turn, which the app runs. A TUI session has no way in from outside.
        guard grok.isHeadless else {
          return .failure(
            "\(grok.name) is a Grok Build session open in a terminal, and Armada cannot message "
              + "one: Grok Build's hooks run in step with a turn and cannot wake an idle "
              + "session. Only a headless one is reached, by running its next turn.")
        }
        guard !grok.isLive else {
          return .failure(
            "\(grok.name) is in the middle of a headless turn. Wait for it to end, with "
              + "armada_wait and `until: change`, then send.")
        }
        (sessionID, vendor) = (grok.id, .grok)
      case .antigravity:
        return .failure("Armada cannot send messages to Antigravity CLI sessions yet.")
      case .claude(let found, _):
        (sessionID, vendor) = (found.id, .claude)
      }

      let outcome = await sender.sendMessage(
        SendMessageRequest(
          sessionID: sessionID, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
          vendor: vendor))
      switch outcome {
      case .refused(let message):
        return .failure(message)
      case .delivered(let name, let project):
        return envelope(
          ["sent": ["id": .string(sessionID), "status": "delivered"]], snapshot: snapshot,
          lede: "Delivered to \(name) in \(project). It is starting a turn on the message.")
      case .queued(let name, let project, let reason):
        return envelope(
          [
            "sent": [
              "id": .string(sessionID), "status": "queued", "reason": .string(reason),
            ]
          ], snapshot: snapshot, lede: "Queued for \(name) in \(project). \(reason)")
      }
    }
  }

  // MARK: - armada_focus_session

  static func add(
    focusSession table: inout ToolTable, source: any FleetSource, focuser: any SessionFocuser
  ) {
    table.add(
      MCPTool(
        name: "armada_focus_session",
        title: "Bring a session forward",
        description:
          "Bring the window a Claude Code or open Antigravity session runs in to the front, on a "
          + "Claude Code session's own tab in VS Code when Armada can find it. Nothing in the session changes. Use it when the "
          + "person asks to see a session. Codex sessions, and sessions with no app window "
          + "(tmux, ssh, headless), cannot be brought forward.",
        properties: ["session": sessionArgument],
        required: ["session"],
        gate: .requiresWrites,
        annotations: .mutating(destructive: false, idempotent: true, openWorld: false))
    ) { arguments in
      let snapshot = await source.snapshot()
      guard snapshot.isEntitled else { return .failure(notEntitled) }

      let sessionID: String
      let vendor: String
      switch lookup(arguments["session"], in: snapshot) {
      case .refused(let refusal):
        return refusal
      case .codex(let codex, _):
        return .failure(
          "\(codex.name) is a Codex session, and Armada cannot bring one forward: Codex keeps no "
            + "record of which process a session runs in.")
      case .grok(let grok, _):
        return .failure(
          "\(grok.name) is a Grok Build session, and Armada does not bring one forward yet.")
      case .antigravity(let session, _):
        guard session.isLive else {
          return .failure(
            "\(session.name) has ended: no Antigravity process holds it, so it has no window.")
        }
        (sessionID, vendor) = (session.id, "antigravity")
      case .claude(let found, _):
        (sessionID, vendor) = (found.id, "claude")
      }

      switch await focuser.focusSession(FocusSessionRequest(sessionID: sessionID, vendor: vendor)) {
      case .refused(let message):
        return .failure(message)
      case .focused(let focused):
        return envelope(
          [
            "focused": object([
              "id": .string(sessionID), "name": .string(focused.name),
              "project": .string(focused.project), "app": .string(focused.app),
              "reach": .string(focused.reach.rawValue),
              "accessibilityGranted": focused.accessibilityGranted ? .none : .bool(false),
            ])
          ], snapshot: snapshot, lede: focusLede(focused))
      }
    }
  }

  static func focusLede(_ focused: FocusedSession) -> String {
    let what = "\(focused.name) in \(focused.project)"
    switch focused.reach {
    case .tab:
      return "Brought \(what) forward on its tab in \(focused.app)."
    case .window:
      return "Brought \(what) forward in \(focused.app)."
    case .application:
      let why =
        focused.accessibilityGranted
        ? "no window of it is titled with the session's folder"
        : "Armada has no Accessibility access (Device Control and Data Access on macOS 27) to pick the window"
      return "Brought \(focused.app) forward for \(what), but not a particular window: \(why)."
    }
  }
}
