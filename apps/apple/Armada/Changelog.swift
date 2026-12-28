import SwiftUI

/// What changed, in the build you are running.
///
/// Generated from the repository's `CHANGELOG.md` by `make changelog`: a copy
/// nobody regenerates is a copy that rots, and here it would rot into the worst
/// possible shape — release notes that confidently describe a different build.
///
/// **Why generated rather than bundled.** The obvious alternative is to ship
/// `CHANGELOG.md` as a resource and parse it at launch. Baking the text in at
/// generation time means the parse happens once, in Node, where
/// `make changelog-check` can assert the result, rather than on every launch
/// where nothing can — and it keeps a markdown parser out of an app that
/// deliberately carries no dependency it does not need.
///
/// Every string below is **raw markdown**. The generator does not decide what
/// bold looks like; `markdown(_:_:)` renders it.
///
/// The list is capped — see `SHOWN` in `scripts/generate-changelog.mjs` —
/// because this is the pane you open after updating, not an archive. The full
/// history is a link away, and `CHANGELOG.md` remains the source of truth.
///
/// Cupertino's file, copied: the three direct-distribution apps share no package.
///
/// `nonisolated`, because `SettingsPane.badge` reads `hasUnseen`, and that requirement
/// belongs to SupportKit's `Sendable` protocol, which gives it no actor to run on. Nothing
/// here needs one: the members are constants, `UserDefaults` and the bundle.
nonisolated enum Changelog {
  /// One released version.
  struct Release: Identifiable, Hashable {
    /// `"1.0.0"`. Compared against the marketing version and the seen key.
    let version: String
    /// `"2026-09-14"`. Kept as the ISO string the CHANGELOG wrote rather than a
    /// `Date` literal: a `Date(timeIntervalSince1970:)` in a generated file is
    /// unreadable in a diff, and formatting at generation time would bake the
    /// generating machine's locale into every build.
    let date: String
    let sections: [Section]

    var id: String { version }
  }

  /// One `### Added` / `### Fixed` block.
  ///
  /// `name` is whatever the CHANGELOG wrote, so nothing here is an enum.
  struct Section: Identifiable, Hashable {
    let name: String
    /// The prose that can sit between the heading and the first bullet.
    /// Dropping it silently shortens the notes, which is exactly the kind of
    /// loss nothing would report.
    let lead: [String]
    let entries: [Entry]

    var id: String { name }
  }

  /// One bullet.
  struct Entry: Identifiable, Hashable {
    /// Emitted rather than derived, so `ForEach` has a stable identity without
    /// hashing prose or inventing a `UUID` that changes every render.
    ///
    /// Unique across the whole **release**, not within its section. SwiftUI
    /// flattens the section/entry `ForEach` pair inside a `Form`, so
    /// per-section numbering collides as soon as a release has two sections —
    /// and the pane then draws the first section's bullet a second time in
    /// place of the second section's.
    let ordinal: Int
    /// The leading `**…**`, asterisks removed — or nil. Not every bullet opens
    /// with one, so this is an optional by observation rather than by caution.
    let headline: String?
    /// The rest, one string per paragraph.
    let body: [String]

    var id: Int { ordinal }
  }

  /// Where the full history lives, since only the most recent releases are here.
  static let historyURL = URL(
    string: "https://github.com/mgcrea/armada/blob/main/CHANGELOG.md")!

  // MARK: - Which build this is

  /// The marketing version alone: no build number, no `-dev`.
  ///
  /// Neither `AppInfo.version` nor `AppInfo.shortVersion` will do. The first is
  /// `"1.0.0 (60)"` and the second appends `developmentSuffix` — both correct for
  /// showing a human, and both wrong for comparing against a version string
  /// written in a defaults key, where `"1.0.0-dev"` would never equal anything.
  static var marketingVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
  }

  /// Whether this build was compiled with `[Unreleased]` still meaning
  /// something. See `unreleased`.
  static var showsUnreleased: Bool {
    #if DEBUG
      return true
    #else
      return false
    #endif
  }

  /// `a` is a later release than `b`, comparing dotted numbers.
  ///
  /// Numeric per component, so `1.10.0` is correctly newer than `1.9.0` — the
  /// comparison a lexicographic one gets backwards. Anything non-numeric compares
  /// as 0, which makes an unparseable version "not newer" rather than a crash.
  static func isVersion(_ a: String, newerThan b: String) -> Bool {
    let left = a.split(separator: ".").map { Int($0) ?? 0 }
    let right = b.split(separator: ".").map { Int($0) ?? 0 }
    for index in 0..<max(left.count, right.count) {
      let l = index < left.count ? left[index] : 0
      let r = index < right.count ? right[index] : 0
      if l != r { return l > r }
    }
    return false
  }

  // MARK: - Seen

  /// The last version whose notes were actually read.
  ///
  /// A marketing version string, not a bool: the question the indicator answers
  /// is "did anything ship since you last looked", which needs the comparison.
  static let seenKey = "changelogSeenVersion"

  /// Seed the seen version on a launch that has never set it.
  ///
  /// Without this, a fresh install lights every indicator on first launch — the
  /// key is absent, so everything looks unread, and Armada greets somebody who
  /// has never run it with a stack of "new" releases. The cost is that the
  /// indicator does nothing until the *next* release; the alternative costs every
  /// new user a false badge.
  static func markSeenIfUnset() {
    guard UserDefaults.standard.string(forKey: seenKey) == nil else { return }
    markSeen()
  }

  /// Record that the notes for this build have been read.
  static func markSeen() {
    UserDefaults.standard.set(marketingVersion, forKey: seenKey)
  }

  /// Releases newer than the last one whose notes were read.
  ///
  /// Empty rather than everything when the key is unset — see
  /// `markSeenIfUnset()`.
  static var unseen: [Release] {
    guard let seen = UserDefaults.standard.string(forKey: seenKey), !seen.isEmpty else { return [] }
    return releases.filter { isVersion($0.version, newerThan: seen) }
  }

  /// Whether to draw an indicator anywhere.
  ///
  /// False under a screenshot capture, as in bastion and cupertino: an indicator
  /// is news about *this* install, and a plate that carries one depends on which
  /// release the capturing Mac last read the notes for.
  ///
  /// One of the five screenshot guards, which move together — this one, and in
  /// `HostedWindow` the frame restore, the frame saver and the activation, and the
  /// activation in `DockPresence`. See `fleet-direct-conventions`.
  static var hasUnseen: Bool {
    !ScreenshotMode.isEnabled && !unseen.isEmpty
  }

  // MARK: - Rendering

  /// One markdown string as `Text` can draw it.
  ///
  /// `Text` honours `**bold**`, `_italic_` and links from an `AttributedString`
  /// on its own. It does nothing at all for `` `code` `` — the markdown parser
  /// records that as a semantic `inlinePresentationIntent` and applies no font —
  /// so the loop below is the whole of the missing half.
  ///
  /// The style is a parameter because setting `.font` on a run **overrides** the
  /// view's own `.font()` for that run: a body-sized helper used inside a
  /// caption makes one word jump a size. And the emphasis has to be reapplied,
  /// because headlines here contain code spans inside the bold — assigning a
  /// plain monospaced font would silently un-bold them.
  ///
  /// `Text("**bold**")` renders markdown only for string *literals*, through the
  /// `LocalizedStringKey` overload. Every string here is a variable, which takes
  /// the `StringProtocol` overload and draws the asterisks, so this is not an
  /// embellishment; without it the pane shows raw markdown.
  static func markdown(_ source: String, _ style: Font.TextStyle = .body) -> AttributedString {
    guard
      var text = try? AttributedString(
        markdown: source,
        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    else {
      // Literal asterisks are ugly and honest. Nothing here is worth a crash.
      return AttributedString(source)
    }
    for run in text.runs {
      guard let intent = run.inlinePresentationIntent, intent.contains(.code) else { continue }
      var font = Font.system(style, design: .monospaced)
      if intent.contains(.stronglyEmphasized) { font = font.bold() }
      if intent.contains(.emphasized) { font = font.italic() }
      text[run.range].font = font
    }
    return text
  }

  // MARK: - Generated

  // <generated:changelog> generated from CHANGELOG.md by `make changelog` — do not edit by hand

  /// The most recent 5 releases, newest first.
  ///
  /// Split into one `let` per release rather than a single nested literal.
  /// Swift's expression type-checker is superlinear in the depth of an array
  /// literal, and this one is releases of sections of entries of strings — the
  /// exact shape that turns into a multi-second type-check with no diagnostic.
  // swift-format-ignore
  static let releases: [Release] = [v1_25_0, v1_24_0, v1_23_0, v1_22_0, v1_21_0]

  // swift-format-ignore
  private static let v1_25_0: Release = Release(
    version: "1.25.0",
    date: "2026-12-26",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Antigravity's plan and limits in the MCP tools.",
            body: [
              "`armada_get_usage` now answers for Antigravity CLI as the app does: the Gemini models' 5-hour and 7-day windows, with the partner models' own pool beside them. `armada_get_fleet` gives its plan.",
            ]),
          Entry(
            ordinal: 1,
            headline: "The project and skill tools say when a transcript could not be read,",
            body: [
              "and how many, so an agent knows the totals leave them out.",
            ]),
          Entry(
            ordinal: 2,
            headline: "Antigravity sessions show the build slot they hold or wait for,",
            body: [
              "and Grok Build sessions in the menu bar panel have Fork Session, as the other agents' already did.",
            ]),
        ]),
      Section(
        name: "Fixed",
        lead: [],
        entries: [
          Entry(
            ordinal: 3,
            headline: "Grok Build's weekly allowance is back with grok 2,",
            body: [
              "which answers a different request from grok 1. Armada asks the new way first and still works with the older version.",
            ]),
          Entry(
            ordinal: 4,
            headline: "An error or an interruption no longer empties a Claude Code session's context.",
            body: [
              "The meter dropped to zero, reported a compaction that never happened and silenced the prompt cache alert until the next turn.",
            ]),
          Entry(
            ordinal: 5,
            headline: "A Codex session left open for more than a week stays in the list,",
            body: [
              "and a session's token total is its newest one, not an older one.",
            ]),
          Entry(
            ordinal: 6,
            headline: "A forecast no longer says a limit was reached in the past,",
            body: [
              "as in \"at this rate, 100% 2 hours ago\".",
            ]),
          Entry(
            ordinal: 7,
            headline: "Two builds started side by side in one worktree take two build slots.",
            body: [
              "`make app & make test` used to run both on one. Builds started by another build still share its slot.",
            ]),
          Entry(
            ordinal: 8,
            headline: "Tests go to your other Mac only when they use Apple's own toolchain,",
            body: [
              "and a project holding a link that points at itself queues locally instead of failing.",
            ]),
          Entry(
            ordinal: 9,
            headline: "Focus next and previous session reach Grok Build and Antigravity sessions too,",
            body: [
              "and skip Codex subagents.",
            ]),
          Entry(
            ordinal: 10,
            headline: "Cutting a two-button mouse shortcut short no longer sends a stray button release",
            body: [
              "to the application under the pointer.",
            ]),
          Entry(
            ordinal: 11,
            headline: "Several messages waiting for one session arrive in the order they were sent.",
            body: []),
          Entry(
            ordinal: 12,
            headline: "A Console session in regular use keeps its Console mark",
            body: [
              "past 30 days, so resuming it does not go back to the plan.",
            ]),
          Entry(
            ordinal: 13,
            headline: "Show all opens a cut tool call in full",
            body: [
              "in the transcript, and a compaction whose size was not recorded no longer reads as 0 tokens.",
            ]),
          Entry(
            ordinal: 14,
            headline: "A transcript folder that could not be opened is no longer taken for deleted",
            body: [
              "in the usage history.",
            ]),
          Entry(
            ordinal: 15,
            headline: "Dismissing a spoken question while the microphone is still opening closes the microphone.",
            body: []),
          Entry(
            ordinal: 16,
            headline: "Opening a session just after launch scrolls to it",
            body: [
              "in the Claude Code and Codex lists, and Adjust… under the usage chart opens the Usage settings.",
            ]),
          Entry(
            ordinal: 17,
            headline: "In a room, a round keeps its own number when another begins,",
            body: [
              "and a seat whose opening message could not be read is tried again. With Drive other agents off, the room tools no longer tell agents to use a tool they cannot see.",
            ]),
          Entry(
            ordinal: 18,
            headline: "The MCP server answers a client's ping,",
            body: [
              "and clients on the newest MCP revision can connect.",
            ]),
          Entry(
            ordinal: 19,
            headline: "The licence and MCP Server panes say what Armada writes and reaches.",
            body: [
              "Codex threads and headless Grok Build sessions can be sent messages, which the MCP Server pane denied.",
            ]),
        ]),
    ])

  // swift-format-ignore
  private static let v1_24_0: Release = Release(
    version: "1.24.0",
    date: "2026-12-19",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Keep awake is two settings.",
            body: [
              "General › Keep the Mac awake and Keep the display on each choose Never, While an agent is working, or Always, as `caffeinate -i` and `caffeinate -d` do. Keeping the display on keeps the Mac awake too, and closing the lid still sleeps it. Your earlier choice carries over on first launch.",
            ]),
        ]),
      Section(
        name: "Changed",
        lead: [],
        entries: [
          Entry(
            ordinal: 1,
            headline: "Sparkle 2.11 for updates.",
            body: [
              "It fixes a sandbox escape and how links clicked in HTML release notes are opened. Armada now refuses an update that arrives as an installer package rather than its signed zip, and `make audit` checks that it does.",
            ]),
        ]),
    ])

  // swift-format-ignore
  private static let v1_23_0: Release = Release(
    version: "1.23.0",
    date: "2026-12-17",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Settings › Build Slots › Another Mac.",
            body: [
              "Enter an SSH alias and press Connect: Armada installs a private worker on that account, with no app, daemon or shims to set up there. Approve Swift package folders or Xcode projects one by one, then turn on Send tests when every slot is taken. A free local slot always wins; only a full queue makes the offer, and anything the worker cannot take runs locally as before. `ARMADA_BUILD_MODE=verify` sends an `xcodebuild build` compile check too, and `ARMADA_BUILD_MODE=local` keeps a command on this Mac.",
            ]),
          Entry(
            ordinal: 1,
            headline: "What a remote build sends is written down.",
            body: [
              "The worker receives the approved folder's tracked and non-ignored files, uncommitted edits included, and keeps sources and caches until you remove them. The privacy page, `SECURITY.md` and the README list it as Armada's third opt-in network feature, and `make audit` checks the bundled worker against its source.",
            ]),
        ]),
    ])

  // swift-format-ignore
  private static let v1_22_0: Release = Release(
    version: "1.22.0",
    date: "2026-12-15",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Help › Check for Updates….",
            body: [
              "The Help menu checks for a new Armada at once, as Settings › Updates › Check Now does.",
            ]),
        ]),
      Section(
        name: "Fixed",
        lead: [],
        entries: [
          Entry(
            ordinal: 1,
            headline: "A Grok Build account just after its reset shows 0 %, not nothing.",
            body: [
              "Grok leaves the percentage out of a fresh period's billing answer, and Armada read that as no reading at all.",
            ]),
          Entry(
            ordinal: 2,
            headline: "Codex's popover summary no longer shows an empty 5h or 7d meter",
            body: [
              "for a window the account does not report.",
            ]),
          Entry(
            ordinal: 3,
            headline: "The transcript follows a session only when something you can see is added.",
            body: [
              "Expanding an entry, or turning thinking or tools on or off, no longer pulls the view to the bottom, and a new entry the filters hide no longer scrolls it either.",
            ]),
          Entry(
            ordinal: 4,
            headline: "Show all appears on every folded tool call, tool result and thinking block",
            body: [
              "that has more than it shows, not only on the ones cut at the size cap. A long result in a narrow window can now be opened out.",
            ]),
          Entry(
            ordinal: 5,
            headline: "A transcript that could not be read clears its error once it can be,",
            body: [
              "even when the file's size and date did not change (its permissions put back, say).",
            ]),
          Entry(
            ordinal: 6,
            headline: "Recording a voice shortcut takes keys only from the Settings window it was started in,",
            body: [
              "and stops when that window loses focus, so ⌘F typed into History is no longer eaten by a recorder left armed.",
            ]),
          Entry(
            ordinal: 7,
            headline: "Detecting a mouse button stops with its row.",
            body: [
              "Turning mouse bindings off, or removing the row being detected, cancels the capture, and a button detected while rows moved lands on the binding it was for.",
            ]),
          Entry(
            ordinal: 8,
            headline: "Deliver messages to sessions can be turned off",
            body: [
              "after the MCP server or Allow writes was turned off first, so its hook can always be taken out of Claude Code's settings.",
            ]),
          Entry(
            ordinal: 9,
            headline: "A project group's header shows the project's full path",
            body: [
              "on hover and to VoiceOver.",
            ]),
          Entry(
            ordinal: 10,
            headline: "The projects list and usage history keep up with large fleets.",
            body: [
              "Matching live sessions to projects is about 80 times faster with a hundred projects, and saving usage history no longer runs on the main thread.",
            ]),
        ]),
    ])

  // swift-format-ignore
  private static let v1_21_0: Release = Release(
    version: "1.21.0",
    date: "2026-11-30",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Continue a Claude Code session on your Console account when the plan runs out.",
            body: [
              "When Claude Code has a Console sign-in saved (`claude auth login --console`), a session's right-click and details offer Continue on Console: Armada forks the conversation into a terminal with `ANTHROPIC_PROFILE` set, so the copy is billed by API usage, and the original keeps running. Back to Subscription forks it back. New Session's menu starts a session on Console too. Armada reads only the profile names and never writes a sign-in, and sessions it started on Console are marked in the list.",
            ]),
          Entry(
            ordinal: 1,
            headline: "Drive other agents, as its own switch.",
            body: [
              "Settings ▸ MCP Server can leave the tools that start, resume, close, message and bring forward a session off the MCP server, even with Allow writes on. Turn it off when Drakar, or another app, already drives your sessions, so an agent has one way to do it. Codex schedules and investigation rooms stay with Allow writes. The switch defaults on, so a server that already allows writes keeps those tools until you turn it off. Voice can start a session or bring one forward only while both switches are on.",
            ]),
          Entry(
            ordinal: 2,
            headline: "Independent reviews in investigation rooms.",
            body: [
              "An agent can open a room with `mode: independent`: Armada names the seats reviewer-a onwards, in a random order, and each seat submits one review of up to 12,000 characters. No review is shown until every reviewer has submitted, so the first one in cannot anchor the rest. Armada then shows them all at once and posts a notification. Closing the room early shows the reviews already in. After the open, room answers leave out which vendor and session sits in each seat. Armada's other tools can still show a reviewer's session, which is why it is called independent, not blind.",
            ]),
        ]),
      Section(
        name: "Fixed",
        lead: [],
        entries: [
          Entry(
            ordinal: 3,
            headline: "Configuring Codex or Grok Build no longer drops a setting you added to Armada's entry.",
            body: [
              "When Armada updated its block in `config.toml` (after a new token, or a new port) and the block held something it cannot write back as it was, such as a decimal timeout beside a readable setting under the same name, that value went without a word. The update is now refused by line instead.",
            ]),
          Entry(
            ordinal: 4,
            headline: "A client config holding Armada's token is never readable by another user during a write.",
            body: [
              "The new file used to be staged at the default mode, and a swap hands the new file the old one's mode, so a 0644 config held the new token at 0644 until a chmod after the swap. It is now staged 0600, and an existing config is made 0600 before the swap.",
            ]),
        ]),
    ])

  /// Work that is written down but not shipped.
  ///
  /// `nil` in any tagged build: CI asserts the CHANGELOG's head section is the
  /// tag's version, so there is no `[Unreleased]` left to emit by then. The
  /// pane shows it in debug builds only, where it is true of what is running.
  // swift-format-ignore
  private static let unreleasedRelease: Release = Release(
    version: "Unreleased",
    date: "",
    sections: [
      Section(
        name: "Added",
        lead: [],
        entries: [
          Entry(
            ordinal: 0,
            headline: "Builds, in the main window.",
            body: [
              "With Build Slots on, the sidebar lists Builds under Overview, with a count of the builds waiting. The pane shows what is running and what is waiting, and a click on a build opens the session that started it.",
            ]),
        ]),
      Section(
        name: "Changed",
        lead: [],
        entries: [
          Entry(
            ordinal: 1,
            headline: "The build queue is no longer in Settings.",
            body: [
              "The menu bar's build slots row opens Builds, and Settings › Build Slots keeps the switch, the limits and the other Mac.",
            ]),
          Entry(
            ordinal: 2,
            headline: "Waiting builds take their turn.",
            body: [
              "A free build slot goes to the build that has waited longest; before, whichever looked first got it, and one could wait past 20 minutes while newer ones went ahead. The line a waiting build prints says how many are ahead of it.",
            ]),
        ]),
    ])

  // swift-format-ignore
  static let unreleased: Release? = unreleasedRelease
  // </generated:changelog>
}
