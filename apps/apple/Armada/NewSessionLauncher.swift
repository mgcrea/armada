import AppKit
import SwiftUI
import os

/// Starting a session, and saying so when it does not start.
///
/// One object rather than state in the menu, because the menu is not the only place a
/// session is started from: a row's context menu offers "New Session in <project>" too,
/// and a context menu is gone by the time an asynchronous LaunchServices failure comes
/// back. So the failure lands here and whichever pane is on screen shows it.
@MainActor
@Observable
final class NewSessionLauncher {
  static let shared = NewSessionLauncher()

  private static let logger = Logger(subsystem: "io.mgcrea.armada", category: "new-session")

  /// The last failure, until it is dismissed. Nil the rest of the time, which is
  /// almost always — a launch either opens a window or explains itself.
  var failure: String?

  /// The terminal from Settings, resolved per launch rather than held.
  ///
  /// Read straight from `UserDefaults` rather than through `@AppStorage`: this is not
  /// a view, and the value is wanted at the moment of the click rather than watched.
  var terminal: TerminalApp {
    TerminalApp.preferred(
      stored: UserDefaults.standard.string(forKey: TerminalApp.defaultsKey) ?? "")
  }

  /// Where a launch of `agent` goes: VS Code when chosen and able to take it, else the terminal.
  func opensInVSCode(_ agent: NewSession.Agent, start: NewSession.Start = .fresh) -> Bool {
    VSCodeLaunch.handles(agent, start: start, supervisor: false)
  }

  /// What to call that destination in a sentence.
  func destinationName(for agent: NewSession.Agent) -> String {
    opensInVSCode(agent) ? VSCodeLaunch.name : terminal.name
  }

  func start(
    _ agent: NewSession.Agent, in project: URL, start: NewSession.Start = .fresh,
    name: String? = nil, billing: ClaudeBilling? = nil
  ) {
    if let message = startReporting(agent, in: project, start: start, name: name, billing: billing)
    {
      failure = message
    }
  }

  /// `start`, handing back the failure it would have shown.
  ///
  /// For a caller starting several sessions at once, which owes the person one sentence about
  /// all of them rather than an alert each (see `SessionBatch`). The asynchronous half still
  /// lands in `failure`, because by the time it arrives the batch has already answered.
  ///
  /// `fromMenuBar` opens the main window for that late failure, as `startFromMenuBar` does.
  func startReporting(
    _ agent: NewSession.Agent, in project: URL, start: NewSession.Start = .fresh,
    name: String? = nil, billing: ClaudeBilling? = nil, fromMenuBar: Bool = false
  ) -> String? {
    trustIfSaved(agent, in: project)
    return launch(
      agent, in: project, start: start, name: name, billing: billing,
      completion: { [weak self] message in
        self?.failure = message
        if fromMenuBar { AppDelegate.shared?.showMain() }
      })
  }

  /// The one fork in the road: VS Code for what `VSCodeLaunch` takes, the terminal for the rest.
  ///
  /// `name` reaches only a terminal launch. VS Code takes fresh sessions alone (see
  /// `VSCodeLaunch.handles`), and the one caller that names a session starts a fork.
  ///
  /// So does `billing`: a session on a Console profile always opens in the terminal, because
  /// the variable that chooses the profile can only be set in the script (see `TerminalApp`),
  /// and VS Code's extension starts its `claude` with the editor's environment.
  private func launch(
    _ agent: NewSession.Agent, in project: URL, start: NewSession.Start, name: String? = nil,
    billing: ClaudeBilling? = nil, completion: @escaping @MainActor (String) -> Void
  ) -> String? {
    if case .claude(let folder) = agent, billing == nil, opensInVSCode(agent, start: start) {
      return VSCodeLaunch.start(
        folder, accountName: Accounts.shared.account(id: folder.path)?.displayName ?? folder.path,
        in: project, completion: completion)
    }
    return NewSession.start(
      agent, in: project, terminal: terminal, start: start, name: name,
      model: nil, billing: billing, completion: completion)
  }

  /// The same launch, from the menu bar panel, which has no alert of its own.
  ///
  /// `newSessionFailureAlert()` is attached to the windows, and the popover is not one —
  /// so a launch that fails from there would set `failure` with nothing on screen to
  /// show it, which is precisely the button-that-does-nothing `NewSession` exists to
  /// prevent. Opening the main window gives the alert somewhere to land.
  ///
  /// A failure that arrives later opens the main window too. For a terminal that is a rare
  /// LaunchServices error; for VS Code it is most of them — a window that would not come to
  /// the front, a folder in Restricted Mode — and each needs somewhere to be read.
  func startFromMenuBar(
    _ agent: NewSession.Agent, in project: URL, start: NewSession.Start = .fresh,
    name: String? = nil, billing: ClaudeBilling? = nil
  ) {
    trustIfSaved(agent, in: project)
    if let message = launch(
      agent, in: project, start: start, name: name, billing: billing,
      completion: { [weak self] message in
        self?.failure = message
        AppDelegate.shared?.showMain()
      })
    {
      failure = message
      AppDelegate.shared?.showMain()
    }
  }

