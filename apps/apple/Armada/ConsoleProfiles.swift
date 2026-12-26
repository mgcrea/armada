import Foundation

/// Which sign-in a Claude Code session Armada starts is billed through, when Armada chooses.
///
/// **Claude Code reads Console sign-ins from a profile store shared by every config folder**,
/// `~/.config/anthropic` (see `ConsoleProfiles`), and `ANTHROPIC_PROFILE=<name>` makes a session
/// use one of them instead of the account's own login. Its own words, from 2.1.332: "To use your
/// saved Claude Console sign-in instead, set the ANTHROPIC_PROFILE environment variable to its
/// profile name". So switching a session to API billing is one line in its launch script, and
/// Armada holds no secret: Claude Code reads and refreshes the profile's token itself.
///
/// **Per launch, never global.** Nothing here writes Claude Code's Keychain item, its settings
/// or the profile store. An account that a Console login silently replaced is how this feature
/// was found (2026-11-30: `~/.claude`'s Keychain item emptied to `{}`, every session on the
/// profile), and a switch that rewrote sign-ins would make that the normal state.
///
/// Measured 2026-11-30 on 2.1.332, with `claude -p`: a subscription session forked with
/// `ANTHROPIC_PROFILE=default` answered from its history on the Console sign-in, and forking
/// that one back without the variable answered on the subscription. `auth status` reads
/// `oauth_token` with the variable set and `claude.ai` without it, on a folder holding both.
nonisolated enum ClaudeBilling: Hashable, Sendable {
  /// The account's own sign-in: `ANTHROPIC_PROFILE` unset, so a profile a shell exports cannot
  /// keep a session on Console that the person asked to take off it.
  case account
  /// A Console profile, by name.
  case console(profile: String)
}

/// The Console profiles Claude Code can be pointed at, read from the profile store's folder.
///
/// **Names only.** A profile is `configs/<name>.json` (which org, which sign-in method) and
/// `credentials/<name>.json` (the tokens). Armada lists the first folder's file names and never
/// opens `credentials/`, so nothing secret passes through it.
nonisolated enum ConsoleProfiles {
  /// The folder Claude Code reads profiles from: `ANTHROPIC_CONFIG_DIR` when set, else
  /// `~/.config/anthropic` — the CLI's own wording, "your Anthropic config directory
  /// (ANTHROPIC_CONFIG_DIR, if set)". Read from Armada's environment, which a shell profile
  /// does not reach; someone who moves the store in `.zshrc` alone gets the default folder's
  /// list here and their own folder in the session, the same names in the usual case.
  static func directory(environment: [String: String], home: URL) -> URL {
    if let configured = environment["ANTHROPIC_CONFIG_DIR"], configured.hasPrefix("/") {
      return URL(filePath: configured, directoryHint: .isDirectory)
    }
    return home.appending(path: ".config/anthropic", directoryHint: .isDirectory)
  }

  /// Profile names, `default` first and the rest in alphabetical order. Empty when there is no
  /// store, which is every Mac where nobody signed in to the Console from Claude Code.
  ///
  /// **Only a profile with a credentials file**, checked for existence and never opened: one
  /// without would start on the plan instead (see `LaunchScript.billingLines`), so it is not
  /// offered. The launch script checks again, for a profile signed out since the menu opened.
  static func names(in directory: URL) -> [String] {
    let fileManager = FileManager.default
    let configs = directory.appending(path: "configs", directoryHint: .isDirectory)
    let credentials = directory.appending(path: "credentials", directoryHint: .isDirectory)
    let files = (try? fileManager.contentsOfDirectory(atPath: configs.path)) ?? []
    let names = files.compactMap { file -> String? in
      guard file.hasSuffix(".json") else { return nil }
      let name = String(file.dropLast(".json".count))
      guard isValidName(name),
        fileManager.fileExists(
          atPath: credentials.appending(path: file).path(percentEncoded: false))
      else { return nil }
      return name
    }
    return names.sorted { lhs, rhs in
      if lhs == "default" || rhs == "default" { return lhs == "default" && rhs != "default" }
      return lhs.localizedStandardCompare(rhs) == .orderedAscending
    }
  }

  /// The CLI's rule, from its refusal: "ANTHROPIC_PROFILE isn't a valid profile name (letters,
  /// digits, '_', '.', '-')". A name it would refuse is not offered, so the launch never opens
  /// a terminal on that sentence. `.` and `..` are excluded too: they name folders.
  static func isValidName(_ name: String) -> Bool {
    guard !name.isEmpty, name != ".", name != ".." else { return false }
    return name.unicodeScalars.allSatisfy { scalar in
      scalar.isASCII
        && (CharacterSet.alphanumerics.contains(scalar) || "_.-".unicodeScalars.contains(scalar))
    }
  }
}

/// The sessions Armada started on a Console profile, by session id.
///
/// **Armada's own record, because Claude Code keeps none it can read.** The transcript's
/// `session-owner` line names the same account and organisation whichever sign-in paid
/// (measured 2026-11-30 on 2.1.332), and the registry says nothing either. So a session is known
/// to be on Console only when Armada launched it there, under an id it chose
/// (`--fork-session --session-id`, measured the same day), and one started from a shell with
/// `ANTHROPIC_PROFILE` exported is not badged.
nonisolated struct ConsoleSessionLedger: Codable, Equatable, Sendable {
  struct Entry: Codable, Equatable, Sendable {
    let profile: String
    let lastUsedAt: Date

    /// Stored as `startedAt`, the name it had when it was only ever the start.
    private enum CodingKeys: String, CodingKey {
      case profile
      case lastUsedAt = "startedAt"
    }
  }

  private(set) var entries: [String: Entry] = [:]

  /// How long an entry is kept after its session was last used. A session idle for a month is past the point where its billing
  /// is a live question, and the record should not grow for ever.
  static let retention: TimeInterval = 30 * 24 * 60 * 60

  func profile(for sessionID: String) -> String? { entries[sessionID]?.profile }

  mutating func record(_ sessionID: String, profile: String, at date: Date) {
    entries[sessionID] = Entry(profile: profile, lastUsedAt: date)
  }

  /// A session seen running is in use, so its month starts again. At most once a day, since
  /// each renewal is a write. Returns whether anything changed.
  @discardableResult
  mutating func renew(_ sessionID: String, at date: Date) -> Bool {
    guard let entry = entries[sessionID],
      date.timeIntervalSince(entry.lastUsedAt) >= 24 * 60 * 60
    else { return false }
    record(sessionID, profile: entry.profile, at: date)
    return true
  }

  mutating func forget(_ sessionID: String) {
    entries[sessionID] = nil
  }

  /// A process that moved to a new session id, as `/clear` does, keeps its sign-in: the
  /// profile is read once, at startup. Returns whether anything changed.
  @discardableResult
  mutating func carry(from oldID: String, to newID: String) -> Bool {
    guard let entry = entries[oldID], entries[newID] == nil else { return false }
    entries[newID] = entry
    return true
  }

  /// Drop entries older than `retention`. Returns whether anything went, so the caller writes
  /// only when it has to.
  @discardableResult
  mutating func prune(now: Date) -> Bool {
    let cutoff = now.addingTimeInterval(-Self.retention)
    let before = entries.count
    entries = entries.filter { $0.value.lastUsedAt >= cutoff }
    return entries.count != before
  }
}
