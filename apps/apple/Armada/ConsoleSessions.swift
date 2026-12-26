import SwiftUI

/// The Console profiles on this Mac, and the sessions Armada started on one.
///
/// See `ClaudeBilling` for why a profile is the way to bill a session through the Console, and
/// `ConsoleSessionLedger` for why the record is Armada's own.
@MainActor
@Observable
final class ConsoleSessions {
  static let shared = ConsoleSessions()

  static let defaultsKey = "armada.consoleSessions"

  private(set) var ledger: ConsoleSessionLedger

  /// The profile list, re-read at most every few seconds. Rows ask for it as they draw, and a
  /// directory listing per row per redraw is waste; a profile signed in a moment ago shows up
  /// on the next menu that opens after that.
  @ObservationIgnored private var cachedProfiles: (names: [String], readAt: Date)?
  private static let profileTTL: TimeInterval = 5

  private init() {
    let stored = UserDefaults.standard.data(forKey: Self.defaultsKey)
    ledger =
      stored.flatMap { try? JSONDecoder().decode(ConsoleSessionLedger.self, from: $0) }
      ?? ConsoleSessionLedger()
    if ledger.prune(now: .now) { save() }
  }

  /// The profile names Claude Code would accept, `default` first.
  var profiles: [String] {
    if let cached = cachedProfiles, Date.now.timeIntervalSince(cached.readAt) < Self.profileTTL {
      return cached.names
    }
    let names = ConsoleProfiles.names(
      in: ConsoleProfiles.directory(
        environment: ProcessInfo.processInfo.environment,
        home: FileManager.default.homeDirectoryForCurrentUser))
    cachedProfiles = (names, .now)
    return names
  }

  /// The Console profile Armada started this session on, or nil.
  func profile(for sessionID: String) -> String? { ledger.profile(for: sessionID) }

  /// The billing a resume of this session should ask for: its Console profile when Armada put
  /// it on one and the profile is still signed in. A session whose profile has gone resumes on
  /// the account, so its entry goes too, or it would be marked Console while on the plan.
  func billingForResume(of sessionID: String) -> ClaudeBilling? {
    guard let profile = profile(for: sessionID) else { return nil }
    if profiles.contains(profile) { return .console(profile: profile) }
    forget(sessionID)
    return nil
  }

  func forget(_ sessionID: String) {
    guard profile(for: sessionID) != nil else { return }
    ledger.forget(sessionID)
    save()
  }

  /// See `ConsoleSessionLedger.carry`. Called by `SessionWatcher` when a live process shows up
  /// under a new id.
  func carry(from oldID: String, to newID: String) {
    if ledger.carry(from: oldID, to: newID) { save() }
  }

  /// See `ConsoleSessionLedger.renew`. Called by `SessionWatcher` for every running
  /// session on every rescan, which costs a dictionary lookup unless a day has gone by.
  func renew(_ sessionID: String) {
    if ledger.renew(sessionID, at: .now) { save() }
  }

  func record(_ sessionID: String, profile: String) {
    ledger.record(sessionID, profile: profile, at: .now)
    ledger.prune(now: .now)
    save()
  }

  private func save() {
    guard let data = try? JSONEncoder().encode(ledger) else { return }
    UserDefaults.standard.set(data, forKey: Self.defaultsKey)
  }
}

/// A Claude Code session forked onto another sign-in on the same account: a Console profile, or
/// back to the account's own.
///
/// **A fork, for the reason `NewSession.Start` gives**: the original keeps running untouched,
/// and its process cannot change sign-in anyway, since the profile is read at startup. The copy
/// starts under an id Armada mints, so a copy on Console can be recorded and badged.
nonisolated struct BillingSwitchTarget: Hashable, Sendable {
  let folder: ClaudeConfigFolder
  let project: URL
  let sessionID: String
  let accountName: String
  let billing: ClaudeBilling
  /// What the copy starts under. See `HandoverTarget.name`.
  let name: String?

  var title: String {
    switch billing {
    case .account: "Back to Subscription"
    case .console: "Continue on Console"
    }
  }

  /// The item's name inside a submenu of profiles.
  var profileName: String {
    if case .console(let profile) = billing { return profile }
    return title
  }

  var note: String {
    switch billing {
    case .account:
      "Armada forks this conversation back onto \(accountName)'s own sign-in, in a terminal, and this Console session keeps running, untouched. The copy gets a new session id."
    case .console(let profile):
      "Armada forks this conversation onto the Console profile \(profile), billed by API usage rather than \(accountName)'s plan, in a terminal, and this session keeps running, untouched. The copy gets a new session id and is marked Console."
    }
  }
}