  /// The sessions agents started through `armada_start_session` lately. See `AgentLaunchBudget`.
  private(set) var agentLaunches = AgentLaunchBudget()

  /// A launch that did not go through `startForAgent`: a headless Grok Build turn, which Armada
  /// runs itself rather than asking a terminal to. It counts against the same budget.
  func noteAgentLaunch(_ date: Date) { agentLaunches.record(date) }

  /// A launch an agent asked for, through `SessionStarterBridge`.
  ///
  /// **Returns the failure rather than setting `failure`.** Nobody clicked anything, so an
  /// alert would arrive out of nowhere; the sentence goes back to the agent instead. Only the
  /// asynchronous LaunchServices half still lands in `failure`, because by then the tool has
  /// answered and a pane is the one place left to say so.
  func startForAgent(
    _ agent: NewSession.Agent, in project: URL, start: NewSession.Start = .fresh, prompt: String?,
    model: String? = nil
  ) -> String? {
    trustIfSaved(agent, in: project)
    // Always the terminal, whatever the person chose for their own sessions. VS Code would need
    // Armada to be the active app to bring the project's window forward, which it is when the
    // person clicks and is not when an agent calls; measured 2026-11-28, a room seat sent there
    // never opened. In the terminal the session also gets an id the agent can watch and close,
    // and its opening message goes on the command line. Opened behind the person's app, so
    // starting a room does not take the keyboard from them (see `NewSession.start`).
    let message = NewSession.start(
      agent, in: project, terminal: terminal, start: start, prompt: prompt, name: nil,
      model: model, activates: false,
      completion: { [weak self] message in self?.failure = message })
    if message == nil { agentLaunches.record(Date()) }
    return message
  }

  /// Start a Claude Code session with Armada's MCP server attached, which is all a
  /// supervisor is. See `NewSession.Supervisor` and `MCPServerPane`.
  ///
  /// Refuses rather than starting a plain session when the server is off: a supervisor with
  /// no server answers every question about the fleet with a connection error, which is a
  /// worse way to learn the switch is off than this sentence.
  func startSupervisor(on folder: ClaudeConfigFolder, in project: URL) {
    let controller = MCPServerController.shared
    guard let port = controller.runningPort else {
      failure =
        "Turn on the MCP server in Settings ▸ MCP Server first. The supervisor reads your sessions through it."
      return
    }
    let token = controller.token
    guard !token.isEmpty else {
      failure =
        "Armada could not read the MCP server's token from the keychain"
        + (controller.tokenError.map { ": \($0)" } ?? ".")
      return
    }
    trustIfSaved(.claude(folder), in: project)
    if let message = NewSession.start(
      .claude(folder), in: project, terminal: terminal,
      supervisor: NewSession.Supervisor(port: port, token: token),
      completion: { [weak self] message in self?.failure = message })
    {
      failure = message
    }
  }

  /// Pick a folder, then start there.
  ///
  /// `runModal` rather than a sheet: Armada's windows are hosted `NSWindow`s (see
  /// `HostedWindow`), and the open panel is the one piece of UI in the app that is
  /// AppKit's to own anyway.
  func chooseFolder(
    for agent: NewSession.Agent, near suggestion: URL? = nil, billing: ClaudeBilling? = nil
  ) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.directoryURL = suggestion
    panel.prompt = "Start Session"
    panel.message = "Choose the folder to start a \(agent.vendorName) session in."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    if case .console(let profile) = billing, case .claude(let folder) = agent {
      startOnConsole(folder, in: url, profile: profile)
    } else {
      start(agent, in: url)
    }
  }

  /// Mark a saved project trusted on the Claude account about to open it, so the session
  /// starts on its prompt rather than on Claude Code's folder trust dialog. See `ClaudeTrust`.
  ///
  /// **Saved projects only, matched on the folder itself.** Saving a folder is the decision
  /// the dialog asks for; a folder picked for one launch is not, and neither is a subfolder
  /// of a saved project. Every launch rather than once when the project is added, so the
  /// projects saved before this existed are covered, and so is a project moved to another
  /// account. A write that is skipped is logged and nothing more: the dialog then asks, as it
  /// always did.
  private func trustIfSaved(_ agent: NewSession.Agent, in project: URL) {
    guard case .claude(let folder) = agent,
      let saved = ProjectStore.shared.project(at: project.path(percentEncoded: false))
    else { return }
    if case .skipped(let reason) = ClaudeTrust.ensure(
      folder: saved.path, configFile: folder.usageJSON)
    {
      Self.logger.info("trust not written: \(reason, privacy: .public)")
    }
  }
}

extension View {
  /// The alert a failed launch shows, attached once per window: the main window, and
  /// Settings ▸ MCP Server.
  func newSessionFailureAlert() -> some View {
    modifier(NewSessionFailureAlert())
  }
}

private struct NewSessionFailureAlert: ViewModifier {
  @State private var launcher = NewSessionLauncher.shared

  func body(content: Content) -> some View {
    content.alert(
      "Could not start a session",
      isPresented: Binding(
        get: { launcher.failure != nil },
        set: { if !$0 { launcher.failure = nil } })
    ) {
      Button("OK") { launcher.failure = nil }
    } message: {
      Text(launcher.failure ?? "")
    }
  }
}
