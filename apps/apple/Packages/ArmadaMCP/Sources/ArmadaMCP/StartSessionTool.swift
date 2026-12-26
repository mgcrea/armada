import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_start_session

  static func add(
    startSession table: inout ToolTable, source: any FleetSource, starter: any SessionStarter,
    rooms: any RoomStore
  ) {
    table.add(
      MCPTool(
        name: "armada_start_session",
        title: "Start a session",
        description:
          "Open a Claude Code, Codex, Grok Build or Antigravity session in a saved project, "
          + "in a terminal. `resume` continues a closed session (not Codex). It asks "
          + "for permissions and shows in armada_get_fleet under `sessionId`. `headless` runs a "
          + "Grok Build turn with no terminal, held to existing allow rules. `room` and `seat` "
          + "start that seat from the room's brief, with no prompt or resume.",
        properties: [
          "project": [
            "type": "string",
            "description": "From armada_get_projects.",
          ],
          "vendor": [
            "type": "string", "enum": .array(vendors.map(JSONValue.string)),
            "description": "Default: the project's agent.",
          ],
          "account": [
            "type": "string",
            "description": "Id or name. Default: the project's.",
          ],
          "prompt": [
            "type": "string", "maxLength": .int(maxPromptCharacters),
            "description": "Cannot start with -, ! or /.",
          ],
          "resume": [
            "type": "string",
            "description": "A closed session's id. Replaces project and account.",
          ],
          "model": [
            "type": "string", "maxLength": 100,
            "description": "opus, gpt-6-astra, grok-4.6.",
          ],
          "headless": [
            "type": "boolean",
            "description": "Grok Build only.",
          ],
          "room": [
            "type": "string",
            "description": "With seat, start that seat.",
          ],
          "seat": [
            "type": "string",
            "description": "The seat from armada_room_open.",
          ],
        ],
        gate: .requiresWrites,
        annotations: .mutating(destructive: false, idempotent: false, openWorld: false))
    ) { arguments in
      let snapshot = await source.projects()
      guard snapshot.isEntitled else { return .failure(notEntitled) }

      var vendor = arguments["vendor"]?.stringValue
      if let vendor, !vendors.contains(vendor) {
        return .failure("`vendor` is claude, codex, grok or antigravity, not \"\(vendor)\".")
      }
      let roomAsked = given(arguments["room"])
      let seatAsked = given(arguments["seat"])
      if roomAsked != seatAsked { return .failure("Pass both room and seat, or neither.") }
      if roomAsked, given(arguments["prompt"]) || given(arguments["resume"]) {
        return .failure(
          "A room seat takes its opening message from the room. Leave prompt and resume out.")
      }
      var prompt = arguments["prompt"]?.stringValue
      if !roomAsked, let prompt, let refusal = promptRefusal(prompt) { return .failure(refusal) }
      let model = arguments["model"]?.stringValue?.trimmingCharacters(in: .whitespaces)
      if let model, let refusal = modelRefusal(model) { return .failure(refusal) }
      let headless = arguments["headless"]?.boolValue ?? false
      var roomName: String?
      var roomSeat: String?
      if roomAsked {
        let name = arguments["room"]?.stringValue ?? ""
        let seatName = arguments["seat"]?.stringValue ?? ""
        switch await rooms.room(name) {
        case .refused(let message):
          return .failure(message)
        case .ok(let value):
          if value.room.closedAt != nil { return .failure("Room \(name) is closed.") }
          guard let seat = value.room.seats.first(where: { $0.seat == seatName }) else {
            return .failure("Seat \(seatName) is not in this room.")
          }
          if seat.projectPath != nil {
            return .failure("Seat \(seatName) has already been started.")
          }
          if value.room.isIndependent, vendor != nil {
            // Any answer that compared the two would tell the caller the seat's vendor.
            return .failure(
              "Seat \(seatName) is in an independent review, which set its vendor when it "
                + "opened. Leave vendor out.")
          }
          if let vendor, vendor != seat.vendor {
            return .failure("Seat \(seatName) is a \(seat.vendor) seat, not \(vendor).")
          }
          let brief = value.room.brief(for: seat)
          if let refusal = promptRefusal(brief) { return .failure(refusal) }
          prompt = brief
          vendor = seat.vendor
          roomName = name
          roomSeat = seatName
        }
      }
      if headless {
        if let vendor, vendor != "grok" {
          return .failure(
            "Only a Grok Build turn runs headless. A Claude Code, Codex or Antigravity session "
              + "opens in a terminal.")
        }
        guard prompt != nil else {
          return .failure("A headless turn needs `prompt`: it has nobody else to take one from.")
        }
      }

      var projectID: String?
      var projectPath: String?
      let resume = arguments["resume"]?.stringValue?.trimmingCharacters(in: .whitespaces)
      if let resume {
        guard !given(arguments["project"]), !given(arguments["account"]) else {
          return .failure(
            "Pass `resume` on its own, without `project` or `account`: a resumed session runs "
              + "where it ran before, on the account that holds its transcript.")
        }
        guard vendor != "codex" else {
          return .failure(
            "Only a Claude Code, Grok Build or Antigravity session can be resumed here.")
        }
        // It reaches a script, quoted, but a session id has exactly one shape.
        guard UUID(uuidString: resume) != nil else {
          return .failure(
            "`resume` takes a full session id, such as the `id` armada_get_fleet or "
              + "armada_close_session returned, not a prefix or a name.")
        }
      } else {
        switch lookupProject(
          arguments["project"], in: snapshot.projects, isEntitled: snapshot.isEntitled)
        {
        case .refused(let refusal): return refusal
        case .found(let found):
          projectID = found.id
          projectPath = found.path
        }
      }

      // Reserve the seat before anything opens, so a second start of it, or a room closed in
      // the meantime, is refused here rather than after a session holding the brief is running.
      if let roomName, let roomSeat {
        let reserved = await rooms.attach(
          RoomAttachment(
            room: roomName, seat: roomSeat, projectPath: projectPath ?? "", sessionID: nil,
            promptAwaitsSend: false, headless: headless))
        if case .refused(let message) = reserved { return .failure(message) }
      }

      let outcome = await starter.startSession(
        StartSessionRequest(
          projectID: projectID, vendor: vendor, account: arguments["account"]?.stringValue,
          prompt: prompt?.trimmingCharacters(in: .whitespacesAndNewlines),
          resume: resume?.lowercased(), model: model, headless: headless))

      switch outcome {
      case .refused(let message):
        if let roomName, let roomSeat { _ = await rooms.release(roomName, seat: roomSeat) }
        return .failure(message)
      case .started(let started):
        let vendorName =
          switch started.vendor {
          case "codex": "Codex"
          case "grok": "Grok Build"
          case "antigravity": "Antigravity"
          default: "Claude Code"
          }
        let message =
          started.promptAwaitsSend
          ? ", with the opening message typed into its input but not sent"
          : started.withPrompt ? ", with the opening message" : ""
        let appears =
          started.promptAwaitsSend
          ? "It appears in armada_get_fleet once the person sends the message."
          : "It appears in armada_get_fleet within a few seconds."
        let action = started.resumed ? "resume a" : "start a"
        let on = started.model.map { " on \($0)" } ?? ""
        var lede =
          started.headless
          ? "Running a headless \(vendorName) turn in \(started.project) on \(started.account)"
            + "\(on). It appears in armada_get_fleet within a few seconds and ends with its turn."
          : "Asked \(started.terminal) to \(action) \(vendorName) session in \(started.project) on "
            + "\(started.account)\(on)\(message). \(appears)"
        var note =
          started.headless
          ? "Armada runs this turn itself, under Grok Build's dontAsk permission mode: it can "
            + "read, search, create empty files and folders, and do what allow rules already "
            + "permit, the person's and any the project's own config carries. Everything else is "
            + "denied. armada_wait with `until: change` returns when it ends; read the answer "
            + "with armada_read_transcript, then follow up with armada_send_message."
          : started.sessionID != nil
            ? "\(started.terminal) was asked to open. Armada does not own the session; it will be "
              + "in armada_get_fleet under `sessionId` once it has started."
            : "\(started.terminal) was asked to open. Armada does not own the session and has no "
              + "id for it; look for a new session in this project in armada_get_fleet."
        if let roomName, let roomSeat {
          let confirmed = await rooms.confirm(
            RoomAttachment(
              room: roomName, seat: roomSeat, projectPath: started.path,
              sessionID: started.sessionID, promptAwaitsSend: started.promptAwaitsSend,
              headless: started.headless))
          if case .refused(let message) = confirmed {
            // The seat is reserved in this project, so it still binds by its marker. Do not
            // start it again: a second session with the same brief makes it ambiguous.
            lede +=
              " The session started, but Armada could not record it on seat \(roomSeat): "
              + "\(message) Do not start the seat again."
          }
          if started.promptAwaitsSend {
            note += " The seat stays unbound until the person sends the opening message."
          }
          if started.vendor == "grok", !started.headless {
            note +=
              " A Grok Build seat is nudged on later rounds only when it was started with "
              + "headless: true."
          }
        }
        return envelope(
          object([
            "started": object([
              "project": .string(started.project), "path": .string(started.path),
              "vendor": .string(started.vendor), "accountId": .string(started.accountID),
              "account": .string(started.account), "terminal": .string(started.terminal),
              "withPrompt": .bool(started.withPrompt),
              "promptAwaitsSend": .bool(started.promptAwaitsSend),
              "sessionId": started.sessionID.map(JSONValue.string),
              "resumed": .bool(started.resumed),
              "model": started.model.map(JSONValue.string),
              "headless": started.headless ? .bool(true) : nil,
            ]),
            "note": .string(note),
          ]), takenAt: snapshot.takenAt, isEntitled: snapshot.isEntitled, lede: lede)
      }
    }
  }
}
