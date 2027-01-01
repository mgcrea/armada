import CoreGraphics
import CryptoKit
import Foundation
import SQLite3

/// Unit checks for the parts of Armada that are pure functions of their input.
///
/// A standalone `swiftc` binary rather than an XCTest bundle, for the reason
/// `scripts/license-check.swift` gives: the Xcode project has no test target, and
/// adding one means hand-editing project.pbxproj. The files under test are compiled
/// unmodified beside this driver, with the app target's own concurrency settings.
///
/// **What is covered is what fails silently.** Every parser here reads an
/// undocumented vendor file and returns nil on anything it does not recognise, so a
/// regression renders as an empty row rather than an error; a sort that is not a total
/// order renders as rows that swap places on a tick; and a forecast that reads the
/// wrong clock is a caption that is merely wrong.
///
/// Run with `make unit`.
@main
struct UnitCheck {
  static var failures = 0
  static var checks = 0

  static func main() {
    jsonLines()
    transcriptTitle()
    transcriptContext()
    transcriptLog()
    transcriptStyle()
    transcriptQuota()
    contextWindow()
    usageForecast()
    usageUnavailable()
    usageCountdown()
    usageChartSeries()
    dayWeights()
    workingHours()
    sessionOrder()
    sessionState()
    sessionRegistry()
    claudeConfigFolder()
    changelog()
    hostWindow()
    codexRollout()
    grokFiles()
    antigravityFiles()
    panelVisibility()
    keepAwake()
    licenseKey()
    projects()
    usageLedger()
    usageIndexer()
    skillIndexer()
    usageLines()
    usageIngest()
    skillLines()
    projectStats()
    skillStats()
    recentSessions()
    sessionHistory()
    launchScript()
    consoleProfiles()
    sessionClosePolicy()
    agentLaunchBudget()
    sessionBatch()
    newAccount()
    addedHomes()
    codexAutomationFile()
    codexAutomations()
    claudeDesktopSchedules()
    editorLaunch()
    claudeTrust()
    transcriptHandover()
    transcriptArchive()
    storeFile()
    usageHistoryStore()
    usageHistory()
    messageHook()
    mouseChord()
    modifierHold()
    mouseSentKey()
    codexQueue()
    grokHeadlessCommand()

    print("")
    if failures == 0 {
      print("  \(checks) checks passed")
    } else {
      print("  \(failures) of \(checks) checks FAILED")
      exit(1)
    }
  }

  // MARK: - Harness

  static func section(_ title: String) {
    print("\n\(title)")
  }

  static func check(_ label: String, _ condition: @autoclosure () -> Bool) {
    checks += 1
    if condition() {
      print("  ok   \(label)")
    } else {
      print("  FAIL \(label)")
      failures += 1
    }
  }

  static func expectEqual<T: Equatable>(_ label: String, _ actual: T, _ expected: T) {
    checks += 1
    if actual == expected {
      print("  ok   \(label)")
    } else {
      print("  FAIL \(label)")
      print("         got \(actual), expected \(expected)")
      failures += 1
    }
  }

  static func close(_ a: Double?, _ b: Double, within tolerance: Double = 1e-6) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tolerance
  }

  /// Newline-joined, the way a transcript is written.
  static func ndjson(_ lines: [String], trailingNewline: Bool = true) -> Data {
    Data((lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")).utf8)
  }

  static func strings(_ lines: some Sequence<Data>) -> [String] {
    lines.map { String(decoding: $0, as: UTF8.self) }
  }

  static let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
  }()

  static let paris: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return calendar
  }()

  static func date(_ iso: String) -> Date {
    UsageSnapshot.parseTimestamp(iso)!
  }

  static func parisDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date {
    paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
  }

  // MARK: - JSONLines

  /// The transcript window's material.
  ///
  /// Small, but every failure here is silent: an unrecognised stored value renders as a
  /// blank picker rather than an error, and a style whose `isTranslucent` disagrees with the
  /// material it draws gives a flat grey window that reads as a broken material.
  static func transcriptStyle() {
    section("TranscriptStyle")

    expectEqual(
      "every case round-trips through defaults",
      TranscriptStyle.allCases.map { TranscriptStyle(stored: $0.stored) }, TranscriptStyle.allCases)
    expectEqual(
      "an unknown stored value falls back", TranscriptStyle(stored: "aerogel"),
      TranscriptStyle.fallback)
    expectEqual("so does an empty one", TranscriptStyle(stored: ""), TranscriptStyle.fallback)
    expectEqual(
      "the fallback is the opaque one, which is the only one whose contrast Armada controls",
      TranscriptStyle.fallback, .solid)
    check(
      "every case has a label and a detail",
      TranscriptStyle.allCases.allSatisfy { !$0.label.isEmpty && !$0.detail.isEmpty })
    expectEqual(
      "no two cases share a label",
      Set(TranscriptStyle.allCases.map(\.label)).count, TranscriptStyle.allCases.count)
    check(
      "only the solid one lets the window keep painting",
      TranscriptStyle.allCases.filter { !$0.isTranslucent } == [.solid])
  }

  /// The reader behind the transcript pane.
  ///
  /// Everything checked here fails silently in the app: a line that throws during decode is
  /// skipped, so a shape this parser does not expect renders as a conversation with a hole
  /// in it rather than as an error. The three that actually bit during the measuring —
  /// string `content`, base64 images, and a cut landing mid-character — each have a case.
  static func transcriptLog() {
    section("TranscriptLog")

    func entries(_ lines: [String], options: TranscriptLog.Options = .init())
      -> [TranscriptLog.Entry]
    {
      TranscriptLog.entries(
        inChunk: Data(lines.joined(separator: "\n").utf8), droppingFirstLine: false,
        options: options)
    }

    let turn = """
      {"type":"user","uuid":"u1","timestamp":"2026-09-18T10:00:00.000Z",\
      "message":{"role":"user","content":[{"type":"text","text":"why is it slow"}]}}
      """
    let reply = """
      {"type":"assistant","uuid":"a1","timestamp":"2026-09-18T10:00:01.000Z",\
      "message":{"role":"assistant","model":"claude-opus-5","content":[\
      {"type":"thinking","thinking":"weighing it up"},\
      {"type":"text","text":"because of the images"},\
      {"type":"tool_use","name":"Bash","input":{"command":"du -sh .","description":"size"}}]}}
      """
    let result = """
      {"type":"user","uuid":"u2","message":{"role":"user","content":[\
      {"type":"tool_result","content":"3.5G\\t."}]}}
      """

    let conversation = entries([turn, reply, result])
    expectEqual(
      "a turn, a thought, a reply, a call and its result",
      conversation.map(\.kind), [.user, .thinking, .assistant, .toolUse, .toolResult])
    expectEqual("the model rides on the assistant's blocks", conversation[2].model, "claude-opus-5")
    expectEqual("a tool call is named", conversation[3].tool, "Bash")
    expectEqual(
      "a copied transcript labels and times each entry, a blank line between",
      TranscriptLog.plainText(Array(conversation.prefix(2))),
      "You · 10:00:00\nwhy is it slow\n\nThinking · 10:00:01\nweighing it up")
    expectEqual(
      "and summarised by the argument that says which, not by its whole input",
      conversation[3].text, "du -sh .")
    expectEqual(
      "one line becomes several rows with ids of their own",
      Set(conversation.map(\.id)).count, conversation.count)
    expectEqual(
      "the timestamp is passed through unparsed", conversation[0].at, "2026-09-18T10:00:00.000Z")

    // The shape that made the first JSONDecoder version drop 56 lines of a 24MB file.
    let bare = """
      {"type":"user","uuid":"u3","message":{"role":"user","content":"just a string"}}
      """
    expectEqual(
      "content as a bare string is a turn, not a dropped line",
      entries([bare]).map(\.text), ["just a string"])

    // 34% of a 24MB transcript. The payload must never become a String.
    let image = """
      {"type":"user","uuid":"u4","message":{"role":"user","content":[{"type":"tool_result",\
      "content":[{"type":"image","source":{"type":"base64","media_type":"image/png",\
      "data":"iVBORw0KGgoAAAANSUhEUg"}}]}]}}
      """
    expectEqual(
      "an image is named, never decoded", entries([image]).map(\.text), ["[image]"])

    // A sidechain is a conversation of its own; meta is injected context nobody typed.
    let sidechain = """
      {"type":"assistant","uuid":"s1","isSidechain":true,\
      "message":{"role":"assistant","content":[{"type":"text","text":"subagent"}]}}
      """
    let meta = """
      {"type":"user","uuid":"m1","isMeta":true,\
      "message":{"role":"user","content":[{"type":"text","text":"injected"}]}}
      """
    check("subagent and meta turns are left out by default", entries([sidechain, meta]).isEmpty)
    expectEqual(
      "and come back when asked for",
      entries([sidechain, meta], options: .init(includeSidechain: true, includeMeta: true)).count,
      2)
    check(
      "thinking can be left out",
      entries([reply], options: .init(includeThinking: false)).allSatisfy { $0.kind != .thinking })

    // Entry types that are most of a transcript's lines and none of its conversation.
    let noise = [
      #"{"type":"ai-title","aiTitle":"Why it is slow"}"#,
      #"{"type":"file-history-snapshot","snapshot":{"a":1}}"#,
      #"{"type":"attachment","attachment":{"type":"model"}}"#,
      #"{"type":"queue-operation","operation":"add"}"#,
    ]
    check(
      "titles, snapshots, attachments and queue operations are not conversation",
      entries(noise).isEmpty)

    let compact = """
      {"type":"system","uuid":"c1","compactMetadata":{"trigger":"manual",\
      "preTokens":497468,"postTokens":17143}}
      """
    let boundary = entries([compact])
    expectEqual("a compaction is a notice", boundary.map(\.kind), [.notice])
    check(
      "and says what it did",
      boundary[0].text == "Compacted (manual): 497468 tokens became 17143.")
    let unmeasured = [
      #"{"type":"system","uuid":"c2","compactMetadata":{"trigger":"auto","preTokens":497468}}"#,
      #"{"type":"system","uuid":"c3","compactMetadata":{"trigger":"auto","postTokens":17143}}"#,
      #"{"type":"system","uuid":"c4","compactMetadata":{"trigger":"auto"}}"#,
    ]
    expectEqual(
      "a figure the entry leaves out is not a zero", entries(unmeasured).map(\.text),
      [
        "Compacted (auto) from 497468 tokens.", "Compacted (auto) to 17143 tokens.",
        "Compacted (auto).",
      ])

    // The cut, which is the whole reason this file exists.
    let long = String(repeating: "x", count: 5_000)
    let big = """
      {"type":"user","uuid":"u5","message":{"role":"user","content":[\
      {"type":"tool_result","content":"\(long)"}]}}
      """
    let cut = entries([big])
    expectEqual("a long result is cut to the cap", cut[0].text.utf8.count, 2_048)
    expectEqual("and reports its uncut size in bytes", cut[0].fullBytes, 5_000)
    check("and says it was cut", cut[0].truncated)
    check("a short one is not", conversation[4].truncated == false)
    expectEqual(
      "the cap is a setting", entries([big], options: .init(cap: 100))[0].text.utf8.count, 100)

    // A cut landing inside a multi-byte character must not produce a replacement glyph.
    let accented = String(repeating: "é", count: 2_000)  // two bytes each
    let unicode = """
      {"type":"user","uuid":"u6","message":{"role":"user","content":[\
      {"type":"tool_result","content":"\(accented)"}]}}
      """
    let trimmed = entries([unicode], options: .init(cap: 101))[0]
    check("a cut backs up to a scalar boundary", trimmed.text.utf8.count == 100)
    check("so no character is broken", !trimmed.text.contains("\u{FFFD}"))

    // The byte range is what makes "show all" possible without an index.
    let file = FileManager.default.temporaryDirectory
      .appending(path: "armada-unit-\(UUID().uuidString).jsonl")
    let text = ([turn, reply, big].joined(separator: "\n") + "\n")
    try? Data(text.utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    if let whole = TranscriptLog.whole(of: file) {
      expectEqual("a file reads to the same entries as its buffer", whole.count, 5)
      let cutEntry = whole.first { $0.truncated }
      check("the cut entry is found again", cutEntry != nil)
      if let cutEntry {
        expectEqual(
          "and reopens at full length from its byte range",
          TranscriptLog.fullText(of: cutEntry, in: file)?.count, 5_000)
        check(
          "a copy is read uncut, not at the window's cap",
          TranscriptLog.plainText(of: file)?.contains(String(repeating: "x", count: 5_000)) == true)
        check(
          "its range really is where the line sits",
          Data(text.utf8)[cutEntry.line].starts(with: Data(#"{"type":"user""#.utf8)))
      }
      // A tail must not report an offset relative to the window it read.
      if let tail = TranscriptLog.tail(of: file, bytes: 200) {
        check(
          "a tail's ranges are file offsets, not window offsets",
          tail.allSatisfy { $0.line.lowerBound >= 0 && $0.line.upperBound <= text.utf8.count })
        check(
          "and a tail's entries reopen too",
          tail.filter(\.truncated).allSatisfy { TranscriptLog.fullText(of: $0, in: file) != nil })
      }
    } else {
      check("a file reads", false)
    }

    // A prompt typed as a bare string, and a system notice, are cut like any block.
    let typed = String(repeating: "y", count: 5_000)
    let plainFile = FileManager.default.temporaryDirectory
      .appending(path: "armada-unit-\(UUID().uuidString).jsonl")
    let plainLines = [
      #"{"type":"user","uuid":"p1","message":{"role":"user","content":"\#(typed)"}}"#,
      #"{"type":"system","uuid":"s1","content":"\#(typed)"}"#,
      #"{"type":"assistant","uuid":"a1","message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"\#(typed)"}}]}}"#,
    ]
    try? Data((plainLines.joined(separator: "\n") + "\n").utf8).write(to: plainFile)
    defer { try? FileManager.default.removeItem(at: plainFile) }
    let plainEntries = TranscriptLog.whole(of: plainFile) ?? []
    expectEqual(
      "a bare-string prompt, a notice and a tool call are all cut",
      plainEntries.filter(\.truncated).count, 3)
    for entry in plainEntries {
      expectEqual(
        "and a cut \(entry.kind) reopens at full length",
        TranscriptLog.fullText(of: entry, in: plainFile)?.count, 5_000)
    }

    // Following reads from an offset, not a tail, so a burst bigger than any tail window
    // cannot drop turns. The docs record a real ~140KB burst after a single turn.
    let growing = FileManager.default.temporaryDirectory
      .appending(path: "armada-unit-\(UUID().uuidString).jsonl")
    let opening = ([turn, reply].joined(separator: "\n") + "\n")
    try? Data(opening.utf8).write(to: growing)
    defer { try? FileManager.default.removeItem(at: growing) }
    if let first = TranscriptLog.whole(of: growing), let mark = first.last?.line.upperBound {
      expectEqual("a first read takes everything", first.count, 4)
      expectEqual(
        "and a follow-up from its end finds nothing new",
        TranscriptLog.entries(of: growing, from: mark)?.count, 0)

      // A burst far larger than any tail window, so a tail-based follower would miss the
      // beginning of it and this must not.
      let filler = Array(
        repeating: #"{"type":"file-history-snapshot","snapshot":{"a":1}}"#, count: 4_000)
      // The turn goes FIRST and the noise on top of it: that is the shape of the real
      // burst — a turn, then edits appending file-history entries after it — and the only
      // arrangement where a tail-based reader actually loses something.
      let burst = (([result] + filler).joined(separator: "\n") + "\n")
      if let handle = try? FileHandle(forWritingTo: growing) {
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(burst.utf8))
        try? handle.close()
      }
      check("the burst is bigger than a 64KB tail", burst.utf8.count > 64 * 1024)
      let appended = TranscriptLog.entries(of: growing, from: mark)
      expectEqual("a read from the mark finds the turn buried under it", appended?.count, 1)
      expectEqual("and it is the right one", appended?.first?.kind, .toolResult)
      check(
        "a tail of the same file would have missed it",
        TranscriptLog.tail(of: growing, bytes: 64 * 1024)?.isEmpty == true)
      // The offset a mid-file read reports has to be a file offset, or reopening a cut
      // entry would seek into the wrong line.
      if let entry = appended?.first, let bytes = try? Data(contentsOf: growing) {
        check("its range is a file offset, not a window offset", entry.line.lowerBound > mark)
        check("and lands on the start of a line", bytes[entry.line].first == UInt8(ascii: "{"))
      }
      // A file that shrank was replaced; old offsets mean nothing and must not be trusted.
      try? Data("{}\n".utf8).write(to: growing)
      expectEqual(
        "a shrunken file yields nothing rather than garbage",
        TranscriptLog.entries(of: growing, from: mark)?.count, 0)
    } else {
      check("a growing file reads", false)
    }

    check("an empty buffer yields nothing", entries([]).isEmpty)
    check("a line that is not JSON is skipped", entries(["{not json", turn]).count == 1)
  }

  static func jsonLines() {
    section("JSONLines")
    let plain = Data("a\nb\nc".utf8)
    expectEqual(
      "newest first over a whole buffer",
      strings(JSONLines.newestFirst(plain, droppingFirstLine: false)), ["c", "b", "a"])
    expectEqual(
      "oldest first over a whole buffer",
      strings(JSONLines.oldestFirst(plain, droppingFirstLine: false)), ["a", "b", "c"])

    let tail = Data("gment\"}\nb\nc\n".utf8)
    expectEqual(
      "the leading fragment is dropped newest first",
      strings(JSONLines.newestFirst(tail, droppingFirstLine: true)), ["c", "b"])
    expectEqual(
      "and oldest first",
      strings(JSONLines.oldestFirst(tail, droppingFirstLine: true)), ["b", "c"])

    expectEqual(
      "empty lines are never yielded",
      strings(JSONLines.newestFirst(Data("\n\na\n\n\nb\n\n".utf8), droppingFirstLine: false)),
      ["b", "a"])
    expectEqual(
      "a buffer opening on a newline still loses its first non-empty line",
      strings(JSONLines.oldestFirst(Data("\nwhole\nnext".utf8), droppingFirstLine: true)),
      ["next"])
    check(
      "a lone fragment yields nothing",
      Array(JSONLines.newestFirst(Data("fragment".utf8), droppingFirstLine: true)).isEmpty)
    check(
      "an empty buffer yields nothing",
      Array(JSONLines.oldestFirst(Data(), droppingFirstLine: false)).isEmpty
        && Array(JSONLines.newestFirst(Data(), droppingFirstLine: true)).isEmpty)

    // Indices that do not start at zero, which is what `prefix` and `dropFirst` return.
    let slice = Data("skip\nA\nB\nC".utf8).dropFirst(5)
    expectEqual(
      "a slice is walked from its own start",
      strings(JSONLines.oldestFirst(slice, droppingFirstLine: false)), ["A", "B", "C"])
    expectEqual(
      "and from its own end",
      strings(JSONLines.newestFirst(slice, droppingFirstLine: true)), ["C", "B"])

    // Against the split-and-drop every caller used to do, on buffers of every shape.
    var generator = SplitMix(seed: 42)
    var agrees = true
    for _ in 0..<300 {
      let bytes = (0..<Int(generator.next() % 40)).map { _ in
        generator.next() % 4 == 0 ? UInt8(0x0A) : UInt8(97 + generator.next() % 3)
      }
      let buffer = Data(bytes)
      for drop in [false, true] {
        var expected = buffer.split(separator: 0x0A, omittingEmptySubsequences: true)
          .map { Data($0) }
        if drop, !expected.isEmpty { expected.removeFirst() }
        let forward = JSONLines.oldestFirst(buffer, droppingFirstLine: drop).map { Data($0) }
        let backward = JSONLines.newestFirst(buffer, droppingFirstLine: drop).map { Data($0) }
        if forward != expected || backward != Array(expected.reversed()) { agrees = false }
      }
    }
    check("agrees with split-and-drop on 600 generated buffers", agrees)
  }

  // MARK: - TranscriptTitle

  static func transcriptTitle() {
    section("TranscriptTitle")
    let titled = ndjson([
      #"{"type":"ai-title","aiTitle":"Draft"}"#,
      #"{"type":"user","message":{"content":"hi"}}"#,
      #"{"type":"ai-title","aiTitle":"Refined"}"#,
      #"{"type":"ai-title","aiTitle":""}"#,
      #"{"type":"assistant","message":{"content":[{"type":"text","text":"ok"}]}}"#,
    ])
    expectEqual(
      "the last title wins, and an empty one is skipped",
      TranscriptTitle.newestTitle(inChunk: titled, droppingFirstLine: false), "Refined")

    let firstOnly = ndjson([
      #"{"type":"ai-title","aiTitle":"In the fragment"}"#, #"{"type":"user"}"#,
    ])
    expectEqual(
      "a title on a tail's first line is not trusted",
      TranscriptTitle.newestTitle(inChunk: firstOnly, droppingFirstLine: true), nil as String?)
    expectEqual(
      "the same line read from byte zero is",
      TranscriptTitle.newestTitle(inChunk: firstOnly, droppingFirstLine: false), "In the fragment")
    let broken = ndjson([
      #"tle","aiTitle":"half a line"}"#, #"{"type":"ai-title","aiTitle":"Whole"}"#,
    ])
    expectEqual(
      "a fragment is skipped, not parsed",
      TranscriptTitle.newestTitle(inChunk: broken, droppingFirstLine: true), "Whole")

    // The shapes are real: Claude Code keeps writing AI titles after a rename.
    let renamed = ndjson([
      #"{"type":"ai-title","aiTitle":"Before the rename"}"#,
      #"{"type":"custom-title","customTitle":"Competitive brief for apps"}"#,
      #"{"type":"ai-title","aiTitle":"New session"}"#,
    ])
    expectEqual(
      "a custom title outranks a newer AI one",
      TranscriptTitle.newestTitle(inChunk: renamed, droppingFirstLine: false),
      "Competitive brief for apps")
    let renamedTwice = ndjson([
      #"{"type":"custom-title","customTitle":"First name"}"#,
      #"{"type":"ai-title","aiTitle":"Between"}"#,
      #"{"type":"custom-title","customTitle":"Second name"}"#,
    ])
    expectEqual(
      "the newest custom title wins",
      TranscriptTitle.newestTitle(inChunk: renamedTwice, droppingFirstLine: false), "Second name")
    let fork = ndjson([
      #"{"type":"user","message":{"content":"hi"}}"#,
      #"{"type":"custom-title","customTitle":"Fill PDF templates (fork)"}"#,
    ])
    expectEqual(
      "a fork, which has no AI title",
      TranscriptTitle.newestTitle(inChunk: fork, droppingFirstLine: false),
      "Fill PDF templates (fork)")
    let emptyCustom = ndjson([
      #"{"type":"ai-title","aiTitle":"Kept"}"#, #"{"type":"custom-title","customTitle":""}"#,
    ])
    expectEqual(
      "an empty custom title falls back to the AI one",
      TranscriptTitle.newestTitle(inChunk: emptyCustom, droppingFirstLine: false), "Kept")
    let mentioned = ndjson([
      #"{"type":"ai-title","aiTitle":"Real"}"#,
      #"{"type":"user","message":{"content":"what is a custom-title entry?"}}"#,
    ])
    expectEqual(
      "a user line that mentions custom-title is not one",
      TranscriptTitle.newestTitle(inChunk: mentioned, droppingFirstLine: false), "Real")

    let toolUse = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1"}]}}"#
    let toolResult =
      #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}"#
    let text = #"{"type":"assistant","message":{"content":[{"type":"text","text":"done"}]}}"#
    let noise = #"{"type":"file-history-snapshot"}"#
    check(
      "an unanswered tool_use under later noise is awaiting",
      TranscriptTitle.isAwaitingToolResult(
        inChunk: ndjson([text, toolUse, noise]), droppingFirstLine: false))
    check(
      "an answered one is not",
      !TranscriptTitle.isAwaitingToolResult(
        inChunk: ndjson([toolUse, toolResult, noise]), droppingFirstLine: false))
    check(
      "a turn that ends on text is not",
      !TranscriptTitle.isAwaitingToolResult(
        inChunk: ndjson([toolUse, toolResult, text]), droppingFirstLine: false))
    check(
      "a tool_use only in the fragment is not trusted",
      !TranscriptTitle.isAwaitingToolResult(
        inChunk: ndjson([toolUse, noise]), droppingFirstLine: true))
  }

  // MARK: - TranscriptContext

  static func assistant(
    input: Int = 2, creation: Int = 1_000, read: Int, block: Int, at: String,
    model: String = "claude-opus-5"
  ) -> String {
    #"{"type":"assistant","apiBlockIndex":\#(block),"timestamp":"\#(at)","message":{"model":"\#(model)","usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(creation),"cache_read_input_tokens":\#(read),"output_tokens":7}}}"#
  }

  static func transcriptContext() {
    section("TranscriptContext")
    // The six requests measured in `TranscriptContext.series`'s comment, each written
    // three times over as blocks 0, 1 and 2 carrying an identical `usage`.
    let measured = [379_344, 383_213, 384_317, 386_716, 388_217, 389_013]
    var lines: [String] = []
    for (index, total) in measured.enumerated() {
      let at = String(format: "2026-09-12T10:00:%02d.000Z", index * 10)
      for block in 0..<3 {
        lines.append(assistant(read: total - 1_002, block: block, at: at))
      }
    }
    let buffer = ndjson(lines)
    let series = TranscriptContext.series(inChunk: buffer, droppingFirstLine: false)
    expectEqual("one reading per request, not one per block", series.map(\.total), measured)
    let growth = ContextGrowth(series: series)
    expectEqual("about 1.9k tokens per request", growth?.tokensPerRequest, 1_933)
    check(
      "per second, over the requests' own timestamps",
      close(growth?.tokensPerSecond, Double(389_013 - 379_344) / 50))
    expectEqual(
      "the newest reading sums all three input fields",
      TranscriptContext.newestReading(inChunk: buffer, droppingFirstLine: false)?.total, 389_013)
    expectEqual(
      "the baseline is the first reading in the head",
      TranscriptContext.baseline(inChunk: buffer)?.loadedAtStart, 379_344)

    // What Claude Code writes for an error or an interruption: no request was made.
    let interrupted = ndjson(
      lines + [
        assistant(
          input: 0, creation: 0, read: 0, block: 0, at: "2026-09-12T10:02:00.000Z",
          model: "<synthetic>")
      ])
    expectEqual(
      "an entry Claude Code wrote itself is not an empty context",
      TranscriptContext.newestReading(inChunk: interrupted, droppingFirstLine: false)?.total,
      389_013)
    expectEqual(
      "nor a request in the series",
      TranscriptContext.series(inChunk: interrupted, droppingFirstLine: false).map(\.total),
      measured)

    let lateBlocks = ndjson([
      assistant(read: 388_011, block: 1, at: "2026-09-12T10:01:00Z"),
      assistant(read: 388_011, block: 2, at: "2026-09-12T10:01:00Z"),
    ])
    check(
      "a tail holding only blocks 1 and 2 has no series",
      TranscriptContext.series(inChunk: lateBlocks, droppingFirstLine: false).isEmpty)
    expectEqual(
      "but still has a current reading",
      TranscriptContext.newestReading(inChunk: lateBlocks, droppingFirstLine: false)?.total,
      389_013)

    let falling = TranscriptContext.series(
      inChunk: ndjson([
        assistant(read: 388_011, block: 0, at: "2026-09-12T10:00:00Z"),
        assistant(read: 58_998, block: 0, at: "2026-09-12T10:00:10Z"),
      ]), droppingFirstLine: false)
    check("no growth rate across a compaction", ContextGrowth(series: falling) == nil)

    let incomplete = ndjson([#"{"type":"assistant","message":{"usage":{"input_tokens":2}}}"#])
    check(
      "a usage missing its cache fields is no reading, rather than a zero",
      TranscriptContext.newestReading(inChunk: incomplete, droppingFirstLine: false) == nil)

    let models = ndjson([
      #"{"type":"attachment","attachment":{"type":"model","identity":{"modelId":"claude-opus-5[1m]"}}}"#,
      assistant(read: 10, block: 0, at: "2026-09-12T10:00:00Z"),
      #"{"type":"attachment","attachment":{"type":"model","identity":{"modelId":"claude-sonnet-5"}}}"#,
    ])
    expectEqual(
      "the newest model attachment wins",
      TranscriptContext.newestModelID(inChunk: models, droppingFirstLine: false),
      "claude-sonnet-5")

    let boundaries = ndjson([
      #"{"type":"system","subtype":"compact_boundary","timestamp":"2026-09-12T09:00:00Z","compactMetadata":{"trigger":"auto","preTokens":150000}}"#,
      #"{"type":"system","subtype":"compact_boundary","timestamp":"2026-09-12T11:00:00Z","compactMetadata":{"trigger":"manual","preTokens":390000,"postTokens":41000}}"#,
      assistant(read: 40_000, block: 0, at: "2026-09-12T11:00:05Z"),
    ])
    let compaction = TranscriptContext.newestCompaction(
      inChunk: boundaries, droppingFirstLine: false)
    check(
      "the newest compaction is found, with both of its figures",
      compaction?.wasManual == true && compaction?.preTokens == 390_000
        && compaction?.postTokens == 41_000)

    // A compaction made while the session is watched: the boundary, then hundreds of KB
    // of re-read attachments before the next reply, so a 64KB tail never sees it.
    let watched = FileManager.default.temporaryDirectory
      .appending(path: "armada-unit-\(UUID().uuidString).jsonl")
    defer { try? FileManager.default.removeItem(at: watched) }
    func append(_ text: String) {
      guard let handle = try? FileHandle(forWritingTo: watched) else { return }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: Data(text.utf8))
      try? handle.close()
    }
    try? Data((assistant(read: 10, block: 0, at: "2026-09-12T10:00:00Z") + "\n").utf8)
      .write(to: watched)
    let seeded = UInt64((try? Data(contentsOf: watched))?.count ?? 0)
    let boundary =
      #"{"type":"system","subtype":"compact_boundary","timestamp":"2026-09-12T12:00:00Z","compactMetadata":{"trigger":"auto","preTokens":180000,"postTokens":30000}}"#
    let attachment = #"{"type":"attachment","text":"\#(String(repeating: "a", count: 1_000))"}"#
    // Half the boundary line first, as a read can land mid-write.
    append(String(boundary.prefix(60)))
    let partial = TranscriptContext.compactionAppended(to: watched, since: seeded)
    check("half a line is not read as one", partial?.compaction == nil)
    expectEqual("and is read again next time", partial?.through, seeded)
    append(String(boundary.dropFirst(60)) + "\n")
    append(Array(repeating: attachment, count: 300).joined(separator: "\n") + "\n")
    let size = UInt64((try? Data(contentsOf: watched))?.count ?? 0)
    let appended = TranscriptContext.compactionAppended(to: watched, since: partial?.through ?? 0)
    check(
      "a compaction written since the last read is found past the tail's reach",
      appended?.compaction?.preTokens == 180_000)
    expectEqual("and the next read starts at the end", appended?.through, size)
    let earlier = Compaction(
      trigger: "auto", preTokens: 1, postTokens: 1, at: date("2026-09-12T08:00:00Z"))
    expectEqual(
      "a newer compaction replaces the one held",
      Compaction.newer(appended?.compaction, than: earlier)?.preTokens, 180_000)
    expectEqual(
      "an older one does not", Compaction.newer(earlier, than: appended?.compaction)?.preTokens,
      180_000)
    expectEqual(
      "and none found keeps what is held", Compaction.newer(nil, than: earlier)?.preTokens, 1)

    // The split as Claude Code writes it, keys in either order.
    func split(_ fiveMinute: Int, _ oneHour: Int) -> String {
      #"{"type":"assistant","timestamp":"2026-09-24T10:00:00Z","message":{"usage":{"input_tokens":2,"cache_creation_input_tokens":\#(fiveMinute + oneHour),"cache_read_input_tokens":389000,"output_tokens":7,"cache_creation":{"ephemeral_1h_input_tokens":\#(oneHour),"ephemeral_5m_input_tokens":\#(fiveMinute)}}}}"#
    }
    func ttl(_ line: String) -> PromptCacheTTL? {
      TranscriptContext.newestReading(inChunk: ndjson([line]), droppingFirstLine: false)?.cacheTTL
    }
    expectEqual("a 1h write reads as the hour cache", ttl(split(0, 508)), .oneHour)
    expectEqual("a 5m write reads as five minutes", ttl(split(329, 0)), .fiveMinutes)
    expectEqual("a turn writing to both lapses with the shorter", ttl(split(10, 508)), .fiveMinutes)
    check("a full cache hit names no lifetime", ttl(split(0, 0)) == nil)
    check(
      "a usage with no split names no lifetime",
      ttl(assistant(read: 10, block: 0, at: "2026-09-24T10:00:00Z")) == nil)

    let hour = PromptCache(
      ttl: .oneHour, lastRequest: date("2026-09-24T10:00:00Z"), tokens: 389_000)
    check(
      "warm and quiet with most of the hour left",
      hour.isWarm(at: date("2026-09-24T10:30:00Z"))
        && !hour.isExpiringSoon(at: date("2026-09-24T10:30:00Z")))
    check(
      "expiring soon in the last quarter", hour.isExpiringSoon(at: date("2026-09-24T10:45:00Z")))
    check(
      "cold at the hour, and no longer expiring",
      !hour.isWarm(at: date("2026-09-24T11:00:00Z"))
        && !hour.isExpiringSoon(at: date("2026-09-24T11:00:00Z")))
    let five = PromptCache(
      ttl: .fiveMinutes, lastRequest: date("2026-09-24T10:00:00Z"), tokens: 389_000)
    check(
      "five minutes warns at 75 seconds, not before",
      !five.isExpiringSoon(at: date("2026-09-24T10:03:44Z"))
        && five.isExpiringSoon(at: date("2026-09-24T10:03:45Z")))

    let late = date("2026-09-24T10:50:00Z")
    func alert(_ scope: PromptCacheAlertScope, waiting: Bool, minimum: Int = 100_000, at: Date)
      -> Bool
    {
      PromptCacheAlert.shouldAlert(
        hour, isWaiting: waiting, scope: scope, minimumTokens: minimum, now: at)
    }
    check("off never alerts", !alert(.off, waiting: true, at: late))
    check("waiting alerts a session at a prompt", alert(.waiting, waiting: true, at: late))
    check("waiting leaves an idle session alone", !alert(.waiting, waiting: false, at: late))
    check("between turns takes an idle session too", alert(.stopped, waiting: false, at: late))
    check(
      "a prompt under the minimum is left alone",
      !alert(.stopped, waiting: true, minimum: 400_000, at: late))
    check(
      "no alert with most of the hour left",
      !alert(.stopped, waiting: true, at: date("2026-09-24T10:30:00Z")))
    check("no alert once cold", !alert(.stopped, waiting: true, at: date("2026-09-24T11:00:01Z")))
    expectEqual(
      "ten minutes left reads as ten", PromptCacheAlert.remaining(hour, now: late), "about 10 min")
    expectEqual(
      "the last seconds round up to a minute",
      PromptCacheAlert.remaining(hour, now: date("2026-09-24T10:59:50Z")), "about 1 min")
  }

  // MARK: - TranscriptQuota

  static func transcriptQuota() {
    section("TranscriptQuota, and the cache's milliseconds")
    let refused =
      #"{"type":"assistant","timestamp":"2026-09-11T10:44:34.121Z","quotaLimits":{"status":"rejected","resetsAt":1789124400,"rateLimitType":"five_hour"},"error":"rate_limit"}"#
    let hit = TranscriptQuota.newestHit(
      inChunk: ndjson([#"{"type":"user"}"#, refused]), droppingFirstLine: false)
    expectEqual(
      "resetsAt is read as seconds", hit?.resetsAt, Date(timeIntervalSince1970: 1_789_124_400))
    check(
      "which lands in 2026, not in 1970 or the year 58000",
      hit.map { utc.component(.year, from: $0.resetsAt) } == 2026)
    expectEqual("the window is named", hit?.length, UsageWindowLength.fiveHour)

    let reported = refused.replacingOccurrences(of: "rejected", with: "allowed")
    check(
      "a window that merely reported itself is not a hit",
      TranscriptQuota.newestHit(inChunk: ndjson([reported]), droppingFirstLine: false) == nil)
    let unknown = refused.replacingOccurrences(of: "five_hour", with: "fortnightly")
    let unattributed = TranscriptQuota.newestHit(
      inChunk: ndjson([unknown]), droppingFirstLine: false)
    check(
      "an unknown window is a hit attributed to nothing",
      unattributed != nil && unattributed?.length == nil)
    let later = refused.replacingOccurrences(of: "10:44:34.121Z", with: "12:01:00.000Z")
    expectEqual(
      "the newest of two refusals wins",
      TranscriptQuota.newestHit(inChunk: ndjson([refused, later]), droppingFirstLine: false)?.at,
      date("2026-09-11T12:01:00.000Z"))

    let snapshot = UsageSnapshot.decode(root: [
      "cachedUsageUtilization": [
        "fetchedAtMs": 1_789_124_400_000.0,
        "utilization": [
          "five_hour": ["utilization": 17, "resets_at": "2026-09-10T23:00:00.431496+00:00"]
        ],
      ]
    ])
    expectEqual(
      "the cache's fetchedAtMs is read as milliseconds", snapshot?.fetchedAt,
      Date(timeIntervalSince1970: 1_789_124_400))
    check(
      "and its six-digit fractional resets_at parses",
      snapshot?.fiveHour?.utilization == 17 && snapshot?.fiveHour?.resetsAt != nil)
  }

  // MARK: - ContextWindow

  static func contextWindow() {
    section("ContextWindow.resolve")
    let session = ContextWindow.resolve(
      sessionModelID: "claude-opus-5[1m]", accountModelID: "sonnet",
      messageModelID: "claude-opus-5", observedTotal: 50_000)
    check(
      "the session's own record wins, and its suffix means 1M",
      session.limit == 1_000_000 && session.source == .sessionModel("claude-opus-5[1m]")
        && session.displayModelID == "claude-opus-5[1m]")

    let account = ContextWindow.resolve(
      sessionModelID: nil, accountModelID: "opus[1m]", messageModelID: "claude-opus-5",
      observedTotal: 50_000)
    check(
      "then the account's default, which is never shown as the session's model",
      account.limit == 1_000_000 && account.source == .accountDefault("opus[1m]")
        && account.displayModelID == nil)

    let assumed = ContextWindow.resolve(
      sessionModelID: nil, accountModelID: nil, messageModelID: "claude-opus-5",
      observedTotal: 200_000)
    check(
      "then the transcript's bare id, at 200k, even when exactly full",
      assumed.limit == 200_000 && assumed.source == .assumed("claude-opus-5"))

    let unknown = ContextWindow.resolve(
      sessionModelID: nil, accountModelID: nil, messageModelID: nil, observedTotal: 0)
    check("and nothing at all is 200k", unknown.limit == 200_000 && unknown.source == .unknown)

    let observed = ContextWindow.resolve(
      sessionModelID: nil, accountModelID: nil, messageModelID: "claude-opus-5",
      observedTotal: 389_013)
    check(
      "a reading past the resolved window raises it to 1M",
      observed.limit == 1_000_000 && observed.source == .observed)
    let beyond = ContextWindow.resolve(
      sessionModelID: "claude-opus-5[1m]", accountModelID: nil, messageModelID: nil,
      observedTotal: 1_200_000)
    check(
      "and past 1M, to the reading itself",
      beyond.limit == 1_200_000 && beyond.source == .observed)
  }

  // MARK: - UsageChartSeries

  static func usageChartSeries() {
    section("UsageChartSeries")
    let start = date("2026-11-02T00:00:00Z")
    func sample(_ minutes: Double, _ w: Int) -> UsageSample {
      UsageSample(t: start.addingTimeInterval(minutes * 60), h: nil, w: w)
    }

    // A week read every two minutes is what the history holds: thousands of points for
    // a chart a few hundred points wide.
    let week = (0..<5_040).map { sample(Double($0) * 2, $0 / 60) }
    let thinned = UsageChartSeries.thin(week)
    check(
      "a week of two-minute readings comes down to one per quarter hour",
      thinned.count <= 7 * 24 * 4 + 1)
    check("and is still a line", thinned.count >= 7 * 24 * 4 - 1)
    expectEqual("the first reading is kept, where the line starts", thinned.first, week.first)
    expectEqual("the latest reading is kept, where the projection starts", thinned.last, week.last)
    check("still oldest first", zip(thinned, thinned.dropFirst()).allSatisfy { $0.t < $1.t })
    check("only readings that were taken", thinned.allSatisfy { Set(week).contains($0) })

    // Each quarter hour keeps its latest reading, the one the next quarter climbs from.
    let quarter = [sample(0, 1), sample(5, 2), sample(14, 3), sample(16, 4), sample(29, 5)]
    expectEqual(
      "one per quarter hour, its last", UsageChartSeries.thin(quarter).map(\.w),
      [1, 3, 5])

    let few = [sample(0, 1), sample(1, 2)]
    expectEqual("nothing to thin is left alone", UsageChartSeries.thin(few), few)
    expectEqual("empty stays empty", UsageChartSeries.thin([]), [])

    // The chart compares its inputs by the minute, so the pane's one-second clock does not
    // rebuild it.
    let at = date("2026-11-09T14:29:07Z")
    expectEqual(
      "a time is floored to its minute", UsageChartSeries.minute(at),
      date("2026-11-09T14:29:00Z"))
    expectEqual(
      "seconds later, the same minute", UsageChartSeries.minute(at.addingTimeInterval(52)),
      UsageChartSeries.minute(at))
    check(
      "a minute later, another",
      UsageChartSeries.minute(at.addingTimeInterval(53)) != UsageChartSeries.minute(at))
  }

  // MARK: - UsageCountdown

  static func usageCountdown() {
    section("UsageCountdown")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func narrow(_ seconds: TimeInterval) -> String {
      UsageCountdown.text(from: now, to: now.addingTimeInterval(seconds), style: .narrow)
    }
    func spelled(_ seconds: TimeInterval, _ fields: Set<Date.ComponentsFormatStyle.Field>) -> String
    {
      let end = now.addingTimeInterval(seconds)
      return (now..<end).formatted(.components(style: .narrow, fields: fields))
    }
    // The relative style these replace. 4h 40m rounds to "in 5h"; 6d 14h rounds to "in 1w".
    expectEqual(
      "four hours forty minutes keeps the minutes", narrow(4 * 3600 + 40 * 60),
      spelled(4 * 3600 + 40 * 60, [.hour, .minute]))
    expectEqual(
      "six days fourteen hours stays in days", narrow(6 * 86400 + 14 * 3600),
      spelled(6 * 86400 + 14 * 3600, [.day, .hour]))
    expectEqual("a full week is seven days", narrow(7 * 86400), spelled(7 * 86400, [.day, .hour]))
    expectEqual("five hours is five hours", narrow(5 * 3600), spelled(5 * 3600, [.hour, .minute]))
    expectEqual("under a minute is seconds", narrow(12), spelled(12, [.second]))
    let sixDays = now.addingTimeInterval(6 * 86400 + 14 * 3600)
    check(
      "six days does not round up to a week",
      narrow(6 * 86400 + 14 * 3600)
        != sixDays.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)))
    expectEqual(
      "the wide caption spells the same fields",
      UsageCountdown.text(from: now, to: sixDays, style: .wide),
      (now..<sixDays).formatted(.components(style: .wide, fields: [.day, .hour])))
  }

  // MARK: - UsageForecast

  static func usageUnavailable() {
    section("UsageUnavailable")
    func status(_ json: String) -> UsageUnavailable? {
      UsageUnavailable(authStatus: Data(json.utf8))
    }
    // `claude auth status` on 2.1.332, trimmed: the personal folder after a token replaced its
    // claude.ai login, and the Team folder beside it.
    expectEqual(
      "a long-lived token", status(#"{"loggedIn": true, "authMethod": "oauth_token"}"#), .token)
    expectEqual(
      "a claude.ai login with no limits is not explained away",
      status(#"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "team"}"#),
      .unknown)
    expectEqual("an API key", status(#"{"loggedIn": true, "authMethod": "api_key"}"#), .apiKey)
    expectEqual(
      "a key helper", status(#"{"loggedIn": true, "authMethod": "api_key_helper"}"#), .apiKey)
    expectEqual(
      "Bedrock or Vertex", status(#"{"loggedIn": true, "authMethod": "third_party"}"#), .apiKey)
    expectEqual(
      "signed out", status(#"{"loggedIn": false, "authMethod": "oauth_token"}"#), .signedOut)
    expectEqual("no method", status(#"{"loggedIn": true, "authMethod": "none"}"#), .signedOut)
    expectEqual(
      "a method nobody knows yet", status(#"{"loggedIn": true, "authMethod": "sso"}"#), .unknown)
    check("text output is not an answer", status("Logged in with a token\n") == nil)
    check("an object without loggedIn is not an answer", status(#"{"authMethod": "x"}"#) == nil)
    check("a token offers sign-in", UsageUnavailable.token.offersSignIn)
    check("API billing does not", !UsageUnavailable.apiKey.offersSignIn)

    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func answer(_ json: String) -> UsageProbeAnswer? {
      guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
      else { return nil }
      return UsageProbeAnswer(payload: object, fetchedAt: now)
    }
    // The token account's answer, measured 2026-11-28, with `session` left out.
    if case .noLimits? = answer(
      #"{"subscription_type": null, "rate_limits_available": false, "rate_limits": null}"#)
    {
      check("no limits is an answer", true)
    } else {
      check("no limits is an answer", false)
    }
    if case .limits(let snapshot)? = answer(
      #"{"rate_limits_available": true, "rate_limits": {"five_hour": {"utilization": 21, "resets_at": "2026-11-28T17:40:00.260574+00:00"}}}"#
    ) {
      expectEqual("limits decode as the cache does", snapshot.fiveHour?.utilization, 21)
      check("and are live", snapshot.source == .live)
    } else {
      check("limits are an answer", false)
    }
    check(
      "available with no windows is a failed probe",
      answer(#"{"rate_limits_available": true, "rate_limits": {}}"#) == nil)
    check("no flag is a failed probe", answer(#"{"rate_limits": {}}"#) == nil)
  }

  static func usageForecast() {
    section("UsageForecast")
    // A five-hour window, 10:00 to 15:00.
    let reset = date("2026-09-14T15:00:00Z")
    func fiveHour(_ used: Int, asOf: String?, now: String, resetsAt: Date? = reset)
      -> UsageForecast?
    {
      UsageForecast(
        window: UsageWindow(utilization: used, resetsAt: resetsAt), length: .fiveHour,
        profile: .even, asOf: asOf.map(date), now: date(now), calendar: utc)
    }

    check(
      "no reset time, no forecast",
      fiveHour(50, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:30:00Z", resetsAt: nil)
        == nil)
    check(
      "no reading time, no forecast",
      fiveHour(50, asOf: nil, now: "2026-09-14T12:30:00Z") == nil)
    check(
      "a reading written after its window had reset",
      fiveHour(17, asOf: "2026-09-14T15:02:37Z", now: "2026-09-14T15:03:00Z") == nil)
    check(
      "a window that has reset since the reading",
      fiveHour(50, asOf: "2026-09-14T14:50:00Z", now: "2026-09-14T15:01:00Z") == nil)
    check(
      "a reading from before the window began",
      fiveHour(50, asOf: "2026-09-14T09:59:00Z", now: "2026-09-14T10:02:00Z") == nil)
    check(
      "a reading older than a tenth of the window",
      fiveHour(50, asOf: "2026-09-14T12:00:00Z", now: "2026-09-14T12:31:00Z") == nil)
    check(
      "one just inside that",
      fiveHour(50, asOf: "2026-09-14T12:00:00Z", now: "2026-09-14T12:29:00Z") != nil)
    check(
      "a spent window has nothing left to forecast",
      fiveHour(100, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:31:00Z") == nil)
    check(
      "nor one past its limit",
      fiveHour(104, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:30:00Z") == nil)
    check(
      "a point short still runs out after the reading, not before it",
      fiveHour(99, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:30:00Z")?
        .exhaustsAt.map { $0 > date("2026-09-14T12:30:00Z") } == true)
    // 95% an hour and a half in runs out at 11:34:44, between the reading and now.
    let overtaken = fiveHour(95, asOf: "2026-09-14T11:30:00Z", now: "2026-09-14T11:50:00Z")
    check(
      "an exhaustion the clock has passed since the reading is not still to come",
      overtaken != nil && overtaken?.exhaustsAt == nil)
    check(
      "and the window reads as ahead of pace",
      { if case .ahead = overtaken?.verdict { true } else { false } }())
    let early = fiveHour(5, asOf: "2026-09-14T10:20:00Z", now: "2026-09-14T10:20:00Z")
    check(
      "under a tenth of the window elapsed still has a pace",
      close(early?.expected, 20.0 / 300) && close(early?.deltaPoints, 5 - 100 * 20.0 / 300))
    check(
      "but no projection, and nothing projected from it",
      early != nil && early?.projected == nil && early?.exhaustsAt == nil)

    let even = fiveHour(50, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:30:00Z")
    check(
      "half spent at half time projects 100%, and does not run out",
      close(even?.projected, 1) && even?.exhaustsAt == nil)
    let hot = fiveHour(75, asOf: "2026-09-14T12:30:00Z", now: "2026-09-14T12:30:00Z")
    check(
      "three quarters spent at half time runs out two thirds of the way in",
      close(
        hot?.exhaustsAt?.timeIntervalSince(date("2026-09-14T13:20:00Z")), 0, within: 0.001))
    check(
      "and says so first", hot?.verdict == .exhausting(hot?.exhaustsAt ?? .distantPast))

    // Weekly, a fifth spent. Far from the real clock on purpose: the forfeit is
    // reported only when the reset is within a day of the forecast's own `now`.
    let weeklyNow = date("2030-01-10T12:00:00Z")
    func weekly(resetsIn hours: Double) -> UsageForecast? {
      UsageForecast(
        window: UsageWindow(
          utilization: 20, resetsAt: weeklyNow.addingTimeInterval(hours * 3600)),
        length: .sevenDay, profile: .even, asOf: weeklyNow, now: weeklyNow, calendar: utc)
    }
    let closing = weekly(resetsIn: 12)
    check(
      "a weekly window half a day from reset, mostly unspent, is forfeiting",
      closing.map {
        if case .forfeiting = $0.verdict { return true }
        return false
      } == true)
    check(
      "the same reading two days out is on pace, by the forecast's clock",
      weekly(resetsIn: 48)?.verdict == .onPace)

    // Two hours into a weekly window: the first day, far under a tenth of the week.
    func firstDay(used: Int) -> UsageForecast? {
      UsageForecast(
        window: UsageWindow(
          utilization: used, resetsAt: weeklyNow.addingTimeInterval(166 * 3600)),
        length: .sevenDay, profile: .even, asOf: weeklyNow, now: weeklyNow, calendar: utc)
    }
    let burst = firstDay(used: 15)
    check(
      "a first day well past its pace says ahead, and does not claim it will run out",
      burst?.exhaustsAt == nil
        && burst.map {
          if case .ahead = $0.verdict { return true }
          return false
        } == true)
    check(
      "a quiet first day is on pace rather than forfeiting a week it has barely begun",
      firstDay(used: 1)?.verdict == .onPace)
    check(
      "a first day well past its pace raises the overrun chevron with no projection",
      burst?.projected == nil && burst?.isOverrunning == true)
    check(
      "a first day just past its pace does not",
      firstDay(used: 5)?.isOverrunning == false)
    check(
      "once projected, the projection alone decides the chevron",
      even?.isOverrunning == false && hot?.isOverrunning == true)

    // A week from Monday 00:00, worked 09:00 to 17:00 and nothing outside that: 56
    // working hours, four of them gone by 13:00 on the Monday.
    let officeWeek = PaceProfile(
      days: .even, hours: WorkingHours(start: 9, end: 17, outside: 0))
    let mondayLunch = date("2030-01-07T13:00:00Z")
    let office = UsageForecast(
      window: UsageWindow(utilization: 5, resetsAt: date("2030-01-14T00:00:00Z")),
      length: .sevenDay, profile: officeWeek, asOf: mondayLunch, now: mondayLunch,
      calendar: utc)
    check("working hours shape the weekly pace", close(office?.expected, 4.0 / 56))
    let session = UsageForecast(
      window: UsageWindow(utilization: 5, resetsAt: date("2030-01-07T15:00:00Z")),
      length: .fiveHour, profile: officeWeek, asOf: mondayLunch, now: mondayLunch,
      calendar: utc)
    check("and leave the five-hour window alone", close(session?.expected, 3.0 / 5))
  }

  // MARK: - DayWeights

  static func dayWeights() {
    section("DayWeights")
    // Sunday first, Foundation's numbering: Monday at 1, Tuesday at 0.5.
    let weekdays = PaceProfile(days: DayWeights(values: [0, 1, 0.5, 1, 1, 1, 0]))
    let mondayNight = date("2026-09-14T22:00:00Z")
    expectEqual(
      "across midnight, each side at its own day's weight",
      weekdays.consumed(
        from: mondayNight, to: mondayNight.addingTimeInterval(4 * 3600), calendar: utc),
      2 * 3600 + 0.5 * 2 * 3600)

    // 2026-03-29, a Sunday, is 23 hours long in Paris; 2026-10-25 is 25.
    let springSaturday = parisDate(2026, 3, 28, 12)
    let springMonday = parisDate(2026, 3, 30, 12)
    expectEqual(
      "even weights across the spring change count real seconds",
      PaceProfile.even.consumed(from: springSaturday, to: springMonday, calendar: paris),
      47 * 3600)
    let sundayOnly = PaceProfile(days: DayWeights(values: [1, 0, 0, 0, 0, 0, 0]))
    expectEqual(
      "the short Sunday carries 23 hours of weight",
      sundayOnly.consumed(from: springSaturday, to: springMonday, calendar: paris), 23 * 3600)
    expectEqual(
      "the long one 25",
      sundayOnly.consumed(
        from: parisDate(2026, 10, 24, 12), to: parisDate(2026, 10, 26, 12), calendar: paris),
      25 * 3600)
    expectEqual(
      "segments end at local midnight on both sides of the change",
      PaceProfile(days: DayWeights(values: [0, 1, 0, 0, 0, 0, 1])).consumed(
        from: springSaturday, to: springMonday, calendar: paris),
      24 * 3600)

    expectEqual(
      "the inverse walks the same short day",
      PaceProfile.even.date(
        reaching: 47 * 3600, from: parisDate(2026, 3, 28, 0), limit: parisDate(2026, 4, 4, 0),
        calendar: paris),
      parisDate(2026, 3, 30, 0))
    expectEqual(
      "and steps over a zero-weight Sunday rather than dividing by it",
      PaceProfile(days: DayWeights(values: [0, 1, 1, 1, 1, 1, 1])).date(
        reaching: 2 * 3600, from: date("2026-09-12T23:00:00Z"),
        limit: date("2026-09-19T00:00:00Z"), calendar: utc),
      date("2026-09-14T01:00:00Z"))
    expectEqual(
      "a target past the limit is never reached",
      PaceProfile.even.date(
        reaching: 10 * 3600, from: mondayNight, limit: mondayNight.addingTimeInterval(3600),
        calendar: utc),
      nil as Date?)

    check("an all-zero profile degrades to even", DayWeights(stored: "0,0,0,0,0,0,0") == .even)
    check("so does a short one", DayWeights(stored: "100,50") == .even)
    expectEqual(
      "a stored profile round-trips",
      DayWeights(stored: "25,100,100,50,100,100,25").stored, "25,100,100,50,100,100,25")
  }

  // MARK: - WorkingHours

  static func workingHours() {
    section("WorkingHours")
    let officeHours = WorkingHours(start: 9, end: 17, outside: 0.5)
    let monday = date("2026-09-14T00:00:00Z")
    let tuesday = date("2026-09-15T00:00:00Z")
    expectEqual(
      "a day is its working hours at full weight and the rest at the outside weight",
      PaceProfile(days: .even, hours: officeHours).consumed(
        from: monday, to: tuesday, calendar: utc),
      8 * 3600 + 0.5 * 16 * 3600)

    // Monday at 1, Tuesday at 0.5, and a shift from 22:00 to 02:00 with nothing outside it.
    let lateShift = PaceProfile(
      days: DayWeights(values: [0, 1, 0.5, 1, 1, 1, 0]),
      hours: WorkingHours(start: 22, end: 2, outside: 0))
    expectEqual(
      "a range across midnight counts its small hours at the next day's weight",
      lateShift.consumed(
        from: date("2026-09-14T12:00:00Z"), to: date("2026-09-15T12:00:00Z"), calendar: utc),
      2 * 3600 + 0.5 * 2 * 3600)

    // 02:00 does not exist on 2026-03-29 in Paris, and happens twice on 2026-10-25.
    expectEqual(
      "a start hour the spring change skips begins at 03:00",
      PaceProfile(days: .even, hours: WorkingHours(start: 2, end: 12, outside: 0)).consumed(
        from: parisDate(2026, 3, 29, 0), to: parisDate(2026, 3, 30, 0), calendar: paris),
      9 * 3600)
    expectEqual(
      "and the autumn change's repeated hour is worked twice",
      PaceProfile(days: .even, hours: WorkingHours(start: 1, end: 4, outside: 0)).consumed(
        from: parisDate(2026, 10, 25, 0), to: parisDate(2026, 10, 26, 0), calendar: paris),
      4 * 3600)

    expectEqual(
      "the inverse steps over a night weighted to nothing",
      PaceProfile(days: .even, hours: WorkingHours(start: 9, end: 17, outside: 0)).date(
        reaching: 2 * 3600, from: date("2026-09-14T16:00:00Z"),
        limit: date("2026-09-21T00:00:00Z"), calendar: utc),
      date("2026-09-15T10:00:00Z"))
    expectEqual(
      "boundaries fall at both ends of the working hours and at midnight",
      PaceProfile(days: .even, hours: officeHours).boundaries(
        from: monday, to: tuesday, calendar: utc),
      [date("2026-09-14T09:00:00Z"), date("2026-09-14T17:00:00Z"), tuesday])
    expectEqual(
      "and only at midnight when every hour counts the same",
      PaceProfile.even.boundaries(from: monday, to: tuesday, calendar: utc), [tuesday])

    check("the default counts every hour the same", WorkingHours.flat.isFlat)
    check(
      "so does a range that starts where it ends",
      WorkingHours(start: 9, end: 9, outside: 0).isFlat)
    check("anything unparseable is the default", WorkingHours(stored: "9,x") == .flat)
    expectEqual("a stored range round-trips", WorkingHours(stored: "9,20,10").stored, "9,20,10")
    expectEqual(
      "and is clamped on the way in", WorkingHours(stored: "-3,30,150").stored, "0,23,100")
  }

  // MARK: - SessionOrder

  static func sessionOrder() {
    section("SessionOrder")
    let base = date("2026-09-14T10:00:00Z")

    // Collisions on every key but the id, and activity inside one bucket.
    var items: [FakeItem] = []
    for index in 0..<24 {
      // Two checkouts share the folder name "api", as `~/work/api` and `~/oss/api` do.
      let path = ["/work/api", "/oss/api", "/work/web"][index % 3]
      items.append(
        FakeItem(
          id: "s\(index)",
          displayName: ["api", "Api", "web", "armada-2", "armada-10"][index % 5],
          projectName: (path as NSString).lastPathComponent,
          projectPath: path,
          startedAt: index % 4 == 0 ? nil : base.addingTimeInterval(Double(index % 3) * 60),
          lastActivity: base.addingTimeInterval(Double(index % 5) * 20),
          stateKey: ["waiting", "working", "idle"][index % 3],
          stateLabel: ["Waiting", "Working", "Idle"][index % 3],
          stateRank: index % 3,
          contextTokens: index % 2 == 0 ? index * 1_000 : nil))
    }

    var generator = SplitMix(seed: 7)
    for sort in SessionSort.allCases {
      let reference = SessionOrder.sorted(items, by: sort).map(\.id)
      var total = true
      for _ in 0..<20 {
        if SessionOrder.sorted(items.shuffled(using: &generator), by: sort).map(\.id) != reference {
          total = false
        }
      }
      check("sorting by \(sort.rawValue) is a total order", total)
    }
    for grouping in SessionGrouping.allCases {
      func layout(_ input: [FakeItem]) -> [String] {
        SessionOrder.arrange(input, sort: .activity, grouping: grouping).map {
          "\($0.id):" + $0.items.map(\.id).joined(separator: ",")
        }
      }
      let reference = layout(items)
      let stable = (0..<20).allSatisfy { _ in layout(items.shuffled(using: &generator)) == reference
      }
      check("grouping by \(grouping.rawValue) is the same from any input order", stable)
    }

    let quiet = FakeItem(
      id: "quiet", startedAt: base.addingTimeInterval(-600),
      lastActivity: base.addingTimeInterval(50))
    let fresh = FakeItem(
      id: "fresh", startedAt: base.addingTimeInterval(-300),
      lastActivity: base.addingTimeInterval(10))
    let latest = FakeItem(
      id: "latest", startedAt: base.addingTimeInterval(-900),
      lastActivity: base.addingTimeInterval(65))
    expectEqual(
      "activity inside one minute falls back to newest started, so rows hold still",
      SessionOrder.sorted([quiet, fresh, latest], by: .activity).map(\.id),
      ["latest", "fresh", "quiet"])

    expectEqual(
      "names compare numerically, armada-2 before armada-10",
      SessionOrder.sorted(
        [FakeItem(id: "b", displayName: "armada-10"), FakeItem(id: "a", displayName: "armada-2")],
        by: .name
      ).map(\.displayName),
      ["armada-2", "armada-10"])

    let byProject = SessionOrder.sorted(items, by: .project).map(\.projectPath)
    let apis = byProject.filter { $0.hasSuffix("/api") }
    check(
      "two checkouts sharing a folder name stay contiguous",
      Array(byProject.prefix(apis.count)) == apis
        && apis == apis.sorted()
        && Set(apis).count == 2)

    let projectGroups = SessionOrder.group(items, by: .project)
    expectEqual(
      "project sections run by title, then path",
      projectGroups.map(\.id), ["/oss/api", "/work/api", "/work/web"])
    expectEqual(
      "state sections run by triage rank",
      SessionOrder.group(items, by: .state).map(\.id), ["waiting", "working", "idle"])
    let flat = SessionOrder.group(items, by: .none)
    check(
      "no grouping is one group holding everything", flat.count == 1 && flat[0].items.count == 24)
    check(
      "a section with no readings totals nil, not zero",
      SessionGroup(id: "x", title: "x", subtitle: nil, items: [FakeItem(id: "n")]).contextTokens
        == nil)
  }

  // MARK: - Changelog

  static func changelog() {
    section("Changelog.isVersion")
    check("1.10.0 is newer than 1.9.0", Changelog.isVersion("1.10.0", newerThan: "1.9.0"))
    check("and not the other way round", !Changelog.isVersion("1.9.0", newerThan: "1.10.0"))
    check("a version is not newer than itself", !Changelog.isVersion("1.0.0", newerThan: "1.0.0"))
    check(
      "a missing component counts as zero",
      !Changelog.isVersion("1.0", newerThan: "1.0.0")
        && Changelog.isVersion("1.0.1", newerThan: "1.0"))
    check("something unparseable is not newer", !Changelog.isVersion("next", newerThan: "0.0.1"))
  }

  // MARK: - HostWindow

  static func hostWindow() {
    section("HostWindow.mentions")
    check(
      "a folder named as a word of its own",
      HostWindow.mentions("Menubar icon halo border — armada — Skitrust", "armada"))
    check("inside brackets", HostWindow.mentions("[armada] main", "armada"))
    check("as the whole title", HostWindow.mentions("armada", "armada"))
    check("not as the stem of a longer folder", !HostWindow.mentions("armada-old — Code", "armada"))
    check("not as a file name", !HostWindow.mentions("armada.ts — web", "armada"))
    check(
      "not inside a word",
      !HostWindow.mentions("armadas", "armada") && !HostWindow.mentions("my_armada", "armada"))
    check(
      "a later whole-word mention still counts",
      HostWindow.mentions("armada-old, then armada", "armada"))
    check("an empty folder matches nothing", !HostWindow.mentions("anything", ""))

    // The names are VS Code's own, read off live tabs on 2026-09-15.
    section("HostWindow.tabLabel")
    check(
      "a short title, with the editor group after it",
      HostWindow.tabLabel(
        "Settings sidebar reorder, Editor Group 1", names: "Settings sidebar reorder"))
    check(
      "a short title, with nothing after it",
      HostWindow.tabLabel("iPadOS support", names: "iPadOS support"))
    check(
      "a long title, cut at an ellipsis",
      HostWindow.tabLabel(
        "Session list popover but…, Editor Group 1",
        names: "Session list popover button and ordering"))
    check(
      "a cut that keeps the space before the ellipsis",
      HostWindow.tabLabel(
        "Armada supervisor agent …", names: "Armada supervisor agent architecture"))
    check(
      "a title with commas of its own",
      HostWindow.tabLabel(
        "Talk to Armada: a shortcut, a spoken question, Editor Group 2",
        names: "Talk to Armada: a shortcut, a spoken question"))
    check(
      "not a longer tab for a shorter title",
      !HostWindow.tabLabel("Settings sidebar reorder, Editor Group 1", names: "Settings sidebar"))
    check(
      "not a tab shown in full for a longer title",
      !HostWindow.tabLabel("iPadOS support", names: "iPadOS support for balise"))
    check(
      "not a cut that is the whole title",
      !HostWindow.tabLabel("Session list popover but…", names: "Session list popover but"))
    check(
      "not a cut that differs",
      !HostWindow.tabLabel("Session list popover but…", names: "Session sort menu and grouping"))
    check("an empty title matches nothing", !HostWindow.tabLabel("", names: ""))

    section("HostWindow.grantName")
    check(
      "macOS 26 still calls it Accessibility",
      HostWindow.grantName(
        on: OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0))
        == "Accessibility")
    check(
      "macOS 27 calls it Device Control and Data Access",
      HostWindow.grantName(
        on: OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
        == "Device Control and Data Access")
  }

  // MARK: - CodexRollout

  static func panelVisibility() {
    section("PanelVisibility")
    let claude = "/Users/me/.claude"
    let grok = "/Users/me/.grok"
    let hidden = PanelVisibility.setting(grok, shown: false, in: "")
    check(
      "hiding stores the id, and nothing else is hidden",
      PanelVisibility.hidden(stored: hidden) == [grok])
    check(
      "hiding twice stores it once",
      PanelVisibility.setting(grok, shown: false, in: hidden) == hidden)
    let both = PanelVisibility.setting(claude, shown: false, in: hidden)
    check(
      "showing one again leaves the other hidden",
      PanelVisibility.hidden(stored: PanelVisibility.setting(grok, shown: true, in: both))
        == [claude])
    check("nothing stored hides nothing", PanelVisibility.hidden(stored: "").isEmpty)

    section("MenuBarBuilds")
    let quiet = MenuBarBuilds(running: 0, waiting: 0)
    check("an empty queue draws nothing and says nothing", quiet.isEmpty && quiet.spoken == nil)
    let mixed = MenuBarBuilds(running: 2, waiting: 1)
    check(
      "two running and one waiting draw two dots and a ring, no plus",
      mixed.filled == 2 && mixed.rings == 1 && !mixed.overflows)
    check("and say so", mixed.spoken == "2 builds running, 1 waiting")
    check(
      "one waiting alone is singular",
      MenuBarBuilds(running: 0, waiting: 1).spoken == "1 build waiting")
    let full = MenuBarBuilds(running: 2, waiting: 7)
    check(
      "past five marks the rings stop and a plus follows",
      full.filled == 2 && full.rings == 3 && full.overflows)
    let busy = MenuBarBuilds(running: 8, waiting: 3)
    check(
      "running builds take the row first", busy.filled == 5 && busy.rings == 0 && busy.overflows)
    check(
      "exactly five marks is no overflow",
      !MenuBarBuilds(running: 3, waiting: 2).overflows)
    check(
      "the cache key tells apart rows that draw differently, and only those",
      full.marksKey != mixed.marksKey
        && MenuBarBuilds(running: 2, waiting: 7).marksKey
          == MenuBarBuilds(running: 2, waiting: 9).marksKey
    )

    section("MenuBarHalo with Grok")
    check(
      "a working Grok session lights the default halo",
      MenuBarHalo.working.isLit(
        claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
        grokWorking: 1))
    check(
      "an idle open Grok session lights only the widest rung",
      !MenuBarHalo.blocked.isLit(
        claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
        grokAwaitingInput: 1)
        && MenuBarHalo.waiting.isLit(
          claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
          grokAwaitingInput: 1)
    )

    section("MenuBarHalo with Antigravity")
    check(
      "a working Antigravity session lights the default halo",
      MenuBarHalo.working.isLit(
        claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
        antigravityWorking: 1))
    check(
      "an idle open Antigravity session lights only the widest rung, as Grok's does",
      !MenuBarHalo.blocked.isLit(
        claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
        antigravityAwaitingInput: 1)
        && MenuBarHalo.waiting.isLit(
          claudeWorking: 0, claudeBlocked: 0, codexWorking: 0, codexAwaitingInput: 0,
          antigravityAwaitingInput: 1)
    )
  }

  static func keepAwake() {
    section("KeepAwake")
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    func working(
      claude: Int = 0, toolCalls: [Date?] = [], codex: Int = 0, grok: Int = 0,
      antigravity: Int = 0
    ) -> Bool {
      KeepAwake.isWorking(
        claudeWriting: claude, claudeToolCalls: toolCalls, codexWorking: codex,
        grokWorking: grok, antigravityWorking: antigravity, now: now)
    }
    check("nothing working holds nothing", !working())
    check("a writing Claude session holds", working(claude: 1))
    check("a working Codex session holds", working(codex: 1))
    check("a working Grok session holds", working(grok: 1))
    check("a working Antigravity session holds", working(antigravity: 1))
    check("a tool call from five minutes ago holds", working(toolCalls: [now - 5 * 60]))
    check(
      "a tool call past the cap does not",
      !working(toolCalls: [now - KeepAwake.toolCallCap - 1]))
    check("an undated tool call does not", !working(toolCalls: [nil]))
    check(
      "one fresh tool call among stale ones holds",
      working(toolCalls: [nil, now - 2 * KeepAwake.toolCallCap, now - 60]))
    func options(_ system: KeepAwake, _ display: KeepAwake, working: Bool)
      -> ProcessInfo.ActivityOptions?
    {
      KeepAwake.options(system: system, display: display, working: working)
    }
    let mac: ProcessInfo.ActivityOptions = .idleSystemSleepDisabled
    let both: ProcessInfo.ActivityOptions = [.idleSystemSleepDisabled, .idleDisplaySleepDisabled]
    check("never/never takes no assertion", options(.never, .never, working: true) == nil)
    check(
      "while working holds nothing when idle", options(.whileWorking, .never, working: false) == nil
    )
    check("while working is caffeinate -i", options(.whileWorking, .never, working: true) == mac)
    check("always holds when idle", options(.always, .never, working: false) == mac)
    check("display while working adds -d", options(.never, .whileWorking, working: true) == both)
    check(
      "display while working falls back to the Mac's always",
      options(.always, .whileWorking, working: false) == mac)
    check("display always is -di even when idle", options(.never, .always, working: false) == both)

    func migrated(_ legacy: String?, preset: Bool = false) -> (KeepAwake, KeepAwake, Bool) {
      let suite = "armada.unitcheck.keepAwake"
      let defaults = UserDefaults(suiteName: suite)!
      defaults.removePersistentDomain(forName: suite)
      if let legacy { defaults.set(legacy, forKey: KeepAwake.legacyKey) }
      if preset { defaults.set(KeepAwake.always.rawValue, forKey: KeepAwake.displayKey) }
      KeepAwake.migrate(defaults)
      defer { defaults.removePersistentDomain(forName: suite) }
      return (
        KeepAwake.read(KeepAwake.systemKey, from: defaults),
        KeepAwake.read(KeepAwake.displayKey, from: defaults),
        defaults.object(forKey: KeepAwake.legacyKey) == nil
      )
    }
    check("legacy off migrates to never/never", migrated("off") == (.never, .never, true))
    check(
      "legacy system migrates to working/never",
      migrated("system") == (.whileWorking, .never, true))
    check(
      "legacy display migrates to working/working",
      migrated("display") == (.whileWorking, .whileWorking, true))
    check(
      "migration leaves new settings alone",
      migrated("display", preset: true) == (.never, .always, true))
    check("no legacy key is a no-op", migrated(nil) == (.never, .never, true))
  }

  static func grokFiles() {
    section("GrokFiles")
    // Shapes from grok 1.0.34, 2026-09-17. See docs/grok-sessions.md.
    let active = GrokFiles.activeSessions(
      Data(
        #"[{"session_id":"01A0AED0-C99B-7CD1-A1AC-B6FD20AC67A6","pid":1623,"cwd":"/work/cadence","opened_at":"2026-09-17T10:01:54.041918Z"},{"session_id":"x","pid":0}]"#
          .utf8))
    check(
      "active sessions keep a real pid, lowercase the id, and drop the rest",
      active == [
        GrokFiles.ActiveSession(
          sessionId: "01a0aed0-c99b-7cd1-a1ac-b6fd20ac67a6", pid: 1623, cwd: "/work/cadence")
      ])

    let summary = GrokFiles.summary(
      Data(
        #"{"info":{"id":"01a0af67-f521-75d2-b771-920a03e5fdf9","cwd":"/work/armada"},"session_summary":"","created_at":"2026-09-17T12:47:00.906515Z","last_active_at":"2026-09-17T12:47:11.224707Z","current_model_id":"grok-4.6","generated_title":"French Greeting"}"#
          .utf8))
    check(
      "a TUI summary gives its title, model, folder and six-digit dates",
      summary?.title == "French Greeting" && summary?.model == "grok-4.6"
        && summary?.projectName == "armada" && summary?.kind == nil
        && summary?.createdAt != nil && summary?.updatedAt != nil)
    let headless = GrokFiles.summary(
      Data(#"{"info":{"id":"a","cwd":"/w/p"},"session_summary":"","session_kind":"headless"}"#.utf8)
    )
    check(
      "an empty session_summary is no title, and headless is read",
      headless?.title == nil && headless?.kind == "headless")

    func tail(_ updates: [String]) -> GrokFiles.UpdatesTail {
      GrokFiles.updatesTail(
        Data(
          updates.map { #"{"timestamp":1789648307,"method":"m","params":{"update":\#($0)}}"# }
            .joined(separator: "\n").utf8), droppingFirstLine: false)
    }
    let prompt = #"{"sessionUpdate":"user_message_chunk"}"#
    let tool = #"{"sessionUpdate":"tool_call_update","status":"completed"}"#
    let stopHook = #"{"sessionUpdate":"hook_execution","event_name":"stop"}"#
    let completed = #"{"sessionUpdate":"turn_completed","stop_reason":"end_turn"}"#
    let endHook = #"{"sessionUpdate":"hook_execution","event_name":"session_end"}"#
    let background = #"{"sessionUpdate":"background_tasks","tasks":[]}"#
    let promptHook = #"{"sessionUpdate":"hook_execution","event_name":"user_prompt_submit"}"#
    check(
      "a tool call with no turn_completed is a running turn", tail([prompt, tool]).isTurnRunning)
    check(
      "hooks after turn_completed do not reopen the turn",
      !tail([prompt, tool, stopHook, completed, endHook, stopHook, background]).isTurnRunning)
    check(
      "a prompt hook after a finished turn opens the next",
      tail([prompt, completed, promptHook]).isTurnRunning)
    check(
      "another turn_ update also ends a turn",
      !tail([prompt, #"{"sessionUpdate":"turn_cancelled"}"#]).isTurnRunning)
    check(
      "the timestamp is epoch seconds",
      tail([prompt]).lastEventAt == Date(timeIntervalSince1970: 1_789_648_307))

    let usage = GrokFiles.usage(
      Data(
        #"{"sessionId":"a","session":{"totalTokens":72175,"costUsdTicks":196472400,"turnCount":2}}"#
          .utf8))
    check(
      "usage.json gives tokens, turns and dollars from ticks",
      usage?.totalTokens == 72175 && usage?.turnCount == 2
        && abs((usage?.costUSD ?? 0) - 0.01964724) < 1e-9)
    let context = GrokFiles.context(
      Data(#"{"turnCount":2,"contextTokensUsed":11790,"contextWindowTokens":500000}"#.utf8))
    expectEqual(
      "signals.json gives the context Grok measured", context,
      GrokFiles.Context(used: 11790, window: 500000))
    let billing =
      (try? JSONSerialization.jsonObject(
        with: Data(
          #"{"config":{"creditUsagePercent":13.4,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-09-15T21:25:12.584887+00:00","end":"2026-09-22T21:25:12.584887+00:00"},"onDemandCap":{"val":0},"isUnifiedBillingUser":true,"billingPeriodEnd":"2026-09-22T21:25:12.584887+00:00"},"subscription_tier":"X Premium"}"#
            .utf8))) as? [String: Any] ?? [:]
    let limits = GrokFiles.limits(billing, observedAt: Date(timeIntervalSince1970: 0))
    check(
      "the billing answer is a weekly window with its reset and tier",
      limits?.utilization == 13 && limits?.length == .sevenDay && limits?.tier == "X Premium"
        && limits?.resetsAt == UsageSnapshot.parseTimestamp("2026-09-22T21:25:12.584887+00:00")
        && limits?.asSnapshot.sevenDay?.utilization == 13 && limits?.asSnapshot.fiveHour == nil)
    check(
      "and says it came from Grok Build, not from Claude Code",
      limits?.asSnapshot.source == .grok)
    let fresh = GrokFiles.limits(
      ["config": ["currentPeriod": ["type": "USAGE_PERIOD_TYPE_WEEKLY"]]], observedAt: .now)
    check(
      "a fresh Grok period starts at zero", fresh?.utilization == 0 && fresh?.period == "weekly")
    let monthly = GrokFiles.limits(
      [
        "config": [
          "creditUsagePercent": 40, "currentPeriod": ["type": "USAGE_PERIOD_TYPE_MONTHLY"],
        ]
      ],
      observedAt: .now)
    check(
      "a monthly allowance has no weekly window to pace",
      monthly?.period == "monthly" && monthly?.length == nil && monthly?.window(.sevenDay) == nil)
    check(
      "no credit percentage is no reading",
      GrokFiles.limits(["config": [:]], observedAt: .now) == nil)
    let accountUsage = GrokFiles.limits(
      [
        "kind": "planUsage", "plan": "Premium", "period": "weekly",
        "usedPercent": 6.673889490790899, "resetsAtMs": 1_798_493_789_463,
        "onDemand": ["mode": "unlimited", "usedCents": 0], "partialFailure": NSNull(),
      ],
      observedAt: .now)
    check(
      "grok 2's account usage is the same weekly window",
      accountUsage?.utilization == 7 && accountUsage?.length == .sevenDay
        && accountUsage?.tier == "Premium"
        && abs((accountUsage?.resetsAt?.timeIntervalSince1970 ?? 0) - 1_798_493_789.463) < 0.001)
    check(
      "an account billed by API key has no allowance to read",
      GrokFiles.limits(["kind": "apiKey"], observedAt: .now) == nil)
    let reset = GrokFiles.limits(
      [
        "config": [
          "currentPeriod": [
            "type": "USAGE_PERIOD_TYPE_WEEKLY", "start": "2026-11-30T21:36:29.463+00:00",
            "end": "2026-12-07T21:36:29.463+00:00",
          ],
          "isUnifiedBillingUser": true, "billingPeriodEnd": "2026-12-07T21:36:29.463+00:00",
        ],
        "subscription_tier": "SuperGrok",
      ],
      observedAt: .now)
    check(
      "just after a reset grok leaves the percentage out, and that is 0 %, not no reading",
      reset?.utilization == 0 && reset?.length == .sevenDay && reset?.tier == "SuperGrok"
        && reset?.resetsAt == UsageSnapshot.parseTimestamp("2026-12-07T21:36:29.463+00:00"))
    check(
      "session directories are UUIDs",
      GrokFiles.isSessionId("01a0af59-ee50-7b73-a473-2f2bcf56012e")
        && !GrokFiles.isSessionId("session_search.sqlite"))
  }

  static func antigravityFiles() {
    section("AntigravityFiles")
    // `agy`'s flags, 1.5.18: `--conversation=<id>` resumes, `-i` opens the TUI on a prompt.
    expectEqual(
      "a resume names the conversation in one word",
      AntigravityLaunch.arguments(start: .resume("abc"), model: nil, prompt: nil),
      ["--conversation=abc"])
    expectEqual(
      "a fresh start takes the model as one word",
      AntigravityLaunch.arguments(start: .fresh, model: "m", prompt: nil), ["--model=m"])
    expectEqual(
      "a prompt goes through -i, so the TUI stays open",
      AntigravityLaunch.arguments(start: .fresh, model: nil, prompt: "p"), ["-i", "p"])
    expectEqual(
      "the model comes before the prompt",
      AntigravityLaunch.arguments(start: .fresh, model: "m", prompt: "p"),
      ["--model=m", "-i", "p"])
    expectEqual(
      "a fresh start with nothing else has no arguments",
      AntigravityLaunch.arguments(start: .fresh, model: nil, prompt: nil), [])
    // Review Focus 5: a close or focus reaches only the `agy` a scan saw, not a reused pid.
    let scanned = Date(timeIntervalSince1970: 1_800_000_000)
    check(
      "a start 10 s away from the scan's is another process",
      !AntigravityPresence.startMatches(claimed: scanned, actual: scanned.addingTimeInterval(10)))
    check(
      "a pid the kernel no longer knows matches nothing",
      !AntigravityPresence.startMatches(claimed: scanned, actual: nil))
    check(
      "a start 1 s away is the same process",
      AntigravityPresence.startMatches(claimed: scanned, actual: scanned.addingTimeInterval(1)))
    // Shapes from the Antigravity CLI 1.5.18, 2026-11-27. See docs/antigravity-sessions.md.
    let parsed = AntigravityFiles.date("2026-11-27 07:56:39.575551+00:00")
    let expected = utc.date(
      from: DateComponents(year: 2026, month: 11, day: 27, hour: 7, minute: 56, second: 39))!
      .addingTimeInterval(0.575551)
    check(
      "a summary time has six fractional digits and a spaced offset",
      close(parsed?.timeIntervalSince1970, expected.timeIntervalSince1970, within: 0.001))
    check(
      "a time without a fraction is read too",
      AntigravityFiles.date("2026-11-27 07:56:32+00:00") != nil)
    check("anything else is no time", AntigravityFiles.date("x") == nil)

    expectEqual(
      "the folder is the first file URL, percent-decoded",
      AntigravityFiles.cwd(workspaceURIs: #"["file:///private/tmp/a%20b/ws"]"#),
      "/private/tmp/a b/ws")
    expectEqual("no workspace is no folder", AntigravityFiles.cwd(workspaceURIs: "[]"), "")

    let directory = FileManager.default.temporaryDirectory.appending(
      // A space, `%`, `#` and `?`: the immutable open passes the path as a URI.
      path: "armada-unit-agy %#? \(ProcessInfo.processInfo.processIdentifier)",
      directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let database = directory.appending(path: "conversation_summaries.db")
    var db: OpaquePointer?
    sqlite3_open(database.path(percentEncoded: false), &db)
    // The real schema, and the three measured rows with the second caught mid-turn. In WAL
    // mode, as `agy` keeps it: closing the last connection checkpoints and removes the `-wal`
    // and `-shm`, which is how the file sits once no `agy` has it open.
    sqlite3_exec(
      db,
      #"""
      PRAGMA journal_mode=WAL;
      CREATE TABLE `conversation_summaries` (`conversation_id` text,`title` text NOT NULL DEFAULT "",`preview` text NOT NULL DEFAULT "",`step_count` integer NOT NULL DEFAULT 0,`last_modified_time` datetime NOT NULL,`workspace_uris` text NOT NULL,`status` text NOT NULL DEFAULT "",`source` text NOT NULL DEFAULT "",`project_id` text NOT NULL DEFAULT "",`agent_name` text NOT NULL DEFAULT "",`parent_conversation_id` text NOT NULL DEFAULT "",`nesting_depth` integer NOT NULL DEFAULT 0,`battle_id` text NOT NULL DEFAULT "",`winning_conversation_id` text NOT NULL DEFAULT "",`not_fully_idle` numeric NOT NULL DEFAULT false,`killed` numeric NOT NULL DEFAULT false,`last_user_input_time` datetime NOT NULL,`last_user_input_step_index` integer NOT NULL DEFAULT -1,`app_data_dir` text NOT NULL DEFAULT "",`raw_summary` blob,`group_id` text NOT NULL DEFAULT "",PRIMARY KEY (`conversation_id`));
      INSERT INTO conversation_summaries (conversation_id, title, preview, step_count, last_modified_time, workspace_uris, status, last_user_input_time) VALUES
      ('657374e8-d811-4cd7-bbf5-b41c297de8f4', '', 'Read README.md and tell me its content in one line.', 4, '2026-11-27 07:56:39.575551+00:00', '["file:///private/tmp/agyprobe/ws"]', 'CASCADE_RUN_STATUS_IDLE', '2026-11-27 07:56:32.799469+00:00'),
      ('33a760cd-88ed-464b-8f42-2051d73812ab', '', 'Say hi in one word.', 2, '2026-11-27 07:57:16.601741+00:00', '["file:///private/tmp/agyprobe/ws"]', 'CASCADE_RUN_STATUS_RUNNING', '2026-11-27 07:57:09.810133+00:00'),
      ('7bde737a-d7cc-400a-b7e0-3e628f0611d5', 'Run Command Probe Ok', 'Run Command Probe Ok', 4, '2026-11-27 07:57:49.028972+00:00', '', 'CASCADE_RUN_STATUS_IDLE', '2026-11-27 07:57:45.838986+00:00');
      """#, nil, nil, nil)
    // Apple's SQLite keeps the `-wal` after the last close unless told not to; `agy`'s does not.
    var persistWAL: Int32 = 0
    sqlite3_file_control(db, "main", SQLITE_FCNTL_PERSIST_WAL, &persistWAL)
    sqlite3_close(db)
    let all = AntigravityFiles.summaries(databaseAt: database, since: .distantPast) ?? []
    expectEqual(
      "reading the database leaves no -wal or -shm beside it",
      (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))?
        .sorted(), ["conversation_summaries.db"])
    let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    expectEqual("every row is read", all.count, 3)
    let headless = byId["657374e8-d811-4cd7-bbf5-b41c297de8f4"]
    check(
      "a headless row has no title, its prompt as preview, and its folder",
      headless?.title == nil
        && headless?.preview == "Read README.md and tell me its content in one line."
        && headless?.cwd == "/private/tmp/agyprobe/ws" && headless?.projectName == "ws"
        && headless?.stepCount == 4 && headless?.isRunning == false
        && headless?.lastUserInput != nil && headless?.parentId == nil)
    check(
      "a RUNNING row is running",
      byId["33a760cd-88ed-464b-8f42-2051d73812ab"]?.isRunning == true)
    let titled = byId["7bde737a-d7cc-400a-b7e0-3e628f0611d5"]
    check(
      "a TUI row keeps its title, and no workspace is no folder",
      titled?.title == "Run Command Probe Ok" && titled?.cwd == ""
        && titled?.projectName == "Unknown folder")
    expectEqual(
      "rows modified before since are left out",
      Set(
        AntigravityFiles.summaries(
          databaseAt: database, since: AntigravityFiles.date("2026-11-27 07:57:00+00:00")!
        )?.map(\.id) ?? []),
      ["33a760cd-88ed-464b-8f42-2051d73812ab", "7bde737a-d7cc-400a-b7e0-3e628f0611d5"])
    check(
      "a missing database is no rows",
      AntigravityFiles.summaries(
        databaseAt: directory.appending(path: "missing.db"), since: .distantPast
      )?.isEmpty == true)
    let garbage = directory.appending(path: "garbage.db")
    try? Data("not a database".utf8).write(to: garbage)
    check(
      "one that cannot be read is no answer, not no rows",
      AntigravityFiles.summaries(databaseAt: garbage, since: .distantPast) == nil)
    try? FileManager.default.removeItem(at: garbage)

    let transcript = [
      #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-11-27T07:56:32Z","content":"<USER_REQUEST>\nRead README.md and tell me its content in one line.\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nThe current local time is: 2026-11-27T08:56:32+01:00.\n</ADDITIONAL_METADATA>\n<USER_SETTINGS_CHANGE>\nThe user changed setting `Model Selection` from None to Gemini 4 Hydrogen (High).\n</USER_SETTINGS_CHANGE>"}"#,
      #"{"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-11-27T07:56:32Z","model":"gemini-4-hydrogen-high","input_tokens":11635,"cache_read_tokens":0,"output_tokens":168,"tool_calls":[{"name":"read_file","args":{"Path":"\"/private/tmp/agyprobe/ws/README.md\""}}]}"#,
      #"{"step_index":2,"source":"MODEL","type":"GENERIC","status":"ERROR","error":"tool call denied by pre-tool hook: ","created_at":"2026-11-27T07:56:34Z","content":"Created At: 2026-11-27T08:56:34+01:00\nCompleted At: 2026-11-27T08:56:35+01:00\nEncountered error in step execution: tool call denied by pre-tool hook: "}"#,
      #"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-11-27T07:56:35Z","model":"gemini-4-hydrogen-high","input_tokens":2251,"cache_read_tokens":9586,"output_tokens":747,"content":"I am blocked from reading README.md.","thinking":"Halting execution."}"#,
    ]
    let whole = ndjson(transcript)
    let delta = AntigravityFiles.transcriptDelta(whole)
    check(
      "a transcript counts its steps and adds its tokens",
      delta.steps == 4 && delta.inputTokens == 11635 + 2251 && delta.outputTokens == 168 + 747
        && delta.cacheReadTokens == 9586)
    check(
      "and gives the model, the prompt and the last step's time",
      delta.model == "gemini-4-hydrogen-high"
        && delta.lastPrompt == "Read README.md and tell me its content in one line."
        && delta.lastStepAt == UsageSnapshot.parseTimestamp("2026-11-27T07:56:35Z"))
    expectEqual("every whole line is consumed", delta.consumed, whole.count)
    let cut = AntigravityFiles.transcriptDelta(
      whole + Data(#"{"step_index":4,"source":"MODEL","type":"PLANNER_RESPONSE","input_t"#.utf8))
    expectEqual(
      "a line cut mid-write is neither counted nor consumed", cut, delta)
    expectEqual(
      "nothing whole is nothing", AntigravityFiles.transcriptDelta(Data(#"{"step"#.utf8)),
      AntigravityFiles.TranscriptDelta(
        consumed: 0, steps: 0, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, model: nil,
        lastStepAt: nil, lastPrompt: nil))

    expectEqual(
      "the prompt is the text inside USER_REQUEST, without the metadata",
      AntigravityFiles.promptText(
        "<USER_REQUEST>\n  Say hi.\n</USER_REQUEST>\n<ADDITIONAL_METADATA>\nlocal time\n</ADDITIONAL_METADATA>"
      ), "Say hi.")
    expectEqual(
      "a prompt with no wrapper is kept whole", AntigravityFiles.promptText("  plain \n"), "plain")

    let presence = "/Users/x/.gemini/antigravity-cli/presence"
    expectEqual(
      "a lock in the presence folder names its conversation, lowercased",
      AntigravityPresence.conversationId(
        lockPath: presence + "/33A760CD-88ED-464B-8F42-2051D73812AB.lock", presenceDir: presence),
      "33a760cd-88ed-464b-8f42-2051d73812ab")
    let uuid = "33a760cd-88ed-464b-8f42-2051d73812ab"
    check(
      "a resolved lock path matches the resolved folder",
      AntigravityPresence.conversationId(
        lockPath: "/private/tmp/p/\(uuid).lock", presenceDir: "/private/tmp/p") == uuid)
    check(
      "an unresolved one does not",
      AntigravityPresence.conversationId(
        lockPath: "/tmp/p/\(uuid).lock", presenceDir: "/private/tmp/p") == nil)
    check(
      "a name that is not a UUID is no conversation",
      AntigravityPresence.conversationId(
        lockPath: "/private/tmp/p/settings.lock", presenceDir: "/private/tmp/p") == nil)
    check(
      "nor is a lock in another folder, or below this one",
      AntigravityPresence.conversationId(
        lockPath: "/private/tmp/q/\(uuid).lock", presenceDir: "/private/tmp/p") == nil
        && AntigravityPresence.conversationId(
          lockPath: "/private/tmp/p/sub/\(uuid).lock", presenceDir: "/private/tmp/p") == nil
    )
    check(
      "nor a lock being written",
      AntigravityPresence.conversationId(
        lockPath: "/private/tmp/p/\(uuid).lock.tmp", presenceDir: "/private/tmp/p") == nil)

    let holder = AntigravityPresence.Holder(pid: 26944, startedAt: .distantPast)
    let running = byId["33a760cd-88ed-464b-8f42-2051d73812ab"]
    let idle = byId["657374e8-d811-4cd7-bbf5-b41c297de8f4"]
    expectEqual(
      "a RUNNING row nobody holds is a crashed agy, so ended",
      AntigravitySessionState.of(holder: nil, summary: running), .ended)
    expectEqual(
      "a held RUNNING row is working", AntigravitySessionState.of(holder: holder, summary: running),
      .working)
    expectEqual(
      "a held idle row awaits input", AntigravitySessionState.of(holder: holder, summary: idle),
      .awaitingInput)
    expectEqual(
      "and so does a held conversation with no row yet",
      AntigravitySessionState.of(holder: holder, summary: nil), .awaitingInput)

    // The scan's listing. `now` is a minute after the newest measured row.
    let now = AntigravityFiles.date("2026-11-27 07:58:49+00:00")!
    let stale = AntigravityFiles.Summary(
      id: "00000000-0000-4000-8000-000000000001", title: nil, preview: "Old.",
      cwd: "/work/old", status: "CASCADE_RUN_STATUS_IDLE", stepCount: 2,
      lastModified: now.addingTimeInterval(-13 * 3600), lastUserInput: nil, parentId: nil)
    let staleHeld = AntigravityFiles.Summary(
      id: "00000000-0000-4000-8000-000000000002", title: nil, preview: "Old, open.",
      cwd: "/work/open", status: "CASCADE_RUN_STATUS_IDLE", stepCount: 2,
      lastModified: now.addingTimeInterval(-13 * 3600), lastUserInput: nil, parentId: nil)
    let unprompted = "00000000-0000-4000-8000-000000000003"
    let orphan = "00000000-0000-4000-8000-000000000004"
    let merged = AntigravityFiles.merge(
      summaries: all + [stale, staleHeld],
      holders: [unprompted: holder, orphan: holder, staleHeld.id: holder],
      lastConversations: [
        "/work/tui": unprompted, "/private/tmp/agyprobe/ws": "7bde737a-d7cc-400a-b7e0-3e628f0611d5",
      ],
      now: now)
    let listed = Dictionary(merged.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    expectEqual("each id is listed once", merged.count, listed.count)
    check(
      "a held id with no row is kept, its folder from last_conversations.json",
      listed[unprompted]?.summary == nil && listed[unprompted]?.holder == holder
        && listed[unprompted]?.cwd == "/work/tui")
    check(
      "and with no folder when last_conversations.json does not name it",
      listed[orphan]?.summary == nil && listed[orphan]?.cwd == "")
    check("an unheld row older than 12 h is dropped", listed[stale.id] == nil)
    check(
      "a held row older than 12 h is kept",
      listed[staleHeld.id]?.summary == staleHeld && listed[staleHeld.id]?.cwd == "/work/open")
    let recentIdle = listed["657374e8-d811-4cd7-bbf5-b41c297de8f4"]
    check(
      "an unheld row within 12 h is kept, and ended",
      recentIdle?.holder == nil && recentIdle?.cwd == "/private/tmp/agyprobe/ws"
        && AntigravitySessionState.of(holder: recentIdle?.holder, summary: recentIdle?.summary)
          == .ended
    )
    expectEqual(
      "a row with no workspace takes its folder from last_conversations.json",
      listed["7bde737a-d7cc-400a-b7e0-3e628f0611d5"]?.cwd, "/private/tmp/agyprobe/ws")

    // Finding 2 of the final review: the TUI conversation 7bde737a's row has no workspace, and
    // last_conversations.json names only each folder's newest conversation.
    let tui = "7bde737a-d7cc-400a-b7e0-3e628f0611d5"
    let tuiHolder = AntigravityPresence.Holder(
      pid: 27001, startedAt: .distantPast, cwd: "/private/tmp/agyprobe/tui")
    func folder(
      holder: AntigravityPresence.Holder?, last: [String: String], remembered: [String: String]
    ) -> String? {
      AntigravityFiles.merge(
        summaries: all, holders: holder.map { [tui: $0] } ?? [:], lastConversations: last,
        remembered: remembered, now: now
      ).first { $0.id == tui }?.cwd
    }
    let newer = ["/private/tmp/agyprobe/ws": "657374e8-d811-4cd7-bbf5-b41c297de8f4"]
    expectEqual(
      "the holder's working directory names a TUI conversation's folder",
      folder(holder: tuiHolder, last: newer, remembered: [:]), "/private/tmp/agyprobe/tui")
    expectEqual(
      "and comes before last_conversations.json and what an earlier scan found",
      folder(
        holder: tuiHolder, last: ["/work/last": tui], remembered: [tui: "/work/remembered"]),
      "/private/tmp/agyprobe/tui")
    expectEqual(
      "a row's own workspace comes before the holder's",
      AntigravityFiles.merge(
        summaries: all, holders: ["657374e8-d811-4cd7-bbf5-b41c297de8f4": tuiHolder],
        lastConversations: [:], now: now
      ).first { $0.id == "657374e8-d811-4cd7-bbf5-b41c297de8f4" }?.cwd,
      "/private/tmp/agyprobe/ws")
    expectEqual(
      "last_conversations.json comes before what an earlier scan found",
      folder(holder: nil, last: ["/work/last": tui], remembered: [tui: "/work/remembered"]),
      "/work/last")
    expectEqual(
      "once the TUI has exited and a newer conversation took its folder, the remembered one",
      folder(holder: nil, last: newer, remembered: [tui: "/private/tmp/agyprobe/tui"]),
      "/private/tmp/agyprobe/tui")
    expectEqual(
      "with none of them, no folder", folder(holder: nil, last: newer, remembered: [:]), "")
    check(
      "a holder whose directory the kernel withheld falls through to the rest",
      folder(
        holder: AntigravityPresence.Holder(pid: 27001, startedAt: .distantPast), last: [:],
        remembered: [tui: "/work/remembered"]) == "/work/remembered")
    expectEqual(
      "a process's working directory is read from the kernel",
      AntigravityPresence.workingDirectory(of: getpid()),
      realpath(FileManager.default.currentDirectoryPath, nil).map { resolved in
        defer { free(resolved) }
        return String(cString: resolved)
      })

    expectEqual(
      "last_conversations.json maps folders to conversations, lowercased",
      AntigravityFiles.lastConversations(
        Data(#"{"/work/a": "7BDE737A-D7CC-400A-B7E0-3E628F0611D5", "/work/b": 3}"#.utf8)),
      ["/work/a": "7bde737a-d7cc-400a-b7e0-3e628f0611d5"])
    expectEqual(
      "and anything else maps nothing", AntigravityFiles.lastConversations(Data("[]".utf8)), [:])

    // Measured `statusLine` payload from `agy` 1.5.18 (2026-11-27).
    let statusPayload = Data(
      #"""
      {
        "plan_tier": "Google AI Pro",
        "email": "dev@example.com",
        "quota": {
          "3p-5h": {"remaining_fraction": 1, "reset_time": "1970-01-01T00:00:00Z", "reset_in_seconds": 0},
          "3p-weekly": {"remaining_fraction": 0.42, "reset_time": "2026-12-03T09:00:00Z", "reset_in_seconds": 500000},
          "gemini-5h": {"remaining_fraction": 0.8578933, "reset_time": "2026-11-27T15:28:20Z", "reset_in_seconds": 16781},
          "gemini-weekly": {"remaining_fraction": 0.9644733, "reset_time": "2026-12-04T10:28:20Z", "reset_in_seconds": 603581},
          "disabled-5h": {"remaining_fraction": 0, "reset_time": "2026-11-27T15:28:20Z", "reset_in_seconds": 100, "disabled": true}
        }
      }
      """#.utf8)
    let agyLimits = AntigravityFiles.limits(statusPayload, observedAt: now)
    expectEqual(
      "quota buckets are ordered Gemini first, then Partner models, skipping disabled ones",
      agyLimits?.buckets.map(\.id), ["gemini-5h", "gemini-weekly", "3p-5h", "3p-weekly"])
    check(
      "remaining_fraction converts to spent %, and plan_tier is kept",
      agyLimits?.tier == "Google AI Pro"
        && agyLimits?.buckets[0].utilization == 14
        && agyLimits?.buckets[0].resetsAt == UsageSnapshot.parseTimestamp("2026-11-27T15:28:20Z")
        && agyLimits?.buckets[1].utilization == 4
        && agyLimits?.buckets[2].utilization == 0
        && agyLimits?.buckets[3].utilization == 58)
    check(
      "an untouched bucket at epoch 0 has no reset time, so it is not voided as rolled",
      agyLimits?.buckets[2].resetsAt == nil
        && agyLimits?.buckets[2].window.hasRolled(asOf: now) == false)
    check(
      "peakWindow picks the highest utilization per length, while primaryWindow stays on Gemini",
      agyLimits?.peakWindow(.fiveHour, at: now)?.utilization == 14
        && agyLimits?.peakWindow(.sevenDay, at: now)?.utilization == 58
        && agyLimits?.primaryWindow(.sevenDay)?.utilization == 4
        && agyLimits?.asSnapshot.sevenDay?.utilization == 4
        && agyLimits?.asSnapshot.source == .antigravity)
    expectEqual(
      "the pools the main windows leave out are the partner models'",
      agyLimits?.otherBuckets.map(\.id), ["3p-5h", "3p-weekly"])
    let afterFiveHour = UsageSnapshot.parseTimestamp("2026-11-27T18:00:00Z")!
    let rolledFiveHour = agyLimits?.peakWindow(.fiveHour, at: afterFiveHour)
    check(
      "a five-hour pool past its reset does not stay the peak over an untouched one",
      rolledFiveHour?.utilization == 0 && rolledFiveHour?.resetsAt == nil
        && agyLimits?.peakWindow(.sevenDay, at: afterFiveHour)?.utilization == 58)
    let overshadowed = AntigravityFiles.limits(
      Data(
        #"""
        {"quota":{
          "gemini-5h":{"remaining_fraction":0.2,"reset_time":"2026-11-27T12:00:00Z","reset_in_seconds":1},
          "3p-5h":{"remaining_fraction":0.6,"reset_time":"2026-11-27T20:00:00Z","reset_in_seconds":7200}}}
        """#.utf8), observedAt: now)
    let duringPartner = UsageSnapshot.parseTimestamp("2026-11-27T13:00:00Z")!
    let open = overshadowed?.peakWindow(.fiveHour, at: duringPartner)
    check(
      "peak follows the pool whose window is still open",
      open?.utilization == 40
        && open?.resetsAt == UsageSnapshot.parseTimestamp("2026-11-27T20:00:00Z"))
    let partnerOnly = AntigravityFiles.limits(
      Data(#"{"quota":{"3p-5h":{"remaining_fraction":0.5,"reset_in_seconds":300}}}"#.utf8),
      observedAt: now)
    check(
      "a pool that stands in for Gemini's is not listed twice",
      partnerOnly?.primaryWindow(.fiveHour)?.utilization == 50
        && partnerOnly?.otherBuckets.isEmpty == true)
    let bare = AntigravityFiles.limits(
      Data(
        #"{"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_in_seconds":300}}}"#.utf8),
      observedAt: now)
    check(
      "a later reading with no plan keeps the tier already known",
      bare?.tier == nil && bare?.keepingTier(from: agyLimits).tier == "Google AI Pro"
        && bare?.keepingTier(from: agyLimits).buckets.first?.utilization == 50)
    check(
      "window(length:model:) resolves each model group for MenuBarLimit",
      agyLimits?.window(length: .fiveHour, model: "Gemini", now: now)?.utilization == 14
        && agyLimits?.window(length: .sevenDay, model: "Partner models", now: now)?.utilization
          == 58
        && agyLimits?.window(length: .fiveHour, model: "Partner models", now: now)?.utilization
          == 0
    )
    check(
      "a payload with no quota is no reading",
      AntigravityFiles.limits(Data(#"{"agent_state":"authenticating"}"#.utf8), observedAt: now)
        == nil)
  }

  static func codexRollout() {
    section("CodexRollout")
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "armada-unit-\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    func write(_ name: String, _ text: String) -> URL {
      let url = directory.appending(path: name, directoryHint: .notDirectory)
      try? Data(text.utf8).write(to: url)
      return url
    }

    // A thread id is a UUIDv7, so it holds the moment it was made and with it the day folder
    // its rollout is filed under.
    let home = CodexHome(base: directory)
    let started = Date(timeIntervalSince1970: 1_790_000_000)
    let old = String(format: "%012llx", UInt64(1_790_000_000_000))
    let oldID = "\(old.prefix(8))-\(old.suffix(4))-7abc-8def-0123456789ab"
    let calendar = Calendar.current
    func dayFolder(_ date: Date) -> URL {
      let parts = calendar.dateComponents([.year, .month, .day], from: date)
      return home.sessionsDir.appending(
        path: String(format: "%04d/%02d/%02d", parts.year!, parts.month!, parts.day!),
        directoryHint: .isDirectory)
    }
    let later = started.addingTimeInterval(20 * 24 * 60 * 60)
    for day in [started, later] {
      try? FileManager.default.createDirectory(
        at: dayFolder(day), withIntermediateDirectories: true)
    }
    func paths(_ ids: [String]) -> [String] {
      home.dayDirectories(back: 7, holding: ids, from: later).map { $0.path(percentEncoded: false) }
    }
    let recent = dayFolder(later).path(percentEncoded: false)
    expectEqual("only the last days are listed", paths([]), [recent])
    expectEqual(
      "and the day an older open session started", paths([oldID]),
      [recent, dayFolder(started).path(percentEncoded: false)])
    expectEqual(
      "an id that is no UUIDv7 names no day",
      paths(["", "zzzz", "not-a-uuid", oldID.replacingOccurrences(of: "-7abc", with: "-4abc")]),
      [recent])

    let sessionID = "0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    let meta =
      #"{"timestamp":"2026-09-11T05:01:34.000Z","type":"session_meta","payload":{"id":"\#(sessionID)","cwd":"/work/armada","originator":"codex_cli_rs","cli_version":"0.40.0"}}"#
    let turn =
      #"{"timestamp":"2026-09-11T05:01:35.000Z","type":"turn_context","payload":{"model":"gpt-5-codex"}}"#

    let short = CodexRollout.meta(at: write("short.jsonl", meta + "\n" + turn))
    check(
      "a short file keeps its last line, and with it the model",
      short?.sessionId == sessionID && short?.model == "gpt-5-codex")
    check(
      "with a trailing newline as well",
      CodexRollout.meta(at: write("newline.jsonl", meta + "\n" + turn + "\n"))?.model
        == "gpt-5-codex")
    check(
      "a file that is only its session_meta is still a session",
      CodexRollout.meta(at: write("alone.jsonl", meta))?.cwd == "/work/armada")

    let message = String(repeating: "x", count: 1_000)
    var long = meta + "\n" + turn + "\n"
    while long.utf8.count < CodexRollout.headBytes + 4_096 {
      long +=
        #"{"timestamp":"2026-09-11T05:02:00.000Z","type":"event_msg","payload":{"type":"agent_message","message":"\#(message)"}}"#
        + "\n"
    }
    let longURL = write("long.jsonl", long)
    let truncated = CodexRollout.meta(at: longURL)
    check(
      "a file longer than the head read still parses its head",
      truncated?.model == "gpt-5-codex" && truncated?.startedAt != nil)
    expectEqual(
      "and its tail is read from the newest whole line",
      CodexRollout.tail(at: longURL)?.lastEventType, "agent_message")

    let refusedLines = """
      {"timestamp":"2026-11-27T13:22:26.806Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","plan_type":"plus","primary":{"used_percent":96.0,"window_minutes":300,"resets_at":1795798786},"secondary":{"used_percent":15.0,"window_minutes":10080,"resets_at":1796385586}}}}
      {"timestamp":"2026-11-27T13:28:25.814Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"premium","primary":null,"secondary":null,"plan_type":"plus"}}}
      {"timestamp":"2026-11-27T13:28:25.819Z","type":"event_msg","payload":{"type":"task_complete","error":{"message":"You’ve hit your usage limit.","codex_error_info":"usage_limit_exceeded"}}}
      """
    let refusedTail = CodexRollout.tail(at: write("refused.jsonl", refusedLines))
    check(
      "null premium token_count is skipped and usage_limit_exceeded is recorded",
      refusedTail?.rateLimits?.window(.fiveHour)?.utilization == 96
        && refusedTail?.refusalAt == UsageSnapshot.parseTimestamp("2026-11-27T13:28:25.819Z"))

    let corrected = refusedTail?.rateLimits?.corrected(
      by: refusedTail?.refusalAt, now: refusedTail?.refusalAt ?? .now)
    check(
      "a newer refusal overrides the active 5h window to 100% without touching 7d",
      corrected?.window(.fiveHour)?.utilization == 100
        && corrected?.window(.fiveHour)?.rejectedAt == refusedTail?.refusalAt
        && corrected?.window(.sevenDay)?.utilization == 15
        && corrected?.window(.sevenDay)?.rejectedAt == nil)

    // Both windows have rolled over since: the refusal no longer marks anything.
    let rolled = refusedTail?.rateLimits?.corrected(
      by: refusedTail?.refusalAt, now: Date(timeIntervalSince1970: 1_800_000_000))
    check(
      "a refusal is not kept on a window that has since reset",
      rolled?.window(.fiveHour)?.utilization == 96 && rolled?.window(.fiveHour)?.rejectedAt == nil
        && rolled?.window(.sevenDay)?.rejectedAt == nil)

    let refusalOnlyLines = """
      {"timestamp":"2026-11-27T16:30:45.244Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"premium","primary":null,"secondary":null,"plan_type":null}}}
      {"timestamp":"2026-11-27T16:30:45.255Z","type":"event_msg","payload":{"type":"task_complete","error":{"message":"You’ve hit your usage limit.","codex_error_info":"usage_limit_exceeded"}}}
      """
    let refusalOnlyTail = CodexRollout.tail(at: write("refusal-only.jsonl", refusalOnlyLines))
    check(
      "a rollout with only a failed turn still surfaces refusalAt",
      refusalOnlyTail?.rateLimits == nil
        && refusalOnlyTail?.refusalAt == UsageSnapshot.parseTimestamp("2026-11-27T16:30:45.255Z"))

    func counted(_ total: Int, _ second: Int, limits: String) -> String {
      #"{"timestamp":"2026-11-27T16:40:0\#(second).000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)}},"rate_limits":\#(limits)}}"#
    }
    let spent = #"{"primary":{"used_percent":96.0,"window_minutes":300,"resets_at":1795798786}}"#
    let unlimited = #"{"limit_id":"premium","primary":null,"secondary":null}"#
    let totals = CodexRollout.tail(
      at: write(
        "totals.jsonl",
        [counted(100, 1, limits: spent), counted(200, 2, limits: unlimited)]
          .joined(separator: "\n") + "\n"))
    check(
      "the newest token total stands when only an older event has limits",
      totals?.totalTokens == 200 && totals?.rateLimits?.window(.fiveHour)?.utilization == 96)

    let sevenDaySaturated = CodexRateLimits(
      primary: CodexWindow(
        usage: UsageWindow(utilization: 12, resetsAt: Date(timeIntervalSince1970: 1_795_798_786)),
        minutes: 300),
      secondary: CodexWindow(
        usage: UsageWindow(utilization: 98, resetsAt: Date(timeIntervalSince1970: 1_796_385_586)),
        minutes: 10080),
      planType: "plus",
      observedAt: Date(timeIntervalSince1970: 1_795_785_000))
    let sevenDayRefused = sevenDaySaturated.corrected(
      by: Date(timeIntervalSince1970: 1_795_786_000),
      now: Date(timeIntervalSince1970: 1_795_786_001))
    check(
      "when the weekly window is the exhausted one, refusal targets 7d",
      sevenDayRefused.window(.fiveHour)?.rejectedAt == nil
        && sevenDayRefused.window(.sevenDay)?.utilization == 100
        && sevenDayRefused.window(.sevenDay)?.rejectedAt != nil)
    check(
      "a stale refusal older than observedAt leaves limits untouched",
      sevenDaySaturated.corrected(by: Date(timeIntervalSince1970: 1_795_784_000)).window(.sevenDay)?
        .utilization == 98)
  }

  // MARK: - Projects

  static func projects() {
    section("ProjectPath")
    expectEqual(
      "a trailing slash is dropped", ProjectPath.normalize("/work/armada/"), "/work/armada")
    expectEqual("but the root keeps its only slash", ProjectPath.normalize("/"), "/")
    expectEqual(
      "dot segments are resolved without touching the disk",
      ProjectPath.normalize("/work/./armada/apps/.."), "/work/armada")

    check("a folder contains itself", ProjectPath.contains("/work/armada", "/work/armada"))
    check("and anything below it", ProjectPath.contains("/work/armada", "/work/armada/apps/apple"))
    check(
      "but not a sibling whose name starts the same way",
      !ProjectPath.contains("/work/armada", "/work/armada-old"))
    check(
      "whichever side carries a trailing slash",
      ProjectPath.contains("/work/armada/", "/work/armada")
        && ProjectPath.contains("/work/armada", "/work/armada/apps/"))
    check("the root contains everything", ProjectPath.contains("/", "/work"))

    let nested = [
      ProjectPath.Candidate(id: "outer", keys: ["/work/armada"]),
      ProjectPath.Candidate(id: "inner", keys: ["/work/armada/apps/website"]),
      ProjectPath.Candidate(id: "linked", keys: ["/Users/me/link", "/Volumes/data/real"]),
    ]
    expectEqual(
      "the deepest project wins",
      ProjectPath.deepest(for: "/work/armada/apps/website/src", in: nested), "inner")
    expectEqual(
      "whatever order the candidates come in",
      ProjectPath.deepest(for: "/work/armada/apps/website", in: Array(nested.reversed())), "inner")
    expectEqual(
      "a subfolder only the outer project holds is the outer one's",
      ProjectPath.deepest(for: "/work/armada/apps/apple", in: nested), "outer")
    expectEqual(
      "a worktree inside a repository counts for the repository",
      ProjectPath.deepest(for: "/work/armada/.claude/worktrees/feature", in: nested), "outer")
    expectEqual(
      "a second key, the resolved path, matches too",
      ProjectPath.deepest(for: "/Volumes/data/real/src", in: nested), "linked")
    expectEqual(
      "a folder outside every project has none",
      ProjectPath.deepest(for: "/work/other", in: nested), nil as String?)

    check("/tmp is temporary", ProjectPath.isTemporary("/tmp/scratch"))
    check(
      "and so is the /private/tmp it resolves to",
      ProjectPath.isTemporary("/private/tmp/claude-501/x/scratchpad"))
    check("a home folder is not", !ProjectPath.isTemporary("/Users/me/work"))

    section("ProjectsFile")
    let added = date("2026-09-14T13:00:00Z")
    let saved = [
      Project(
        id: "A", path: "/work/armada", name: nil, agent: .claude(accountID: "/Users/me/.claude"),
        addedAt: added),
      Project(
        id: "B", path: "/work/site", name: "Marketing", agent: .codex(homeID: "/Users/me/.codex"),
        addedAt: added),
      Project(
        id: "C", path: "/work/cadence", name: nil, agent: .grok(homeID: "/Users/me/.grok"),
        addedAt: added),
      Project(
        id: "D", path: "/work/orbit", name: nil, agent: .antigravity(homeID: "/h"),
        addedAt: added),
    ]
    let data = try? ProjectsFile.encode(saved)
    expectEqual("a list round-trips", data.flatMap { try? ProjectsFile.decode($0) }, saved)
    check(
      "with short keys and unescaped slashes, since people open this file",
      data.map { String(decoding: $0, as: UTF8.self).contains(#""p":"/work/armada""#) } == true)
    check(
      "a file from a newer build is refused rather than read as empty",
      (try? ProjectsFile.decode(Data(#"{"v":2,"projects":[]}"#.utf8))) == nil)
    expectEqual("an unnamed project is called after its folder", saved[0].displayName, "armada")
    expectEqual("a named one by its name", saved[1].displayName, "Marketing")
    check(
      "a Grok Build project is stored as grok",
      data.map { String(decoding: $0, as: UTF8.self).contains(#""g":"grok""#) } == true)
    check(
      "an Antigravity project is stored as antigravity",
      data.map { String(decoding: $0, as: UTF8.self).contains(#""g":"antigravity""#) } == true)
    expectEqual("and is labelled Antigravity", saved[3].agent.vendorName, "Antigravity")
  }

  // MARK: - Usage ledger

  static func claudeLine(
    id: String, model: String = "claude-opus-5", input: Int = 2, write: Int? = 100,
    read: Int? = 1_000, output: Int = 50, at: String = "2026-09-14T10:00:00.000Z",
    cwd: String = "/work/armada", session: String = "s1"
  ) -> String {
    var usage = #""input_tokens":\#(input),"output_tokens":\#(output)"#
    if let write { usage += #","cache_creation_input_tokens":\#(write)"# }
    if let read { usage += #","cache_read_input_tokens":\#(read)"# }
    return
      #"{"type":"assistant","cwd":"\#(cwd)","sessionId":"\#(session)","timestamp":"\#(at)","message":{"id":"\#(id)","model":"\#(model)","usage":{\#(usage)}}}"#
  }

  /// `text` as a JSON string literal, slashes left alone the way Claude Code writes them.
  static func quoted(_ text: String) -> String {
    let data = try? JSONSerialization.data(
      withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
    return data.map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
  }

  /// An assistant line calling the `Skill` tool once per id, as Claude Code writes an
  /// automatic use.
  static func skillToolLine(
    ids: [String], skills: [String], uuid: String = "e1",
    at: String = "2026-10-24T21:51:53.591Z"
  ) -> String {
    let blocks = zip(ids, skills).map { id, skill in
      #"{"type":"tool_use","id":\#(quoted(id)),"name":"Skill","input":{"skill":\#(quoted(skill)),"args":"go"}}"#
    }
    return
      #"{"type":"assistant","uuid":\#(quoted(uuid)),"sessionId":"s1","timestamp":"\#(at)","message":{"content":[\#(blocks.joined(separator: ","))]}}"#
  }

  enum SlashOrder { case messageFirst, nameFirst }

  /// A user line for a typed `/name`, in either of the two tag orders Claude Code writes.
  /// `cwd` is the entry's own field, left out when nil, as older lines have none.
  static func slashLine(
    name: String, uuid: String = "u1", args: String? = nil, order: SlashOrder = .messageFirst,
    cwd: String? = nil, session: String = "s1", at: String = "2026-10-24T21:50:00.000Z"
  ) -> String {
    let content =
      switch order {
      case .messageFirst:
        "<command-message>\(name)</command-message>\n<command-name>/\(name)</command-name>"
          + (args.map { "\n<command-args>\($0)</command-args>" } ?? "")
      case .nameFirst:
        "<command-name>/\(name)</command-name>\n            <command-message>\(name)</command-message>\n            <command-args>\(args ?? "")</command-args>"
      }
    let folder = cwd.map { #""cwd":\#(quoted($0)),"# } ?? ""
    return
      #"{"type":"user","uuid":\#(quoted(uuid)),\#(folder)"sessionId":\#(quoted(session)),"timestamp":"\#(at)","message":{"role":"user","content":\#(quoted(content))}}"#
  }

  /// A user line holding a message the person typed.
  static func humanLine(text: String, uuid: String = "h1") -> String {
    #"{"type":"user","uuid":\#(quoted(uuid)),"sessionId":"s1","timestamp":"2026-10-24T21:52:00.000Z","message":{"role":"user","content":\#(quoted(text))}}"#
  }

  static func codexTokens(
    _ input: Int, cached: Int, output: Int, reasoning: Int = 0, at: String
  ) -> String {
    #"{"timestamp":"\#(at)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(cached),"cache_write_input_tokens":0,"output_tokens":\#(output),"reasoning_output_tokens":\#(reasoning),"total_tokens":\#(input + output)}}}}"#
  }

  /// A result carried out of the indexer's actor to the synchronous checks.
  nonisolated final class Blocked<Value>: @unchecked Sendable {
    var value: Value?
  }

  /// Runs `body` off the main thread and waits for it: the checks are synchronous.
  static func blocking<Value>(_ body: @escaping @Sendable () async -> Value) -> Value {
    let result = Blocked<Value>()
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      result.value = await body()
      done.signal()
    }
    done.wait()
    return result.value!
  }

  static func usageIndexer() {
    section("UsageIndexer")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-indexer-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    let projects = root.appending(path: "projects", directoryHint: .isDirectory)
    func write(_ lines: [String], to relative: String) {
      let url = projects.appending(path: relative, directoryHint: .notDirectory)
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
    }
    // One session in two project folders, as a `cp -R` of a renamed repo leaves it: the
    // copy is the original as it stood, and the original has gone on.
    let first = claudeLine(id: "m1", session: "s1")
    let second = claudeLine(id: "m2", at: "2026-09-14T10:05:00.000Z", session: "s1")
    write([first, second], to: "-work-armada/s1.jsonl")
    write([first], to: "-work-armada-old/s1.jsonl")

    let source = UsageIndexer.Source(account: "me", vendor: .claude, root: projects)
    expectEqual(
      "a session found in two folders is read from one of them",
      UsageIndexer.enumerate([source]).items.count, 1)

    let indexer = UsageIndexer(url: root.appending(path: "ledger.sqlite"))
    // Read here: `utc` is the main actor's, and the main thread is about to wait.
    let calendar = utc
    func pass() -> UsageLedgerSnapshot? {
      blocking {
        await indexer.runPass(
          sources: [source], calendar: calendar, progress: { _ in }, publish: { _ in })?.snapshot
      }
    }
    let outputs = (0..<4).map { _ in pass()?.rows.reduce(0) { $0 + $1.tokens.output } }
    expectEqual(
      "and pass after pass counts its two messages once", outputs, [100, 100, 100, 100])
    let locked = projects.appending(path: "-work-armada/s2.jsonl", directoryHint: .notDirectory)
    write([claudeLine(id: "m3", session: "s2")], to: "-work-armada/s2.jsonl")
    try? fileManager.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    let short = pass()
    check(
      "a transcript that cannot be read is counted as skipped, and the pass still completes",
      short?.filesSkipped == 1 && short?.firstPassDone == true)
    expectEqual(
      "the count outlives the app", blocking { await indexer.loadSnapshot() }?.filesSkipped, 1)
    try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)
    expectEqual("and goes once the transcript reads", pass()?.filesSkipped, 0)
    unreadableFolders(root: root, calendar: calendar)
  }

  /// A folder that exists and cannot be listed says nothing about the files in it, so none
  /// of them folds; one that is gone takes its files with it.
  static func unreadableFolders(root: URL, calendar: Calendar) {
    let fileManager = FileManager.default
    let claudeRoot = root.appending(path: "unreadable/projects", directoryHint: .isDirectory)
    let codexHome = root.appending(path: "unreadable/codex", directoryHint: .isDirectory)
    func write(_ line: String, to url: URL) {
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? ndjson([line]).write(to: url)
    }
    func rollout(_ id: String) -> String { "rollout-2026-09-14T10-00-00-\(id).jsonl" }
    write(claudeLine(id: "u1", session: "u1"), to: claudeRoot.appending(path: "-work-a/u1.jsonl"))
    write(claudeLine(id: "u2", session: "u2"), to: claudeRoot.appending(path: "-work-b/u2.jsonl"))
    write(
      claudeLine(id: "u3", session: "u1"),
      to: claudeRoot.appending(path: "-work-b/u2/subagents/agent-x.jsonl"))
    let day = codexHome.appending(path: "sessions/2026/09/14", directoryHint: .isDirectory)
    let archived = codexHome.appending(path: "archived_sessions", directoryHint: .isDirectory)
    write(
      codexTokens(10, cached: 0, output: 5, at: "2026-09-14T10:00:00.000Z"),
      to: day.appending(path: rollout("c1")))
    write(
      codexTokens(20, cached: 0, output: 7, at: "2026-09-14T11:00:00.000Z"),
      to: archived.appending(path: rollout("c2")))

    let url = root.appending(path: "unreadable.sqlite")
    let indexer = UsageIndexer(url: url)
    let sources = [
      UsageIndexer.Source(account: "me", vendor: .claude, root: claudeRoot),
      UsageIndexer.Source(account: "codex", vendor: .codex, root: codexHome),
    ]
    func paths() -> [String] {
      _ = blocking {
        await indexer.runPass(
          sources: sources, calendar: calendar, progress: { _ in }, publish: { _ in })
      }
      return ledgerColumn(url, "SELECT path FROM files ORDER BY path")
    }
    func locked(_ folder: URL) -> [String] {
      let path = folder.path(percentEncoded: false)
      _ = chmod(path, 0)
      defer { _ = chmod(path, 0o755) }
      return paths()
    }
    let all = paths()
    expectEqual("five files are read", all.count, 5)
    let folders = [
      ("a project folder", claudeRoot.appending(path: "-work-b")),
      ("a subagents folder", claudeRoot.appending(path: "-work-b/u2/subagents")),
      ("a day of rollouts", day), ("the sessions folder", codexHome.appending(path: "sessions")),
      ("the archived rollouts", archived),
    ]
    for (name, folder) in folders {
      expectEqual("\(name) that cannot be listed folds nothing", locked(folder), all)
    }
    try? fileManager.removeItem(at: claudeRoot.appending(path: "-work-b"))
    try? fileManager.removeItem(at: archived)
    expectEqual(
      "and folders that are gone fold their files", paths(),
      ["-work-a/u1.jsonl", "sessions/2026/09/14/" + rollout("c1")])
  }

  /// The ledger as it stood at schema 1, before skills were counted.
  static let ledgerSchemaV1 = """
    CREATE TABLE files(
      slot INTEGER PRIMARY KEY, account TEXT NOT NULL, vendor INTEGER NOT NULL,
      key TEXT NOT NULL, path TEXT NOT NULL, inode INTEGER NOT NULL, size INTEGER NOT NULL,
      mtime REAL NOT NULL, head_hash INTEGER NOT NULL, head_len INTEGER NOT NULL, cwd TEXT,
      cursor TEXT NOT NULL, replaces INTEGER, superseded INTEGER NOT NULL DEFAULT 0);
    CREATE UNIQUE INDEX files_key ON files(vendor, account, key) WHERE superseded = 0;
    CREATE TABLE seen(hash INTEGER PRIMARY KEY, slot INTEGER NOT NULL) WITHOUT ROWID;
    CREATE TABLE file_usage(
      slot INTEGER NOT NULL, day INTEGER NOT NULL, model TEXT NOT NULL,
      fresh INTEGER NOT NULL, cache_write INTEGER NOT NULL, cache_read INTEGER NOT NULL,
      output INTEGER NOT NULL, reasoning INTEGER NOT NULL,
      PRIMARY KEY(slot, day, model)) WITHOUT ROWID;
    CREATE TABLE archive(
      day INTEGER NOT NULL, cwd TEXT NOT NULL, account TEXT NOT NULL, vendor INTEGER NOT NULL,
      model TEXT NOT NULL, fresh INTEGER NOT NULL, cache_write INTEGER NOT NULL,
      cache_read INTEGER NOT NULL, output INTEGER NOT NULL, reasoning INTEGER NOT NULL,
      PRIMARY KEY(day, cwd, account, vendor, model)) WITHOUT ROWID;
    CREATE TABLE sessions(
      account TEXT NOT NULL, vendor INTEGER NOT NULL, session_id TEXT NOT NULL,
      cwd TEXT NOT NULL, first_at REAL NOT NULL, last_at REAL NOT NULL,
      is_child INTEGER NOT NULL, PRIMARY KEY(account, vendor, session_id)) WITHOUT ROWID;
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
    """

  /// The first column of every row `sql` returns, read straight from the ledger file.
  static func ledgerColumn(_ url: URL, _ sql: String) -> [String] {
    guard let db = try? UsageDatabase(url: url) else { return [] }
    defer { db.close() }
    var values: [String] = []
    try? db.query(sql) { values.append($0.text(0) ?? "NULL") }
    return values
  }

  /// Writes to the ledger file behind the indexer's back, as an older build would have.
  static func ledgerExecute(_ url: URL, _ sql: String) {
    guard let db = try? UsageDatabase(url: url) else { return }
    defer { db.close() }
    do { try db.execute(sql) } catch { check("ledger edit: \(error.localizedDescription)", false) }
  }

  static func skillIndexer() {
    section("UsageIndexer, skills")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-skills-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    // Read here: `utc` is the main actor's, and the main thread is about to wait.
    let calendar = utc
    func home(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }
    func ledger(_ name: String) -> URL { root.appending(path: "\(name).sqlite") }
    func write(_ lines: [String], to relative: String, in home: URL) {
      let url = home.appending(path: relative, directoryHint: .notDirectory)
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? ndjson(lines).write(to: url)
    }
    /// As Claude Code writes: onto the end of the same file.
    func append(_ lines: [String], to relative: String, in home: URL) {
      let url = home.appending(path: relative, directoryHint: .notDirectory)
      guard let handle = try? FileHandle(forWritingTo: url) else { return }
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: ndjson(lines))
    }
    func pass(
      _ indexer: UsageIndexer, _ home: URL,
      progress: @escaping @Sendable (UsageIndexer.Progress) -> Void = { _ in }
    ) -> UsageLedgerSnapshot? {
      let sources = [UsageIndexer.Source(account: "me", vendor: .claude, root: home)]
      return blocking {
        await indexer.runPass(
          sources: sources, calendar: calendar, progress: progress, publish: { _ in })?.snapshot
      }
    }
    func uses(_ snapshot: UsageLedgerSnapshot?, _ kind: SkillKind) -> Int {
      snapshot?.skills.filter { $0.kind == kind }.reduce(0) { $0 + $1.count } ?? -1
    }
    func output(_ snapshot: UsageLedgerSnapshot?) -> Int {
      snapshot?.rows.reduce(0) { $0 + $1.tokens.output } ?? -1
    }

    let mainHome = home("main")
    let mainURL = ledger("main")
    let session = [
      claudeLine(id: "m1"),
      slashLine(name: "code-health", uuid: "u1"),
      skillToolLine(ids: ["toolu_1"], skills: ["code-health"]),
      skillToolLine(ids: ["toolu_2"], skills: ["simplify"], uuid: "e2"),
      humanLine(text: "no, not that one"),
    ]
    write(session, to: "-work-armada/s1.jsonl", in: mainHome)
    let indexer = UsageIndexer(url: mainURL)
    let first = pass(indexer, mainHome)
    check(
      "a transcript's uses are counted: two the model chose, one typed",
      uses(first, .auto) == 2 && uses(first, .slash) == 1)
    check(
      "the skills pass is done, and starts on the day of the first use",
      first?.skillsPassDone == true && first?.earliestSkillDay == 20_261_024)
    let again = pass(indexer, mainHome)
    check(
      "a second pass changes nothing",
      Set(again?.skills ?? []) == Set(first?.skills ?? []) && output(again) == output(first))
    expectEqual(
      "the person's next message is kept as the reply",
      ledgerColumn(mainURL, "SELECT reply FROM skill_uses WHERE use_id = 'a:toolu_2'"),
      ["no, not that one"])
    expectEqual(
      "each use is the file's session, in the stored folder",
      ledgerColumn(mainURL, "SELECT DISTINCT session_id || ' ' || cwd FROM skill_uses"),
      ["s1 /work/armada"])

    // Read on connections of their own while `indexer` keeps its own open: a passing
    // check is two connections on one ledger, as the pane's read beside a running pass.
    func recent(_ skill: String, since day: Int = .min, limit: Int = 20) -> [SkillUseRecord] {
      UsageIndexer.recentSkillUses(at: mainURL, skill: skill, sinceDay: day, limit: limit)
    }
    expectEqual(
      "recent uses are the skill's own, newest first", recent("code-health").map(\.kind),
      [.auto, .slash])
    expectEqual(
      "the reply is carried", recent("simplify").first?.reply, "no, not that one")
    write(
      [
        slashLine(
          name: "push-testflight-build", uuid: "u9", args: "armada mac", cwd: "/work/armada",
          session: "s9")
      ],
      to: "-work-armada/s9.jsonl", in: mainHome)
    _ = pass(indexer, mainHome)
    let typed = recent("push-testflight-build").first
    check(
      "and the args, with the use's session and folder",
      typed?.args == "armada mac" && typed?.sessionID == "s9" && typed?.cwd == "/work/armada"
        && typed?.account == "me")
    let newest = recent("code-health", limit: 1)
    check(
      "limit holds, keeping the newest",
      newest.count == 1 && newest.first?.kind == .auto && newest.first?.id == "a:toolu_1")
    expectEqual(
      "a day floor leaves older uses out", recent("code-health", since: 20_261_025).count, 0)
    let absent = root.appending(path: "absent.sqlite")
    let fromNothing = UsageIndexer.recentSkillUses(
      at: absent, skill: "code-health", sinceDay: .min, limit: 20)
    check(
      "a missing ledger gives nothing and is not created",
      fromNothing.isEmpty && !fileManager.fileExists(atPath: absent.path(percentEncoded: false)))

    write(
      session + [skillToolLine(ids: ["toolu_3"], skills: ["simplify"], uuid: "e3")],
      to: "-work-armada/s2.jsonl", in: mainHome)
    let resumed = pass(indexer, mainHome)
    expectEqual("a resumed copy adds only the use it is first to hold", uses(resumed, .auto), 3)

    write(
      [skillToolLine(ids: ["toolu_sub"], skills: ["code-health"], uuid: "e9")],
      to: "-work-armada/s1/subagents/agent-x.jsonl", in: mainHome)
    _ = pass(indexer, mainHome)
    expectEqual(
      "a subagent's use counts under its session, in its session's folder",
      ledgerColumn(
        mainURL, "SELECT session_id || ' ' || cwd FROM skill_uses WHERE use_id = 'a:toolu_sub'"),
      ["s1 /work/armada"])

    append(
      [skillToolLine(ids: ["toolu_4"], skills: ["simplify"], uuid: "e4")],
      to: "-work-armada/s1.jsonl", in: mainHome)
    _ = pass(indexer, mainHome)
    append([humanLine(text: "later", uuid: "h2")], to: "-work-armada/s1.jsonl", in: mainHome)
    let beforeDeletion = pass(indexer, mainHome)
    expectEqual(
      "a use still waiting when a pass ends gets the reply the next one reads",
      ledgerColumn(mainURL, "SELECT reply FROM skill_uses WHERE use_id = 'a:toolu_4'"),
      ["later"])

    try? fileManager.removeItem(
      at: mainHome.appending(path: "-work-armada/s2.jsonl", directoryHint: .notDirectory))
    let gone = pass(indexer, mainHome)
    check(
      "a deleted transcript's uses stay counted",
      Set(gone?.skills ?? []) == Set(beforeDeletion?.skills ?? []) && uses(gone, .auto) == 5)
    expectEqual(
      "with no file holding them",
      ledgerColumn(mainURL, "SELECT slot IS NULL FROM skill_uses WHERE use_id = 'a:toolu_3'"),
      ["1"])

    let rowsBefore = ledgerColumn(mainURL, "SELECT COUNT(*) FROM skill_uses")
    let tokensBefore = ledgerColumn(mainURL, "SELECT SUM(output) FROM file_usage")
    // Marks only a re-read can clear, on a use still on disk and on one whose file is gone.
    ledgerExecute(
      mainURL,
      """
      UPDATE skill_uses SET skill = 'stale' WHERE use_id = 'a:toolu_2';
      UPDATE skill_uses SET skill = 'kept' WHERE use_id = 'a:toolu_3';
      """)
    // Gone just before the bump, so its uses are still on a slot when the pass starts.
    try? fileManager.removeItem(
      at: mainHome.appending(
        path: "-work-armada/s1/subagents/agent-x.jsonl", directoryHint: .notDirectory))
    // What a build with a newer parser finds: every file read by the one before.
    ledgerExecute(
      mainURL,
      "UPDATE files SET skill_parser = 0; UPDATE meta SET value = '0' WHERE key = 'skill_parser'")
    let reparsing = UsageIndexer(url: mainURL)
    check(
      "a new skill parser starts the skills pass over",
      blocking { await reparsing.loadSnapshot() }?.skillsPassDone == false)
    let reparsed = pass(reparsing, mainHome)
    let replies = ledgerColumn(mainURL, "SELECT reply FROM skill_uses WHERE use_id = 'a:toolu_2'")
    let names = ledgerColumn(mainURL, "SELECT skill FROM skill_uses WHERE use_id = 'a:toolu_2'")
    check(
      "and the next pass reads each file's uses again",
      reparsed?.skillsPassDone == true && names == ["simplify"]
        && replies == ["no, not that one"])
    expectEqual(
      "a use whose file was gone before is left as it was",
      ledgerColumn(mainURL, "SELECT skill FROM skill_uses WHERE use_id = 'a:toolu_3'"),
      ["kept"])
    expectEqual(
      "one whose file went just before the bump is kept, with no file",
      ledgerColumn(mainURL, "SELECT slot IS NULL FROM skill_uses WHERE use_id = 'a:toolu_sub'"),
      ["1"])
    expectEqual(
      "so no use is lost", ledgerColumn(mainURL, "SELECT COUNT(*) FROM skill_uses"), rowsBefore)
    expectEqual(
      "and no token touched",
      ledgerColumn(mainURL, "SELECT SUM(output) FROM file_usage"), tokensBefore)

    let v1URL = ledger("v1")
    if let v1 = try? UsageDatabase(url: v1URL) {
      try? v1.execute(ledgerSchemaV1)
      try? v1.setUserVersion(1)
      try? v1.execute(
        """
        INSERT INTO archive VALUES (20260801, '/work', 'me', 0, 'claude-opus-5', 1, 2, 3, 4, 0);
        INSERT INTO files(slot, account, vendor, key, path, inode, size, mtime, head_hash,
          head_len, cwd, cursor)
        VALUES (1, 'me', 0, 's0', '-work/s0.jsonl', 1, 10, 0, 0, 10, '/work', '{"offset":10}');
        """)
      v1.close()
    }
    let opened = blocking { await UsageIndexer(url: v1URL).loadSnapshot() }
    expectEqual("a v1 ledger opens as v2", ledgerColumn(v1URL, "PRAGMA user_version"), ["2"])
    expectEqual(
      "with its archive intact", opened?.rows,
      [
        UsageRow(
          day: 20_260_801, cwd: "/work", account: "me", vendor: .claude, model: "claude-opus-5",
          tokens: TokenTally(fresh: 1, cacheWrite: 2, cacheRead: 3, output: 4))
      ])
    expectEqual(
      "and its files given a skill cursor at zero, read by no skill parser yet",
      ledgerColumn(
        v1URL,
        "SELECT skill_offset || ' ' || IFNULL(skill_state, '-') || ' ' || skill_parser FROM files"
      ), ["0 - 0"])

    let upgradeHome = home("upgrade")
    let upgradeURL = ledger("upgrade")
    write(
      [
        claudeLine(id: "m1", cwd: "/work"),
        skillToolLine(ids: ["toolu_1"], skills: ["code-health"]),
        claudeLine(id: "m2", output: 70, cwd: "/work"),
        skillToolLine(ids: ["toolu_2"], skills: ["simplify"], uuid: "e2"),
      ], to: "-work/s1.jsonl", in: upgradeHome)
    let upgrading = UsageIndexer(url: upgradeURL)
    let tokensRead = output(pass(upgrading, upgradeHome))
    // What a v1 ledger holds once migrated: every token read, no use yet.
    ledgerExecute(
      upgradeURL,
      "DELETE FROM skill_uses; UPDATE files SET skill_offset = 0, skill_state = NULL, skill_parser = 0"
    )
    let upgraded = pass(upgrading, upgradeHome)
    expectEqual(
      "a ledger read before skills were counted counts them on its next pass",
      uses(upgraded, .auto), 2)
    expectEqual("and its tokens stay what they were", output(upgraded), tokensRead)
    expectEqual(
      "its file is marked read by this skill parser",
      ledgerColumn(upgradeURL, "SELECT skill_parser FROM files"),
      ["\(UsageIndexer.skillParserVersion)"])

    // Past the commit size many times over, at a size a check can afford.
    let small: Int64 = 4_096
    let longHome = home("long")
    let longLines =
      [claudeLine(id: "m0", cwd: "/work")]
      + (1...40).flatMap { n in
        [
          skillToolLine(ids: ["toolu_\(n)"], skills: ["skill-\(n % 3)"], uuid: "e\(n)"),
          claudeLine(id: "m\(n)", cwd: "/work"),
        ]
      }
    write(longLines, to: "-work/s1.jsonl", in: longHome)
    let clean = pass(UsageIndexer(url: ledger("clean")), longHome)
    let longURL = ledger("long")
    let backfilling = UsageIndexer(url: longURL, commitBytes: small, chunkBytes: Int(small))
    _ = pass(backfilling, longHome)
    ledgerExecute(
      longURL,
      "DELETE FROM skill_uses; UPDATE files SET skill_offset = 0, skill_state = NULL, skill_parser = 0"
    )
    _ = pass(backfilling, longHome) { progress in
      // The app quitting: the pass stops once its first commit is in.
      if progress.bytesDone >= small { withUnsafeCurrentTask { $0?.cancel() } }
    }
    let stoppedAt = ledgerColumn(longURL, "SELECT skill_offset FROM files").first.flatMap {
      Int($0)
    }
    check(
      "a backfill cancelled after its first commit stops partway",
      stoppedAt.map { $0 > 0 && $0 < ndjson(longLines).count } == true)
    let finished = pass(backfilling, longHome)
    check(
      "the next pass resumes it and counts each use once",
      uses(finished, .auto) == 40 && Set(finished?.skills ?? []) == Set(clean?.skills ?? []))
    check(
      "and the tokens match a clean read",
      output(clean) > 0 && Set(finished?.rows ?? []) == Set(clean?.rows ?? []))

    // Rewritten, read partway, then rewritten again: the partial read's slot is dropped.
    write(
      [
        #"{"type":"summary","summary":"One"}"#,
        skillToolLine(ids: ["toolu_p"], skills: ["p"], uuid: "ep"),
      ] + longLines,
      to: "-work/s1.jsonl", in: longHome)
    _ = pass(backfilling, longHome) { progress in
      if progress.bytesDone >= small { withUnsafeCurrentTask { $0?.cancel() } }
    }
    write(
      [#"{"type":"summary","summary":"Two"}"#] + longLines.prefix(3), to: "-work/s1.jsonl",
      in: longHome)
    let twice = pass(backfilling, longHome)
    expectEqual(
      "a use only a dropped partial read held is kept, with no file",
      ledgerColumn(longURL, "SELECT slot IS NULL FROM skill_uses WHERE use_id = 'a:toolu_p'"),
      ["1"])
    expectEqual(
      "one the last version holds is that version's",
      ledgerColumn(
        longURL, "SELECT slot = (SELECT slot FROM files) FROM skill_uses WHERE use_id = 'a:toolu_1'"
      ), ["1"])
    expectEqual("and every use still counts once", uses(twice, .auto), 41)

    let rewriteHome = home("rewrite")
    let rewriteURL = ledger("rewrite")
    write(
      [
        claudeLine(id: "m1"),
        skillToolLine(ids: ["toolu_a"], skills: ["a"]),
        claudeLine(id: "m2"),
        skillToolLine(ids: ["toolu_b"], skills: ["b"], uuid: "e2"),
        claudeLine(id: "m3"),
      ], to: "-work-armada/s1.jsonl", in: rewriteHome)
    let rewriting = UsageIndexer(url: rewriteURL)
    let oldTokens = output(pass(rewriting, rewriteHome))
    // Skills lag tokens, as mid-backfill, when Claude Code rewrites the file shorter.
    ledgerExecute(rewriteURL, "UPDATE files SET skill_offset = 0, skill_state = NULL")
    write(
      [
        #"{"type":"summary","summary":"Resumed"}"#,
        claudeLine(id: "m1"),
        skillToolLine(ids: ["toolu_a"], skills: ["a"]),
        skillToolLine(ids: ["toolu_c"], skills: ["c"], uuid: "e3"),
      ], to: "-work-armada/s1.jsonl", in: rewriteHome)
    let rewritten = pass(rewriting, rewriteHome)
    expectEqual(
      "a transcript rewritten during the backfill keeps both versions' uses, once each",
      ledgerColumn(
        rewriteURL,
        """
        SELECT use_id || IIF(slot = (SELECT slot FROM files), ' here', ' gone') FROM skill_uses
        ORDER BY use_id
        """), ["a:toolu_a here", "a:toolu_b gone", "a:toolu_c here"])
    expectEqual(
      "both cursors start again from zero and reach its end",
      ledgerColumn(
        rewriteURL,
        "SELECT skill_offset = size AND skill_offset = json_extract(cursor, '$.offset') FROM files"
      ),
      ["1"])
    expectEqual("its tokens follow the rewrite rule", output(rewritten), oldTokens)
    expectEqual(
      "what only the old version counted is kept in the archive",
      ledgerColumn(rewriteURL, "SELECT SUM(output) FROM archive"), ["100"])

    // Read to its end for both, then rewritten shorter with a use before the old cursors.
    write(
      [
        #"{"type":"summary","summary":"Again"}"#,
        skillToolLine(ids: ["toolu_d"], skills: ["d"], uuid: "e4"),
      ], to: "-work-armada/s1.jsonl", in: rewriteHome)
    let shorter = pass(rewriting, rewriteHome)
    let held = ledgerColumn(
      rewriteURL,
      "SELECT slot = (SELECT slot FROM files) FROM skill_uses WHERE use_id = 'a:toolu_d'")
    check(
      "a rewrite of a file read to its end reads its uses from the start",
      shorter?.skills.contains { $0.skill == "d" } == true && held == ["1"])

    // A fork or branch copies a typed line with its time and folder, under a new uuid.
    let forkHome = home("forks")
    let forkURL = ledger("forks")
    write(
      [slashLine(name: "code-health", uuid: "u1", cwd: "/work/armada")],
      to: "-work-armada/s1.jsonl", in: forkHome)
    write(
      [slashLine(name: "code-health", uuid: "u2", cwd: "/work/armada", session: "s2")],
      to: "-work-armada/s2.jsonl", in: forkHome)
    let forking = UsageIndexer(url: forkURL)
    expectEqual(
      "the same typed line in two sessions, under two uuids, counts once",
      uses(pass(forking, forkHome), .slash), 1)
    write(
      [
        slashLine(name: "code-health", uuid: "u1", cwd: "/work/armada/sub", session: "s3"),
        slashLine(name: "simplify", uuid: "u3", cwd: "/work/armada", session: "s3"),
      ], to: "-work-armada/s3.jsonl", in: forkHome)
    expectEqual(
      "and so does one uuid written again with another folder, beside a new use",
      uses(pass(forking, forkHome), .slash), 2)

    // One typed use in three files: C has the entry under a subfolder, A under the folder, and
    // D, a fork of A, has A's key under a new uuid. C and D share nothing; A links them.
    let copies = [
      "C": slashLine(name: "code-health", uuid: "u1", cwd: "/work/armada/sub", session: "c"),
      "A": slashLine(name: "code-health", uuid: "u1", cwd: "/work/armada", session: "a"),
      "D": slashLine(name: "code-health", uuid: "u2", cwd: "/work/armada", session: "d"),
    ]
    for order in [["C", "A", "D"], ["A", "C", "D"], ["D", "C", "A"]] {
      let name = "order-" + order.joined()
      let orderHome = home(name)
      let ordered = UsageIndexer(url: ledger(name))
      var last: UsageLedgerSnapshot?
      for file in order {
        write([copies[file]!], to: "-work-armada/\(file).jsonl", in: orderHome)
        last = pass(ordered, orderHome)
      }
      expectEqual(
        "read \(order.joined(separator: ", ")) in three passes, it counts once",
        uses(last, .slash), 1)
    }

    archiveSkills(root: root, calendar: calendar)
  }

  /// The transcript archive, read for its uses and never for its tokens.
  static func archiveSkills(root: URL, calendar: Calendar) {
    let fileManager = FileManager.default
    func write(_ lines: [String], to relative: String, in home: URL) {
      let url = home.appending(path: relative, directoryHint: .notDirectory)
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? ndjson(lines).write(to: url)
    }
    func run(
      _ indexer: UsageIndexer, _ sources: [UsageIndexer.Source], budget: Int64? = nil,
      progress: @escaping @Sendable (UsageIndexer.Progress) -> Void = { _ in }
    ) -> UsageIndexer.PassResult? {
      blocking {
        await indexer.runPass(
          sources: sources, calendar: calendar, byteBudget: budget, progress: progress,
          publish: { _ in })
      }
    }
    func pass(_ indexer: UsageIndexer, _ sources: [UsageIndexer.Source]) -> UsageLedgerSnapshot? {
      run(indexer, sources)?.snapshot
    }
    func uses(_ snapshot: UsageLedgerSnapshot?) -> Int {
      snapshot?.skills.reduce(0) { $0 + $1.count } ?? -1
    }

    let liveHome = root.appending(path: "archive-live", directoryHint: .isDirectory)
    let archiveHome = root.appending(path: "Armada Archive/claude/projects")
    let live = UsageIndexer.Source(account: "me", vendor: .claude, root: liveHome)
    let archive = UsageIndexer.Source(
      account: "me", vendor: .claude, root: archiveHome, skillsOnly: true)
    let s1 = [
      claudeLine(id: "m1"),
      skillToolLine(ids: ["toolu_l1"], skills: ["code-health"]),
      claudeLine(id: "m2", output: 70),
      skillToolLine(ids: ["toolu_l2"], skills: ["simplify"], uuid: "e2"),
    ]
    write(s1, to: "-work-armada/s1.jsonl", in: liveHome)
    write(s1, to: "-work-armada/s1.jsonl", in: archiveHome)
    // Gone from this Mac, as Claude Code deletes a transcript after 30 days.
    write(
      [
        claudeLine(id: "m0", output: 900, session: "s0"),
        skillToolLine(ids: ["toolu_s0"], skills: ["code-health"], uuid: "e0"),
      ], to: "-work-armada/s0.jsonl", in: archiveHome)

    let liveOnlyURL = root.appending(path: "archive-live-only.sqlite")
    _ = pass(UsageIndexer(url: liveOnlyURL), [live])
    let liveTokens = ledgerColumn(liveOnlyURL, "SELECT SUM(output) FROM file_usage")

    let bothURL = root.appending(path: "archive-both.sqlite")
    let indexer = UsageIndexer(url: bothURL)
    let both = pass(indexer, [live, archive])
    expectEqual(
      "a live copy and an archive copy count their uses once, with the archive's own",
      uses(both), 3)
    expectEqual(
      "tokens never come from the archive",
      ledgerColumn(bothURL, "SELECT SUM(output) FROM file_usage"), liveTokens)
    expectEqual(
      "an archive file adds no tokens and no session",
      ledgerColumn(
        bothURL,
        """
        SELECT (SELECT COUNT(*) FROM file_usage JOIN files USING(slot) WHERE key LIKE '~a:%')
          || ' ' || (SELECT group_concat(session_id) FROM sessions)
        """), ["0 s1"])
    expectEqual(
      "an archive file has its own row, beside the live copy's",
      ledgerColumn(bothURL, "SELECT key FROM files ORDER BY key"), ["s1", "~a:s0", "~a:s1"])
    expectEqual(
      "a use both copies hold is the live copy's",
      ledgerColumn(
        bothURL,
        """
        SELECT DISTINCT IFNULL(f.key, 'none') FROM skill_uses u LEFT JOIN files f USING(slot)
        WHERE u.use_id IN ('a:toolu_l1', 'a:toolu_l2')
        """), ["s1"])
    expectEqual(
      "and a use only the archive holds is its session's",
      ledgerColumn(bothURL, "SELECT session_id FROM skill_uses WHERE use_id = 'a:toolu_s0'"),
      ["s0"])

    // The NAS not mounted: the source's folder is not there.
    let unmounted = UsageIndexer.Source(
      account: "me", vendor: .claude, root: root.appending(path: "Unmounted/claude/projects"),
      skillsOnly: true)
    let away = pass(indexer, [live, unmounted])
    expectEqual(
      "an unmounted archive leaves every use on its file",
      ledgerColumn(bothURL, "SELECT COUNT(*) FROM skill_uses WHERE slot IS NULL"), ["0"])
    check(
      "and the totals as they were",
      uses(away) == 3 && Set(away?.rows ?? []) == Set(both?.rows ?? []))

    // A rewrite the archive kept beside the new copy, and a subagent under the same session.
    write(
      [
        claudeLine(id: "m00", session: "s0"),
        skillToolLine(ids: ["toolu_s0_old"], skills: ["simplify"], uuid: "e00"),
      ], to: "-work-armada/s0~1.jsonl", in: archiveHome)
    write(
      [skillToolLine(ids: ["toolu_s0_sub"], skills: ["code-health"], uuid: "e01")],
      to: "-work-armada/s0/subagents/agent-x.jsonl", in: archiveHome)
    let kept = pass(indexer, [live, archive])
    expectEqual("an archive-only use counts", uses(kept), 5)
    expectEqual(
      "under its session, without the kept rewrite's number",
      ledgerColumn(bothURL, "SELECT session_id FROM skill_uses WHERE use_id = 'a:toolu_s0_old'"),
      ["s0"])
    expectEqual(
      "an archive subagent's use is its session's, in its session's folder",
      ledgerColumn(
        bothURL,
        "SELECT session_id || ' ' || cwd FROM skill_uses WHERE use_id = 'a:toolu_s0_sub'"),
      ["s0 /work/armada"])
    expectEqual(
      "and still no token from the archive",
      ledgerColumn(bothURL, "SELECT SUM(output) FROM file_usage"), liveTokens)

    archivePasses(root: root, live: live, archive: archive, archiveHome: archiveHome, run: run)

    let codexHome = root.appending(path: "Armada Archive/codex", directoryHint: .isDirectory)
    write(
      [codexTokens(10, cached: 0, output: 5, at: "2026-09-14T10:00:00.000Z")],
      to: "sessions/2026/09/14/rollout-2026-09-14T10-00-00-c1.jsonl", in: codexHome)
    let codexArchive = UsageIndexer.Source(
      account: "codex", vendor: .codex, root: codexHome, skillsOnly: true)
    check(
      "an archived rollout is never read: it holds only tokens",
      UsageIndexer.enumerate([codexArchive]).items.isEmpty)
  }

  /// The archive read in a pass of its own, after the live one, as `UsageIndex` runs it.
  static func archivePasses(
    root: URL, live: UsageIndexer.Source, archive: UsageIndexer.Source, archiveHome: URL,
    run: (
      UsageIndexer, [UsageIndexer.Source], Int64?,
      @escaping @Sendable (UsageIndexer.Progress) -> Void
    ) -> UsageIndexer.PassResult?
  ) {
    let fileManager = FileManager.default
    func uses(_ result: UsageIndexer.PassResult?) -> Int {
      result?.snapshot.skills.reduce(0) { $0 + $1.count } ?? -1
    }
    func meta(_ url: URL) -> [String] {
      ledgerColumn(url, "SELECT key FROM meta WHERE key LIKE '%pass_done' ORDER BY key")
    }

    // Read alone, the archive says nothing about the live transcripts.
    let aloneURL = root.appending(path: "archive-alone.sqlite")
    let aloneIndexer = UsageIndexer(url: aloneURL)
    let alone = run(aloneIndexer, [archive], nil, { _ in })
    check(
      "an archive-only pass reads its uses",
      alone?.reachedEnd == true && uses(alone) == 5)
    check(
      "and leaves first_pass_done and skills_pass_done unset",
      alone?.snapshot.firstPassDone == false && alone?.snapshot.skillsPassDone == false
        && meta(aloneURL).isEmpty)
    _ = run(aloneIndexer, [live], nil, { _ in })
    expectEqual(
      "a live pass sets both", meta(aloneURL), ["first_pass_done", "skills_pass_done"])
    expectEqual(
      "and folds no archive file it did not list",
      ledgerColumn(
        aloneURL,
        """
        SELECT (SELECT COUNT(*) FROM files WHERE key LIKE '~a:%') || ' '
          || (SELECT COUNT(*) FROM skill_uses WHERE slot IS NULL)
        """), ["4 0"])
    // What a new skill parser leaves: the live transcripts' skills read again.
    ledgerExecute(aloneURL, "DELETE FROM meta WHERE key = 'skills_pass_done'")
    let afterBump = run(aloneIndexer, [archive], nil, { _ in })
    check(
      "an archive-only pass leaves a cleared skills_pass_done cleared",
      afterBump?.snapshot.skillsPassDone == false && meta(aloneURL) == ["first_pass_done"])
    expectEqual(
      "and folds no live file",
      ledgerColumn(
        aloneURL,
        """
        SELECT (SELECT COUNT(*) FROM files WHERE key NOT LIKE '~a:%') || ' '
          || (SELECT COUNT(*) FROM skill_uses WHERE slot IS NULL)
        """), ["1 0"])

    // On a budget: one byte is spent by the first file, so no second one starts.
    let budgetURL = root.appending(path: "archive-budget.sqlite")
    let budgetIndexer = UsageIndexer(url: budgetURL)
    let cut = run(budgetIndexer, [archive], 1, { _ in })
    check(
      "a pass over budget stops starting files, and says it did not reach the end",
      cut?.reachedEnd == false && (1..<5).contains(uses(cut)))
    expectEqual(
      "having read one file of four", ledgerColumn(budgetURL, "SELECT COUNT(*) FROM files"),
      ["1"])
    let rest = run(budgetIndexer, [archive], nil, { _ in })
    check(
      "the next pass reads the rest from there, each use once",
      rest?.reachedEnd == true && uses(rest) == 5
        && ledgerColumn(budgetURL, "SELECT COUNT(*) FROM files") == ["4"])
    let settled = run(budgetIndexer, [archive], 1, { _ in })
    check(
      "and a budgeted pass with nothing left to read reaches the end",
      settled?.reachedEnd == true && uses(settled) == 5)

    // A share remounted: every copy has a new inode, its bytes and date as they were.
    let copyURL = archiveHome.appending(path: "-work-armada/s1.jsonl")
    let slotsBefore = ledgerColumn(
      budgetURL, "SELECT key || ' ' || slot || ' ' || inode FROM files ORDER BY key")
    let slotKeys = ledgerColumn(budgetURL, "SELECT key || ' ' || slot FROM files ORDER BY key")
    let usesBefore = ledgerColumn(
      budgetURL, "SELECT use_id || ' ' || IFNULL(slot, 'none') FROM skill_uses ORDER BY use_id")
    func replaceInode(_ url: URL, keepDate: Bool) {
      let path = url.path(percentEncoded: false)
      var info = Darwin.stat()
      guard lstat(path, &info) == 0, let bytes = fileManager.contents(atPath: path) else {
        check("could not stat \(path)", false)
        return
      }
      let fresh = path + ".new"
      _ = fileManager.createFile(atPath: fresh, contents: bytes)
      if keepDate {
        var times = [info.st_atimespec, info.st_mtimespec]
        _ = utimensat(AT_FDCWD, fresh, &times, 0)
      }
      _ = rename(fresh, path)
    }
    replaceInode(copyURL, keepDate: true)
    let seen = Blocked<UsageIndexer.Progress>()
    let remounted = run(budgetIndexer, [archive], nil, { seen.value = $0 })
    let slotsAfter = ledgerColumn(
      budgetURL, "SELECT key || ' ' || slot || ' ' || inode FROM files ORDER BY key")
    check(
      "an archive copy whose inode changed and bytes did not is unchanged",
      remounted?.reachedEnd == true && seen.value?.filesTotal == 0 && slotsAfter == slotsBefore)
    replaceInode(copyURL, keepDate: false)
    let touched = run(budgetIndexer, [archive], nil, { seen.value = $0 })
    check(
      "and with a new date too, it is read from its cursor, not from zero",
      touched?.reachedEnd == true && seen.value?.filesTotal == 1 && seen.value?.bytesTotal == 0
        && ledgerColumn(budgetURL, "SELECT key || ' ' || slot FROM files ORDER BY key")
          == slotKeys
    )
    check(
      "and no use moves",
      uses(touched) == 5
        && ledgerColumn(
          budgetURL, "SELECT use_id || ' ' || IFNULL(slot, 'none') FROM skill_uses ORDER BY use_id")
          == usesBefore
    )

    // A live transcript keeps today's rule: a new inode at the same path is a rewrite.
    let liveURL = live.root.appending(path: "-work-armada/s1.jsonl")
    let liveSlot = ledgerColumn(aloneURL, "SELECT slot FROM files WHERE key = 's1'")
    replaceInode(liveURL, keepDate: true)
    _ = run(aloneIndexer, [live], nil, { _ in })
    check(
      "a live transcript under a new inode is still read again from zero",
      ledgerColumn(aloneURL, "SELECT slot FROM files WHERE key = 's1'") != liveSlot)
  }

  static func usageLedger() {
    section("StableHash and LocalDay")
    expectEqual(
      "FNV-1a of nothing is its offset basis", StableHash.fnv1a64([UInt8]()),
      0xcbf2_9ce4_8422_2325)
    expectEqual(
      "and of \"a\" the published value, the same in every process",
      StableHash.fnv1a64(Array("a".utf8)), 0xaf63_dc4c_8601_ec8c)
    expectEqual(
      "a day is the local one", LocalDay.key(date("2026-09-13T23:30:00Z"), calendar: paris),
      20_260_914)
    expectEqual(
      "in UTC the same instant is the day before",
      LocalDay.key(date("2026-09-13T23:30:00Z"), calendar: utc), 20_260_913)
    expectEqual(
      "stepping back across a month", LocalDay.adding(-6, to: 20_260_903, calendar: utc),
      20_260_828)
  }

  static func usageLines() {
    section("Usage lines")
    let event = ClaudeUsageLine.parse(Data(claudeLine(id: "msg_1").utf8))
    check(
      "an assistant line is one event with its four token kinds",
      event?.messageID == "msg_1"
        && event?.tokens == TokenTally(fresh: 2, cacheWrite: 100, cacheRead: 1_000, output: 50))
    expectEqual(
      "missing cache fields count as zero rather than dropping the message",
      ClaudeUsageLine.parse(Data(claudeLine(id: "m", write: nil, read: nil).utf8))?.tokens.total,
      52)
    check(
      "a synthetic message is not usage",
      ClaudeUsageLine.parse(Data(claudeLine(id: "m", model: "<synthetic>").utf8)) == nil)
    check(
      "nor is a line without a message id",
      ClaudeUsageLine.parse(
        Data(
          #"{"type":"assistant","timestamp":"2026-09-14T10:00:00Z","message":{"model":"claude-opus-5","usage":{"input_tokens":1,"output_tokens":1}}}"#
            .utf8)) == nil)
    check(
      "nor a user line that mentions usage",
      ClaudeUsageLine.parse(Data(#"{"type":"user","message":{"content":"\"usage\""}}"#.utf8))
        == nil)

    let tokens = CodexUsageLine.parse(
      Data(
        codexTokens(1_000, cached: 800, output: 40, reasoning: 10, at: "2026-09-14T10:00:00Z")
          .utf8))
    if case .tokenCount(let cumulative, _) = tokens {
      expectEqual(
        "Codex input includes the cached part, so fresh is the rest",
        cumulative.delta(from: nil),
        TokenTally(fresh: 200, cacheWrite: 0, cacheRead: 800, output: 40, reasoning: 10))
    } else {
      check("a token_count line parses", false)
    }
    check(
      "a token_count with no info yet is nothing",
      CodexUsageLine.parse(
        Data(
          #"{"timestamp":"2026-09-14T10:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null}}"#
            .utf8)) == nil)
    check(
      "turn_context carries the model",
      CodexUsageLine.parse(
        Data(#"{"type":"turn_context","payload":{"model":"gpt-5.4","cwd":"/work"}}"#.utf8))
        == .turnContext(model: "gpt-5.4"))
    check(
      "session_meta carries the folder and whether it is a subagent",
      CodexUsageLine.parse(
        Data(
          #"{"type":"session_meta","payload":{"id":"x","cwd":"/work","parent_thread_id":"p"}}"#
            .utf8)) == .meta(cwd: "/work", isChild: true))
  }

  /// Feeds `buffers` to an ingest one after another, carrying what it did not consume, the
  /// way the indexer's chunked reads do. Totals per day.
  static func ingest(
    _ buffers: [Data], seen: inout Set<UInt64>, cursor: inout IngestCursor, codex: Bool = false
  ) -> [Int: TokenTally] {
    var totals: [Int: TokenTally] = [:]
    var pending = Data()
    // Skills read alongside, from the same byte, so only tokens are in play here.
    var skills = SkillCursor(offset: cursor.offset)
    for buffer in buffers {
      pending.append(buffer)
      let used =
        codex
        ? FileIngest.codex(
          pending, cursor: &cursor, calendar: utc, claim: { seen.insert($0).inserted },
          sink: { totals[$0.day, default: TokenTally()] += $0.tokens })
        : FileIngest.claude(
          pending, base: cursor.offset, cursor: &cursor, skills: &skills, tokens: true,
          subagent: false, calendar: utc, claim: { seen.insert($0).inserted },
          sink: { totals[$0.day, default: TokenTally()] += $0.tokens }, skill: { _ in false },
          reply: { _, _ in })
      pending = Data(pending.dropFirst(used))
    }
    return totals
  }

  /// A reply `FileIngest.claude` handed back: the uses it answers and what the person said.
  struct SkillReply: Equatable {
    let ids: [String]
    let text: String
  }

  /// What one run of the two-cursor Claude ingest did.
  struct SkillRead {
    var tokens = TokenTally()
    var sinks = 0
    var uses: [String] = []
    var replies: [SkillReply] = []
  }

  /// Feeds `buffers`, the first starting at file offset `base`, to the Claude ingest with
  /// both cursors, carrying what it did not consume. `claimed` is what `skill` answers.
  static func skillIngest(
    _ buffers: [Data], base: Int64 = 0, cursor: inout IngestCursor, skills: inout SkillCursor,
    tokens: Bool = true, subagent: Bool = false, claimed: Bool = true
  ) -> SkillRead {
    var read = SkillRead()
    var seen: Set<UInt64> = []
    var start = base
    var pending = Data()
    for buffer in buffers {
      pending.append(buffer)
      let used = FileIngest.claude(
        pending, base: start, cursor: &cursor, skills: &skills, tokens: tokens,
        subagent: subagent, calendar: utc, claim: { seen.insert($0).inserted },
        sink: {
          read.sinks += 1
          read.tokens += $0.tokens
        },
        skill: {
          read.uses.append($0.event.useID)
          return claimed
        },
        reply: { read.replies.append(SkillReply(ids: $0, text: $1)) })
      pending = Data(pending.dropFirst(used))
      start += Int64(used)
    }
    return read
  }

  static func sum(_ totals: [Int: TokenTally]) -> TokenTally {
    totals.values.reduce(TokenTally(), +)
  }

  static func usageIngest() {
    section("FileIngest")
    let opening =
      #"{"type":"user","cwd":"/work/armada","sessionId":"s1","timestamp":"2026-09-13T23:29:00.000Z"}"#
    let first = (0..<3).map { _ in claudeLine(id: "msg_a", at: "2026-09-13T23:30:00.000Z") }
    // The agent's shell `cd`s: later lines carry a subfolder, and the session still belongs
    // to the folder it started in.
    let second = (0..<3).map { _ in
      claudeLine(
        id: "msg_b", output: 70, at: "2026-09-14T00:30:00.000Z", cwd: "/work/armada/apps/apple")
    }
    let whole = ndjson([opening] + first + second)

    var seen: Set<UInt64> = []
    var cursor = IngestCursor()
    let once = ingest([whole], seen: &seen, cursor: &cursor)
    expectEqual(
      "each message counts once, on its own day", once,
      [
        20_260_913: TokenTally(fresh: 2, cacheWrite: 100, cacheRead: 1_000, output: 50),
        20_260_914: TokenTally(fresh: 2, cacheWrite: 100, cacheRead: 1_000, output: 70),
      ])
    expectEqual("the session belongs to the folder it started in", cursor.cwd, "/work/armada")
    expectEqual("the cursor ends after the last whole line", cursor.offset, Int64(whole.count))

    var splitsAgree = true
    for split in 1..<whole.count {
      var splitSeen: Set<UInt64> = []
      var splitCursor = IngestCursor()
      let parts = [Data(whole.prefix(split)), Data(whole.dropFirst(split))]
      if ingest(parts, seen: &splitSeen, cursor: &splitCursor) != once
        || splitCursor.offset != Int64(whole.count)
      {
        splitsAgree = false
      }
    }
    check("the same totals whichever byte a read stops at", splitsAgree)

    var partialSeen: Set<UInt64> = []
    var partialCursor = IngestCursor()
    _ = ingest(
      [whole + Data(claudeLine(id: "msg_c").utf8.prefix(40))], seen: &partialSeen,
      cursor: &partialCursor)
    expectEqual(
      "a line still being written is left for the next read", partialCursor.offset,
      Int64(whole.count))

    // A resumed or mirrored transcript copies msg_b under a new session id, then goes on.
    let mirror = ndjson(
      [#"{"type":"bridge-session","sessionId":"s2"}"#]
        + (0..<2).map { _ in
          claudeLine(id: "msg_b", output: 70, at: "2026-09-14T00:30:00.000Z", session: "s2")
        }
        + [claudeLine(id: "msg_d", output: 5, at: "2026-09-14T01:00:00.000Z", session: "s2")])
    func both(_ one: Data, _ two: Data) -> TokenTally {
      var shared: Set<UInt64> = []
      var oneCursor = IngestCursor()
      var twoCursor = IngestCursor()
      let a = ingest([one], seen: &shared, cursor: &oneCursor)
      let b = ingest([two], seen: &shared, cursor: &twoCursor)
      return sum(a) + sum(b)
    }
    let forward = both(whole, mirror)
    expectEqual("a message copied into a second transcript counts once", forward.output, 125)
    expectEqual("whichever transcript is read first", both(mirror, whole), forward)

    section("FileIngest, skills")
    let lines = [
      claudeLine(id: "msg_a"),
      skillToolLine(ids: ["toolu_1"], skills: ["code-health"]),
      claudeLine(id: "msg_b", output: 70),
      skillToolLine(ids: ["toolu_2"], skills: ["simplify"], uuid: "e2"),
    ]
    let mixed = ndjson(lines)
    var tokenSeen: Set<UInt64> = []
    var tokenCursor = IngestCursor()
    let tokensAlone = sum(ingest([mixed], seen: &tokenSeen, cursor: &tokenCursor))

    var freshCursor = IngestCursor()
    var freshSkills = SkillCursor()
    let fresh = skillIngest([mixed], cursor: &freshCursor, skills: &freshSkills)
    check(
      "a fresh read counts the same tokens as before",
      fresh.tokens == tokensAlone
        && fresh.tokens == TokenTally(fresh: 4, cacheWrite: 200, cacheRead: 2_000, output: 120))
    expectEqual("and hands over each use once", fresh.uses, ["a:toolu_1", "a:toolu_2"])
    check(
      "both cursors end after the last whole line",
      freshCursor.offset == Int64(mixed.count) && freshSkills.offset == Int64(mixed.count))

    var backfillCursor = IngestCursor()
    backfillCursor.offset = Int64(mixed.count)
    var backfillSkills = SkillCursor()
    let backfill = skillIngest([mixed], cursor: &backfillCursor, skills: &backfillSkills)
    expectEqual("a backfill counts no tokens", backfill.sinks, 0)
    expectEqual("but every use", backfill.uses, ["a:toolu_1", "a:toolu_2"])
    expectEqual(
      "and leaves the token cursor where it was", backfillCursor.offset, Int64(mixed.count))
    expectEqual("the skill cursor catches up", backfillSkills.offset, Int64(mixed.count))
    expectEqual("the folder is learnt on a backfill too", backfillCursor.cwd, "/work/armada")

    var overlapCursor = IngestCursor()
    overlapCursor.offset = Int64(ndjson(Array(lines.prefix(1))).count)
    var overlapSkills = SkillCursor()
    let overlap = skillIngest([mixed], cursor: &overlapCursor, skills: &overlapSkills)
    expectEqual(
      "tokens count only from the token cursor on", overlap.tokens,
      TokenTally(fresh: 2, cacheWrite: 100, cacheRead: 1_000, output: 70))
    expectEqual("skills from their own", overlap.uses, ["a:toolu_1", "a:toolu_2"])

    var archiveCursor = IngestCursor()
    var archiveSkills = SkillCursor()
    let archive = skillIngest(
      [mixed], cursor: &archiveCursor, skills: &archiveSkills, tokens: false)
    expectEqual("with tokens off nothing is sunk", archive.sinks, 0)
    check(
      "and both cursors still advance",
      archiveCursor.offset == Int64(mixed.count) && archiveSkills.offset == Int64(mixed.count))
    expectEqual("the folder is still learnt", archiveCursor.cwd, "/work/armada")

    let use = ndjson([skillToolLine(ids: ["toolu_1"], skills: ["code-health"])])
    let pushback = ndjson([
      humanLine(text: "loading skill", uuid: "m1").replacingOccurrences(
        of: #""type":"user","#, with: #""type":"user","isMeta":true,"#),
      humanLine(text: "no"),
    ])
    var replyCursor = IngestCursor()
    var replySkills = SkillCursor()
    let replied = skillIngest([use, pushback], cursor: &replyCursor, skills: &replySkills)
    expectEqual(
      "the person's next message is the use's reply, past a meta line", replied.replies,
      [SkillReply(ids: ["a:toolu_1"], text: "no")])
    expectEqual("and nothing waits after it", replySkills.awaiting, [])

    var subagentCursor = IngestCursor()
    var subagentSkills = SkillCursor()
    let subagentRead = skillIngest(
      [use, pushback], cursor: &subagentCursor, skills: &subagentSkills, subagent: true)
    expectEqual("a subagent's use is counted", subagentRead.uses, ["a:toolu_1"])
    expectEqual("but gets no reply", subagentRead.replies, [])

    var unclaimedCursor = IngestCursor()
    var unclaimedSkills = SkillCursor()
    let unclaimed = skillIngest(
      [use], cursor: &unclaimedCursor, skills: &unclaimedSkills, claimed: false)
    check(
      "a use counted before never waits for a reply",
      unclaimed.uses == ["a:toolu_1"] && unclaimedSkills.awaiting.isEmpty)

    let head = ndjson([claudeLine(id: "msg_a")])
    let writing = skillToolLine(ids: ["toolu_9"], skills: ["code-health"])
    var writingCursor = IngestCursor()
    var writingSkills = SkillCursor()
    let unfinished = skillIngest(
      [head + Data(writing.utf8)], cursor: &writingCursor, skills: &writingSkills)
    expectEqual("a Skill line still being written is not counted", unfinished.uses, [])
    expectEqual("and the skill cursor stops before it", writingSkills.offset, Int64(head.count))
    let finished = skillIngest(
      [ndjson([writing])], base: writingSkills.offset, cursor: &writingCursor,
      skills: &writingSkills)
    expectEqual("once finished it counts once", finished.uses, ["a:toolu_9"])

    section("FileIngest, Codex")
    let meta =
      #"{"timestamp":"2026-09-14T09:00:00.000Z","type":"session_meta","payload":{"id":"p","cwd":"/work/armada"}}"#
    let turn =
      #"{"timestamp":"2026-09-14T09:00:01.000Z","type":"turn_context","payload":{"model":"gpt-5.4"}}"#
    let history = [(1_000, 800, 40), (2_500, 2_000, 90), (4_000, 3_500, 150), (6_000, 5_000, 200)]
      .enumerated().map { index, tuple in
        codexTokens(
          tuple.0, cached: tuple.1, output: tuple.2, at: "2026-09-14T09:0\(index + 1):00.000Z")
      }
    let parent = ndjson([meta, turn] + history)
    let forkMeta = meta.replacingOccurrences(
      of: #""id":"p""#, with: #""id":"f","forked_from_id":"p""#)
    let fork = ndjson(
      [forkMeta, turn] + history
        + [codexTokens(7_000, cached: 5_900, output: 260, at: "2026-09-14T10:00:00.000Z")])
    var codexSeen: Set<UInt64> = []
    var parentCursor = IngestCursor()
    var forkCursor = IngestCursor()
    let parentTotal = sum(ingest([parent], seen: &codexSeen, cursor: &parentCursor, codex: true))
    let forkTotal = sum(ingest([fork], seen: &codexSeen, cursor: &forkCursor, codex: true))
    expectEqual("a rollout adds up to its last cumulative total", parentTotal.total, 6_200)
    expectEqual(
      "a fork adds only what came after the history it replayed", forkTotal.total, 1_060)
    expectEqual("the folder comes from session_meta", forkCursor.cwd, "/work/armada")

    let falling = ndjson([
      meta, turn,
      codexTokens(1_000, cached: 0, output: 0, at: "2026-09-14T09:01:00.000Z"),
      codexTokens(500, cached: 0, output: 0, at: "2026-09-14T09:02:00.000Z"),
      codexTokens(800, cached: 0, output: 0, at: "2026-09-14T09:03:00.000Z"),
    ])
    var fallingSeen: Set<UInt64> = []
    var fallingCursor = IngestCursor()
    expectEqual(
      "a total that goes down restarts the count rather than subtracting",
      sum(ingest([falling], seen: &fallingSeen, cursor: &fallingCursor, codex: true)).total,
      1_300)

    let switched = ndjson([
      meta, turn,
      codexTokens(1_000, cached: 0, output: 0, at: "2026-09-14T09:01:00.000Z"),
      #"{"timestamp":"2026-09-14T09:01:30.000Z","type":"turn_context","payload":{"model":"gpt-5.4-mini"}}"#,
      codexTokens(1_600, cached: 0, output: 0, at: "2026-09-14T09:02:00.000Z"),
    ])
    var modelSeen: Set<UInt64> = []
    var modelCursor = IngestCursor()
    var models: [String: Int] = [:]
    _ = FileIngest.codex(
      switched, cursor: &modelCursor, calendar: utc, claim: { modelSeen.insert($0).inserted },
      sink: { models[$0.model, default: 0] += $0.tokens.total })
    expectEqual(
      "each delta goes to the model of the turn it came from", models,
      ["gpt-5.4": 1_000, "gpt-5.4-mini": 600])
  }

  static func skillLines() {
    section("Skill lines")
    func parse(_ line: String, wantHuman: Bool = false) -> [ClaudeSkillLine.Event] {
      ClaudeSkillLine.parse(Data(line.utf8), wantHuman: wantHuman)
    }
    func uses(_ line: String) -> [SkillUseEvent] {
      parse(line).compactMap { if case .use(let use) = $0 { use } else { nil } }
    }

    let auto = uses(skillToolLine(ids: ["toolu_1"], skills: ["superpowers:brainstorming"]))
    check(
      "a Skill tool_use is one automatic use, keyed on its tool_use id",
      auto.count == 1 && auto.first?.useID == "a:toolu_1" && auto.first?.kind == .auto
        && auto.first?.skill == "superpowers:brainstorming" && auto.first?.entryUUID == "e1")
    expectEqual(
      "and is stamped with the line's time", auto.first?.at,
      date("2026-10-24T21:51:53.591Z"))
    expectEqual(
      "two Skill calls in one line are two uses",
      uses(skillToolLine(ids: ["toolu_1", "toolu_2"], skills: ["a", "b"])).map(\.useID),
      ["a:toolu_1", "a:toolu_2"])
    check(
      "a Skill call without a timestamp is skipped",
      uses(skillToolLine(ids: ["t"], skills: ["a"], at: "")).isEmpty)

    let slash = uses(slashLine(name: "code-health", uuid: "u1", args: "src/", cwd: "/w/a"))
    check(
      "a typed /name is one slash use, keyed on its instant, folder and name, with its args",
      slash.count == 1 && slash.first?.useID == "s:1792878600000|/w/a|code-health"
        && slash.first?.kind == .slash && slash.first?.skill == "code-health"
        && slash.first?.args == "src/" && slash.first?.entryUUID == "u1")
    expectEqual(
      "a fork's copy, with a new uuid and session, has the same key",
      uses(slashLine(name: "code-health", uuid: "u2", cwd: "/w/a", session: "s2")).map(\.useID),
      slash.map(\.useID))
    expectEqual(
      "two spellings of one instant, and a folder with a trailing slash, give the same key",
      uses(slashLine(name: "code-health", cwd: "/w/a/", at: "2026-10-24T21:50:00Z"))
        .map(\.useID), slash.map(\.useID))
    expectEqual(
      "a line with no cwd of its own keys on an empty folder",
      uses(slashLine(name: "code-health")).map(\.useID),
      ["s:1792878600000||code-health"])
    let nameFirst = uses(slashLine(name: "compact", order: .nameFirst))
    check(
      "the name-first order of built-ins and old commands is read too, empty args as nil",
      nameFirst.count == 1 && nameFirst.first?.skill == "compact"
        && nameFirst.first?.args == nil)
    check(
      "a message quoting <command-name> past its start is not a use",
      uses(
        humanLine(
          text:
            "[Workflow harness — user request] … <command-name>/code-health</command-name>"
        )
      ).isEmpty)
    for type in ["api-request-blob", "attachment", "api-request-shape"] {
      check(
        "nor is the slash text inside an \(type) entry",
        uses(
          slashLine(name: "code-health").replacingOccurrences(
            of: #""type":"user""#, with: #""type":"\#(type)""#)
        ).isEmpty)
    }
    expectEqual("invalid JSON is nothing", parse(#"{"type":"user","Skill"#, wantHuman: true), [])

    let typed = humanLine(text: "no, that's wrong")
    expectEqual(
      "a typed message is reported when asked for", parse(typed, wantHuman: true),
      [.human("no, that's wrong")])
    expectEqual("and only then", parse(typed, wantHuman: false), [])
    expectEqual(
      "a meta entry is not something the person typed",
      parse(
        typed.replacingOccurrences(of: #""type":"user","#, with: #""type":"user","isMeta":true,"#),
        wantHuman: true), [])
    expectEqual(
      "nor is a tool result, even with text beside it",
      parse(
        #"{"type":"user","uuid":"h2","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"ok"},{"type":"text","text":"looks fine"}]}}"#,
        wantHuman: true), [])
    let markedSlash = slashLine(name: "code-health").replacingOccurrences(
      of: #""message":"#, with: #""toolUseResult":{"type":"tool_result"},"message":"#)
    check(
      "a tool result's marker never hides a typed command, awaiting a reply or not",
      [true, false].allSatisfy { wantHuman in
        parse(markedSlash, wantHuman: wantHuman).map { event -> String in
          if case .use(let use) = event { use.skill } else { "" }
        } == ["code-health"]
      })
    check(
      "nor a Skill call",
      parse(
        skillToolLine(ids: ["toolu_t"], skills: ["simplify"]).replacingOccurrences(
          of: #""message":"#, with: #""toolUseResult":{"type":"tool_result"},"message":"#),
        wantHuman: true
      ).count == 1)
    expectEqual(
      "nor a local command's output",
      parse(
        humanLine(text: "<local-command-stdout>done</local-command-stdout>"), wantHuman: true),
      [])
    expectEqual(
      "nor a slash command",
      parse(slashLine(name: "compact", order: .nameFirst), wantHuman: true)
        .filter { if case .human = $0 { true } else { false } }, [])
    func flagged(_ flag: String) -> String {
      typed.replacingOccurrences(of: #""type":"user","#, with: #""type":"user",\#(flag),"#)
    }
    expectEqual(
      "nor a compaction summary",
      parse(flagged(#""isCompactSummary":true"#), wantHuman: true), [])
    expectEqual(
      "nor a turn whose origin is a task notification",
      parse(flagged(#""origin":{"kind":"task-notification"}"#), wantHuman: true), [])
    expectEqual(
      "nor one another session sent",
      parse(flagged(#""turnOrigin":"peer""#), wantHuman: true), [])
    expectEqual(
      "but one marked human is",
      parse(flagged(#""origin":{"kind":"human"},"turnOrigin":"human""#), wantHuman: true),
      [.human("no, that's wrong")])
    expectEqual(
      "a task notification is not typed, even without an origin",
      parse(humanLine(text: "<task-notification>\n<status>completed</status>"), wantHuman: true),
      [])
    expectEqual(
      "the editor's open-file block is dropped and the person's words beside it kept",
      parse(
        #"{"type":"user","uuid":"h4","message":{"role":"user","content":[{"type":"text","text":"<ide_opened_file>The user opened a file</ide_opened_file>"},{"type":"text","text":"fix it"}]}}"#,
        wantHuman: true), [.human("fix it")])
    expectEqual(
      "a list of nothing but injected tags is not typed",
      parse(
        #"{"type":"user","uuid":"h5","message":{"role":"user","content":[{"type":"text","text":"<ide_opened_file>a file</ide_opened_file>"},{"type":"text","text":" <system-reminder>x</system-reminder>"}]}}"#,
        wantHuman: true), [])
    expectEqual(
      "a < that opens no tag is the person's",
      parse(humanLine(text: "<3 thanks"), wantHuman: true), [.human("<3 thanks")])
    expectEqual(
      "pressing Esc is the person pushing back",
      parse(humanLine(text: "[Request interrupted by user]"), wantHuman: true),
      [.human("[Request interrupted by user]")])
    expectEqual(
      "a message sent as text blocks is read from them",
      parse(
        #"{"type":"user","uuid":"h3","message":{"role":"user","content":[{"type":"text","text":"try again"}]}}"#,
        wantHuman: true), [.human("try again")])

    let long = ClaudeSkillLine.excerpt(String(repeating: "é", count: 499) + "😀😀")
    check(
      "an excerpt is cut at 500 characters on a character boundary, still valid UTF-8",
      long?.count == 500 && long.map { String(decoding: Data($0.utf8), as: UTF8.self) } == long
        && long?.hasSuffix("é😀") == true)
    check("an excerpt of only whitespace is nil", ClaudeSkillLine.excerpt("   ") == nil)
  }

  static func projectStats() {
    section("ProjectStats")
    func row(
      _ day: Int, _ cwd: String, _ model: String = "claude-opus-5", account: String = "/a",
      vendor: UsageVendor = .claude, output: Int
    ) -> UsageRow {
      UsageRow(
        day: day, cwd: cwd, account: account, vendor: vendor, model: model,
        tokens: TokenTally(output: output))
    }
    func session(
      _ id: String, _ cwd: String, lastAt: String, vendor: UsageVendor = .claude,
      isChild: Bool = false
    ) -> UsageSessionRow {
      UsageSessionRow(
        account: "/a", vendor: vendor, sessionID: id, cwd: cwd,
        firstAt: date(lastAt).addingTimeInterval(-600), lastAt: date(lastAt), isChild: isChild)
    }
    let ledger = UsageLedgerSnapshot(
      generation: 1,
      rows: [
        row(20_260_914, "/work/armada", output: 1),
        // Six days before today: the oldest day inside seven.
        row(20_260_908, "/work/armada/apps/apple", output: 10),
        row(20_260_907, "/work/armada", output: 100),
        row(
          20_260_801, "/work/armada", "gpt-5.4", account: "/codex", vendor: .codex, output: 1_000),
        row(20_260_914, "/work/armada/apps/website", output: 10_000),
        row(20_260_914, "/work/armada-old", output: 100_000),
      ],
      sessions: [
        session("s1", "/work/armada", lastAt: "2026-09-14T10:00:00Z"),
        session("s2", "/work/armada/apps/apple", lastAt: "2026-09-01T10:00:00Z"),
        session(
          "c1", "/work/armada", lastAt: "2026-09-14T09:00:00Z", vendor: .codex, isChild: true),
      ],
      earliestDay: 20_260_801, firstPassDone: true, skills: [], skillsPassDone: true,
      earliestSkillDay: nil)
    let stats = ProjectStats.compute(
      projects: [
        ProjectPath.Candidate(id: "outer", keys: ["/work/armada"]),
        ProjectPath.Candidate(id: "inner", keys: ["/work/armada/apps/website"]),
      ],
      ledger: ledger, today: date("2026-09-14T12:00:00Z"), calendar: utc)
    expectEqual(
      "seven days counts today and the six before it", stats["outer"]?.tokens[.week]?.output, 11)
    expectEqual("thirty days", stats["outer"]?.tokens[.month]?.output, 111)
    expectEqual("all time", stats["outer"]?.tokens[.all]?.output, 1_111)
    expectEqual(
      "a nested project's tokens are its own, not its parent's",
      stats["inner"]?.tokens[.all]?.output, 10_000)
    check(
      "a sibling folder sharing the name as a prefix counts for neither",
      stats.values.allSatisfy { ($0.tokens[.all]?.output ?? 0) < 100_000 })
    expectEqual(
      "sessions in the window, subagents not counted", stats["outer"]?.sessions[.week], 1)
    expectEqual("sessions all time", stats["outer"]?.sessions[.all], 2)
    expectEqual(
      "last active is the newest session's", stats["outer"]?.lastActive,
      date("2026-09-14T10:00:00Z"))
    expectEqual(
      "split by model, largest first", stats["outer"]?.byModel.map(\.key),
      ["gpt-5.4", "claude-opus-5"])
    expectEqual(
      "and by folder, relative to the project", stats["outer"]?.byFolder.map(\.key).sorted(),
      ["", "apps/apple"])
  }

  // MARK: - SkillStats

  static func skillStats() {
    func use(
      _ skill: String, _ kind: SkillKind, _ cwd: String = "/p/canopy", day: Int = 20_261_103,
      account: String = "/Users/x/.claude", count: Int = 1,
      lastAt: String = "2026-11-03T09:00:00Z"
    ) -> SkillUsageRow {
      SkillUsageRow(
        day: day, cwd: cwd, account: account, vendor: .claude, skill: skill, kind: kind,
        count: count, lastAt: date(lastAt))
    }

    section("SkillCatalog.classify")
    let onDisk: Set<String> = [
      "/Users/x/.claude/commands/distill.md",
      "/Users/x/.claude/skills/code-health/SKILL.md",
      "/Users/x/.claude-work/commands/review.md",
      "/p/canopy/.claude/skills/caresheet/SKILL.md",
      "/p/canopy/.claude/commands/deploy.md",
      "/q/.claude/commands/outside.md",
      // Above home, which the walk never reaches.
      "/p/.claude/skills/above/SKILL.md",
      // Relative to wherever the app runs: a `~tmp` row has no folder to walk.
      "~tmp/.claude/skills/scratch/SKILL.md",
    ]
    var probed: [String] = []
    let sources = SkillCatalog.classify(
      [
        use("marketing:seo-audit", .slash),
        use("brainstorm", .slash),
        use("brainstorm", .auto),
        use("distill", .slash),
        use("code-health", .slash),
        use("review", .slash),
        use("caresheet", .slash, "/p/canopy/sub"),
        use("deploy", .slash, "/p/canopy/sub/deeper"),
        use("outside", .slash, "/q/deep"),
        use("above", .slash, "/p/canopy/sub"),
        use("scratch", .slash, "~tmp"),
        use("compact", .slash, "/p/canopy/sub"),
        use("nowhere", .slash, "/elsewhere/deep"),
      ],
      configs: [
        URL(filePath: "/Users/x/.claude", directoryHint: .isDirectory),
        URL(filePath: "/Users/x/.claude-work", directoryHint: .isDirectory),
      ],
      home: "/p/canopy/",
      fileExists: { path in
        probed.append(path)
        return onDisk.contains(path)
      })
    expectEqual("a name with a colon is a plugin", sources["marketing:seo-audit"], .plugin)
    expectEqual("a name the model called is a skill", sources["brainstorm"], .skill)
    expectEqual("a command in the config folder", sources["distill"], .command)
    expectEqual("a skill in the config folder", sources["code-health"], .skill)
    expectEqual("in any account's config folder", sources["review"], .command)
    expectEqual("a skill in a parent's .claude", sources["caresheet"], .skill)
    expectEqual("a command two folders up", sources["deploy"], .command)
    expectEqual("a folder outside home walks to the root", sources["outside"], .command)
    expectEqual("nothing above home is looked at", sources["above"], .builtin)
    expectEqual("a temp folder is not walked", sources["scratch"], .builtin)
    expectEqual("anything else is built in", sources["compact"], .builtin)
    expectEqual("outside home too", sources["nowhere"], .builtin)
    expectEqual(
      "looked for in each config, then each folder up to the root, the root left out",
      probed.filter { $0.contains("nowhere") },
      [
        "/Users/x/.claude/skills/nowhere/SKILL.md", "/Users/x/.claude/commands/nowhere.md",
        "/Users/x/.claude-work/skills/nowhere/SKILL.md",
        "/Users/x/.claude-work/commands/nowhere.md",
        "/elsewhere/deep/.claude/skills/nowhere/SKILL.md",
        "/elsewhere/deep/.claude/commands/nowhere.md",
        "/elsewhere/.claude/skills/nowhere/SKILL.md", "/elsewhere/.claude/commands/nowhere.md",
      ])
    expectEqual("every name gets a source", sources.count, 12)
    check(
      "a plugin or an auto use never touches the disk",
      !probed.contains { $0.contains("seo-audit") || $0.contains("brainstorm") })
    check(
      "nor does a folder above home, the root, or a temp folder",
      !probed.contains {
        $0.hasPrefix("/p/.claude/") || $0.hasPrefix("/.claude/") || $0.hasPrefix("~")
      })

    section("StatsWindow.floor")
    let today = date("2026-11-03T12:00:00Z")
    expectEqual(
      "seven days starts six days back", StatsWindow.week.floor(today: today, calendar: utc),
      20_261_028)
    expectEqual(
      "thirty days", StatsWindow.month.floor(today: today, calendar: utc), 20_261_005)
    expectEqual("all time has no floor", StatsWindow.all.floor(today: today, calendar: utc), .min)

    section("SkillStats.compute")
    let tallies = SkillStats.compute(
      [
        use("tdd", .auto, "/work/armada", lastAt: "2026-11-03T09:00:00Z"),
        use(
          "tdd", .slash, "/work/armada/apps/apple", day: 20_261_024,
          lastAt: "2026-10-24T10:00:00Z"),
        use("tdd", .auto, "/work/armada", day: 20_260_924, lastAt: "2026-09-24T10:00:00Z"),
        use("tdd", .slash, "/work/armada", account: "/b", count: 4),
        use("tdd", .auto, "/work/armada/apps/website"),
        use("tdd", .auto, "/work/armada-old"),
        use("tdd", .slash, "~tmp", count: 2),
        use("compact", .slash, "/work/armada", day: 20_260_901),
      ],
      projects: [
        ProjectPath.Candidate(id: "outer", keys: ["/work/armada"]),
        ProjectPath.Candidate(id: "inner", keys: ["/work/armada/apps/website"]),
      ],
      sources: ["tdd": .skill, "compact": .builtin], today: today, calendar: utc)
    func tally(
      _ project: String?, _ window: StatsWindow, _ skill: String = "tdd",
      account: String = "/Users/x/.claude"
    ) -> SkillTally? {
      tallies.first {
        $0.projectID == project && $0.account == account && $0.skill == skill
          && $0.window == window
      }
    }
    expectEqual(
      "7d, 30d and all time, as ProjectStats counts them",
      [StatsWindow.week, .month, .all].map { tally("outer", $0)?.total }, [1, 2, 3])
    expectEqual(
      "split into the model's and the person's",
      tally("outer", .month).map { [$0.auto, $0.slash] },
      [1, 1])
    expectEqual(
      "last used is the newest in the window, whatever the row order",
      tally("outer", .all)?.lastAt, date("2026-11-03T09:00:00Z"))
    expectEqual("the source is carried", tally("outer", .all)?.source, .skill)
    expectEqual(
      "each account its own, with its count", tally("outer", .week, account: "/b")?.slash, 4)
    expectEqual(
      "a nested folder goes to the deepest project", tally("inner", .week)?.total, 1)
    expectEqual(
      "outside every project, or in a temp folder, is no project's",
      tally(nil, .week)?.total, 3)
    expectEqual(
      "a window with no use has no tally",
      tallies.filter { $0.skill == "compact" }.map(\.window), [.all])
    expectEqual(
      "one per project, account, skill and window", tallies.count, 3 + 3 + 3 + 3 + 1)

    section("SkillStats summaries and shares")
    func summary(_ window: StatsWindow, _ skill: String = "tdd") -> SkillSummary? {
      SkillStats.summaries(tallies, window: window).first { $0.skill == skill }
    }
    expectEqual(
      "every skill in the window, built-ins left out",
      SkillStats.summaries(tallies, window: .all).map(\.skill), ["tdd"])
    // Week: auto 1 (outer) + 1 (inner) + 1 (armada-old); slash 4 (/b, outer) + 2 (~tmp).
    expectEqual(
      "summed across projects and accounts", summary(.week).map { [$0.auto, $0.slash] }, [3, 6])
    expectEqual(
      "last used is the newest across projects", summary(.all)?.lastAt,
      date("2026-11-03T09:00:00Z"))
    func handTally(_ skill: String, _ total: Int) -> SkillTally {
      SkillTally(
        projectID: "p", account: "/a", skill: skill, source: .skill, window: .week, auto: 0,
        slash: total, lastAt: today)
    }
    let hand = [handTally("b", 3), handTally("a", 3), handTally("c", 5)]
    expectEqual(
      "most used first, then by name", SkillStats.summaries(hand, window: .week).map(\.skill),
      ["c", "a", "b"])
    check(
      "a skill with no use in the window has no summary",
      !SkillStats.summaries(tallies, window: .week).contains { $0.skill == "compact" })
    expectEqual(
      "nor does a window with no use at all", SkillStats.summaries(hand, window: .month), [])
    let byProject = SkillStats.byProject(tallies, skill: "tdd", window: .week)
    expectEqual(
      "per project, most first, outside saved projects last", byProject.map(\.key),
      ["outer", "inner", nil])
    expectEqual(
      "a project's share sums its accounts",
      byProject.first { $0.key == "outer" }?.total,
      [tally("outer", .week), tally("outer", .week, account: "/b")].compactMap { $0?.total }
        .reduce(0, +))
    expectEqual(
      "and carries what was typed", byProject.map(\.slash), [4, 0, 2])
    expectEqual(
      "per account, most first",
      SkillStats.byAccount(tallies, skill: "tdd", window: .week).map { [$0.key, "\($0.total)"] },
      [["/Users/x/.claude", "5"], ["/b", "4"]])
  }

  // MARK: - RecentSessions

  static func recentSessions() {
    section("RecentSessions")
    func row(
      _ id: String, _ cwd: String, _ lastAt: String, account: String = "/a",
      vendor: UsageVendor = .claude, isChild: Bool = false
    ) -> UsageSessionRow {
      UsageSessionRow(
        account: account, vendor: vendor, sessionID: id, cwd: cwd,
        firstAt: date(lastAt).addingTimeInterval(-600), lastAt: date(lastAt), isChild: isChild)
    }
    let candidates = [
      ProjectPath.Candidate(id: "outer", keys: ["/work/armada"]),
      ProjectPath.Candidate(id: "inner", keys: ["/work/armada/apps/website"]),
    ]
    let rows = [
      row("old", "/work/armada", "2026-09-18T09:00:00Z"),
      row("new", "/work/armada/apps/apple", "2026-09-21T09:00:00Z"),
      row("mid", "/work/armada", "2026-09-20T09:00:00Z"),
      row("live", "/work/armada", "2026-09-21T10:00:00Z"),
      row("site", "/work/armada/apps/website", "2026-09-21T11:00:00Z"),
      row("codex", "/work/armada", "2026-09-21T12:00:00Z", vendor: .codex),
      row("child", "/work/armada", "2026-09-21T13:00:00Z", isChild: true),
      row("elsewhere", "/work/other", "2026-09-21T14:00:00Z"),
      row("new", "/work/armada/apps/apple", "2026-09-21T09:00:00Z", account: "/b"),
    ]
    func ids(_ project: String, limit: Int = 8) -> [String] {
      RecentSessions.pick(
        from: rows, project: project, candidates: candidates, live: ["live"], limit: limit
      ).map(\.sessionID)
    }
    expectEqual(
      "newest first, without the live one, another vendor's, a child's or another folder's",
      ids("outer"), ["new", "mid", "old"])
    expectEqual("a nested project keeps its own, as the stats count them", ids("inner"), ["site"])
    expectEqual("the limit keeps the newest", ids("outer", limit: 2), ["new", "mid"])
    expectEqual(
      "an id the ledger holds under two accounts is one row, on the account that sorts first",
      RecentSessions.pick(
        from: rows, project: "outer", candidates: candidates, live: [], limit: 8
      ).filter { $0.sessionID == "new" }.map(\.account), ["/a"])
  }

  // MARK: - SessionHistory

  static func sessionHistory() {
    section("SessionHistory.pick")
    func row(
      _ id: String, _ lastAt: String, account: String = "/a", vendor: UsageVendor = .claude,
      isChild: Bool = false
    ) -> UsageSessionRow {
      UsageSessionRow(
        account: account, vendor: vendor, sessionID: id, cwd: "/work/\(id)",
        firstAt: date(lastAt).addingTimeInterval(-600), lastAt: date(lastAt), isChild: isChild)
    }
    let rows = [
      row("old", "2026-09-18T09:00:00Z"),
      row("new", "2026-09-21T09:00:00Z"),
      row("live", "2026-09-21T10:00:00Z"),
      row("codex", "2026-09-21T12:00:00Z", vendor: .codex),
      row("child", "2026-09-21T13:00:00Z", isChild: true),
      row("theirs", "2026-09-20T09:00:00Z", account: "/b"),
      // The copy a handover staged on /b, written later than the original on /a.
      row("new", "2026-09-21T11:00:00Z", account: "/b"),
    ]
    func ids(_ account: String?) -> [String] {
      SessionHistory.pick(from: rows, account: account, live: ["live"]).map(\.sessionID)
    }
    expectEqual(
      "one account's, newest first, without the live one, another vendor's or a child's",
      ids("/a"), ["new", "old"])
    expectEqual("another account's are its own", ids("/b"), ["new", "theirs"])
    expectEqual(
      "every account's, with an id held by two accounts listed once",
      ids(nil), ["new", "theirs", "old"])
    expectEqual(
      "and that once on the account that wrote it last",
      SessionHistory.pick(from: rows, account: nil, live: []).first { $0.sessionID == "new" }?
        .account, "/b")

    section("SessionHistory.days")
    let now = parisDate(2026, 9, 28, 10)
    let english = Locale(identifier: "en_US")
    func title(_ year: Int, _ month: Int, _ day: Int) -> String {
      SessionHistory.dayTitle(
        for: parisDate(year, month, day, 15), now: now, calendar: paris, locale: english)
    }
    expectEqual("today", title(2026, 9, 28), "Today")
    expectEqual("yesterday", title(2026, 9, 27), "Yesterday")
    expectEqual("earlier this week by weekday", title(2026, 9, 22), "Tuesday")
    expectEqual("a week ago by date", title(2026, 9, 21), "Sep 21")
    expectEqual("another year with its year", title(2025, 12, 31), "Dec 31, 2025")
    let dayRows = [
      UsageSessionRow(
        account: "/a", vendor: .claude, sessionID: "late", cwd: "/w",
        firstAt: parisDate(2026, 9, 27, 22), lastAt: parisDate(2026, 9, 27, 23), isChild: false),
      UsageSessionRow(
        account: "/a", vendor: .claude, sessionID: "early", cwd: "/w",
        firstAt: parisDate(2026, 9, 27, 0), lastAt: parisDate(2026, 9, 27, 1), isChild: false),
      UsageSessionRow(
        account: "/a", vendor: .claude, sessionID: "now", cwd: "/w",
        firstAt: parisDate(2026, 9, 28, 8), lastAt: parisDate(2026, 9, 28, 9), isChild: false),
    ]
    let days = SessionHistory.days(
      SessionHistory.pick(from: dayRows, account: "/a", live: []), now: now, calendar: paris,
      locale: english)
    expectEqual(
      "a day per local calendar day, newest first", days.map(\.title), ["Today", "Yesterday"])
    expectEqual(
      "each day's rows in the order they came", days.map { $0.rows.map(\.sessionID) },
      [["now"], ["late", "early"]])

    section("SessionHistory.matches")
    check("no query matches everything", SessionHistory.matches("  ", title: nil, cwd: "/w"))
    check(
      "a title matches regardless of case and accents",
      SessionHistory.matches("revue", title: "Révue de l'app", cwd: "/w"))
    check(
      "so does the folder",
      SessionHistory.matches("silhouette", title: nil, cwd: "/Users/o/Projects/apps/silhouette"))
    check(
      "every word has to be found, in either",
      SessionHistory.matches(
        "mobile silhouette", title: "Mobile app viability", cwd: "/p/silhouette"))
    check(
      "and a word found in neither is no match",
      !SessionHistory.matches("mobile calque", title: "Mobile app viability", cwd: "/p/silhouette"))

    section("SessionHistory.countLabel")
    expectEqual(
      "the whole history", SessionHistory.countLabel(shown: 1, total: 1, locale: english),
      "1 session")
    expectEqual(
      "in thousands", SessionHistory.countLabel(shown: 1_461, total: 1_461, locale: english),
      "1,461 sessions")
    expectEqual(
      "what a search leaves of it",
      SessionHistory.countLabel(shown: 12, total: 1_461, locale: english),
      "12 of 1,461 sessions")
  }

  // MARK: - SessionState

  static func sessionState() {
    section("SessionState")
    func resolve(_ reported: SessionState?, wrote: Bool, awaiting: Bool = false)
      -> SessionState
    {
      SessionState.resolve(
        reported: reported, wrote: wrote, hasTranscript: true, awaitingTool: { awaiting })
    }
    expectEqual(
      "a write does not hide a session the registry says is waiting",
      resolve(.waiting, wrote: true), .waiting)
    expectEqual(
      "nor turn a reported idle into working", resolve(.idle, wrote: true), .idle)
    expectEqual(
      "a reported busy session on an unanswered tool_use is running a tool, write or not",
      resolve(.working, wrote: true, awaiting: true), .runningTool)
    expectEqual(
      "and working otherwise", resolve(.working, wrote: true), .working)
    expectEqual(
      "with no reported status, a write is the evidence of work",
      resolve(nil, wrote: true), .working)
    expectEqual(
      "and silence after it is idle, or a tool call", resolve(nil, wrote: false, awaiting: true),
      .runningTool)
    expectEqual(
      "a session with no transcript yet is idle",
      SessionState.resolve(reported: nil, wrote: false, hasTranscript: false) { true }, .idle)
  }

  // MARK: - SessionRegistry

  static func sessionRegistry() {
    section("SessionRegistry")
    func decode(_ json: String) -> SessionRegistry? {
      try? JSONDecoder().decode(SessionRegistry.self, from: Data(json.utf8))
    }
    let odd = decode(
      #"{"pid":42,"sessionId":"s1","cwd":"/work/a","status":3,"updatedAt":"soon","name":"a-1"}"#)
    check(
      "a field of an unexpected type costs that field, not the session",
      odd?.sessionId == "s1" && odd?.status == nil && odd?.updatedAt == nil && odd?.name == "a-1")
    check(
      "but the three it cannot do without are still required",
      decode(#"{"pid":42,"cwd":"/work/a"}"#) == nil)

    let folder = FileManager.default.temporaryDirectory.appending(
      path: "armada-registry-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: folder) }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let pid = getpid()
    try? Data(#"{"pid":\#(pid),"sessionId":"live","cwd":"/work/a"}"#.utf8)
      .write(to: folder.appending(path: "\(pid).json"))
    // Torn under a live process, the parent: a file left by a dead one is never carried.
    let parent = getppid()
    try? Data(#"{"pid":\#(parent),"sessionId":"torn","cw"#.utf8)
      .write(to: folder.appending(path: "\(parent).json"))
    try? Data(#"{"pid":999999,"sessi"#.utf8).write(to: folder.appending(path: "999999.json"))
    let scanned = SessionRegistry.scanReporting(in: folder)
    expectEqual("a whole file is read", scanned.registries.map(\.sessionId), ["live"])
    expectEqual(
      "and one that did not decode is named by its pid, if that process is alive",
      scanned.undecoded, [parent])

    let held = decode(#"{"pid":\#(parent),"sessionId":"torn","cwd":"/work/b"}"#)!
    let gone = decode(#"{"pid":8,"sessionId":"ended","cwd":"/work/c"}"#)!
    expectEqual(
      "a session whose file did not decode this time is carried, one whose file is gone is not",
      SessionRegistry.carried(held: [held, gone], scanned: scanned).map(\.sessionId),
      ["live", "torn"])
  }

  // MARK: - ClaudeConfigFolder

  static func claudeConfigFolder() {
    section("ClaudeConfigFolder")
    // `/var/folders/…` on disk is `/private/var/folders/…`, the spelling FSEvents reports:
    // the same mismatch a symlinked `~/.claude` makes, with no symlink to set up.
    let home = URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
      .appending(path: "armada-home-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: home) }
    let base = home.appending(path: ".claude", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(
      at: base.appending(path: "sessions"), withIntermediateDirectories: true)
    let folder = ClaudeConfigFolder(
      base: base, usageJSON: home.appending(path: ".claude.json"))
    let resolved = resolvedPath(folder.sessionsDir.path(percentEncoded: false)) ?? ""
    let registries = folder.registryPaths
    check(
      "a registry event under the resolved path is the folder's",
      registries.contains("\(resolved)/123.json"))
    let spelled = folder.sessionsDir.appending(path: "123.json").path(percentEncoded: false)
    check("and one under the path as spelled", registries.contains(spelled))
    check("a sibling folder's is not", !registries.contains("\(resolved)-old/123.json"))

    try? FileManager.default.createSymbolicLink(
      at: home.appending(path: ".claude-alias"), withDestinationURL: base)
    expectEqual(
      "a symlink to a folder already found is not a second account",
      ClaudeConfigFolder.discoverAll(environment: [:], home: home).count, 1)
  }

  // MARK: - ConsoleProfiles

  static func consoleProfiles() {
    section("ConsoleProfiles")
    let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
    expectEqual(
      "the store is ~/.config/anthropic by default",
      ConsoleProfiles.directory(environment: [:], home: home).path(percentEncoded: false),
      "/Users/someone/.config/anthropic/")
    expectEqual(
      "and ANTHROPIC_CONFIG_DIR moves it",
      ConsoleProfiles.directory(environment: ["ANTHROPIC_CONFIG_DIR": "/tmp/p"], home: home)
        .path(percentEncoded: false), "/tmp/p/")
    expectEqual(
      "a relative one is ignored rather than read against Armada's own folder",
      ConsoleProfiles.directory(environment: ["ANTHROPIC_CONFIG_DIR": "p"], home: home)
        .path(percentEncoded: false), "/Users/someone/.config/anthropic/")

    check("a plain name is valid", ConsoleProfiles.isValidName("work-2.api_x"))
    check("a space is not", !ConsoleProfiles.isValidName("my work"))
    check("nor a slash", !ConsoleProfiles.isValidName("../x"))
    check("nor a dot alone", !ConsoleProfiles.isValidName("."))
    check("nor an accent", !ConsoleProfiles.isValidName("équipe"))
    check("nor nothing", !ConsoleProfiles.isValidName(""))

    let store = FileManager.default.temporaryDirectory.appending(
      path: "armada-unit-profiles-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: store) }
    expectEqual(
      "no store lists no profile", ConsoleProfiles.names(in: store), [String]())
    let configs = store.appending(path: "configs", directoryHint: .isDirectory)
    let credentials = store.appending(path: "credentials", directoryHint: .isDirectory)
    for folder in [configs, credentials] {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    let files = [
      "zeta.json", "default.json", "Alpha.json", "bad name.json", "notes.txt", "gone.json",
    ]
    for file in files {
      FileManager.default.createFile(
        atPath: configs.appending(path: file).path(percentEncoded: false), contents: Data("{}".utf8)
      )
      guard file != "gone.json" else { continue }
      FileManager.default.createFile(
        atPath: credentials.appending(path: file).path(percentEncoded: false),
        contents: Data("{}".utf8))
    }
    expectEqual(
      "default first, then by name, skipping what the CLI would refuse or could not sign in with",
      ConsoleProfiles.names(in: store), ["default", "Alpha", "zeta"])

    expectEqual(
      "a Console launch exports the profile, then checks the sign-in",
      Array(LaunchScript.billingLines(.console(profile: "default"), binary: "/x/claude").prefix(2)),
      [
        "export ANTHROPIC_PROFILE='default'",
        #"if ! '/x/claude' auth status --json 2>/dev/null | grep -q '"authMethod": *"oauth_token"'; then"#,
      ])
    expectEqual(
      "and the way back unsets it, over whatever the shell exported",
      LaunchScript.billingLines(.account, binary: "/x/claude"), ["unset ANTHROPIC_PROFILE"])

    // The check run under zsh, against a stub `claude` printing what `auth status` would.
    func guarded(authMethod: String) -> (status: Int32, output: String) {
      let stub = store.appending(path: "claude-\(authMethod)", directoryHint: .notDirectory)
      let body = """
        #!/bin/zsh
        print -r -- '{
          "loggedIn": true,
          "authMethod": "\(authMethod)"
        }'

        """
      FileManager.default.createFile(
        atPath: stub.path(percentEncoded: false), contents: Data(body.utf8),
        attributes: [.posixPermissions: 0o700])
      let script =
        (LaunchScript.billingLines(
          .console(profile: "default"), binary: stub.path(percentEncoded: false))
        + ["echo agent-ran"]).joined(separator: "\n")
      let process = Process()
      process.executableURL = URL(filePath: "/bin/zsh")
      process.arguments = ["-f", "-c", script]
      let output = Pipe()
      process.standardOutput = output
      process.standardError = output
      process.standardInput = FileHandle.nullDevice
      try? process.run()
      process.waitUntilExit()
      return (
        process.terminationStatus,
        String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
      )
    }
    let onProfile = guarded(authMethod: "oauth_token")
    check(
      "a profile that signs in starts the session",
      onProfile.status == 0 && onProfile.output.contains("agent-ran"))
    let fellBack = guarded(authMethod: "claude.ai")
    expectEqual("one that fell back to the plan stops before it", fellBack.status, 1)
    check("without starting", !fellBack.output.contains("agent-ran"))
    check("and says why", fellBack.output.contains("no sign-in"))

    let now = Date(timeIntervalSince1970: 2_000_000_000)
    var ledger = ConsoleSessionLedger()
    ledger.record("old", profile: "default", at: now.addingTimeInterval(-31 * 24 * 60 * 60))
    ledger.record("new", profile: "work", at: now.addingTimeInterval(-60))
    expectEqual("a recorded session names its profile", ledger.profile(for: "new"), "work")
    check("pruning reports that something went", ledger.prune(now: now))
    expectEqual("a month-old session is forgotten", ledger.profile(for: "old"), nil)
    expectEqual("a recent one is kept", ledger.profile(for: "new"), "work")
    check("and a second prune has nothing to do", !ledger.prune(now: now))
    check("a process under a new id keeps its profile", ledger.carry(from: "new", to: "cleared"))
    expectEqual("so the new id is marked", ledger.profile(for: "cleared"), "work")
    check("an unmarked id carries nothing", !ledger.carry(from: "nobody", to: "other"))
    var used = ConsoleSessionLedger()
    used.record("open", profile: "work", at: now.addingTimeInterval(-29 * 24 * 60 * 60))
    check("a session seen running is renewed", used.renew("open", at: now))
    check("but not again the same day", !used.renew("open", at: now.addingTimeInterval(3600)))
    check("an unmarked id is not renewed", !used.renew("nobody", at: now))
    used.prune(now: now.addingTimeInterval(2 * 24 * 60 * 60))
    expectEqual("so it outlives a month from its start", used.profile(for: "open"), "work")
    used.prune(now: now.addingTimeInterval(31 * 24 * 60 * 60))
    expectEqual("and goes a month after its last use", used.profile(for: "open"), nil)
    ledger.forget("cleared")
    expectEqual("a forgotten id is unmarked", ledger.profile(for: "cleared"), nil)
    let roundTrip = (try? JSONEncoder().encode(ledger)).flatMap {
      try? JSONDecoder().decode(ConsoleSessionLedger.self, from: $0)
    }
    expectEqual("the ledger survives being stored", roundTrip, ledger)
  }

  // MARK: - LaunchScript

  static func launchScript() {
    section("LaunchScript")
    expectEqual(
      "a quote is closed, escaped and reopened", LaunchScript.quoted("it's"), #"'it'\''s'"#)
    expectEqual(
      "and nothing inside single quotes expands", LaunchScript.quoted("$HOME `x`"),
      "'$HOME `x`'")
    let prompt = LaunchScript.promptLines(file: "/tmp/a b/prompt.txt")
    expectEqual(
      "the message is read from its file, which is removed before the agent starts",
      prompt.setup, [#"prompt="$(<'/tmp/a b/prompt.txt')""#, #"rm -f '/tmp/a b/prompt.txt'"#])
    expectEqual(
      "and passed as one word the shell does not split or glob", prompt.argument, #""$prompt""#)

    // Run under the zsh the script names, after an agent that exits with `code`.
    func ending(after code: Int32) -> (status: Int32, output: String) {
      let process = Process()
      process.executableURL = URL(filePath: "/bin/zsh")
      let script = (["(exit \(code))"] + LaunchScript.exitLines(command: "claude"))
        .joined(separator: "\n")
      process.arguments = ["-f", "-c", script]
      let output = Pipe()
      process.standardOutput = output
      process.standardError = output
      process.standardInput = FileHandle.nullDevice
      try? process.run()
      process.waitUntilExit()
      let text = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
      return (process.terminationStatus, text)
    }
    let clean = ending(after: 0)
    expectEqual("an agent that exits cleanly leaves a script that exits cleanly", clean.status, 0)
    expectEqual("and prints nothing", clean.output, "")
    check(
      "an agent that fails leaves its status on screen",
      ending(after: 3).output.contains("claude exited with status 3."))
  }

  // MARK: - SessionClosePolicy

  static func sessionClosePolicy() {
    section("SessionClosePolicy")
    let now = date("2026-09-21T10:00:00Z")
    let recent = now.addingTimeInterval(-2)
    expectEqual(
      "an agent waits out a close made two seconds ago",
      SessionClosePolicy.recentClose(for: .agent, last: recent, now: now, throttle: 5), 2)
    check(
      "and closes once the throttle has run",
      SessionClosePolicy.recentClose(
        for: .agent, last: now.addingTimeInterval(-5), now: now, throttle: 5) == nil)
    check(
      "an agent with no close behind it goes at once",
      SessionClosePolicy.recentClose(for: .agent, last: nil, now: now, throttle: 5) == nil)
    check(
      "a person clearing rows is never told to wait",
      SessionClosePolicy.recentClose(for: .person, last: recent, now: now, throttle: 5) == nil)
    check("an agent's close arms the throttle", SessionClosePolicy.armsThrottle(.agent))
    check(
      "a person's does not, so their click cannot refuse an agent",
      !SessionClosePolicy.armsThrottle(.person))
  }

  // MARK: - AgentLaunchBudget

  static func agentLaunchBudget() {
    section("AgentLaunchBudget")
    let now = Date(timeIntervalSince1970: 1_000_000)
    var budget = AgentLaunchBudget()
    check("an empty budget lets a launch go", budget.refusal(at: now) == nil)
    for offset in 0..<(AgentLaunchBudget.limit - 1) {
      budget.record(now.addingTimeInterval(TimeInterval(offset)))
    }
    check(
      "a full room starts back to back",
      budget.refusal(at: now.addingTimeInterval(TimeInterval(AgentLaunchBudget.limit))) == nil)
    budget.record(now.addingTimeInterval(TimeInterval(AgentLaunchBudget.limit)))
    let refusal = budget.refusal(at: now.addingTimeInterval(10))
    check("one more inside the minute is refused", refusal != nil)
    check("and says how long to wait", refusal?.contains("Try again in 50 seconds") == true)
    check(
      "the oldest launch leaving the window frees a place",
      budget.refusal(at: now.addingTimeInterval(AgentLaunchBudget.window)) == nil)
    budget.record(now.addingTimeInterval(AgentLaunchBudget.window + 1))
    expectEqual(
      "recording forgets launches the window passed", budget.launches.count,
      AgentLaunchBudget.limit - 1)
  }

  // MARK: - SessionBatch

  static func sessionBatch() {
    section("SessionBatch")
    expectEqual(
      "a copy keeps the title the row shows",
      SessionBatch.carriedName(title: "API refactor", registryName: "armada", nameSource: nil),
      "API refactor")
    expectEqual(
      "then a name somebody gave it",
      SessionBatch.carriedName(title: nil, registryName: "Release prep", nameSource: "user"),
      "Release prep")
    check(
      "but not one Claude Code derived from the folder",
      SessionBatch.carriedName(title: nil, registryName: "armada", nameSource: "derived") == nil)
    check(
      "and a blank title is no title",
      SessionBatch.carriedName(title: "  ", registryName: nil, nameSource: nil) == nil)

    check(
      "a batch that all went through has nothing to say",
      SessionBatch.report(verb: "moved", attempted: 3, refusals: []) == nil)
    let refusal = SessionBatch.Refusal(name: "Docs", reason: "It has no complete turn yet.")
    expectEqual(
      "a refusal is named once, ahead of a reason that does not name it",
      SessionBatch.line(for: refusal), "Docs: It has no complete turn yet.")
    expectEqual(
      "and not repeated when the reason already does",
      SessionBatch.line(
        for: SessionBatch.Refusal(name: "Docs", reason: "Docs started a turn as you closed it.")),
      "Docs started a turn as you closed it.")
    expectEqual(
      "a partial batch says how many went",
      SessionBatch.report(verb: "moved", attempted: 3, refusals: [refusal]),
      "2 of 3 sessions were moved.\n\nDocs: It has no complete turn yet.")
    let licence = "Armada has no licence and no trial running, so it closes nothing."
    expectEqual(
      "and a reason that is not about any one session is said once",
      SessionBatch.report(
        verb: "closed", attempted: 2,
        refusals: [
          SessionBatch.Refusal(name: "A", reason: licence),
          SessionBatch.Refusal(name: "B", reason: licence),
        ]),
      "None of the 2 sessions were closed.\n\nA, B: \(licence)")
    expectEqual(
      "a short name found inside the reason still gets named",
      SessionBatch.line(for: SessionBatch.Refusal(name: "A", reason: licence)), "A: \(licence)")
    expectEqual(
      "a batch of one that failed reads as one",
      SessionBatch.report(verb: "closed", attempted: 1, refusals: [refusal]),
      "The session was not closed.\n\nDocs: It has no complete turn yet.")
  }

  // MARK: - NewAccount

  static func newAccount() {
    section("NewAccount.check")
    let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
    let taken = "/Users/someone/.claude-work"
    func named(_ typed: String) -> NewAccount.Check {
      NewAccount.check(typed, for: .claude, home: home) {
        $0.path(percentEncoded: false) == taken + "/"
      }
    }
    expectEqual("nothing typed is not an error", named(""), .empty)
    expectEqual("nor is only whitespace", named("  "), .empty)
    expectEqual(
      "a plain name becomes a sibling folder", named("acme"), .ready(folderName: ".claude-acme"))
    expectEqual(
      "surrounding whitespace is dropped", named(" acme "), .ready(folderName: ".claude-acme"))
    expectEqual("the prefix is forgiven", named("claude-acme"), .ready(folderName: ".claude-acme"))
    expectEqual("with its dot too", named(".claude-acme"), .ready(folderName: ".claude-acme"))
    expectEqual(
      "dots, dashes and underscores inside", named("a.b-c_d"), .ready(folderName: ".claude-a.b-c_d")
    )
    check("the prefix alone is refused", isRefused(named("claude-")))
    check("an existing folder is refused", isRefused(named("work")))
    check("a leading dash is refused", isRefused(named("-rf")))
    check("a leading dot is refused", isRefused(named("..")))
    check("a slash is refused", isRefused(named("a/b")))
    check("a space inside is refused", isRefused(named("my work")))
    check("a quote is refused", isRefused(named("it's")))
    check("a non-ASCII letter is refused", isRefused(named("équipe")))
    check("a shell expansion is refused", isRefused(named("$HOME")))
    expectEqual(
      "forty characters are enough",
      named(String(repeating: "a", count: 40)),
      .ready(folderName: ".claude-" + String(repeating: "a", count: 40)))
    check("forty-one are not", isRefused(named(String(repeating: "a", count: 41))))
  }

  static func addedHomes() {
    section("NewAccount, other agents")
    let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
    func named(_ typed: String, _ vendor: NewAccount.Vendor) -> NewAccount.Check {
      NewAccount.check(typed, for: vendor, home: home) { _ in false }
    }
    expectEqual("Codex gets its own stem", named("acme", .codex), .ready(folderName: ".codex-acme"))
    expectEqual(
      "and forgives its own prefix", named("codex-acme", .codex), .ready(folderName: ".codex-acme"))
    expectEqual("Grok Build likewise", named(".grok-acme", .grok), .ready(folderName: ".grok-acme"))
    expectEqual(
      "another agent's prefix is kept as part of the name", named("claude-acme", .codex),
      .ready(folderName: ".codex-claude-acme"))

    section("AddedHomes")
    // A suite named by path, not by name: `removePersistentDomain` empties a named suite but
    // cfprefsd leaves its plist in ~/Library/Preferences, one more file per run. A path puts
    // the file in a folder this check deletes.
    let suiteFolder = FileManager.default.temporaryDirectory.appending(
      path: "armada-unit-defaults-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: suiteFolder, withIntermediateDirectories: true)
    let suite = suiteFolder.appending(path: "defaults").path(percentEncoded: false)
    let defaults = UserDefaults(suiteName: suite)!
    defer {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: suiteFolder)
    }
    AddedHomes.add("/h/.codex-a", for: .codex, in: defaults)
    AddedHomes.add("/h/.codex-a", for: .codex, in: defaults)
    AddedHomes.add("/h/.codex-b", for: .codex, in: defaults)
    expectEqual(
      "a home is remembered once, in order", AddedHomes.paths(for: .codex, in: defaults),
      ["/h/.codex-a", "/h/.codex-b"])
    expectEqual("and per agent", AddedHomes.paths(for: .grok, in: defaults), [])
    AddedHomes.remove("/h/.codex-a", for: .codex, in: defaults)
    expectEqual(
      "and forgotten on request", AddedHomes.paths(for: .codex, in: defaults), ["/h/.codex-b"])

    section("CodexHome.discoverAll, GrokHome.discoverAll with added homes")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-unit-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    func make(_ relative: String) {
      let url = root.appending(path: relative)
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      if relative.hasSuffix("/") {
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
      } else {
        fileManager.createFile(atPath: url.path(percentEncoded: false), contents: Data("{}".utf8))
      }
    }
    make(".codex/sessions/")
    make(".codex-fresh/version.json")
    make(".codex-empty/")
    make(".codex-unlisted/sessions/")
    make(".grok-work/version.json")
    make(".grok-work/sessions/")
    make(".grok-other/user-settings.json")
    make(".grok-other/sessions/")
    func path(_ name: String) -> String { root.appending(path: name).path(percentEncoded: false) }
    let codex = CodexHome.discoverAll(
      environment: [:], home: root,
      added: [path(".codex-fresh"), path(".codex-empty"), path(".codex-missing")]
    ).map { URL(filePath: $0.path).lastPathComponent }
    expectEqual(
      "an added Codex home counts with version.json alone; nothing is found by its name",
      codex, [".codex", ".codex-fresh"])
    let grok = GrokHome.discoverAll(
      environment: [:], home: root, added: [path(".grok-work"), path(".grok-other")]
    ).map { URL(filePath: $0.path).lastPathComponent }
    expectEqual("an added Grok home still has to be xAI's", grok, [".grok-work"])
  }

  static func isRefused(_ check: NewAccount.Check) -> Bool {
    if case .refused = check { return true }
    return false
  }

  // MARK: - Codex automation files

  /// Calls `apiStatus` from a `nonisolated` function body. If the extension that declares it
  /// ever loses its own `nonisolated` (see `Armada/CodexAutomationFile.swift`), `apiStatus`
  /// falls back to this file's `-default-isolation MainActor` and this line stops compiling —
  /// the check is the compile itself, not anything it returns.
  nonisolated static func apiStatusFromNonisolated(_ a: CodexAutomation) -> String { a.apiStatus }

  /// The shape the Codex app's own writer (`dB` in ChatGPT.app's app.asar) produces, with the
  /// person's prompt swapped for one that exercises every escape.
  static let codexGolden = """
    version = 1
    id = "daily-cadence-market-intelligence"
    kind = "cron"
    name = "Daily cadence market intelligence"
    prompt = "Line one\\nSay \\"hi\\"\\tC:\\\\path\\r\\nÉté 🌞"
    status = "PAUSED"
    rrule = "RRULE:FREQ=WEEKLY;BYHOUR=7;BYMINUTE=0;BYDAY=SU,MO,TU,WE,TH,FR,SA"
    model = "gpt-5.5"
    reasoning_effort = "medium"
    execution_environment = "local"
    target = { type = "project", project_id = "d2ef9214-8cf5-41bc-b2c9-31ce7a11ac6b" }
    cwds = ["/Users/olivier/Projects/cadence/cadence-platform"]
    created_at = 1786005649808
    updated_at = 1789932688817

    """

  static func codexAutomationFile() {
    section("Codex automation files")

    guard case .automation(let parsed) = CodexAutomationFile.parse(codexGolden) else {
      check("the golden file parses", false)
      return
    }
    check("the prompt's escapes decode", parsed.prompt == "Line one\nSay \"hi\"\tC:\\path\r\nÉté 🌞")
    check(
      "the project target decodes",
      parsed.target == .project("d2ef9214-8cf5-41bc-b2c9-31ce7a11ac6b"))
    check("cwds decode", parsed.cwds == ["/Users/olivier/Projects/cadence/cadence-platform"])
    check(
      "timestamps decode",
      parsed.createdAt == 1_786_005_649_808 && parsed.updatedAt == 1_789_932_688_817)
    check("it writes back byte for byte", CodexAutomationFile.serialize(parsed) == codexGolden)

    var projectless = parsed
    projectless.target = .projectless
    projectless.model = nil
    projectless.reasoningEffort = nil
    let written = CodexAutomationFile.serialize(projectless)
    check(
      "projectless is an inline table", written.contains("\ntarget = { type = \"projectless\" }\n"))
    check(
      "an absent model writes no line",
      !written.contains("model =") && !written.contains("reasoning_effort ="))
    check(
      "optional keys round-trip",
      {
        var extra = parsed
        extra.notificationPolicy = "failed_runs_only"
        extra.pluginTemplateId = "tpl"
        extra.localEnvironmentConfigPath = "/tmp/env.toml"
        guard
          case .automation(let back) = CodexAutomationFile.parse(
            CodexAutomationFile.serialize(extra))
        else { return false }
        return back == extra
      }())

    let heartbeat = """
      version = 1
      id = "beat"
      kind = "heartbeat"
      name = "Beat"
      prompt = "p"
      status = "ACTIVE"
      rrule = "RRULE:FREQ=MINUTELY;INTERVAL=30"
      target_thread_id = "thread-1"
      created_at = 1
      updated_at = 2

      """
    if case .automation(let beat) = CodexAutomationFile.parse(heartbeat) {
      check(
        "a heartbeat parses with its thread",
        beat.kind == "heartbeat" && beat.targetThreadId == "thread-1")
      check(
        "a heartbeat writes back byte for byte", CodexAutomationFile.serialize(beat) == heartbeat)
    } else {
      check("a heartbeat parses", false)
    }

    func handEdited(_ text: String) -> Bool {
      if case .handEdited = CodexAutomationFile.parse(text) { return true }
      return false
    }
    check("a comment is hand-edited", handEdited(codexGolden + "# note\n"))
    check("an unknown key is hand-edited", handEdited(codexGolden + "color = \"red\"\n"))
    check(
      "a literal string is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(of: "model = \"gpt-5.5\"", with: "model = 'gpt-5.5'")))
    check(
      "a multi-line string is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(of: "model = \"gpt-5.5\"", with: "model = \"\"\"gpt\"\"\"")
      ))
    check(
      "an unknown escape is hand-edited",
      handEdited(codexGolden.replacingOccurrences(of: "\\tC:", with: "\\uC:")))
    check("a duplicate key is hand-edited", handEdited(codexGolden + "name = \"again\"\n"))
    check(
      "version 2 is not an automation",
      {
        if case .notAutomation = CodexAutomationFile.parse(
          codexGolden.replacingOccurrences(of: "version = 1", with: "version = 2"))
        {
          return true
        }
        return false
      }())
    check(
      "a cron without cwds is not an automation",
      {
        let text =
          codexGolden.split(separator: "\n").filter { !$0.hasPrefix("cwds") }
          .joined(separator: "\n") + "\n"
        if case .notAutomation = CodexAutomationFile.parse(text) { return true }
        return false
      }())

    // The schedule check, one case per branch of Codex's `DB`/`EB`.
    let accepted = [
      "RRULE:FREQ=WEEKLY;BYHOUR=7;BYMINUTE=0;BYDAY=SU,MO,TU,WE,TH,FR,SA",
      "RRULE:FREQ=DAILY;BYHOUR=9;BYMINUTE=30",
      "RRULE:FREQ=WEEKLY;BYDAY=MO,WE;BYHOUR=18;BYMINUTE=0",
      "RRULE:FREQ=HOURLY;BYMINUTE=0",
      "RRULE:FREQ=HOURLY;INTERVAL=4",
      "RRULE:FREQ=DAILY;COUNT=1;BYHOUR=8;BYMINUTE=0",
    ]
    for rule in accepted {
      check("accepts \(rule)", CodexAutomationFile.scheduleRefusal(rule) == nil)
    }
    let refused = [
      "RRULE:FREQ=MINUTELY;INTERVAL=5",
      "RRULE:FREQ=MONTHLY;BYMONTHDAY=1",
      "RRULE:FREQ=YEARLY",
      "RRULE:FREQ=HOURLY;BYMINUTE=15",
      "RRULE:FREQ=HOURLY;BYDAY=MO",
      "RRULE:FREQ=DAILY;BYHOUR=25",
      "RRULE:FREQ=DAILY;BYSETPOS=1",
      "DTSTART:20260101T000000Z\nRRULE:FREQ=DAILY",
      "every day at 7",
      "",
    ]
    for rule in refused {
      check("refuses \(rule.debugDescription)", CodexAutomationFile.scheduleRefusal(rule) != nil)
    }
    check(
      "a refusal quotes the rule",
      CodexAutomationFile.scheduleRefusal("RRULE:FREQ=YEARLY")?.contains("FREQ=YEARLY") == true)

    // Review Focus 3: lowercase and a missing prefix are Codex's rule, spelled loosely.
    check(
      "lowercase and no prefix normalise",
      CodexAutomationFile.normalizedRRule("freq=daily;byhour=7;byminute=0")
        == "RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0")
    check(
      "a normalised rule is accepted",
      CodexAutomationFile.scheduleRefusal("freq=daily;byhour=7;byminute=0") == nil)

    check(
      "every day of the week reads as daily",
      CodexAutomationFile.summary(
        "RRULE:FREQ=WEEKLY;BYHOUR=7;BYMINUTE=0;BYDAY=SU,MO,TU,WE,TH,FR,SA")
        == "daily at 07:00")
    check(
      "named days are listed",
      CodexAutomationFile.summary("RRULE:FREQ=WEEKLY;BYDAY=MO,WE;BYHOUR=18;BYMINUTE=0")
        == "weekly on Mon, Wed at 18:00")
    check("hourly", CodexAutomationFile.summary("RRULE:FREQ=HOURLY;BYMINUTE=0") == "hourly")
    check(
      "every 4 hours",
      CodexAutomationFile.summary("RRULE:FREQ=HOURLY;INTERVAL=4") == "every 4 hours")
    check(
      "once",
      CodexAutomationFile.summary("RRULE:FREQ=DAILY;COUNT=1;BYHOUR=8;BYMINUTE=0") == "once at 08:00"
    )
    check(
      "unparseable falls back to the rule", CodexAutomationFile.summary("nonsense") == "nonsense")

    check(
      "a slug",
      CodexAutomationFile.slug("  Daily Cadence: market intel! ") == "daily-cadence-market-intel")
    check("an empty slug becomes automation", CodexAutomationFile.slug("!!!") == "automation")
    check(
      "a taken id counts up",
      CodexAutomationFile.uniqueID(for: "Probe", taken: ["probe", "probe-2"]) == "probe-3")
    check("a free id is kept", CodexAutomationFile.uniqueID(for: "Probe", taken: []) == "probe")

    // Review round 1, issue 3: apiStatus must stay reachable without an actor hop.
    var activeCopy = parsed
    activeCopy.status = "ACTIVE"
    check(
      "apiStatus reads from a nonisolated context",
      apiStatusFromNonisolated(parsed) == "paused"
        && apiStatusFromNonisolated(activeCopy) == "active"
    )

    // Review round 1, issue 1: escaping and unescaping work on Unicode scalars, not on
    // `Character`. A `"`, `\` or `\n` immediately followed by a combining mark is one single
    // `Character` in Swift, not two, so a naive Character-based escape or compare never sees it
    // as the quote, backslash or newline it is — in either direction.
    func roundTrips(_ prompt: String) -> Bool {
      var a = parsed
      a.prompt = prompt
      guard case .automation(let back) = CodexAutomationFile.parse(CodexAutomationFile.serialize(a))
      else { return false }
      return back.prompt == prompt
    }
    check("a quote followed by a combining mark round-trips", roundTrips("a\"\u{0301}b"))
    check("a backslash followed by a combining mark round-trips", roundTrips("a\\\u{0301}b"))
    check("a newline followed by a combining mark round-trips", roundTrips("a\n\u{0301}b"))

    func minimalCron(prompt: String) -> String {
      "version = 1\nid = \"x\"\nkind = \"cron\"\nname = \"X\"\nprompt = \"\(prompt)\"\n"
        + "status = \"ACTIVE\"\nrrule = \"RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0\"\n"
        + "execution_environment = \"local\"\ncwds = []\ncreated_at = 1\nupdated_at = 2\n"
    }
    let tabThenZWJ = minimalCron(prompt: "a\\t\u{200D}b")
    if case .automation(let a) = CodexAutomationFile.parse(tabThenZWJ) {
      check("an escaped tab followed by a ZWJ decodes, not hand-edited", a.prompt == "a\t\u{200D}b")
      check("and it writes back byte for byte", CodexAutomationFile.serialize(a) == tabThenZWJ)
    } else {
      check("an escaped tab followed by a ZWJ parses", false)
    }
    check(
      "an unescaped quote followed by a combining mark is hand-edited",
      handEdited(minimalCron(prompt: "ab\"\u{0301}cd")))

    var longPrompt = ""
    for i in 0..<200 {
      longPrompt +=
        "Line \(i) with emoji 🎉, combining e\u{0301}, CRLF\r\n, back\\slash, quote\", tab\t end.\n"
    }
    check(
      "a long, mixed-content prompt (\(longPrompt.utf8.count) bytes) round-trips byte for byte",
      roundTrips(longPrompt))

    // Review round 1, issue 2: nothing `dB` would not itself produce may parse as `.automation`.
    check(
      "a wrong-typed model is hand-edited",
      handEdited(codexGolden.replacingOccurrences(of: "model = \"gpt-5.5\"", with: "model = 5")))
    check(
      "a wrong-typed target is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(
          of:
            "target = { type = \"project\", project_id = \"d2ef9214-8cf5-41bc-b2c9-31ce7a11ac6b\" }",
          with: "target = \"abc\"")))
    check(
      "a wrong-typed execution_environment is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(
          of: "execution_environment = \"local\"", with: "execution_environment = 1")))
    check(
      "target_thread_id on a cron is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(
          of: "\ncreated_at", with: "\ntarget_thread_id = \"t\"\ncreated_at")))
    check(
      "cwds on a heartbeat is hand-edited",
      handEdited(
        heartbeat.replacingOccurrences(of: "target_thread_id", with: "cwds = []\ntarget_thread_id"))
    )
    check(
      "target on a heartbeat is hand-edited",
      handEdited(
        heartbeat.replacingOccurrences(
          of: "target_thread_id", with: "target = { type = \"projectless\" }\ntarget_thread_id")))
    check(
      "execution_environment on a heartbeat is hand-edited",
      handEdited(
        heartbeat.replacingOccurrences(
          of: "target_thread_id", with: "execution_environment = \"local\"\ntarget_thread_id")))
    check(
      "plugin_template_id on a heartbeat is hand-edited",
      handEdited(
        heartbeat.replacingOccurrences(
          of: "target_thread_id", with: "plugin_template_id = \"t\"\ntarget_thread_id")))
    check(
      "the wrong keys for a projectless target are hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(of: "type = \"project\"", with: "type = \"projectless\"")))
    check(
      "an unknown key in the target table is hand-edited",
      handEdited(codexGolden.replacingOccurrences(of: " }", with: ", foo = \"y\" }")))
    check(
      "a leading + on an integer is hand-edited",
      handEdited(codexGolden.replacingOccurrences(of: "version = 1", with: "version = +1")))
    check(
      "a leading zero on an integer is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(
          of: "created_at = 1786005649808", with: "created_at = 01786005649808")))
    check(
      "a leading - on an integer is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(
          of: "created_at = 1786005649808", with: "created_at = -1786005649808")))
    check(
      "a blank line in the middle is hand-edited",
      handEdited(codexGolden.replacingOccurrences(of: "\nstatus", with: "\n\nstatus")))
    check(
      "a raw tab inside a string is hand-edited", handEdited(minimalCron(prompt: "a\tb")))
    check(
      "a raw control character inside a string is hand-edited",
      handEdited(minimalCron(prompt: "a\u{0001}b")))
    check(
      "a lowercase status is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(of: "status = \"PAUSED\"", with: "status = \"active\"")))
    check(
      "an unrecognized status is hand-edited",
      handEdited(
        codexGolden.replacingOccurrences(of: "status = \"PAUSED\"", with: "status = \"SUSPENDED\""))
    )

    // Review round 1, issue 4.
    check(
      "a duplicate RRULE part is refused",
      CodexAutomationFile.scheduleRefusal("RRULE:FREQ=MONTHLY;FREQ=DAILY") != nil)
    check(
      "an empty BYHOUR item is refused",
      CodexAutomationFile.scheduleRefusal("RRULE:FREQ=DAILY;BYHOUR=7,,8;BYMINUTE=0") != nil)
    check(
      "an empty BYDAY item is refused",
      CodexAutomationFile.scheduleRefusal("RRULE:FREQ=WEEKLY;BYDAY=MO,,WE;BYHOUR=18;BYMINUTE=0")
        != nil)
    check(
      "an embedded CRLF is refused",
      CodexAutomationFile.scheduleRefusal("DTSTART:20260101T000000Z\r\nRRULE:FREQ=DAILY") != nil)
    // Task 2 (added after Task 1 review): a trailing `;`, or `;;`, is an empty part.
    check(
      "an empty rule part is not normalised",
      CodexAutomationFile.normalizedRRule("FREQ=DAILY;;BYHOUR=7") == nil)
    check(
      "a trailing `;` is an empty rule part",
      CodexAutomationFile.normalizedRRule("FREQ=DAILY;BYHOUR=7;") == nil)
    check(
      "so is a rule Codex refuses for it",
      CodexAutomationFile.scheduleRefusal("RRULE:FREQ=DAILY;;BYHOUR=7") != nil)
    // Fix round 1, issue 2: `split(separator: "=")` used to drop an empty key or value, so a
    // doubled `=`, a leading `=`, or a trailing `=` on one part read as a plausible pair.
    check(
      "a doubled = is refused",
      CodexAutomationFile.normalizedRRule("FREQ==DAILY;BYHOUR=7;BYMINUTE=0") == nil)
    check(
      "a leading = is refused",
      CodexAutomationFile.normalizedRRule("=FREQ=DAILY;BYHOUR=7;BYMINUTE=0") == nil)
    check(
      "a trailing = on a part is refused",
      CodexAutomationFile.normalizedRRule("FREQ=DAILY;BYHOUR=7=;BYMINUTE=0") == nil)
    check(
      "a non-zero minute is kept on a daily rule",
      CodexAutomationFile.summary("RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=30") == "daily at 07:30")
    check(
      "a non-zero minute is kept on a weekly rule",
      CodexAutomationFile.summary("RRULE:FREQ=WEEKLY;BYDAY=MO;BYHOUR=9;BYMINUTE=15")
        == "weekly on Mon at 09:15")
    check(
      "no BYHOUR still says the minute",
      CodexAutomationFile.summary("RRULE:FREQ=DAILY;BYMINUTE=30") == "daily at minute 30")
  }

  // MARK: - Codex automations on disk

  /// A throwaway Codex home: `automations/`, and optionally the two databases with only the
  /// columns Armada reads.
  static func codexHomeFixture(
    runRows: [(String, String?, Int64?, Int64?)] = [], roots: [(String, String)] = []
  )
    -> CodexHome
  {
    let base = FileManager.default.temporaryDirectory.appending(
      path: "armada-codex-\(UUID().uuidString)/.codex")
    try? FileManager.default.createDirectory(
      at: base.appending(path: "sqlite"), withIntermediateDirectories: true)
    func exec(_ url: URL, _ sql: String) {
      var db: OpaquePointer?
      sqlite3_open(url.path, &db)
      sqlite3_exec(db, sql, nil, nil, nil)
      sqlite3_close(db)
    }
    if !runRows.isEmpty {
      let url = base.appending(path: "sqlite/codex-dev.db")
      exec(
        url,
        "CREATE TABLE automations (id TEXT, account_id TEXT, next_run_at INTEGER, last_run_at INTEGER)"
      )
      for (id, account, next, last) in runRows {
        exec(
          url,
          "INSERT INTO automations VALUES ('\(id)', \(account.map { "'\($0)'" } ?? "NULL"), "
            + "\(next.map(String.init) ?? "NULL"), \(last.map(String.init) ?? "NULL"))")
      }
    }
    if !roots.isEmpty {
      let url = base.appending(path: "state_5.sqlite")
      exec(url, "CREATE TABLE project_roots (project_id TEXT, position INTEGER, path TEXT)")
      for (id, path) in roots {
        exec(url, "INSERT INTO project_roots VALUES ('\(id)', 0, '\(path)')")
      }
    }
    return CodexHome(base: base)
  }

  static func codexAutomations() {
    section("Codex automations on disk")
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    let create = SaveInput(
      id: nil, name: "Daily probe", prompt: "Say \"probe\".",
      rrule: "freq=daily;byhour=7;byminute=0",
      cwd: "/work/armada/", model: "gpt-5.5", reasoningEffort: "medium", status: nil)

    /// Codex's own `local-<hash>` id, computed the same way `CodexAutomations` does, so a check
    /// on it does not just restate the implementation.
    func localProjectID(_ folder: String) -> String {
      let digest = SHA256.hash(data: Data(folder.utf8))
      return "local-" + digest.map { String(format: "%02x", $0) }.joined().prefix(32)
    }

    // Review Focus 4: no database at all.
    let bare = codexHomeFixture()
    let store = CodexAutomations(home: bare)
    check("an empty home lists nothing", store.list().isEmpty)
    check("no database means no run times", store.runTimes().isEmpty)
    check("no database is not account-owned", !store.isAccountOwned())

    guard case .saved(let made, let created, _) = store.save(create, now: now) else {
      check("a create saves", false)
      return
    }
    check("a create says so", created)
    check("the id is the slug", made.id == "daily-probe")
    check(
      "the rule is stored in Codex's spelling", made.rrule == "RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0"
    )
    check("status defaults to active", made.status == "ACTIVE")
    // Review Focus 5: the trailing slash is gone before it is written or matched.
    check("cwds is the normalised folder", made.cwds == ["/work/armada"])
    // Ruling m5: no project root falls back to Codex's own `local-<hash>`, not `projectless`.
    check(
      "no project root falls back to the local hash Codex itself writes",
      made.target == .project(localProjectID("/work/armada")))
    check(
      "both timestamps are now",
      made.createdAt == 1_790_000_000_000 && made.updatedAt == made.createdAt)
    let file = store.directory.appending(path: "daily-probe/automation.toml")
    check(
      "the file on disk is the serializer's output",
      (try? String(contentsOf: file, encoding: .utf8)) == CodexAutomationFile.serialize(made))
    check(
      "no temporary file is left",
      (try? FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path))
        == ["automation.toml"])
    check("it lists", store.list().map(\.id) == ["daily-probe"])

    // Review Focus 2: the same save again changes nothing but updated_at.
    let later = now.addingTimeInterval(60)
    var again = create
    again.id = "daily-probe"
    if case .saved(let second, let createdAgain, _) = store.save(again, now: later) {
      check("an update is not a create", !createdAgain)
      check(
        "an update keeps the id and created_at",
        second.id == made.id && second.createdAt == made.createdAt)
      check("an update moves updated_at", second.updatedAt == 1_790_000_060_000)
      check("no second folder", store.list().count == 1)
    } else {
      check("an update saves", false)
    }

    var pause = SaveInput(id: "daily-probe")
    pause.status = "paused"
    if case .saved(let paused, _, _) = store.save(pause, now: later) {
      check(
        "an update keeps what it was not given",
        paused.prompt == made.prompt && paused.rrule == made.rrule)
      check("paused is Codex's PAUSED", paused.status == "PAUSED")
    } else {
      check("a pause saves", false)
    }

    var twin = create
    twin.name = "Daily  probe!"
    if case .saved(let second, _, _) = store.save(twin, now: now) {
      check("a colliding name counts up", second.id == "daily-probe-2")
    } else {
      // Ruling m7: this branch used to fall through silently on a failure.
      check("a colliding name saves", false)
    }

    func refused(_ result: SaveResult) -> String? {
      if case .refused(let why) = result { return why }
      return nil
    }
    var bad = create
    bad.rrule = "RRULE:FREQ=MONTHLY"
    check(
      "a rule Codex refuses is refused",
      refused(store.save(bad, now: now))?.contains("FREQ=MONTHLY") == true)
    check("an unknown id is refused", refused(store.save(SaveInput(id: "nope"), now: now)) != nil)
    check(
      // Ruling m9: `remove` and `save` (and Task 5's bridge) share one sentence for this.
      "an unknown id's refusal is the shared sentence",
      refused(store.save(SaveInput(id: "nope"), now: now)) == CodexAutomations.unknownID("nope"))
    var noCwd = create
    noCwd.cwd = nil
    check("a create without a folder is refused", refused(store.save(noCwd, now: now)) != nil)
    var badStatus = create
    badStatus.status = "later"
    check(
      "a status other than active or paused is refused",
      refused(store.save(badStatus, now: now)) != nil)

    // Task 2 (added after Task 1 review): a control character other than \t, \n, \r is refused,
    // in either field, since Codex's own writer would leave it raw and produce invalid TOML.
    var controlName = create
    controlName.name = "Daily\u{0001}probe"
    check(
      "a control character in the name is refused",
      refused(store.save(controlName, now: now))?.contains("name") == true)
    var controlPrompt = create
    controlPrompt.name = "Another probe"
    controlPrompt.prompt = "Say \u{0007}hi."
    check(
      "a control character in the prompt is refused",
      refused(store.save(controlPrompt, now: now))?.contains("prompt") == true)
    var tabPrompt = create
    tabPrompt.name = "Tabbed probe"
    tabPrompt.prompt = "Say\thi.\nAgain\r\n"
    check(
      "tab, newline and CR are not control characters Armada refuses",
      {
        if case .saved = store.save(tabPrompt, now: now) { return true }
        return false
      }())
    // Fix round 1: the same rule applies to `cwd`, `model` and `reasoningEffort`, not just
    // `name` and `prompt`.
    var controlEffort = create
    controlEffort.name = "Yet another probe"
    controlEffort.reasoningEffort = "medium\u{0001}"
    check(
      "a control character in reasoningEffort is refused",
      refused(store.save(controlEffort, now: now))?.contains("reasoningEffort") == true)

    let handDir = store.directory.appending(path: "hand")
    try? FileManager.default.createDirectory(at: handDir, withIntermediateDirectories: true)
    let handBytes =
      codexGolden.replacingOccurrences(of: "daily-cadence-market-intelligence", with: "hand")
      + "# mine\n"
    try? handBytes.write(
      to: handDir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    check(
      "a hand-edited file is listed as such",
      store.list().contains {
        if case .handEdited = $0.parsed { return $0.id == "hand" } else { return false }
      })
    check(
      "a hand-edited file is not rewritten",
      refused(store.save(SaveInput(id: "hand"), now: now)) != nil)
    check(
      // Fix round 1: not just refused — its bytes must not have moved either.
      "and its bytes are unchanged",
      (try? String(contentsOf: handDir.appending(path: "automation.toml"), encoding: .utf8))
        == handBytes)
    check(
      "a hand-edited file is not removed",
      {
        if case .refused = store.remove(id: "hand") { return true }
        return false
      }())

    // Ruling m14: a heartbeat is refused too — it belongs to one Codex thread, changed only in
    // the Codex app, not something Armada's save or remove touches.
    let beat = CodexAutomation(
      id: "beat", kind: "heartbeat", name: "Beat", prompt: "p", status: "ACTIVE",
      rrule: "RRULE:FREQ=MINUTELY;INTERVAL=30", model: nil, reasoningEffort: nil,
      notificationPolicy: nil, pluginTemplateId: nil, executionEnvironment: "local",
      localEnvironmentConfigPath: nil, target: nil, cwds: [], targetThreadId: "thread-1",
      createdAt: 1, updatedAt: 2)
    let beatDir = store.directory.appending(path: "beat")
    try? FileManager.default.createDirectory(at: beatDir, withIntermediateDirectories: true)
    try? CodexAutomationFile.serialize(beat)
      .write(to: beatDir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    check(
      "a heartbeat lists as an automation",
      store.list().contains {
        if case .automation(let a) = $0.parsed { return $0.id == "beat" && a.kind == "heartbeat" }
        return false
      })
    check(
      // Fix round 1: `save` and `remove` now share one `heartbeatRefusal` constant.
      "save refuses a heartbeat with the shared sentence",
      refused(store.save(SaveInput(id: "beat"), now: now))
        == CodexAutomations.heartbeatRefusal(
          "beat"))
    check(
      "remove refuses a heartbeat with the shared sentence",
      {
        if case .refused(let why) = store.remove(id: "beat") {
          return why == CodexAutomations.heartbeatRefusal("beat")
        }
        return false
      }())
    check("a heartbeat is not removed", store.list().contains { $0.id == "beat" })

    check(
      "remove takes the folder",
      {
        if case .removed = store.remove(id: "daily-probe-2") { return true }
        return false
      }())
    check("and it is gone", !store.list().contains { $0.id == "daily-probe-2" })
    check(
      "an unknown id is not removed",
      {
        if case .refused = store.remove(id: "nope") { return true }
        return false
      }())
    check(
      "a path is not an id",
      {
        if case .refused = store.remove(id: "../x") { return true }
        return false
      }())

    // Ruling B2: a folder `list()` would itself skip (no automation.toml Codex would recognise)
    // still blocks its name — `taken` is every entry in `directory`, not just the valid ones.
    let blocked = CodexAutomations(home: codexHomeFixture())
    let blockedDir = blocked.directory.appending(path: "daily-probe")
    try? FileManager.default.createDirectory(at: blockedDir, withIntermediateDirectories: true)
    let versionTwo = "version = 2\n"
    try? versionTwo.write(
      to: blockedDir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    if case .saved(let takenSave, _, _) = blocked.save(create, now: now) {
      check("a folder list() skips still blocks its name", takenSave.id == "daily-probe-2")
    } else {
      check("a save next to a blocked folder works", false)
    }
    check(
      "the blocking file is untouched",
      (try? String(contentsOf: blockedDir.appending(path: "automation.toml"), encoding: .utf8))
        == versionTwo)

    // Fix round 1, issue 1: APFS is case-insensitive, so a folder spelled `Hand` blocks a create
    // that would slug to `hand` — and if it somehow didn't, `write` must still never replace a
    // file it did not itself just create.
    let caseInsensitive = CodexAutomations(home: codexHomeFixture())
    let handCollisionDir = caseInsensitive.directory.appending(path: "Hand")
    try? FileManager.default.createDirectory(
      at: handCollisionDir, withIntermediateDirectories: true)
    let handCollisionBytes = "mine = 1\n"
    try? handCollisionBytes.write(
      to: handCollisionDir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    var handCreate = create
    handCreate.name = "hand"
    if case .saved(let handSaved, let handCreated, _) = caseInsensitive.save(handCreate, now: now) {
      check("a create says so even next to a case-different folder", handCreated)
      check("`hand` counts up past `Hand`", handSaved.id == "hand-2")
    } else {
      check("a save next to a case-different folder works", false)
    }
    check(
      "Hand/automation.toml's bytes are unchanged",
      (try? String(
        contentsOf: handCollisionDir.appending(path: "automation.toml"), encoding: .utf8))
        == handCollisionBytes)

    // Run state, leftover ids, project roots, account ownership.
    let seeded = CodexAutomations(
      home: codexHomeFixture(
        runRows: [("old", nil, nil, 1_790_000_000_000), ("next", nil, 1_790_086_400_000, nil)],
        roots: [("proj-1", "/work/cadence")]))
    check(
      "run times come from codex-dev.db",
      seeded.runTimes()["old"]
        == CodexAutomations.RunTimes(
          lastRunAt: Date(timeIntervalSince1970: 1_790_000_000), nextRunAt: nil))
    check("a project root resolves", seeded.projectID(forFolder: "/work/cadence/") == "proj-1")
    var leftover = create
    leftover.name = "old"
    leftover.cwd = "/work/cadence"
    if case .saved(let a, _, _) = seeded.save(leftover, now: now) {
      check("a leftover database row's id is not reused", a.id == "old-2")
      check("a project root becomes the target", a.target == .project("proj-1"))
    } else {
      check("a save next to leftovers works", false)
    }

    // Ruling m4: a root recorded on one side of the /var ↔ /private/var symlink still matches a
    // folder given on the other side.
    let projectDir = FileManager.default.temporaryDirectory
      .appending(path: "armada-codex-project-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
    let plainPath = projectDir.path(percentEncoded: false)
    let privatePath = plainPath.hasPrefix("/private/") ? plainPath : "/private" + plainPath
    let symlinkStore = CodexAutomations(home: codexHomeFixture(roots: [("proj-sym", plainPath)]))
    check(
      "a root's plain spelling matches a folder given through /private",
      symlinkStore.projectID(forFolder: privatePath) == "proj-sym")

    // Fix round 1: the check above depends on this machine's TMPDIR happening to sit under
    // `/var`. This one makes its own symlink, so it holds regardless of TMPDIR's spelling.
    let realProjectDir = FileManager.default.temporaryDirectory
      .appending(
        path: "armada-codex-real-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: realProjectDir, withIntermediateDirectories: true)
    let linkedProjectDir = FileManager.default.temporaryDirectory
      .appending(
        path: "armada-codex-link-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createSymbolicLink(
      at: linkedProjectDir, withDestinationURL: realProjectDir)
    let ownSymlinkStore = CodexAutomations(
      home: codexHomeFixture(
        roots: [("proj-own-symlink", realProjectDir.path(percentEncoded: false))]))
    check(
      "a folder reached through a symlink made for this check still finds its project root",
      ownSymlinkStore.projectID(forFolder: linkedProjectDir.path(percentEncoded: false))
        == "proj-own-symlink")

    let owned = CodexAutomations(home: codexHomeFixture(runRows: [("x", "acct-1", nil, nil)]))
    check("an account_id row means account-owned", owned.isAccountOwned())
    check(
      "an account-owned home refuses a save",
      refused(owned.save(create, now: now))?.contains("OpenAI account") == true)
    check(
      // Fix round 1: `remove` on an account-owned home was never checked.
      "an account-owned home refuses a remove",
      {
        if case .refused(let why) = owned.remove(id: "x") { return why.contains("OpenAI account") }
        return false
      }())

    // Final review 4: an update cannot empty `name` or `prompt`, as a create cannot omit them.
    let emptied = CodexAutomations(home: codexHomeFixture())
    _ = emptied.save(create, now: now)
    var emptyName = SaveInput(id: "daily-probe")
    emptyName.name = "  "
    check(
      "an update to a blank name is refused",
      refused(emptied.save(emptyName, now: now))?.contains("`name`") == true)
    var emptyPrompt = SaveInput(id: "daily-probe")
    emptyPrompt.prompt = "\n"
    check(
      "an update to a blank prompt is refused",
      refused(emptied.save(emptyPrompt, now: now))?.contains("`prompt`") == true)

    // Final review 5: a name is one line; a prompt keeps its line breaks.
    var twoLineName = SaveInput(id: "daily-probe")
    twoLineName.name = "Daily\nprobe"
    check(
      "a line break in the name is refused, naming the field",
      refused(emptied.save(twoLineName, now: now))?.contains("`name`") == true)
    var crName = create
    crName.name = "Daily\rprobe"
    check(
      "a carriage return in a new name is refused",
      refused(emptied.save(crName, now: now))?.contains("`name`") == true)
    check(
      "the refused update left the name as it was",
      emptied.list().contains {
        if case .automation(let a) = $0.parsed { return a.name == "Daily probe" }
        return false
      })

    // Final review 6: a kind that is neither cron nor heartbeat is read, never changed, with a
    // sentence of its own rather than the heartbeat's.
    let future = CodexAutomation(
      id: "future", kind: "future", name: "Future", prompt: "p", status: "ACTIVE",
      rrule: "RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0", model: nil, reasoningEffort: nil,
      notificationPolicy: nil, pluginTemplateId: nil, executionEnvironment: "local",
      localEnvironmentConfigPath: nil, target: .project("p"), cwds: ["/work/armada"],
      targetThreadId: nil, createdAt: 1, updatedAt: 2)
    let futureDir = emptied.directory.appending(path: "future")
    try? FileManager.default.createDirectory(at: futureDir, withIntermediateDirectories: true)
    let futureBytes = CodexAutomationFile.serialize(future)
    try? futureBytes.write(
      to: futureDir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    let neutral = CodexAutomations.kindRefusal(future)
    check(
      "an unknown kind reads as an automation",
      emptied.list().contains {
        if case .automation(let a) = $0.parsed { return a.kind == "future" }
        return false
      })
    check(
      "an unknown kind has a neutral read-only reason, not the heartbeat's",
      neutral != nil && neutral != CodexAutomations.heartbeatRefusal("future")
        && neutral?.contains("Codex app") == true)
    check("a cron automation has no kind refusal", CodexAutomations.kindRefusal(made) == nil)
    check(
      "a heartbeat's kind refusal is the heartbeat sentence",
      CodexAutomations.kindRefusal(beat) == CodexAutomations.heartbeatRefusal("beat"))
    check(
      "save refuses an unknown kind with that sentence",
      refused(emptied.save(SaveInput(id: "future", name: "x"), now: now)) == neutral)
    check(
      "remove refuses an unknown kind with that sentence",
      {
        if case .refused(let why) = emptied.remove(id: "future") { return why == neutral }
        return false
      }())
    check(
      "and its bytes are unchanged",
      (try? String(contentsOf: futureDir.appending(path: "automation.toml"), encoding: .utf8))
        == futureBytes)

    // Final review 1: Codex keeps a row's `next_run_at` while the row's status matches the
    // file's (docs/implementation.md), so resuming a task whose stored time passed while paused
    // runs it at once, and a new rule on an active task still fires once at the old time.
    let dueAt: Int64 = 1_789_990_000_000  // before `now`
    let laterAt: Int64 = 1_790_050_000_000  // after `now`
    let resumable = CodexAutomations(
      home: codexHomeFixture(
        runRows: [
          ("daily-probe", nil, dueAt, nil), ("weekly-probe", nil, laterAt, nil),
          ("later-probe", nil, laterAt, nil),
        ]))
    func earlyRun(_ result: SaveResult) -> CodexAutomations.EarlyRun?? {
      if case .saved(_, _, let early) = result { return .some(early) }
      return nil
    }
    // A row for an id blocks a create of it, so the two tasks are planted as Codex's own files.
    func plant(_ id: String, status: String, rrule: String) {
      let a = CodexAutomation(
        id: id, kind: "cron", name: id, prompt: "p", status: status, rrule: rrule, model: nil,
        reasoningEffort: nil, notificationPolicy: nil, pluginTemplateId: nil,
        executionEnvironment: "local", localEnvironmentConfigPath: nil, target: .project("p"),
        cwds: ["/work/armada"], targetThreadId: nil, createdAt: 1, updatedAt: 2)
      let dir = resumable.directory.appending(path: id)
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try? CodexAutomationFile.serialize(a).write(
        to: dir.appending(path: "automation.toml"), atomically: true, encoding: .utf8)
    }
    plant("daily-probe", status: "PAUSED", rrule: "RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0")
    plant("weekly-probe", status: "ACTIVE", rrule: "RRULE:FREQ=WEEKLY;BYDAY=MO;BYHOUR=7;BYMINUTE=0")
    var fresh = create
    fresh.name = "Fresh probe"
    check("a create never warns", earlyRun(resumable.save(fresh, now: now)) == .some(nil))
    var stillPaused = SaveInput(id: "daily-probe")
    stillPaused.prompt = "Say \"still\"."
    check(
      "a paused task kept paused does not warn",
      earlyRun(resumable.save(stillPaused, now: now)) == .some(nil))
    var resume = SaveInput(id: "daily-probe")
    resume.status = "active"
    check(
      "resuming a task whose stored run time passed warns it may run at once",
      earlyRun(resumable.save(resume, now: now)) == .dueWhilePaused)
    check(
      "saving it again, already active, does not warn",
      earlyRun(resumable.save(SaveInput(id: "daily-probe", name: "Daily probe"), now: now))
        == .some(nil))
    plant("later-probe", status: "PAUSED", rrule: "RRULE:FREQ=DAILY;BYHOUR=7;BYMINUTE=0")
    var resumeLater = SaveInput(id: "later-probe")
    resumeLater.status = "active"
    check(
      "resuming a task whose stored run time is still ahead does not warn",
      earlyRun(resumable.save(resumeLater, now: now)) == .some(nil))
    var sameRule = SaveInput(id: "weekly-probe")
    sameRule.rrule = "freq=weekly;byday=mo;byhour=7;byminute=0"
    check(
      "the same rule in another spelling does not warn",
      earlyRun(resumable.save(sameRule, now: now)) == .some(nil))
    var moved = SaveInput(id: "weekly-probe")
    moved.rrule = "RRULE:FREQ=WEEKLY;BYDAY=TU;BYHOUR=7;BYMINUTE=0"
    check(
      "a new rule on an active task with a stored run time warns of the old time",
      earlyRun(resumable.save(moved, now: now)) == .oldTime)
    var freshMoved = SaveInput(id: "fresh-probe")
    freshMoved.rrule = "RRULE:FREQ=WEEKLY;BYDAY=TU;BYHOUR=7;BYMINUTE=0"
    check(
      "a new rule on a task Codex has no row for does not warn",
      earlyRun(resumable.save(freshMoved, now: now)) == .some(nil))
  }

  // MARK: - Claude desktop scheduled tasks

  static func claudeDesktopSchedules() {
    section("Claude desktop scheduled tasks")
    let root = FileManager.default.temporaryDirectory.appending(
      path: "armada-claude-\(UUID().uuidString)")
    func put(_ account: String, _ org: String, _ json: String) {
      let dir = root.appending(path: "\(account)/\(org)")
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try? json.write(
        to: dir.appending(path: "scheduled-tasks.json"), atomically: true, encoding: .utf8)
    }
    put(
      "acct", "org1",
      """
      {"scheduledTasks":[
        {"id":"morning","cronExpression":"0 7 * * *","lastRunAt":1790000000000,"filePath":"/x/SKILL.md","approvedPermissions":[]},
        {"id":"once","fireAt":1790086400000,"enabled":false}
      ],"recordedSkips":{}}
      """)
    put("acct", "org2", #"{"scheduledTasks":[],"recordedSkips":{}}"#)
    put("acct", "org3", "not json")
    put(
      "acct", "org4",
      """
      {"scheduledTasks":[
        {"id":"iso-frac","lastRunAt":"2026-09-28T07:00:00.500Z"},
        {"id":"iso-whole","fireAt":"2026-09-28T10:00:00Z"}
      ],"recordedSkips":{}}
      """)

    let tasks = ClaudeDesktopSchedules.read(root: root)
    check("four tasks from two valid files, none from the empty or broken ones", tasks.count == 4)
    check(
      "a cron task",
      tasks.first
        == ClaudeDesktopSchedules.ScheduledTask(
          id: "morning", account: "acct/org1", cronExpression: "0 7 * * *", fireAt: nil,
          lastRunAt: Date(timeIntervalSince1970: 1_790_000_000), enabled: true))
    check(
      "a one-time task, disabled",
      tasks[1]
        == ClaudeDesktopSchedules.ScheduledTask(
          id: "once", account: "acct/org1", cronExpression: nil,
          fireAt: Date(timeIntervalSince1970: 1_790_086_400), lastRunAt: nil, enabled: false))
    check(
      "an ISO string with fractional seconds",
      tasks[2].id == "iso-frac" && tasks[2].lastRunAt != nil)
    check("an ISO string with whole seconds", tasks[3].id == "iso-whole" && tasks[3].fireAt != nil)
    check(
      "a missing root reads as nothing",
      ClaudeDesktopSchedules.read(root: root.appending(path: "none")).isEmpty)
  }

  // MARK: - EditorLaunch

  static func editorLaunch() {
    section("EditorLaunch.shellEnvironment")
    let marker = EditorLaunch.environmentMarker
    var output = Data("Welcome back!\nPATH=/not/this\n\(marker)".utf8)
    output.append(Data("PATH=/opt/homebrew/bin:/usr/bin\0NOTE=two\nlines\0EQ=a=b\0".utf8))
    let shell = EditorLaunch.shellEnvironment(output)
    expectEqual(
      "what a profile prints before the marker is not read",
      shell?["PATH"], "/opt/homebrew/bin:/usr/bin")
    expectEqual("a value keeps its newline", shell?["NOTE"], "two\nlines")
    expectEqual("and an equals sign after the first", shell?["EQ"], "a=b")
    check(
      "no marker is no environment", EditorLaunch.shellEnvironment(Data("PATH=/x\0".utf8)) == nil)

    section("EditorLaunch.windowEnvironment")
    let base = [
      "PATH": "/opt/homebrew/bin", "CLAUDE_CONFIG_DIR": "/Users/me/.claude-work", "SHLVL": "2",
      "VSCODE_IPC_HOOK_CLI": "/tmp/x", "CLAUDECODE": "1", "HOME": "/Users/me",
    ]
    let custom = EditorLaunch.windowEnvironment(shell: base, configDirectory: "/Users/me/.claude-b")
    expectEqual(
      "another account's folder is stated", custom["CLAUDE_CONFIG_DIR"], "/Users/me/.claude-b")
    expectEqual("the shell's PATH is kept", custom["PATH"], "/opt/homebrew/bin")
    check(
      "the shell's own and VS Code's variables are dropped",
      custom["SHLVL"] == nil && custom["VSCODE_IPC_HOOK_CLI"] == nil && custom["CLAUDECODE"] == nil)
    let standard = EditorLaunch.windowEnvironment(shell: base, configDirectory: nil)
    check(
      "the default folder unsets what a profile exported", standard["CLAUDE_CONFIG_DIR"] == nil)

    section("EditorLaunch.hostsAgree")
    check("no windows agree with anything", EditorLaunch.hostsAgree([], configDirectory: "/a"))
    check(
      "every default window agrees with the default",
      EditorLaunch.hostsAgree([nil, ""], configDirectory: nil))
    check(
      "a trailing slash is the same folder",
      EditorLaunch.hostsAgree(["/Users/me/.claude-b/"], configDirectory: "/Users/me/.claude-b"))
    check(
      "one window on another account is enough to refuse",
      !EditorLaunch.hostsAgree([nil, "/Users/me/.claude-b"], configDirectory: nil))
    check(
      "and a default window refuses a custom account",
      !EditorLaunch.hostsAgree([nil], configDirectory: "/Users/me/.claude-b"))

    section("EditorLaunch.windowAgrees")
    let silhouette = EditorLaunch.ExtensionHost(
      configDirectory: nil, folder: "/Users/me/Projects/silhouette")
    let contour = EditorLaunch.ExtensionHost(
      configDirectory: "/Users/me/.claude-b", folder: "/Users/me/Projects/contour")
    let untraced = EditorLaunch.ExtensionHost(configDirectory: "/Users/me/.claude-b", folder: nil)
    check(
      "another window's account does not matter once the project's is found",
      EditorLaunch.windowAgrees(
        [silhouette, contour, untraced], folder: "/Users/me/Projects/silhouette/",
        configDirectory: nil))
    check(
      "the project's own window on another account refuses",
      !EditorLaunch.windowAgrees(
        [silhouette, contour], folder: "/Users/me/Projects/contour", configDirectory: nil))
    check(
      "a window not found falls back to every host",
      !EditorLaunch.windowAgrees(
        [silhouette, untraced], folder: "/Users/me/Projects/armada", configDirectory: nil))
    check(
      "and every host agreeing is still enough",
      EditorLaunch.windowAgrees(
        [untraced], folder: "/Users/me/Projects/armada", configDirectory: "/Users/me/.claude-b/"))

    section("EditorLaunch.hostStorages")
    let exthostLog = """
      2026-09-15 10:53:06.335 [info] Extension host with pid 74130 started
      2026-09-15 10:53:06.335 [info] Skipping acquiring lock for /Users/me/Library/Application Support/Code/User/workspaceStorage/2a5aabf5f6b4d17ed931fec20b4c7124.
      2026-09-15 10:53:06.362 [info] ExtensionService#_doActivateExtension vscode.git, startup: true
      2026-09-15 15:09:17.809 [info] Extension host with pid 60747 started
      2026-09-15 15:09:17.809 [info] Skipping acquiring lock for /Users/me/Library/Application Support/Code/User/workspaceStorage/88d27e154ede36be86209016cf4fd2e2.
      2026-09-15 15:09:18.000 [info] something mentioning /User/workspaceStorage/ffff later
      2026-09-15 16:00:00.000 [info] Extension host with pid 61000 started
      """
    expectEqual(
      "each host of a reloaded window keeps its own storage, and only its first",
      EditorLaunch.hostStorages(log: exthostLog),
      [74130: "2a5aabf5f6b4d17ed931fec20b4c7124", 60747: "88d27e154ede36be86209016cf4fd2e2"])

    section("EditorLaunch.workspaceFolder")
    expectEqual(
      "a folder window's path, decoded",
      EditorLaunch.workspaceFolder(Data(#"{ "folder": "file:///Users/me/My%20App" }"#.utf8)),
      "/Users/me/My App")
    expectEqual(
      "a multi-root workspace is no folder",
      EditorLaunch.workspaceFolder(
        Data(#"{ "workspace": "file:///Users/me/a.code-workspace" }"#.utf8)), nil)

    section("EditorLaunch.settingsSetConfigDirectory")
    check(
      "the setting naming the folder is found",
      EditorLaunch.settingsSetConfigDirectory(
        #"{ "claudeCode.environmentVariables": [{ "name": "CLAUDE_CONFIG_DIR", "value": "/x" }] }"#)
    )
    check(
      "other variables in the setting are not",
      !EditorLaunch.settingsSetConfigDirectory(
        #"{ "claudeCode.environmentVariables": [{ "name": "DEBUG", "value": "1" }] }"#))

    section("EditorLaunch.openURL")
    expectEqual(
      "a fresh tab carries no session",
      EditorLaunch.openURL(scheme: "vscode")?.absoluteString,
      "vscode://anthropic.claude-code/open")
    check(
      "extension folders of any version",
      EditorLaunch.isClaudeExtension("anthropic.claude-code-2.1.273-darwin-arm64")
        && !EditorLaunch.isClaudeExtension("anthropic.claude-codex-1.0"))

    section("EditorLaunch.processArguments")
    var bytes: [UInt8] = []
    withUnsafeBytes(of: Int32(2)) { bytes += $0 }
    bytes += Array("/Applications/Code Helper\0\0\0".utf8)
    bytes += Array(
      "helper\0--type=utility\0A=1\0VSCODE_CRASH_REPORTER_PROCESS_TYPE=extensionHost\0\0junk\0".utf8
    )
    let parsed = EditorLaunch.processArguments(bytes)
    expectEqual(
      "the arguments, without the executable path", parsed?.arguments, ["helper", "--type=utility"])
    expectEqual(
      "the environment after them", parsed?.environment["VSCODE_CRASH_REPORTER_PROCESS_TYPE"],
      "extensionHost")
    check("and nothing past its end", parsed?.environment.count == 2)
    check("too short to hold a count", EditorLaunch.processArguments([1, 0]) == nil)
  }

  // MARK: - MessageHook

  /// The button-combo state machine: what is held back, what fires, what the
  /// application still gets. Every rule here costs a real Back press something, so
  /// each one is pinned rather than left to the tap to demonstrate by hand.
  static func mouseChord() {
    section("MouseChord: holds, combos and what reaches the app")

    let back = 3
    let forward = 4
    let together = MouseBinding(
      modifiers: .none, button: MouseBinding.backAndForward, action: .focusNextWaiting)
    let ordered = MouseBinding(
      modifiers: .none, button: MouseBinding.backThenForward, action: .focusNextSession)
    let single = MouseBinding(modifiers: .option, button: back, action: .showArmada)
    let optionTogether = MouseBinding(
      modifiers: .option, button: MouseBinding.backAndForward, action: .showArmada)
    let none: CGEventFlags = []
    let option: CGEventFlags = [.maskAlternate]

    func chord(_ bindings: [MouseBinding]) -> MouseChord { MouseChord(bindings: bindings) }

    // Nothing to claim the press: today's behaviour, and the one that must not change
    // for a Mac with no combo bound.
    var plain = chord([single])
    expectEqual(
      "an unbound press passes at once", plain.press(button: back, flags: none, at: 0),
      MouseChord.Decision(action: .pass))
    expectEqual(
      "a single binding still fires", plain.press(button: back, flags: option, at: 1),
      MouseChord.Decision(action: .fire(single)))

    // A combo can claim it, so it waits.
    var both = chord([together, ordered])
    expectEqual(
      "a press a combo could claim is held", both.press(button: back, flags: none, at: 0),
      MouseChord.Decision(action: .hold(token: 1)))
    expectEqual(
      "the other button inside the window is the together combo",
      both.press(button: forward, flags: none, at: 0.05),
      MouseChord.Decision(action: .fire(together)))

    var late = chord([together, ordered])
    _ = late.press(button: back, flags: none, at: 0)
    expectEqual(
      "after the window, with the button still down, it is the ordered combo",
      late.press(button: forward, flags: none, at: 0.3),
      MouseChord.Decision(action: .fire(ordered)))
    expectEqual(
      "and it fires again on each further press",
      late.press(button: forward, flags: none, at: 0.9),
      MouseChord.Decision(action: .fire(ordered)))
    expectEqual(
      "releasing the anchor is swallowed, not replayed",
      late.release(button: back, flags: none, at: 1.0),
      MouseChord.Decision(action: .swallow))
    expectEqual(
      "and the run is over: the next press is held again",
      late.press(button: back, flags: none, at: 1.1),
      MouseChord.Decision(action: .hold(token: 2)))

    // A click shorter than the window. The application gets its Back, late.
    var quick = chord([together, ordered])
    _ = quick.press(button: back, flags: none, at: 0)
    expectEqual(
      "a click inside the window settles as a replay on release",
      quick.release(button: back, flags: none, at: 0.02),
      MouseChord.Decision(settled: .replay, action: .swallow))

    // No ordered combo starts with this button, so there is nothing left to wait for.
    var togetherOnly = chord([together])
    _ = togetherOnly.press(button: back, flags: none, at: 0)
    expectEqual(
      "the window expiring settles a together-only hold",
      togetherOnly.windowExpired(token: 1), MouseChord.Decision(settled: .replay))
    expectEqual(
      "an ordered hold outlives the window",
      chordAfterWindow(bindings: [together, ordered], button: back),
      MouseChord.Decision())

    // A hold that settles into the button's own binding rather than a replay.
    var withSingle = chord([optionTogether, single])
    _ = withSingle.press(button: back, flags: option, at: 0)
    expectEqual(
      "a hold whose button has a single binding settles into it, not a replay",
      withSingle.windowExpired(token: 1), MouseChord.Decision(settled: .fire(single)))

    // Modifiers gate the wait, or a ⌥ combo would delay every bare Back on the Mac.
    var modified = chord([optionTogether])
    expectEqual(
      "a combo bound to a modifier never holds a bare press",
      modified.press(button: back, flags: none, at: 0), MouseChord.Decision(action: .pass))

    // A release macOS hid: the stale hold is settled by that button's next press.
    var stale = chord([together, ordered])
    _ = stale.press(button: back, flags: none, at: 0)
    expectEqual(
      "a second press of a held button settles the first",
      stale.press(button: back, flags: none, at: 5),
      MouseChord.Decision(settled: .replay, action: .hold(token: 2)))

    // An unrelated button while a press is held: the held one settles, the new one is
    // not the tap's business.
    var other = chord([together, ordered])
    _ = other.press(button: back, flags: none, at: 0)
    expectEqual(
      "an unrelated press settles the held one and passes",
      other.press(button: 2, flags: none, at: 0.01),
      MouseChord.Decision(settled: .replay, action: .pass))

    // Switching the feature off, or macOS disabling the tap, mid-hold.
    var reset = chord([together, ordered])
    _ = reset.press(button: back, flags: none, at: 0)
    expectEqual("a reset settles what was held", reset.reset(), MouseChord.Settled.replay)
    expectEqual("and leaves nothing behind", reset.reset(), nil)

    // A press another application posted — Cadence's replay of a press it held. Holding
    // it again is what made the two apps bounce one press between them for ever,
    // pinning the pointer to where it was clicked.
    var posted = chord([together, ordered])
    expectEqual(
      "a posted press is never held, even when a combo could claim it",
      posted.press(button: back, flags: none, at: 0, posted: true),
      MouseChord.Decision(action: .pass))
    var postedSingle = chord([single, optionTogether])
    expectEqual(
      "a posted press still fires a single binding",
      postedSingle.press(button: back, flags: option, at: 0, posted: true),
      MouseChord.Decision(action: .fire(single)))
    var postedSecond = chord([together, ordered])
    _ = postedSecond.press(button: back, flags: none, at: 0)
    expectEqual(
      "a posted press of the other button completes no combo",
      postedSecond.press(button: forward, flags: none, at: 0.3, posted: true),
      MouseChord.Decision(settled: .replay, action: .pass))

    var postedMidRun = chord([together, ordered])
    _ = postedMidRun.press(button: back, flags: none, at: 0)
    _ = postedMidRun.press(button: forward, flags: none, at: 0.3)
    _ = postedMidRun.press(button: forward, flags: none, at: 0.5, posted: true)
    expectEqual(
      "a posted press does not end a run, so the anchor's release is still swallowed",
      postedMidRun.release(button: back, flags: none, at: 0.6),
      MouseChord.Decision(action: .swallow))

    // The run ends while its anchor is still down, on a button the pair has no binding for.
    var cutShort = chord([together, ordered])
    _ = cutShort.press(button: back, flags: none, at: 0)
    _ = cutShort.press(button: forward, flags: none, at: 0.3)
    expectEqual(
      "another button ends a run and passes", cutShort.press(button: 2, flags: none, at: 0.5),
      MouseChord.Decision(action: .pass))
    expectEqual(
      "and the anchor's release is still swallowed, as its press was",
      cutShort.release(button: back, flags: none, at: 0.6), MouseChord.Decision(action: .swallow))
    expectEqual(
      "once", cutShort.release(button: back, flags: none, at: 0.7), MouseChord.Decision())
    var resetMidRun = chord([together, ordered])
    _ = resetMidRun.press(button: back, flags: none, at: 0)
    _ = resetMidRun.press(button: forward, flags: none, at: 0.3)
    _ = resetMidRun.reset()
    expectEqual(
      "a reset mid-run keeps the anchor's release too",
      resetMidRun.release(button: back, flags: none, at: 0.6),
      MouseChord.Decision(action: .swallow))
    var lostRelease = chord([ordered])
    _ = lostRelease.press(button: back, flags: none, at: 0)
    _ = lostRelease.press(button: forward, flags: none, at: 0.3)
    _ = lostRelease.reset()
    lostRelease.bindings = []
    _ = lostRelease.press(button: back, flags: none, at: 5)
    expectEqual(
      "until that button is pressed again: its new press reached the application",
      lostRelease.release(button: back, flags: none, at: 5.1), MouseChord.Decision())

    // A real F-key carries fn, and a Carbon hot key — Cadence's dictation shortcut —
    // ignores one that does not, so a posted F17 without it reaches the front app
    // as an unhandled key instead: a beep.
    let sending = MouseBinding(modifiers: .option, button: back, action: .f17)
    expectEqual(
      "a sent F-key carries fn alongside the modifiers it is sent with",
      sending.keystrokeFlags, [.maskAlternate, .maskSecondaryFn])
    var bare = sending
    bare.sentModifiers = MouseModifiers.none
    expectEqual(
      "and carries fn when sent with no modifier", bare.keystrokeFlags, [.maskSecondaryFn])

    // A stale timer, from a hold that has already been settled some other way.
    var stopped = chord([together, ordered])
    _ = stopped.press(button: back, flags: none, at: 0)
    _ = stopped.release(button: back, flags: none, at: 0.01)
    expectEqual(
      "a timer for a settled hold does nothing", stopped.windowExpired(token: 1),
      MouseChord.Decision())
  }

  /// What a "Send a key" binding actually sends: the modifier you hold, or one chosen
  /// for it. The row names the chord to bind in the other app, so the two must agree.
  static func mouseSentKey() {
    section("MouseBinding: the modifier a key is sent with")

    var binding = MouseBinding(
      modifiers: .option, button: MouseBinding.backThenForward, action: .f16)
    expectEqual("as held by default", binding.sentModifiers, nil)
    expectEqual("as held sends the trigger's own", binding.sentFlags, [.maskAlternate])
    expectEqual("and the row says so", binding.actionLabel, "Send ⌥F16")

    binding.sentModifiers = .command
    expectEqual("a chosen modifier replaces the held one", binding.sentFlags, [.maskCommand])
    expectEqual("and the row names it", binding.actionLabel, "Send ⌘F16")

    binding.sentModifiers = MouseModifiers.none
    expectEqual("no modifier sends the bare key", binding.sentFlags, [])
    expectEqual("and the row reads bare", binding.actionLabel, "Send F16")

    binding.action = .focusNextSession
    expectEqual(
      "Armada's own commands ignore it", binding.actionLabel, "Focus next session")

    // A list saved before the field existed.
    let old =
      #"[{"id":"4825754D-7A60-4B85-8C5A-86358BE49C9D","modifiers":"none","button":-2,"action":"f15"}]"#
    let decoded = try? JSONDecoder().decode([MouseBinding].self, from: Data(old.utf8))
    expectEqual("a binding saved before this decodes", decoded?.count, 1)
    expectEqual("and sends as held", decoded?.first?.sentModifiers, nil)
  }

  /// The modifiers Armada holds down while a trigger is held. VS Code's window picker
  /// opens on ⌘F15 and picks when ⌘ comes *up*, so a ⌘ that only ever rode along as
  /// a flag left the picker open for good; these pin the key-down, the key-up, and
  /// that nothing is left down.
  static func modifierHold() {
    section("ModifierHold: the modifier a sent key is held with")
    let command: CGEventFlags = [.maskCommand]
    let back = 3
    let forward = 4

    var hold = ModifierHold()
    expectEqual(
      "the first fire presses the modifier the hand is not holding",
      hold.fire(sent: command, physical: [], releasedBy: [back]),
      [ModifierHold.Event(key: 0x37, down: true, flags: command)])
    expectEqual(
      "a repeat inside the run presses nothing more",
      hold.fire(sent: command, physical: [], releasedBy: [back]), [])
    expectEqual(
      "releasing the other button lets nothing go", hold.release(button: forward), [])
    expectEqual(
      "releasing the held button lets it go, and that is what picks the window",
      hold.release(button: back), [ModifierHold.Event(key: 0x37, down: false, flags: [])])
    expectEqual("and nothing is left down", hold.reset(), [])

    var asHeld = ModifierHold()
    expectEqual(
      "a modifier the hand is already holding is never pressed again",
      asHeld.fire(sent: command, physical: command, releasedBy: [back]), [])

    var bare = ModifierHold()
    expectEqual(
      "a key sent bare presses nothing", bare.fire(sent: [], physical: [], releasedBy: [back]), [])

    var pair = ModifierHold()
    expectEqual(
      "a pair goes down in order, each carrying what is down so far",
      pair.fire(sent: [.maskCommand, .maskShift], physical: [], releasedBy: [back]),
      [
        ModifierHold.Event(key: 0x38, down: true, flags: [.maskShift]),
        ModifierHold.Event(key: 0x37, down: true, flags: [.maskShift, .maskCommand]),
      ])
    expectEqual(
      "and comes up in reverse",
      pair.reset(),
      [
        ModifierHold.Event(key: 0x37, down: false, flags: [.maskShift]),
        ModifierHold.Event(key: 0x38, down: false, flags: []),
      ])

    var changed = ModifierHold()
    _ = changed.fire(sent: command, physical: [], releasedBy: [back])
    expectEqual(
      "a fire with a different modifier lets the old one go first",
      changed.fire(sent: [.maskAlternate], physical: [], releasedBy: [back]),
      [
        ModifierHold.Event(key: 0x37, down: false, flags: []),
        ModifierHold.Event(key: 0x3A, down: true, flags: [.maskAlternate]),
      ])

    var stopped = ModifierHold()
    _ = stopped.fire(sent: command, physical: [], releasedBy: [back])
    expectEqual(
      "a reset — the tap stopping — lets go of everything",
      stopped.reset(), [ModifierHold.Event(key: 0x37, down: false, flags: [])])
  }

  /// A hold that has outlived its window, for a check that only cares that the
  /// expiry did nothing.
  static func chordAfterWindow(bindings: [MouseBinding], button: Int) -> MouseChord.Decision {
    var chord = MouseChord(bindings: bindings)
    _ = chord.press(button: button, flags: [], at: 0)
    return chord.windowExpired(token: 1)
  }
  static func messageHook() {
    section("MessageHook: the settings edit")
    let script = "/Users/me/Library/Application Support/io.mgcrea.armada/hooks/deliver-message.zsh"
    let command = MessageHook.command(script: script, inbox: "/Users/me/inbox")
    func parsed(_ edit: MessageHook.Edit) -> [String: Any]? {
      guard case .edited(let data) = edit else { return nil }
      return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    func stop(_ root: [String: Any]?) -> [[String: Any]]? {
      (root?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
    }
    func commands(_ group: [String: Any]?) -> [String] {
      (group?["hooks"] as? [[String: Any]])?.compactMap { $0["command"] as? String } ?? []
    }
    func text(_ edit: MessageHook.Edit) -> String? {
      if case .edited(let data) = edit { return String(decoding: data, as: UTF8.self) }
      return nil
    }
    func refused(_ edit: MessageHook.Edit) -> Bool {
      if case .refused = edit { return true }
      return false
    }

    let fresh = MessageHook.installing(nil, command: command, script: script)
    check(
      "a missing file becomes one Stop entry", commands(stop(parsed(fresh))?.first) == [command])
    let entry = (stop(parsed(fresh))?.first?["hooks"] as? [[String: Any]])?.first
    check(
      "the entry is an asyncRewake command with the long timeout",
      entry?["asyncRewake"] as? Bool == true
        && entry?["timeout"] as? Int == MessageHook.timeoutSeconds
        && entry?["type"] as? String == "command")

    let busy = #"""
      {
        "effortLevel": "high",
        "cost": 0.30000000000000004,
        "hooks": {
          "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "guard"}]}],
          "Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]
        }
      }
      """#
    let added = MessageHook.installing(Data(busy.utf8), command: command, script: script)
    check(
      "ours goes first in Stop, and the person's Stop and PreToolUse hooks stay",
      commands(stop(parsed(added))?.first) == [command]
        && commands(stop(parsed(added))?.last) == ["say done"]
        && ((parsed(added)?["hooks"] as? [String: Any])?["PreToolUse"] as? [Any])?.count == 1)
    check(
      "a float JSONSerialization cannot write back is left as it was",
      text(added)?.contains("0.30000000000000004") == true)

    let addedData = Data((text(added) ?? "").utf8)
    expectEqual(
      "installing again changes nothing",
      MessageHook.installing(addedData, command: command, script: script), .unchanged)
    expectEqual(
      "removing it gives back the original bytes",
      text(MessageHook.removing(addedData, script: script)), busy)

    let pretty = "{\n  \"effortLevel\": \"high\",\n  \"env\": {}\n}\n"
    let prettyAdded = MessageHook.installing(Data(pretty.utf8), command: command, script: script)
    check(
      "into a file laid out one member per line, hooks gets a line of its own",
      text(prettyAdded)?.hasPrefix("{\n  \"hooks\": ") == true
        && text(prettyAdded)?.contains("},\n  \"effortLevel\"") == true)
    expectEqual(
      "and removing it gives back the original bytes",
      text(MessageHook.removing(Data((text(prettyAdded) ?? "").utf8), script: script)), pretty)

    let freshData = Data((text(fresh) ?? "").utf8)
    check(
      "removing the only hook takes hooks with it",
      parsed(MessageHook.removing(freshData, script: script)).map { $0.isEmpty } == true)

    let onlyStop = #"{"env": {"A": "1"}, "hooks": {"Stop": []}}"#
    let intoEmpty = MessageHook.installing(Data(onlyStop.utf8), command: command, script: script)
    check(
      "an empty Stop list takes the entry", commands(stop(parsed(intoEmpty))?.first) == [command])

    let old = MessageHook.command(script: script, inbox: "/Users/me/old-inbox")
    let outdated = MessageHook.installing(
      Data((text(MessageHook.installing(nil, command: old, script: script)) ?? "").utf8),
      command: command, script: script)
    check(
      "an older command for the same script is replaced, not doubled",
      stop(parsed(outdated))?.count == 1 && commands(stop(parsed(outdated))?.first) == [command])

    let shared =
      #"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}, "#
      + #"{"type": "command", "command": "f='\#(script)'; exit 0"}]}]}}"#
    let unshared = MessageHook.removing(Data(shared.utf8), script: script)
    check(
      "a handler sharing a group with the person's is removed alone",
      commands(stop(parsed(unshared))?.first) == ["say done"])

    check(
      "settings that are not an object are refused",
      refused(MessageHook.installing(Data("[1]".utf8), command: command, script: script))
        && refused(
          MessageHook.installing(Data(#"{"hooks": 3}"#.utf8), command: command, script: script))
    )
    check(
      "isInstalled sees exactly this command",
      MessageHook.isInstalled(addedData, command: command)
        && !MessageHook.isInstalled(addedData, command: old))

    section("MessageHook: the script")
    let fileManager = FileManager.default
    let scratch = fileManager.temporaryDirectory.appending(
      path: "armada-hook-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? fileManager.createDirectory(at: scratch, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: scratch) }

    // Either side of a multiple of 2^31 ms, where a 32-bit stamp changes sign or wraps.
    let written = [1_797_558_000.0, 1_798_309_291.899, 1_798_309_293.899, 1_800_000_000.0].map {
      try? SessionInbox.write(
        "text", session: "order", in: scratch, at: Date(timeIntervalSince1970: $0)
      ).lastPathComponent
    }
    check(
      "waiting messages sort by the time they were written, which is how the hook prints them",
      !written.contains(nil) && written.compactMap { $0 } == written.compactMap { $0 }.sorted())

    let scriptURL = scratch.appending(path: MessageHook.scriptName)
    let inbox = scratch.appending(path: "inbox", directoryHint: .isDirectory)
    try? fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
    try? Data(MessageHook.script.utf8).write(to: scriptURL)

    let syntax = Process()
    syntax.executableURL = URL(filePath: "/bin/zsh")
    syntax.arguments = ["-n", scriptURL.path(percentEncoded: false)]
    try? syntax.run()
    syntax.waitUntilExit()
    expectEqual("the script parses", syntax.terminationStatus, 0)

    let session = "11111111-2222-4333-8444-555555555555"
    func run(_ hookInput: String, deliver message: String?, after: TimeInterval = 0.4) -> (
      status: Int32, stderr: String
    ) {
      let process = Process()
      process.executableURL = URL(filePath: "/bin/sh")
      process.arguments = [
        "-c",
        MessageHook.command(
          script: scriptURL.path(percentEncoded: false), inbox: inbox.path(percentEncoded: false)),
      ]
      let input = Pipe()
      let errors = Pipe()
      process.standardInput = input
      process.standardError = errors
      try? process.run()
      input.fileHandleForWriting.write(Data(hookInput.utf8))
      try? input.fileHandleForWriting.close()
      Thread.sleep(forTimeInterval: after)
      if let message {
        let file = inbox.appending(path: session).appending(path: "0001-test.msg")
        try? Data(message.utf8).write(to: file)
      }
      let deadline = Date().addingTimeInterval(5)
      while process.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
      if process.isRunning {
        process.terminate()
        process.waitUntilExit()
      }
      let text = String(decoding: errors.fileHandleForReading.availableData, as: UTF8.self)
      return (process.isRunning ? -1 : process.terminationStatus, text)
    }
    let delivered = run(
      #"{"session_id":"\#(session.uppercased())","hook_event_name":"Stop"}"#,
      deliver: "run the tests")
    check(
      "a message for this session is printed and exits 2",
      delivered.status == 2 && delivered.stderr.contains("run the tests"))
    check(
      "the message is gone once delivered",
      (try? fileManager.contentsOfDirectory(
        atPath: inbox.appending(path: session).path(percentEncoded: false)))?
        .contains { $0.hasSuffix(".msg") || $0.contains(".msg.") } == false)
    let noSession = run(#"{"hook_event_name":"Stop"}"#, deliver: nil, after: 0)
    expectEqual("input with no session id exits 0 at once", noSession.status, 0)
    let grok = run(
      #"{"hookEventName":"stop","sessionId":"\#(session)","hook_event_name":"Stop","session_id":"\#(session)"}"#,
      deliver: nil, after: 0)
    expectEqual("Grok Build's input, which also has session_id, exits 0 at once", grok.status, 0)

    let missing = Process()
    missing.executableURL = URL(filePath: "/bin/sh")
    missing.arguments = [
      "-c", MessageHook.command(script: "/nonexistent/deliver.zsh", inbox: "/tmp"),
    ]
    try? missing.run()
    missing.waitUntilExit()
    expectEqual("a missing script exits 0, which Claude Code ignores", missing.terminationStatus, 0)
  }

  // MARK: - TranscriptArchive

  static func transcriptArchive() {
    section("TranscriptArchive")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-archive-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    func text(_ url: URL) -> String? {
      (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) }
    }
    func write(_ string: String, _ url: URL, mtime: Double? = nil) {
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? Data(string.utf8).write(to: url)
      if let mtime {
        try? fileManager.setAttributes(
          [.modificationDate: Date(timeIntervalSince1970: mtime)], ofItemAtPath: url.path)
      }
    }

    // Where the archive goes inside the picked folder.
    let picked = root.appending(path: "nas", directoryHint: .isDirectory)
    try? fileManager.createDirectory(at: picked, withIntermediateDirectories: true)
    expectEqual(
      "a plain folder gets an Armada Archive folder inside it",
      TranscriptArchive.root(forPicked: picked).lastPathComponent, "Armada Archive")
    let marked = root.appending(path: "marked", directoryHint: .isDirectory)
    write("{}", marked.appending(path: TranscriptArchive.manifestName))
    expectEqual(
      "a folder holding the manifest is the archive itself",
      TranscriptArchive.root(forPicked: marked).path, marked.path)

    // Folder names, assigned once.
    let claudeA = TranscriptArchive.Source(
      account: "/u/.claude", vendor: .claude, base: URL(filePath: "/u/.claude"), label: "Personal")
    let claudeB = TranscriptArchive.Source(
      account: "/v/.claude", vendor: .claude, base: URL(filePath: "/v/.claude"), label: "Work")
    let codex = TranscriptArchive.Source(
      account: "/u/.codex", vendor: .codex, base: URL(filePath: "/u/.codex"), label: "Codex")
    var manifest = TranscriptArchive.assign([claudeA, codex], in: .init())
    expectEqual("the dot is dropped", manifest.accounts["/u/.claude"]?.folder, "claude")
    expectEqual("a Codex home keeps its name", manifest.accounts["/u/.codex"]?.folder, "codex")
    manifest = TranscriptArchive.assign([claudeB], in: manifest)
    expectEqual(
      "a second folder name is numbered", manifest.accounts["/v/.claude"]?.folder, "claude-2")
    let renamed = TranscriptArchive.Source(
      account: "/u/.claude", vendor: .claude, base: URL(filePath: "/u/.claude"), label: "Renamed")
    manifest = TranscriptArchive.assign([renamed], in: manifest)
    expectEqual(
      "a renamed account keeps its folder", manifest.accounts["/u/.claude"]?.folder, "claude")
    expectEqual(
      "and the manifest takes the new label", manifest.accounts["/u/.claude"]?.label, "Renamed")

    // Codex dates.
    expectEqual(
      "a rollout's date comes from its name",
      TranscriptArchive.codexDay("rollout-2026-09-11T07-01-34-0199.jsonl"), "2026/09/11")
    expectEqual(
      "a name without one is filed as archived",
      TranscriptArchive.codexDay("rollout-odd.jsonl"), "archived")

    // Enumeration.
    let claudeBase = root.appending(path: "home/.claude", directoryHint: .isDirectory)
    let projects = claudeBase.appending(path: "projects/-work-armada", directoryHint: .isDirectory)
    write("{\"a\":1}\n{\"b\":", projects.appending(path: "s1.jsonl"), mtime: 1_000_000)
    write("sub\n", projects.appending(path: "s1/subagents/agent-1.jsonl"))
    write("tool", projects.appending(path: "s1/tool-results/r1.txt"), mtime: 1_000_000)
    write("x", projects.appending(path: ".DS_Store"))
    let source = TranscriptArchive.Source(
      account: claudeBase.path, vendor: .claude, base: claudeBase, label: "Test")
    let items = TranscriptArchive.enumerate(source)
    expectEqual(
      "Claude: everything under projects/, dot-files left out",
      items.map(\.relativePath).sorted(),
      [
        "projects/-work-armada/s1.jsonl", "projects/-work-armada/s1/subagents/agent-1.jsonl",
        "projects/-work-armada/s1/tool-results/r1.txt",
      ])

    let codexBase = root.appending(path: "home/.codex", directoryHint: .isDirectory)
    let name = "rollout-2026-09-11T07-01-34-0199.jsonl"
    write("a\n", codexBase.appending(path: "sessions/2026/09/11/\(name)"))
    write("a\nb\n", codexBase.appending(path: "archived_sessions/\(name)"))
    write(
      "z\n", codexBase.appending(path: "archived_sessions/rollout-2026-08-01T01-00-00-02.jsonl"))
    let codexItems = TranscriptArchive.enumerate(
      .init(account: codexBase.path, vendor: .codex, base: codexBase, label: "Codex"))
    expectEqual(
      "Codex: an archived rollout goes back under its date",
      codexItems.map(\.relativePath).sorted(),
      ["sessions/2026/08/01/rollout-2026-08-01T01-00-00-02.jsonl", "sessions/2026/09/11/\(name)"])
    expectEqual(
      "and the longer of two copies mid-move is the one kept",
      codexItems.first { $0.relativePath.hasSuffix(name) }?.size, 4)

    // Copying.
    let archive = root.appending(path: "archive/claude", directoryHint: .isDirectory)
    func item(_ relative: String) -> TranscriptArchive.Item {
      TranscriptArchive.enumerate(source).first { $0.relativePath == relative }!
    }
    let log = "projects/-work-armada/s1.jsonl"
    let copy = archive.appending(path: log)
    expectEqual(
      "a new transcript is copied up to its last whole line",
      try? TranscriptArchive.sync(item(log), into: archive, cutoff: nil), .copied(8))
    expectEqual("the copy stops at the newline", text(copy), "{\"a\":1}\n")

    write("{\"a\":1}\n{\"b\":2}\n", projects.appending(path: "s1.jsonl"), mtime: 1_000_100)
    expectEqual(
      "a grown transcript is appended to",
      try? TranscriptArchive.sync(item(log), into: archive, cutoff: nil), .appended(8))
    expectEqual("with only the new line", text(copy), "{\"a\":1}\n{\"b\":2}\n")
    expectEqual(
      "the copy takes the source's date",
      (try? fileManager.attributesOfItem(atPath: copy.path)[.modificationDate] as? Date)?
        .timeIntervalSince1970, 1_000_100)
    expectEqual(
      "an unchanged transcript is left alone",
      try? TranscriptArchive.sync(item(log), into: archive, cutoff: nil), .unchanged)

    // A copy cut short mid-line carries on from where it stopped.
    write("{\"a\":1}\n{\"b\"", copy)
    _ = try? TranscriptArchive.sync(item(log), into: archive, cutoff: nil)
    expectEqual("a copy cut short is completed", text(copy), "{\"a\":1}\n{\"b\":2}\n")

    // A rewrite keeps the old copy beside the new one.
    write("{\"z\":0}\n", projects.appending(path: "s1.jsonl"), mtime: 1_000_200)
    expectEqual(
      "a rewritten transcript starts a new copy",
      try? TranscriptArchive.sync(item(log), into: archive, cutoff: nil), .versioned(8))
    expectEqual("the new copy is the rewrite", text(copy), "{\"z\":0}\n")
    expectEqual(
      "and the old one is kept as ~1",
      text(archive.appending(path: "projects/-work-armada/s1~1.jsonl")), "{\"a\":1}\n{\"b\":2}\n")

    let result = "projects/-work-armada/s1/tool-results/r1.txt"
    _ = try? TranscriptArchive.sync(item(result), into: archive, cutoff: nil)
    write("tool, longer", projects.appending(path: "s1/tool-results/r1.txt"), mtime: 1_000_300)
    _ = try? TranscriptArchive.sync(item(result), into: archive, cutoff: nil)
    expectEqual("any other file is replaced", text(archive.appending(path: result)), "tool, longer")

    expectEqual(
      "a source older than the retention period is not copied",
      try? TranscriptArchive.sync(item(log), into: archive, cutoff: 2_000_000), .tooOld)

    // Retention.
    let archiveRoot = root.appending(path: "archive", directoryHint: .isDirectory)
    let pruneManifest = TranscriptArchive.Manifest(accounts: [
      claudeBase.path: .init(
        folder: "claude", vendor: .claude, label: "Test", path: claudeBase.path)
    ])
    try? TranscriptArchive.writeManifest(pruneManifest, at: archiveRoot)
    let foreign = archiveRoot.appending(path: "notes.txt")
    write("mine", foreign, mtime: 1_000)
    let recent = archiveRoot.appending(path: "claude/projects/-new/s9.jsonl")
    write("{}\n", recent, mtime: 3_000_000)
    let removed = TranscriptArchive.prune(
      root: archiveRoot, manifest: pruneManifest, cutoff: 2_000_000)
    // The rewrite, its ~1 and the tool result; the subagent was never copied.
    expectEqual("retention removes every older copy", removed, 3)
    check("keeps a newer one", fileManager.fileExists(atPath: recent.path))
    check(
      "never touches a file outside the account folders",
      fileManager.fileExists(atPath: foreign.path))
    check(
      "or the manifest",
      fileManager.fileExists(
        atPath: archiveRoot.appending(path: TranscriptArchive.manifestName).path))
    check(
      "and removes the folders it emptied",
      !fileManager.fileExists(
        atPath: archiveRoot.appending(path: "claude/projects/-work-armada").path))
    expectEqual("forever means no cutoff", TranscriptArchive.cutoff(days: 0, now: Date()), nil)

    // A manifest that is there and will not decode. It used to read as no manifest: a fresh
    // one was assigned and written over it, re-mapping every account's folder on someone's
    // archive, and prune then works from that map.
    let manifestFile = archiveRoot.appending(path: TranscriptArchive.manifestName)
    let newer = Data(#"{"format":2,"accounts":{"/u/.claude":{"vendor":"gemini"}}}"#.utf8)
    try? newer.write(to: manifestFile)
    do {
      _ = try TranscriptArchive.readManifest(at: archiveRoot)
      check("an unreadable manifest is refused, not read as none", false)
    } catch {
      check("an unreadable manifest is refused, not read as none", true)
      check(
        "naming the file and saying it will not be written over",
        error.localizedDescription.contains(TranscriptArchive.manifestName)
          && error.localizedDescription.contains("will not write over it"))
    }
    expectEqual("and is left exactly as it was", try? Data(contentsOf: manifestFile), newer)
    try? fileManager.removeItem(at: manifestFile)
    check(
      "no manifest at all is none, which a new archive is",
      (try? TranscriptArchive.readManifest(at: archiveRoot)) == .some(nil))

    archiveSkillSources(root: root)
  }

  /// What the usage index reads from the archive, worked out off the main actor.
  static func archiveSkillSources(root: URL) {
    let fileManager = FileManager.default
    let picked = root.appending(path: "skills-nas", directoryHint: .isDirectory)
    expectEqual(
      "a picked folder that is not there gives no source",
      TranscriptArchive.skillSources(target: picked, volume: nil), [])
    try? fileManager.createDirectory(at: picked, withIntermediateDirectories: true)
    expectEqual(
      "nor does an archive with no manifest",
      TranscriptArchive.skillSources(target: picked, volume: nil), [])
    var manifest = TranscriptArchive.Manifest()
    manifest.accounts["/home/.claude"] = .init(
      folder: "claude", vendor: .claude, label: "Me", path: "/home/.claude")
    manifest.accounts["/home/.codex"] = .init(
      folder: "codex", vendor: .codex, label: "Codex", path: "/home/.codex")
    let archiveRoot = TranscriptArchive.root(forPicked: picked)
    try? fileManager.createDirectory(at: archiveRoot, withIntermediateDirectories: true)
    try? TranscriptArchive.writeManifest(manifest, at: archiveRoot)
    let sources = TranscriptArchive.skillSources(target: picked, volume: nil)
    expectEqual(
      "a manifest gives one skills-only source per Claude account, under its projects",
      sources.map { "\($0.account) \($0.vendor) \($0.skillsOnly) \($0.root.path)" },
      [
        "/home/.claude claude true "
          + archiveRoot.appending(path: "claude/projects", directoryHint: .isDirectory).path
      ])
    expectEqual(
      "and none when the folder is not on the volume it was picked on",
      TranscriptArchive.skillSources(target: picked, volume: "/Volumes/Elsewhere"), [])
  }

  // MARK: - StoreFile

  static func storeFile() {
    section("StoreFile")
    // A store that would not decode used to read as an empty one, and the next write put
    // that empty store over the original: a month of usage history gone to a downgrade.
    let fileManager = FileManager.default
    let folder = fileManager.temporaryDirectory.appending(
      path: "armada-storefile-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fileManager.removeItem(at: folder) }
    let file = folder.appending(path: "usage-history.json")
    let decode = { (data: Data) in try JSONDecoder().decode([String].self, from: data) }
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    if case .absent = StoreFile.load(file, now: now, decode: decode) {
      check("no file is absent, which is an empty store", true)
    } else {
      check("no file is absent, which is an empty store", false)
    }

    try? Data(#"["a","b"]"#.utf8).write(to: file)
    if case .decoded(let rows) = StoreFile.load(file, now: now, decode: decode) {
      expectEqual("a file that decodes is its rows", rows, ["a", "b"])
    } else {
      check("a file that decodes is its rows", false)
    }

    // A value this build's types do not accept, which is what a downgrade meeting a newer
    // field looks like.
    let broken = Data(#"["a", 2]"#.utf8)
    try? broken.write(to: file)
    switch StoreFile.load(file, now: now, decode: decode) {
    case .setAside(let aside):
      expectEqual(
        "a file that does not decode is set aside, under its own name and the time",
        aside.lastPathComponent, "usage-history.json.bak-1800000000")
      expectEqual("with the original bytes", try? Data(contentsOf: aside), broken)
      check(
        "so nothing is left at the store's path to write over",
        !fileManager.fileExists(atPath: file.path))
      check(
        "and the store writes as it would on a fresh install",
        (try? StoreFile.write(Data("[]".utf8), to: file, blockedBy: nil)) != nil
          && (try? Data(contentsOf: file)) == Data("[]".utf8))
    default:
      check("a file that does not decode is set aside, not read as empty", false)
    }

    // The same second again, where the name is taken: the move fails, and the original has
    // to stay put and be reported as such. ProjectStore used to drop that answer and start
    // empty, and the first project added after it saved over the original.
    try? broken.write(to: file)
    switch StoreFile.load(file, now: now, decode: decode) {
    case .unreadable(let unreadable):
      expectEqual("a copy that cannot be moved aside is left in place", unreadable.file, file)
      expectEqual("and is left exactly as it was", try? Data(contentsOf: file), broken)
      do {
        try StoreFile.write(Data("[]".utf8), to: file, blockedBy: unreadable)
        check("and a save after it is refused", false)
      } catch {
        check(
          "and a save after it is refused, with a sentence naming the file",
          error.localizedDescription.contains("usage-history.json")
            && error.localizedDescription.contains("will not write over it"))
      }
      expectEqual("so the original survives the save", try? Data(contentsOf: file), broken)
    default:
      check("a copy that cannot be moved aside is reported as still in place", false)
    }

    // A folder the move cannot write into, which is the permissions half of the same failure.
    let locked = folder.appending(path: "locked", directoryHint: .isDirectory)
    let lockedFile = locked.appending(path: "projects.json")
    try? fileManager.createDirectory(at: locked, withIntermediateDirectories: true)
    try? broken.write(to: lockedFile)
    try? fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer { try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    if case .unreadable = StoreFile.load(lockedFile, now: now, decode: decode) {
      check("a folder that will not take the move leaves the store unreadable", true)
    } else {
      check("a folder that will not take the move leaves the store unreadable", false)
    }
    expectEqual("and the original where it was", try? Data(contentsOf: lockedFile), broken)
  }

  // MARK: - UsageHistoryStore

  static func usageHistoryStore() {
    section("UsageHistoryStore")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-history-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    func folder(_ name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory) }
    func sample(_ second: Int, _ w: Int? = 10) -> UsageSample {
      UsageSample(t: Date(timeIntervalSince1970: 1_800_000_000 + Double(second)), h: nil, w: w)
    }
    func bytes(_ url: URL) -> Data? { try? Data(contentsOf: url) }
    func write(_ text: String, _ url: URL) {
      try? fileManager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? Data(text.utf8).write(to: url)
    }
    func add(_ text: String, _ url: URL) {
      var data = bytes(url) ?? Data()
      data.append(Data(text.utf8))
      try? data.write(to: url)
    }

    // The point of it: a reading used to encode and replace every other one.
    var store = UsageHistoryStore(folder: folder("plain"))
    check("a folder with nothing in it is an empty history", store.load().samples.isEmpty)
    let many = (0..<500).map { sample($0) }
    store.fold(["/a": many])
    store.drain()
    let whole = bytes(store.fileURL)
    store.append(sample(600), for: "/a")
    store.append(sample(601, nil), for: "/b")
    store.drain()
    expectEqual("a reading leaves the whole file as it was", bytes(store.fileURL), whole)
    check("and adds its own line only", (bytes(store.journalURL)?.count ?? .max) < 200)
    var loaded = UsageHistoryStore(folder: folder("plain")).load()
    expectEqual("the next launch reads both", loaded.samples["/a"], many + [sample(600)])
    expectEqual("a new account's too", loaded.samples["/b"], [sample(601, nil)])
    check("and asks for a fold", loaded.wantsFold)

    // A fold cut off after the file and before the journal leaves the same readings in both.
    let journal = bytes(store.journalURL) ?? Data()
    store.fold(loaded.samples)
    store.drain()
    check("a fold drops the journal", bytes(store.journalURL) == nil)
    check("and then there is nothing to fold", !store.load().wantsFold)
    try? journal.write(to: store.journalURL)
    expectEqual(
      "a journal already folded adds nothing twice", store.load().samples, loaded.samples)

    // An older Armada reads and writes the whole file only, and leaves the journal behind.
    store = UsageHistoryStore(folder: folder("downgrade"))
    store.fold(["/a": [sample(1), sample(9)]])
    store.drain()
    store.append(sample(5), for: "/a")
    store.drain()
    expectEqual(
      "readings either side of the journal's come back in order",
      store.load().samples["/a"], [sample(1), sample(5), sample(9)])

    // A crash or a full disk part way through a line.
    store = UsageHistoryStore(folder: folder("torn"))
    store.append(sample(1), for: "/a")
    store.drain()
    add("\n{\"a\":\"/a\",\"t\":\"2027-", store.journalURL)
    store.append(sample(3), for: "/a")
    store.drain()
    expectEqual(
      "a line cut short costs itself and not the next", store.load().samples["/a"],
      [sample(1), sample(3)])

    // A fold that cannot write must leave the journal: it is the only copy.
    let blocked = folder("blocked")
    store = UsageHistoryStore(folder: blocked)
    store.append(sample(1), for: "/a")
    store.drain()
    try? fileManager.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
    try? fileManager.createDirectory(
      at: store.fileURL.appending(path: "x"), withIntermediateDirectories: true)
    store.fold(["/a": [sample(1)]])
    store.drain()
    check("a fold that fails keeps the journal", bytes(store.journalURL) != nil)

    // An append that fails is tried again with the next.
    store = UsageHistoryStore(folder: folder("full"))
    try? fileManager.createDirectory(at: store.journalURL, withIntermediateDirectories: true)
    store.append(sample(1), for: "/a")
    store.drain()
    try? fileManager.removeItem(at: store.journalURL)
    store.append(sample(2), for: "/a")
    store.drain()
    expectEqual(
      "a reading that could not be written goes with the next one", store.load().samples["/a"],
      [sample(1), sample(2)])

    store.fold(["/a": [sample(1), sample(2)]])
    store.append(sample(3), for: "/a")
    check("clearing says it did", store.clear())
    check(
      "and has removed both files by then, with writes still queued",
      bytes(store.fileURL) == nil && bytes(store.journalURL) == nil)
    store.append(sample(4), for: "/a")
    store.drain()
    expectEqual(
      "and recording goes on after it", store.load().samples["/a"], [sample(4)])

    // Files from a build this one does not understand.
    store = UsageHistoryStore(folder: folder("newer"))
    write("{\"version\":2}", store.fileURL)
    write("\n[1]\n[2]", store.journalURL)
    loaded = store.load(now: Date(timeIntervalSince1970: 1_800_000_000))
    expectEqual(
      "files that do not decode are both set aside", loaded.setAside.map(\.lastPathComponent),
      ["usage-history.json.bak-1800000000", "usage-history.journal.bak-1800000000"])

    // A newer file this build could read, and would write back without what it added.
    store = UsageHistoryStore(folder: folder("version"))
    write("{\"version\":2,\"accounts\":{}}", store.fileURL)
    expectEqual("a file with a newer version is set aside", store.load().setAside.count, 1)

    // One line of another build's among this one's: the readings count, and the line is kept.
    for (name, count) in [("foreign", 0), ("mixed", 1)] {
      store = UsageHistoryStore(folder: folder(name))
      store.fold(["/a": [sample(1)]])
      if count > 0 { store.append(sample(2), for: "/a") }
      store.drain()
      add("\n{\"b\":\"/a\"}", store.journalURL)
      let original = bytes(store.journalURL)
      loaded = store.load()
      expectEqual("\(name): this build's readings are read", loaded.samples["/a"]?.count, 1 + count)
      expectEqual(
        "\(name): and the journal is set aside whole", loaded.setAside.first.flatMap(bytes),
        original)
      check("\(name): then folded", loaded.wantsFold)
    }

    // A journal that cannot be moved protects itself and the whole file.
    store = UsageHistoryStore(folder: folder("stuck"))
    store.fold(["/a": [sample(1)]])
    store.drain()
    write("[1]", store.journalURL)
    write("", store.journalURL.appendingPathExtension("bak-1800000000"))
    let stuckWhole = bytes(store.fileURL)
    check(
      "a journal that cannot be moved is reported",
      store.load(now: Date(timeIntervalSince1970: 1_800_000_000)).unreadable != nil)
    store.append(sample(2), for: "/a")
    store.drain()
    expectEqual("an append leaves it", bytes(store.journalURL), Data("[1]".utf8))
    store.fold(["/a": [sample(2)]])
    store.drain()
    expectEqual("a fold leaves it", bytes(store.journalURL), Data("[1]".utf8))
    check("and clearing is refused", !store.clear())
    expectEqual("so both are as they were", bytes(store.journalURL), Data("[1]".utf8))
    expectEqual("the whole file too", bytes(store.fileURL), stuckWhole)

    store = UsageHistoryStore(folder: folder("newer"))
    // And one that cannot be moved either: the name is taken in the same second.
    write("{\"version\":2}", store.fileURL)
    loaded = store.load(now: Date(timeIntervalSince1970: 1_800_000_000))
    check("one that cannot be moved is reported", loaded.unreadable != nil)
    store.append(sample(1), for: "/a")
    store.drain()
    check("nothing is journalled beside it", bytes(store.journalURL) == nil)
    store.fold(["/a": [sample(1)]])
    store.drain()
    check("and it is not deleted", !store.clear())
    expectEqual(
      "or written over", bytes(store.fileURL), Data("{\"version\":2}".utf8))
  }

  // MARK: - UsageHistory

  static func usageHistory() {
    section("UsageHistory")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-usage-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 24 * 60 * 60
    func snapshot(_ date: Date) -> UsageSnapshot {
      UsageSnapshot(
        fiveHour: nil, sevenDay: UsageWindow(utilization: 10, resetsAt: nil), limits: [],
        fetchedAt: date)
    }
    /// What the files hold, read as the next launch would.
    func onDisk(_ folder: URL) -> [UsageSample] {
      UsageHistoryStore(folder: folder).load().samples["/a"] ?? []
    }
    func exists(_ url: URL) -> Bool { fileManager.fileExists(atPath: url.path) }

    // More readings than a fold waits for, before the saved month is read.
    var folder = root.appending(path: "early", directoryHint: .isDirectory)
    var files = UsageHistoryStore(folder: folder)
    let month = (0..<50).map {
      UsageSample(t: start.addingTimeInterval(Double($0)), h: nil, w: 1)
    }
    files.fold(["/a": month])
    files.drain()
    var history = UsageHistory(folder: folder)
    let early = UsageHistoryStore.foldEvery + 5
    for second in 0..<early {
      history.record(
        snapshot(start.addingTimeInterval(Double(1_000 + second))), for: "/a", now: start)
    }
    history.load(now: start.addingTimeInterval(10_000))
    history.drain()
    expectEqual(
      "readings taken before the load do not write over the month",
      history.samples["/a"]?.count, 50 + early)
    expectEqual("on disk either", onDisk(folder).count, 50 + early)

    // A fresh install, then the journal until a fold is due.
    folder = root.appending(path: "fresh", directoryHint: .isDirectory)
    files = UsageHistoryStore(folder: folder)
    history = UsageHistory(folder: folder)
    history.load(now: start)
    history.record(snapshot(start), for: "/a", now: start)
    history.drain()
    check("the first reading makes the whole file", exists(files.fileURL))
    for second in 1..<UsageHistoryStore.foldEvery {
      history.record(snapshot(start.addingTimeInterval(Double(second))), for: "/a", now: start)
    }
    history.drain()
    check("the next ones are journalled", exists(files.journalURL))
    history.record(snapshot(start.addingTimeInterval(5_000)), for: "/a", now: start)
    history.drain()
    check("until there are enough to fold", !exists(files.journalURL))
    expectEqual("and none is lost by it", onDisk(folder).count, UsageHistoryStore.foldEvery + 1)

    history.clear()
    let after = start.addingTimeInterval(6_000)
    history.record(snapshot(after), for: "/a", now: after)
    history.drain()
    expectEqual("after a clear only what follows is there", onDisk(folder).map(\.t), [after])

    // The privacy page says 30 days. An app left running on a quiet Mac never reaches the
    // count, so the day is what takes old readings off the disk.
    folder = root.appending(path: "quiet", directoryHint: .isDirectory)
    history = UsageHistory(folder: folder)
    history.load(now: start)
    var oldest: TimeInterval = 0
    for hour in stride(from: 0, to: 24 * 40, by: 8) {
      let now = start.addingTimeInterval(Double(hour) * 3_600)
      history.record(snapshot(now), for: "/a", now: now)
      history.drain()
      if let first = onDisk(folder).first { oldest = max(oldest, now.timeIntervalSince(first.t)) }
    }
    check("nothing on disk is ever older than 30 days", oldest <= 30 * day)
    check("and it does keep four weeks", oldest >= 28 * day)

    // And a launch takes them off even when there is no journal to fold.
    folder = root.appending(path: "expired", directoryHint: .isDirectory)
    files = UsageHistoryStore(folder: folder)
    files.fold(["/a": month])
    files.drain()
    history = UsageHistory(folder: folder)
    history.load(now: start.addingTimeInterval(40 * day))
    history.drain()
    check("a launch drops what has expired from the disk", onDisk(folder).isEmpty)
  }

  // MARK: - ClaudeTrust

  static func transcriptHandover() {
    section("TranscriptHandover.stage")
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appending(
      path: "armada-handover-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    let source = root.appending(path: "a/projects/-work-armada", directoryHint: .isDirectory)
    let target = root.appending(path: "b/projects", directoryHint: .isDirectory)
    let sidecar = source.appending(path: "s1/subagents", directoryHint: .isDirectory)
    try? fileManager.createDirectory(at: sidecar, withIntermediateDirectories: true)
    let transcript = source.appending(path: "s1.jsonl")
    try? Data("{\"a\":1}\n{\"b\":2}\n{\"c\":".utf8).write(to: transcript)
    try? Data("sub\n".utf8).write(to: sidecar.appending(path: "agent-1.jsonl"))
    try? Data("tool\n".utf8).write(to: source.appending(path: "s1/result.txt"))

    let landed = try? TranscriptHandover.stage(transcript: transcript, into: target)
    let expected = target.appending(path: "-work-armada/s1.jsonl")
    expectEqual("lands under the source's own folder name", landed?.path, expected.path)
    expectEqual(
      "stops at the last whole line",
      (try? Data(contentsOf: expected)).map { String(decoding: $0, as: UTF8.self) },
      "{\"a\":1}\n{\"b\":2}\n")
    check(
      "copies the sidecar's nested files",
      fileManager.fileExists(
        atPath: target.appending(path: "-work-armada/s1/subagents/agent-1.jsonl").path))
    check(
      "copies the sidecar's top-level files",
      fileManager.fileExists(atPath: target.appending(path: "-work-armada/s1/result.txt").path))

    // A second handover after the original grew replaces the earlier copy.
    try? Data("{\"a\":1}\n{\"b\":2}\n{\"c\":3}\n".utf8).write(to: transcript)
    check(
      "an earlier copy is refreshed",
      (try? TranscriptHandover.stage(transcript: transcript, into: target)) != nil)
    expectEqual(
      "the refreshed copy has the new line",
      (try? Data(contentsOf: expected)).map { String(decoding: $0, as: UTF8.self) },
      "{\"a\":1}\n{\"b\":2}\n{\"c\":3}\n")

    // A different conversation under the same id is left alone.
    try? Data("{\"other\":1}\n".utf8).write(to: expected)
    var conflict = false
    do { try TranscriptHandover.stage(transcript: transcript, into: target) } catch let failure
      as TranscriptHandover.Failure
    {
      conflict = failure == .conflict(expected)
    } catch {}
    check("refuses to overwrite another conversation", conflict)
    expectEqual(
      "and leaves it as it was",
      (try? Data(contentsOf: expected)).map { String(decoding: $0, as: UTF8.self) },
      "{\"other\":1}\n")

    // Carried back to where it came from: the original there gained Claude Code's closing
    // bookkeeping (no `uuid`) after it left, and is still recognised as an earlier copy.
    let message = "{\"uuid\":\"m1\",\"type\":\"user\"}\n"
    let back = source.appending(path: "s3.jsonl")
    let home = target.appending(path: "-work-armada/s3.jsonl")
    try? Data((message + "{\"uuid\":\"m2\",\"type\":\"assistant\"}\n").utf8).write(to: back)
    try? Data((message + "{\"type\":\"cost-state\"}\n{\"type\":\"last-prompt\"}\n").utf8)
      .write(to: home)
    check(
      "a return trip past trailing bookkeeping goes through",
      (try? TranscriptHandover.stage(transcript: back, into: target)) != nil)
    expectEqual(
      "and takes the conversation that came back",
      (try? Data(contentsOf: home)).map { String(decoding: $0, as: UTF8.self) },
      message + "{\"uuid\":\"m2\",\"type\":\"assistant\"}\n")

    // A message the original gained after it left is a real divergence.
    try? Data((message + "{\"uuid\":\"m3\",\"type\":\"user\"}\n{\"type\":\"cost-state\"}\n").utf8)
      .write(to: home)
    var diverged = false
    do { try TranscriptHandover.stage(transcript: back, into: target) } catch let failure
      as TranscriptHandover.Failure
    {
      diverged = failure == .conflict(home)
    } catch {}
    check("refuses an original that gained a message", diverged)

    let partial = source.appending(path: "s2.jsonl")
    try? Data("{\"half\":".utf8).write(to: partial)
    var empty = false
    do { try TranscriptHandover.stage(transcript: partial, into: target) } catch let failure
      as TranscriptHandover.Failure
    {
      empty = failure == .empty
    } catch {}
    check("refuses a transcript with no whole line", empty)
    check(
      "and writes nothing for it",
      !fileManager.fileExists(atPath: target.appending(path: "-work-armada/s2.jsonl").path))

    var missing = false
    do {
      try TranscriptHandover.stage(transcript: source.appending(path: "nope.jsonl"), into: target)
    } catch { missing = true }
    check("a missing source throws", missing)
  }

  static func claudeTrust() {
    section("ClaudeTrust.trusting")
    func edit(_ json: String, _ folder: String = "/work/armada") -> ClaudeTrust.Edit {
      ClaudeTrust.trusting(Data(json.utf8), folder: folder)
    }
    func text(_ edit: ClaudeTrust.Edit) -> String? {
      if case .edited(let data) = edit { return String(decoding: data, as: UTF8.self) }
      return nil
    }
    func root(_ edit: ClaudeTrust.Edit) -> [String: Any]? {
      guard case .edited(let data) = edit else { return nil }
      return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    func entry(_ edit: ClaudeTrust.Edit, _ folder: String = "/work/armada") -> [String: Any]? {
      (root(edit)?["projects"] as? [String: Any])?[folder] as? [String: Any]
    }
    func trusted(_ edit: ClaudeTrust.Edit, _ folder: String = "/work/armada") -> Bool {
      entry(edit, folder)?["hasTrustDialogAccepted"] as? Bool == true
    }
    func refused(_ edit: ClaudeTrust.Edit) -> Bool {
      if case .refused = edit { return true }
      return false
    }

    // Floats JSONSerialization does not write back as they were, a brace and the field's own
    // name inside a string, and a sibling whose name starts the same.
    let template = #"""
      {
        "lastCost": 0.30000000000000004,
        "note": "a } and \"hasTrustDialogAccepted\": false, in a string",
        "projects": {
          "/work/armada-old": {
            "hasTrustDialogAccepted": false
          },
          "/work/armada": {
            "allowedTools": [],
            "hasTrustDialogAccepted": FLAG,
            "costUSD": 1.2345678901234567
          }
        }
      }
      """#
    let untrusted = template.replacingOccurrences(of: "FLAG", with: "false")
    let expected = template.replacingOccurrences(of: "FLAG", with: "true")
    expectEqual(
      "an untrusted entry has its false made true, and no other byte moves",
      text(edit(untrusted)), expected)
    expectEqual("a trusted entry is left alone", edit(expected), .alreadyTrusted)
    check(
      "a sibling whose name starts the same is not the one trusted",
      entry(edit(untrusted), "/work/armada-old")?["hasTrustDialogAccepted"] as? Bool == false)

    let partial = edit(#"{"projects": {"/work/armada": {"allowedTools": ["Bash(ls)"]}}}"#)
    check(
      "an entry without the field gains it and keeps what it had",
      trusted(partial) && entry(partial)?["allowedTools"] as? [String] == ["Bash(ls)"])

    let missing = edit(#"{"projects": {"/elsewhere": {"hasTrustDialogAccepted": true}}}"#)
    check(
      "a missing entry is written whole, as Claude Code writes one",
      trusted(missing) && entry(missing)?["allowedTools"] as? [String] == []
        && entry(missing)?["mcpServers"] as? [String: Any] != nil
        && entry(missing)?["hasClaudeMdExternalIncludesApproved"] as? Bool == false)
    check("beside the entries already there", trusted(missing, "/elsewhere"))
    check("into an empty projects", trusted(edit(#"{"projects": {}}"#)))

    let signedIn = edit(#"{"oauthAccount": {"emailAddress": "someone@example.com"}, "n": 1}"#)
    check(
      "projects is added when the file has none, and the sign-in stays",
      trusted(signedIn)
        && (root(signedIn)?["oauthAccount"] as? [String: String])?["emailAddress"]
          == "someone@example.com"
    )
    check("an empty object gains projects", trusted(edit("{}")))

    let escaped = #"{"projects": {"\/work\/café": {"hasTrustDialogAccepted": true}}}"#
    expectEqual(
      "a key is compared decoded, escapes and all", edit(escaped, "/work/caf\u{E9}"),
      .alreadyTrusted)
    check(
      "but scalar for scalar, as JavaScript compares it: a decomposed é is another folder",
      edit(escaped, "/work/cafe\u{301}") != .alreadyTrusted)
    check(
      "a folder with a quote in its name is written as a JSON string",
      trusted(edit("{}", #"/work/a"b"#), #"/work/a"b"#))

    check("an array is refused", refused(edit("[]")))
    check("projects that is not an object is refused", refused(edit(#"{"projects": []}"#)))
    check(
      "an entry that is not an object is refused",
      refused(edit(#"{"projects": {"/work/armada": true}}"#)))
    check("a truncated file is refused", refused(edit(#"{"projects": {"#)))
    check("anything after the object is refused", refused(edit("{} {}")))

    section("ClaudeTrust.ensure")
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory.appending(
      path: "armada-trust-\(UUID().uuidString)", directoryHint: .isDirectory)
    let project = directory.appending(path: "armada", directoryHint: .isDirectory)
    let link = directory.appending(path: "link", directoryHint: .notDirectory)
    try! fileManager.createDirectory(at: project, withIntermediateDirectories: true)
    try! fileManager.createSymbolicLink(at: link, withDestinationURL: project)
    defer { try? fileManager.removeItem(at: directory) }
    let projectPath = project.path(percentEncoded: false)
    let key = ClaudeTrust.key(for: projectPath)

    expectEqual(
      "a folder is keyed by its resolved path",
      ClaudeTrust.key(for: link.path(percentEncoded: false)), key)
    expectEqual("with no trailing slash", ClaudeTrust.key(for: projectPath + "/"), key)

    func skipped(_ outcome: ClaudeTrust.Outcome) -> Bool {
      if case .skipped = outcome { return true }
      return false
    }
    func contents(_ url: URL) -> String {
      (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
    func mode(_ url: URL) -> Int? {
      (try? fileManager.attributesOfItem(atPath: url.path(percentEncoded: false)))?[
        .posixPermissions]
        as? Int
    }

    let config = directory.appending(path: ".claude.json", directoryHint: .notDirectory)
    check(
      "a missing file is skipped",
      skipped(ClaudeTrust.ensure(folder: projectPath, configFile: config)))
    check("and not created", !fileManager.fileExists(atPath: config.path(percentEncoded: false)))

    let original = #"{"oauthAccount": {"emailAddress": "someone@example.com"}, "projects": {}}"#
    fileManager.createFile(
      atPath: config.path(percentEncoded: false), contents: Data(original.utf8),
      attributes: [.posixPermissions: 0o600])
    let lock = config.path(percentEncoded: false) + ".lock"
    mkdir(lock, 0o755)
    check(
      "a held lock is waited on briefly, then skipped",
      skipped(
        ClaudeTrust.ensure(folder: projectPath, configFile: config, lockBudget: .milliseconds(60))))
    expectEqual("without touching the file", contents(config), original)
    check("or the lock", fileManager.fileExists(atPath: lock))
    rmdir(lock)

    expectEqual(
      "a free lock and an untrusted folder is written",
      ClaudeTrust.ensure(folder: link.path(percentEncoded: false), configFile: config), .trusted)
    check(
      "under the resolved folder",
      trusted(.edited(Data(contents(config).utf8)), key))
    expectEqual("keeping the file's permissions", mode(config), 0o600)
    check("and releasing the lock", !fileManager.fileExists(atPath: lock))
    expectEqual(
      "a second launch finds it trusted",
      ClaudeTrust.ensure(folder: projectPath, configFile: config), .alreadyTrusted)

    let real = directory.appending(path: "dotfiles-claude.json", directoryHint: .notDirectory)
    let symlinked = directory.appending(path: "symlinked.json", directoryHint: .notDirectory)
    fileManager.createFile(atPath: real.path(percentEncoded: false), contents: Data("{}".utf8))
    try! fileManager.createSymbolicLink(at: symlinked, withDestinationURL: real)
    expectEqual(
      "a symlinked file is written through",
      ClaudeTrust.ensure(folder: projectPath, configFile: symlinked), .trusted)
    check(
      "and stays a symlink",
      (try? fileManager.destinationOfSymbolicLink(atPath: symlinked.path(percentEncoded: false)))
        != nil && trusted(.edited(Data(contents(real).utf8)), key))
    let leftovers =
      ((try? fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))
      ?? []).filter { $0.hasSuffix(".tmp") }
    expectEqual("no temporary file is left behind", leftovers, [])
  }

  // MARK: - LicenseKey

  static func licenseKey() {
    section("LicenseKey.check")
    let signing = Curve25519.Signing.PrivateKey()
    let trusted = base64Url(signing.publicKey.rawRepresentation)

    func mint(
      _ claims: String, prefix: String = "arm1", by key: Curve25519.Signing.PrivateKey? = nil
    ) -> String {
      let payload = base64Url(Data(claims.utf8))
      let signature = try! (key ?? signing).signature(for: Data(payload.utf8))
      return "\(prefix).\(payload).\(base64Url(signature))"
    }
    func refusal(
      _ key: String?, major: Int = 1, revoked: Set<String> = [], publicKey: String? = nil
    ) -> String? {
      let result = LicenseKey.check(
        key, major: major, revoked: revoked, publicKey: publicKey ?? trusted)
      if case .refused(let reason) = result { return reason }
      return nil
    }

    let claims =
      #"{"id":"lic_test","email":"someone@example.com","major":1,"issuedAt":"2026-09-14T09:00:00Z"}"#
    let good = mint(claims)
    let parts = good.split(separator: ".").map(String.init)

    expectEqual(
      "a key signed by the trusted key is valid",
      LicenseKey.check(good, major: 1, revoked: [], publicKey: trusted).license?.email,
      "someone@example.com")
    expectEqual("surrounding whitespace is forgiven", refusal("  \n\(good)\n"), nil as String?)
    // ~240 characters with no spaces, which a mail client hard-wraps; the breaks
    // come back with the paste, inside the payload and the signature.
    let wrapped = stride(from: 0, to: good.count, by: 76).map { start -> String in
      let from = good.index(good.startIndex, offsetBy: start)
      let to = good.index(from, offsetBy: 76, limitedBy: good.endIndex) ?? good.endIndex
      return String(good[from..<to])
    }.joined(separator: "\r\n ")
    expectEqual(
      "a key wrapped across lines by a mail client is forgiven", refusal(wrapped), nil as String?)
    expectEqual("no key", refusal(nil), "no licence key")
    expectEqual("a blank key", refusal("  \n"), "no licence key")
    expectEqual("two parts", refusal("arm1.onlytwo"), "expected three dot-separated parts")
    expectEqual(
      "a bad prefix is named", refusal(mint(claims, prefix: "arm2")), "unknown key format 'arm2'")
    expectEqual("an empty payload", refusal("arm1..\(parts[2])"), "empty payload or signature")
    expectEqual(
      "not base64url", refusal("arm1.***.***"), "payload or signature is not base64url")

    let forged = claims.replacingOccurrences(of: "someone@", with: "anyone@")
    expectEqual(
      "a tampered payload",
      refusal("arm1.\(base64Url(Data(forged.utf8))).\(parts[2])"), "signature does not match")
    var flipped = base64UrlDecode(parts[2])!
    flipped[0] ^= 0x01
    expectEqual(
      "a tampered signature",
      refusal("arm1.\(parts[1]).\(base64Url(flipped))"), "signature does not match")
    expectEqual(
      "a key signed by some other key",
      refusal(mint(claims, by: Curve25519.Signing.PrivateKey())), "signature does not match")
    expectEqual(
      "an unsigned payload that is not even JSON is refused on its signature, before any parse",
      refusal("arm1.\(base64Url(Data("not json".utf8))).\(base64Url(Data(count: 64)))"),
      "signature does not match")
    expectEqual(
      "a correctly signed payload that is not a licence",
      refusal(mint(#"{"hello":"world"}"#)), "payload is not a licence")
    expectEqual(
      "a revoked licence", refusal(good, revoked: ["lic_test"]), "licence lic_test was revoked")
    expectEqual(
      "a forgery naming a revoked id is refused on its signature",
      refusal("arm1.\(base64Url(Data(forged.utf8))).\(parts[2])", revoked: ["lic_test"]),
      "signature does not match")
    expectEqual(
      "the wrong major", refusal(good, major: 2), "key covers 1.x, this build is 2.x")
    expectEqual(
      "a build with no key compiled in", refusal(good, publicKey: ""),
      "this build has no signing key compiled in")
    expectEqual(
      "the key compiled into Armada parses, and did not sign this one",
      { () -> String? in
        if case .refused(let reason) = LicenseKey.check(good, major: 1, revoked: []) {
          return reason
        }
        return nil
      }(), "signature does not match")
  }

  static func base64Url(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  static func base64UrlDecode(_ text: String) -> Data? {
    var padded = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    while padded.count % 4 != 0 { padded.append("=") }
    return Data(base64Encoded: padded)
  }
}

/// The smallest session the list can sort: every key settable, nothing observed.
nonisolated struct FakeItem: SessionListItem {
  let id: String
  var displayName = "session"
  var projectName = "armada"
  var projectPath = "/work/armada"
  var startedAt: Date?
  var lastActivity: Date?
  var stateKey = "idle"
  var stateLabel = "Idle"
  var stateRank = 3
  var contextTokens: Int?
}

/// A seeded generator, so a failing shuffle fails the same way on the next run.
nonisolated struct SplitMix: RandomNumberGenerator {
  var state: UInt64

  init(seed: UInt64) {
    state = seed
  }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

extension UnitCheck {
  // MARK: - CodexQueue

  /// `codex queue`'s answer read for its item, its failures turned into sentences, and the queue
  /// table read for whether the item is still waiting (docs/codex-sessions.md, 2026-11-15).
  static func codexQueue() {
    let item = "01a1ded7-b284-7602-8d0b-f6720750960a"
    check(
      "codex queue: the item id is read from its answer",
      CodexQueue.queuedItem(
        in: "Queued message \(item) for thread 01a1ded7-8ab5-7161-869a-08218030b86b.\n")
        == item)
    check(
      "codex queue: an answer without a uuid is not a queued item",
      CodexQueue.queuedItem(in: "Queued message soon for thread x.") == nil
        && CodexQueue.queuedItem(in: "") == nil)
    check(
      "codex queue: an older codex that takes --thread for a flag is named as too old",
      CodexQueue.failure(
        stderr: "error: unexpected argument '--thread' found\n\nUsage: codex [OPTIONS] [PROMPT]"
      )
      .contains("too old"))
    check(
      "codex queue: another failure quotes the CLI's error line",
      CodexQueue.failure(stderr: "Error: thread not found: abc\n")
        == "codex did not queue the message: Error: thread not found: abc")
    check(
      "codex queue: silence is still a sentence",
      CodexQueue.failure(stderr: "") == "codex did not queue the message.")

    let home = FileManager.default.temporaryDirectory.appending(
      path: "armada-unit-codex-queue-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }

    check(
      "codex queue: no database is not knowing, not delivered",
      CodexQueue.isPending(item: item, home: home.path(percentEncoded: false)) == nil)

    for name in ["queue_1.sqlite", "queue_2.sqlite", "queue_x.sqlite", "state_5.sqlite"] {
      FileManager.default.createFile(
        atPath: home.appending(path: name).path(percentEncoded: false), contents: nil)
    }
    check(
      "codex queue: every numbered queue database is read, newest first",
      CodexQueue.databases(in: home).map(\.lastPathComponent)
        == ["queue_2.sqlite", "queue_1.sqlite"])

    var db: OpaquePointer?
    let path = home.appending(path: "queue_2.sqlite").path(percentEncoded: false)
    sqlite3_open(path, &db)
    sqlite3_exec(
      db,
      """
      CREATE TABLE queued_items (id TEXT PRIMARY KEY NOT NULL, thread_id TEXT NOT NULL,
        payload_json TEXT NOT NULL, queue_order INTEGER NOT NULL, created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL);
      INSERT INTO queued_items VALUES ('\(item)', 't', '{}', 0, 0, 0);
      """, nil, nil, nil)
    sqlite3_close(db)
    let homePath = home.path(percentEncoded: false)
    check(
      "codex queue: a row still in the table is pending",
      CodexQueue.isPending(item: item, home: homePath) == true)
    check(
      "codex queue: a row a client took is not",
      CodexQueue.isPending(item: UUID().uuidString.lowercased(), home: homePath) == false)
    check(
      "codex queue: an id spelled in capitals is the same row",
      CodexQueue.isPending(item: item.uppercased(), home: homePath) == true)

    // A row an older codex wrote to the older schema's file is still pending.
    let older = "01a1ded7-0000-7602-8d0b-f6720750960a"
    var oldDB: OpaquePointer?
    sqlite3_open(home.appending(path: "queue_1.sqlite").path(percentEncoded: false), &oldDB)
    sqlite3_exec(
      oldDB,
      """
      CREATE TABLE queued_items (id TEXT PRIMARY KEY NOT NULL, thread_id TEXT NOT NULL,
        payload_json TEXT NOT NULL, queue_order INTEGER NOT NULL, created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL);
      INSERT INTO queued_items VALUES ('\(older)', 't', '{}', 0, 0, 0);
      """, nil, nil, nil)
    sqlite3_close(oldDB)
    check(
      "codex queue: a row in an older queue database is still pending",
      CodexQueue.isPending(item: older, home: homePath) == true)
    check(
      "codex queue: a codex without the queue command is told apart from other failures",
      CodexQueue.isTooOld(stderr: "error: unexpected argument '--thread' found")
        && !CodexQueue.isTooOld(stderr: "Error: thread not found"))
  }
}

extension UnitCheck {
  // MARK: - GrokHeadlessCommand

  /// The headless Grok Build turn's command line and environment: never the default
  /// permission mode, whose unattended answer is allow, and the prompt only ever in a file.
  static func grokHeadlessCommand() {
    let id = "01a0af59-ee50-7b73-a473-2f2bcf56012e"
    let fresh = GrokHeadlessCommand.arguments(
      start: .fresh(sessionID: id), promptFile: "/tmp/p.txt", cwd: "/work/x", model: nil)
    check(
      "grok headless: a fresh turn names its id, its folder and dontAsk",
      fresh == [
        "--prompt-file", "/tmp/p.txt", "--cwd", "/work/x", "--permission-mode", "dontAsk",
        "--session-id", id,
      ])
    let resumed = GrokHeadlessCommand.arguments(
      start: .resume(sessionID: id), promptFile: "/tmp/p.txt", cwd: "/work/x",
      model: "grok-4.6")
    check(
      "grok headless: a next turn resumes, and a model is one word",
      resumed.suffix(3) == ["--resume", id, "--model=grok-4.6"])
    check(
      "grok headless: no permission mode but dontAsk, and no -p with the prompt in it",
      !fresh.contains("bypassPermissions") && !fresh.contains("-p")
        && !fresh.contains("--always-approve"))

    let base = ["PATH": "/opt/homebrew/bin:/usr/bin", "GROK_HOME": "/elsewhere"]
    let defaultHome = GrokHeadlessCommand.environment(
      base: base, homePath: "/Users/me/.grok", isDefault: true)
    check(
      "grok headless: the default home unsets GROK_HOME and keeps PATH",
      defaultHome["GROK_HOME"] == nil && defaultHome["PATH"] == base["PATH"])
    check(
      "grok headless: a prompt that still comes up is preselected to reject",
      defaultHome["GROK_DEFAULT_SELECTED_PERMISSION"] == "reject")
    check(
      "grok headless: another home is exported",
      GrokHeadlessCommand.environment(
        base: base, homePath: "/Users/me/.grok-work", isDefault: false)[
          "GROK_HOME"] == "/Users/me/.grok-work")

    // Captured from grok 1.0.77 signed out, 2026-11-15.
    let signedOut = """

      Error: Not signed in. To authenticate without a browser, run:
        grok login --device-code

      Alternatively, set the XAI_API_KEY environment variable or run `grok login` on a machine with a browser.
      """
    check(
      "grok headless: a signed-out Grok is reported with the command to run",
      GrokHeadlessCommand.failure(stderr: signedOut, status: 1)
        == "Grok Build stopped at once: Not signed in. To authenticate without a browser, run: "
        + "grok login --device-code")
    check(
      "grok headless: the plain form, with no Error: in front, reads the same",
      GrokHeadlessCommand.failure(
        stderr:
          "Not signed in. To authenticate without a browser, run:\n  grok login --device-code\n",
        status: 1)
        == "Grok Build stopped at once: Not signed in. To authenticate without a browser, run: "
        + "grok login --device-code")
    check(
      "grok headless: silence still says the status",
      GrokHeadlessCommand.failure(stderr: "", status: 2).contains("status 2"))
  }
}
