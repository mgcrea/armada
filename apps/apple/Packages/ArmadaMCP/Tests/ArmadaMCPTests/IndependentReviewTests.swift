import Foundation
import MCPKit
import Testing

@testable import ArmadaMCP

@Suite("Independent review")
struct IndependentReviewTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func root() -> URL {
    FileManager.default.temporaryDirectory.appending(
      path: "armada-review-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  private func review(_ vendors: [String] = ["claude", "codex", "grok"]) throws -> Room {
    let asked = vendors.map { RoomNamedSeat(seat: "", vendor: $0) }
    guard
      case .success(let room) = Room.opened(
        name: "review", question: "Is this safe?", seats: asked, mode: .independent, now: now)
    else {
      Issue.record("review should open")
      throw CancellationError()
    }
    return room
  }

  private func call(
    _ name: String, _ arguments: JSONValue, store: any RoomStore,
    source: FakeFleetSource = FakeFleetSource(), sender: FakeMessageSender = FakeMessageSender()
  ) async -> ToolResult {
    await Tools.table(
      source: source, starter: FakeSessionStarter(), closer: FakeSessionCloser(), sender: sender,
      focuser: FakeSessionFocuser(), schedules: FakeScheduleStore(), rooms: store,
      roomPoll: .milliseconds(1)
    ).call(name: name, arguments: arguments, allowWrites: true)
  }

  private func vendors(_ list: [String]) -> JSONValue {
    .array(list.map { .object(["vendor": .string($0)]) })
  }

  // MARK: - The room

  @Test("Armada names the seats, keeps every vendor, and writes version 2")
  func opens() throws {
    let room = try review()
    #expect(room.mode == .independent)
    #expect(room.version == 2)
    #expect(room.seats.map(\.seat) == ["reviewer-a", "reviewer-b", "reviewer-c"])
    #expect(room.seats.map(\.vendor).sorted() == ["claude", "codex", "grok"])
    let brief = room.brief(for: room.seats[0])
    #expect(brief.hasPrefix("You are reviewer-a in Armada room \"review\", an independent review."))
    #expect(brief.contains("Marker: \(room.seats[0].marker)"))
    #expect(Tools.promptRefusal(brief) == nil)
    #expect(RoomRules.reviewerLabels.count == RoomRules.maxSeats)
    #expect(RoomRules.reviewerLabels.last == "reviewer-h")
  }

  @Test("An open room is still written as version 1")
  func openRoomVersion() throws {
    guard
      case .success(let room) = Room.opened(
        name: "login", question: "Why?", seats: [RoomNamedSeat(seat: "claude", vendor: "claude")],
        now: now)
    else { throw CancellationError() }
    #expect(room.version == 1)
    #expect(room.mode == .open)
  }