enum BillingSwitch {
  /// Where this session can go: back to the account's sign-in when Armada put it on Console,
  /// else one target per Console profile. Empty when it cannot fork, or there is no profile.
  ///
  /// **Offered whatever the account's usage says.** Hiding it until a window is spent would
  /// take it away from the person at 95% with one task to finish, which is when it is wanted.
  @MainActor
  static func targets(
    _ session: Session, in account: Account, sessions: ConsoleSessions = .shared
  ) -> [BillingSwitchTarget] {
    guard let fork = ForkAvailability.claude(session, in: account).target else { return [] }
    let name = SessionBatch.carriedName(
      title: session.title, registryName: session.registry.name,
      nameSource: session.registry.nameSource)
    func target(_ billing: ClaudeBilling) -> BillingSwitchTarget {
      BillingSwitchTarget(
        folder: account.folder, project: fork.project, sessionID: fork.sessionID,
        accountName: account.displayName, billing: billing, name: name)
    }
    if sessions.profile(for: session.id) != nil { return [target(.account)] }
    return sessions.profiles.map { target(.console(profile: $0)) }
  }
}

extension NewSessionLauncher {
  /// Fork the session onto the target's sign-in, and record the copy when it is on Console.
  func switchBilling(_ target: BillingSwitchTarget, fromMenuBar: Bool = false) {
    let newID = UUID().uuidString.lowercased()
    if let message = startReporting(
      .claude(target.folder), in: target.project,
      start: .fork(sessionID: target.sessionID, newID: newID), name: target.name,
      billing: target.billing, fromMenuBar: fromMenuBar)
    {
      failure = message
      if fromMenuBar { AppDelegate.shared?.showMain() }
      return
    }
    if case .console(let profile) = target.billing {
      ConsoleSessions.shared.record(newID, profile: profile)
    }
  }

  /// A fresh session on a Console profile, under an id Armada mints so it can be badged.
  func startOnConsole(_ folder: ClaudeConfigFolder, in project: URL, profile: String) {
    let newID = UUID().uuidString.lowercased()
    if let message = startReporting(
      .claude(folder), in: project, start: .identified(sessionID: newID),
      billing: .console(profile: profile))
    {
      failure = message
      return
    }
    ConsoleSessions.shared.record(newID, profile: profile)
  }
}

/// The detail pane's form: a button for one target, a menu of profiles for several.
struct BillingSwitchButton: View {
  let targets: [BillingSwitchTarget]

  var body: some View {
    if targets.count == 1, let target = targets.first {
      Button {
        NewSessionLauncher.shared.switchBilling(target)
      } label: {
        Label(target.title, systemImage: "creditcard")
      }
      Text(target.note)
        .font(.caption)
        .foregroundStyle(.secondary)
    } else if let first = targets.first {
      Menu {
        BillingSwitchMenuItems(targets: targets)
      } label: {
        Label(first.title, systemImage: "creditcard")
      }
      .fixedSize()
      Text(
        "Armada forks this conversation onto the Console profile you pick, billed by API usage rather than \(first.accountName)'s plan, in a terminal, and this session keeps running, untouched. The copy gets a new session id and is marked Console."
      )
      .font(.caption)
      .foregroundStyle(.secondary)
    }
  }
}

/// One item per target, named by profile when there are several.
struct BillingSwitchMenuItems: View {
  let targets: [BillingSwitchTarget]
  var fromMenuBar = false
  var onStart: () -> Void = {}

  var body: some View {
    ForEach(targets, id: \.self) { target in
      Button(targets.count == 1 ? target.title : target.profileName) {
        NewSessionLauncher.shared.switchBilling(target, fromMenuBar: fromMenuBar)
        onStart()
      }
    }
  }
}

/// `BillingSwitchMenuItems` in a context menu: a submenu once there is more than one profile.
struct BillingSwitchContextItems: View {
  let targets: [BillingSwitchTarget]
  var fromMenuBar = false
  var onStart: () -> Void = {}

  var body: some View {
    if targets.count > 1, let first = targets.first {
      Menu(first.title) {
        BillingSwitchMenuItems(targets: targets, fromMenuBar: fromMenuBar, onStart: onStart)
      }
    } else {
      BillingSwitchMenuItems(targets: targets, fromMenuBar: fromMenuBar, onStart: onStart)
    }
  }
}

/// "Console", after a row's project, for a session Armada started on a Console profile.
struct ConsoleBillingMark: View {
  let profile: String

  var body: some View {
    Text("Console")
      .help("Started by Armada on the Console profile \(profile), billed by API usage")
      .accessibilityLabel("Billed through the Console profile \(profile)")
  }
}