  @Test("A seat name, or a single seat, is refused")
  func openRefusals() {
    let named = Room.opened(
      name: "review", question: "Q",
      seats: [
        RoomNamedSeat(seat: "claude", vendor: "claude"), RoomNamedSeat(seat: "", vendor: "codex"),
      ], mode: .independent, now: now)
    #expect(
      named
        == .failure(
          RoomRefusal(
            "An independent review names its own seats. Give each seat a vendor and no seat.")))
    let single = Room.opened(
      name: "review", question: "Q", seats: [RoomNamedSeat(seat: "", vendor: "codex")],
      mode: .independent, now: now)
    #expect(single == .failure(RoomRefusal("An independent review needs at least two seats.")))
  }

  @Test("A review is held out of the log until the last one, then all show, sorted and numbered")
  func holdsThenReveals() throws {
    var room = try review()
    #expect(
      room.append(seat: "reviewer-c", text: "C says", kind: nil, replyTo: nil, at: now) == nil)
    #expect(
      room.append(seat: "reviewer-a", text: "A says", kind: nil, replyTo: nil, at: now) == nil)
    #expect(room.posts.isEmpty)
    #expect(room.page(after: nil)?.posts.isEmpty == true)
    #expect(room.held.count == 2)
    #expect(room.submittedCount == 2)
    #expect(room.holdsReviews)

    #expect(
      room.append(seat: "reviewer-b", text: "B says", kind: nil, replyTo: nil, at: now) == nil)
    #expect(room.revealed)
    #expect(room.held.isEmpty)
    #expect(room.posts.map(\.id) == ["p1", "p2", "p3"])
    #expect(room.posts.map(\.seat) == ["reviewer-a", "reviewer-b", "reviewer-c"])
    #expect(room.posts.map(\.text) == ["A says", "B says", "C says"])
    #expect(room.posts.allSatisfy { $0.kind == .review })
    #expect(!room.allDone)

    // After the reveal the room is an ordinary log.
    #expect(
      room.append(seat: "reviewer-a", text: "B is wrong", kind: nil, replyTo: "p2", at: now) == nil)
    #expect(room.posts.last?.kind == .note)
    #expect(
      room.append(seat: "reviewer-a", text: "again", kind: .review, replyTo: nil, at: now)
        == "The reviews have been revealed. Post a note, finding, question, blocked or done.")
  }

  @Test("Before the reveal a second review, a kind and a reply are refused")
  func submissionRefusals() throws {
    var room = try review()
    #expect(
      room.append(seat: "reviewer-a", text: "x", kind: .finding, replyTo: nil, at: now)
        == "Until every reviewer has submitted, a post is the seat's review. Leave kind out.")
    #expect(
      room.append(seat: "reviewer-a", text: "x", kind: nil, replyTo: "p1", at: now)
        == "Nothing in this room can be replied to until every reviewer has submitted.")
    #expect(room.append(seat: "reviewer-a", text: "first", kind: nil, replyTo: nil, at: now) == nil)
    #expect(
      room.append(seat: "reviewer-a", text: "second", kind: nil, replyTo: nil, at: now)
        == "Seat reviewer-a has already submitted its review. It is shown when every reviewer "
        + "has submitted.")
    #expect(room.held.map(\.text) == ["first"])
  }

  @Test("A review may run to 12,000 characters, and a note stays at 4,000")
  func reviewLength() throws {
    var room = try review(["claude", "codex"])
    let long = String(repeating: "a", count: 12_000)
    #expect(room.append(seat: "reviewer-a", text: long, kind: nil, replyTo: nil, at: now) == nil)
    #expect(
      room.append(
        seat: "reviewer-b", text: long + "a", kind: nil, replyTo: nil, at: now)
        == "The review is 12001 characters; the limit is 12000.")
    #expect(room.append(seat: "reviewer-b", text: "short", kind: nil, replyTo: nil, at: now) == nil)
    #expect(room.revealed)
    #expect(
      room.append(seat: "reviewer-b", text: long, kind: nil, replyTo: nil, at: now)
        == "The message is 12000 characters; the limit is \(Tools.maxMessageCharacters).")
  }

  @Test("An open room refuses a review kind")
  func openRoomRefusesReview() throws {
    guard
      case .success(var room) = Room.opened(
        name: "login", question: "Why?", seats: [RoomNamedSeat(seat: "claude", vendor: "claude")],
        now: now)
    else { throw CancellationError() }
    #expect(
      room.append(seat: "claude", text: "x", kind: .review, replyTo: nil, at: now)
        == "Only an independent review takes a review.")
    #expect(room.append(seat: "claude", text: "x", kind: nil, replyTo: nil, at: now) == nil)
    #expect(room.posts.last?.kind == .note)
  }

  @Test("Closing reveals what was submitted, and nothing can be submitted after")
  func closeReveals() throws {
    var room = try review()
    _ = room.append(seat: "reviewer-b", text: "B says", kind: nil, replyTo: nil, at: now)
    room.close(at: now)
    #expect(room.revealed)
    #expect(room.posts.map(\.seat) == ["reviewer-b"])
    #expect(
      room.append(seat: "reviewer-a", text: "late", kind: nil, replyTo: nil, at: now)
        == "Room review is closed.")
  }

  @Test("A round sends the review sentence while reviews are held, and skips a seat that is in")
  func nudges() throws {
    var room = try review(["claude", "claude"])
    #expect(room.nudge == RoomNudge.review(name: "review", round: 0))
    #expect(Tools.messageRefusal(room.nudge) == nil)
    let seat = Room.Seat(
      seat: "reviewer-a", vendor: "claude", marker: "abcd1234", projectPath: "/p", sessionID: "s")
    #expect(
      RoomNudgePlan.decide(seat: seat, done: false, live: true, reviewIn: true)
        == .skip("This seat has submitted its review."))
    #expect(
      RoomNudgePlan.decide(seat: seat, done: false, live: true)
        == .send(sessionID: "s", vendor: .claude))
    _ = room.append(seat: "reviewer-a", text: "A", kind: nil, replyTo: nil, at: now)
    _ = room.append(seat: "reviewer-b", text: "B", kind: nil, replyTo: nil, at: now)
    #expect(room.nudge == RoomNudge.text(name: "review", round: 0))
  }

  @Test("A file from 1.19 decodes as an open room, and a review round-trips its held posts")
  func coding() throws {
    let old = Data(
      #"""
      {"version": 1, "name": "login", "question": "Why?", "openedAt": "2027-01-15T08:00:00Z",
       "round": 0, "seats": [{"seat": "claude", "vendor": "claude", "marker": "abcd1234",
       "promptAwaitsSend": false, "headless": false}], "posts": []}
      """#.utf8)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let decoded = try decoder.decode(Room.self, from: old)
    #expect(decoded.mode == .open)
    #expect(decoded.held.isEmpty)
    #expect(decoded.revealedAt == nil)

    var room = try review()
    _ = room.append(seat: "reviewer-a", text: "A", kind: nil, replyTo: nil, at: now)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let again = try decoder.decode(Room.self, from: encoder.encode(room))
    #expect(again == room)
  }

  // MARK: - The store

  @Test("The store reads a version 2 review back, and says once that it was revealed")
  func store() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    let opened = await store.open(
      RoomOpen(
        name: "review", question: "Q",
        seats: [
          RoomNamedSeat(seat: "", vendor: "claude"), RoomNamedSeat(seat: "", vendor: "codex"),
        ],
        mode: .independent, now: now))
    guard case .ok(let value) = opened else { throw CancellationError() }
    #expect(value.room.version == 2)

    func post(_ seat: String, kind: RoomKind? = nil) async -> RoomValue? {
      let outcome = await store.post(
        RoomPosting(room: "review", seat: seat, text: "x", kind: kind, replyTo: nil, now: now))
      if case .ok(let value) = outcome { return value }
      return nil
    }
    #expect(await post("reviewer-a")?.becameRevealed == false)
    #expect(await post("reviewer-b")?.becameRevealed == true)
    #expect(await post("reviewer-a", kind: .done)?.becameRevealed == false)
    guard case .ok(let loaded) = await store.room("review") else { throw CancellationError() }
    #expect(loaded.room.revealed)
    #expect(loaded.room.posts.count == 3)
  }

  // MARK: - The tools

  @Test("No answer names a vendor or a session, and a submission gets a receipt")
  func toolsHide() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    let opened = await call(
      "armada_room_open",
      [
        "name": "review", "question": "Q", "mode": "independent",
        "seats": vendors(["claude", "codex"]),
      ],
      store: store)
    #expect(!opened.isError)
    let briefs = try #require(opened.structuredContent?["briefs"]?.arrayValue)
    #expect(briefs.compactMap { $0["vendor"]?.stringValue }.sorted() == ["claude", "codex"])
    let openSeats = try #require(opened.structuredContent?["seats"]?.arrayValue)
    #expect(openSeats.allSatisfy { $0["vendor"] == nil })

    _ = await store.attach(
      RoomAttachment(
        room: "review", seat: "reviewer-a", projectPath: "/p", sessionID: "secret-session",
        promptAwaitsSend: false, headless: false))

    let first = await call(
      "armada_room_post", ["room": "review", "seat": "reviewer-a", "text": "A's review"],
      store: store)
    #expect(!first.isError)
    #expect(first.text.hasPrefix("Submitted reviewer-a's review, 1 of 2."))
    #expect(first.structuredContent?["posts"] == nil)
    #expect(first.structuredContent?["seats"] == nil)
    #expect(first.structuredContent?["revealed"] == .bool(false))

    let read = await call("armada_room_read", ["room": "review"], store: store)
    #expect(!read.isError)
    #expect(read.text.contains("1 of 2 reviews submitted"))
    #expect(read.structuredContent?["posts"]?.arrayValue?.isEmpty == true)
    #expect(read.structuredContent?["cursor"] == nil)
    let seats = try #require(read.structuredContent?["seats"]?.arrayValue)
    #expect(seats.allSatisfy { $0["vendor"] == nil && $0["sessionId"] == nil })
    #expect(seats.map { $0["submitted"] } == [.bool(true), .bool(false)])
    #expect(seats.first?["bound"] == .bool(true))
    #expect(!read.text.contains("A's review"))

    // A held submission does not wake a wait.
    let waited = await call(
      "armada_room_read", ["room": "review", "wait_seconds": 1], store: store)
    #expect(waited.structuredContent?["timedOut"] == .bool(true))

    let kind = await call(
      "armada_room_post", ["room": "review", "seat": "reviewer-b", "text": "x", "kind": "review"],
      store: store)
    #expect(kind.text == "`kind` is note, finding, question, blocked or done.")

    let last = await call(
      "armada_room_post", ["room": "review", "seat": "reviewer-b", "text": "B's review"],
      store: store)
    #expect(last.text.hasPrefix("Submitted reviewer-b's review. Every reviewer has submitted"))
    #expect(last.structuredContent?["revealed"] == .bool(true))

    let shown = await call("armada_room_read", ["room": "review"], store: store)
    #expect(
      shown.structuredContent?["posts"]?.arrayValue?.map { $0["text"]?.stringValue } == [
        "A's review", "B's review",
      ])
    #expect(shown.structuredContent?["revealed"] == .bool(true))
    #expect(!String(describing: shown.structuredContent).contains("secret-session"))

    let after = await call(
      "armada_room_post",
      ["room": "review", "seat": "reviewer-a", "text": "agree", "reply_to": "p2"],
      store: store)
    #expect(after.text.hasPrefix("Posted p3 in review as reviewer-a."))
    let afterSeats = try #require(after.structuredContent?["seats"]?.arrayValue)
    #expect(afterSeats.allSatisfy { $0["vendor"] == nil && $0["sessionId"] == nil })
  }

  @Test("Open refuses a seat name in independent mode")
  func toolOpenRefusal() async {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    let refused = await call(
      "armada_room_open",
      [
        "name": "review", "question": "Q", "mode": "independent",
        "seats": .array([.object(["seat": "claude", "vendor": "claude"])]),
      ], store: store)
    #expect(
      refused.text
        == "An independent review names its own seats. Give each seat a vendor and no seat.")
    let mode = await call(
      "armada_room_open",
      ["name": "review", "question": "Q", "mode": "blind", "seats": vendors(["claude", "codex"])],
      store: store)
    #expect(mode.text == "`mode` is open or independent.")
  }

  @Test("A round reminds only the seats still out, without naming a session")
  func round() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    _ = await call(
      "armada_room_open",
      [
        "name": "review", "question": "Q", "mode": "independent",
        "seats": vendors(["claude", "claude"]),
      ],
      store: store)
    for (seat, id) in [("reviewer-a", "a-session"), ("reviewer-b", "b-session")] {
      _ = await store.attach(
        RoomAttachment(
          room: "review", seat: seat, projectPath: "/p", sessionID: id, promptAwaitsSend: false,
          headless: false))
    }
    _ = await call(
      "armada_room_post", ["room": "review", "seat": "reviewer-a", "text": "A"], store: store)
    let sender = FakeMessageSender()
    let round = await call("armada_room_round", ["room": "review"], store: store, sender: sender)
    #expect(round.text == "Round 1. 1 nudged, 1 skipped.")
    #expect(sender.requests.map(\.text) == [RoomNudge.review(name: "review", round: 1)])
    #expect(sender.requests.map(\.sessionID) == ["b-session"])
    let rows = try #require(round.structuredContent?["seats"]?.arrayValue)
    #expect(rows[0]["detail"] == .string("This seat has submitted its review."))
    #expect(rows[1]["action"] == .string("sent"))
    #expect(rows[1]["detail"] == .string("Delivered."))
  }

  @Test("A round row never says which vendor a seat is, skipped or refused")
  func roundNeutral() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    let opened = await store.open(
      RoomOpen(
        name: "review", question: "Q",
        seats: [
          RoomNamedSeat(seat: "", vendor: "claude"), RoomNamedSeat(seat: "", vendor: "antigravity"),
        ], mode: .independent, now: now))
    guard case .ok(let value) = opened else { throw CancellationError() }
    for seat in value.room.seats {
      _ = await store.attach(
        RoomAttachment(
          room: "review", seat: seat.seat, projectPath: "/p", sessionID: "\(seat.vendor)-session",
          promptAwaitsSend: false, headless: false))
    }
    let sender = FakeMessageSender()
    sender.outcome = .refused("That Codex thread has ended, so Docs cannot be reached.")
    let round = await call("armada_room_round", ["room": "review"], store: store, sender: sender)
    let rows = try #require(round.structuredContent?["seats"]?.arrayValue)
    let details = rows.compactMap { $0["detail"]?.stringValue }
    #expect(details.sorted() == [RoomNudgePlan.neutralSkip, RoomNudgePlan.neutralRefusal].sorted())
    #expect(!round.text.contains("Antigravity") && !round.text.contains("Codex"))
    #expect(
      RoomNudgePlan.neutral(RoomRules.ambiguous("/secret/project")) == RoomNudgePlan.neutralSkip)
    #expect(
      RoomNudgePlan.neutral("This seat has not been started.") == "This seat has not been started.")
  }

  @Test("Revealed reviews all carry the reveal's time, not their own")
  func revealTime() throws {
    var room = try review(["claude", "codex"])
    let later = now.addingTimeInterval(60)
    _ = room.append(seat: "reviewer-b", text: "B", kind: nil, replyTo: nil, at: now)
    _ = room.append(seat: "reviewer-a", text: "A", kind: nil, replyTo: nil, at: later)
    #expect(room.posts.map(\.at) == [later, later])
  }

  @Test("Starting a reviewer with a vendor is refused before any comparison")
  func startVendor() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    _ = await store.open(
      RoomOpen(
        name: "review", question: "Q",
        seats: [
          RoomNamedSeat(seat: "", vendor: "claude"), RoomNamedSeat(seat: "", vendor: "codex"),
        ],
        mode: .independent, now: now))
    for vendor in ["claude", "codex"] {
      let result = await call(
        "armada_start_session",
        ["room": "review", "seat": "reviewer-a", "vendor": .string(vendor)], store: store)
      #expect(
        result.text
          == "Seat reviewer-a is in an independent review, which set its vendor when it opened. "
          + "Leave vendor out.")
    }
  }

  @Test("Closing a review shows what was submitted and names who never did")
  func toolClose() async throws {
    let directory = root()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RoomDirectory(root: directory)
    _ = await call(
      "armada_room_open",
      [
        "name": "review", "question": "Q", "mode": "independent",
        "seats": vendors(["claude", "codex"]),
      ],
      store: store)
    _ = await call(
      "armada_room_post", ["room": "review", "seat": "reviewer-b", "text": "B"], store: store)
    let closed = await call("armada_room_round", ["room": "review", "close": true], store: store)
    #expect(
      closed.text
        == "Closed room review. 1 of 2 reviews are shown; read them with armada_room_read. Never "
        + "submitted: reviewer-a.")
    #expect(closed.structuredContent?["notSubmitted"] == .array([.string("reviewer-a")]))
    let read = await call("armada_room_read", ["room": "review"], store: store)
    #expect(
      read.structuredContent?["posts"]?.arrayValue?.map { $0["seat"] } == [.string("reviewer-b")])
  }
}
