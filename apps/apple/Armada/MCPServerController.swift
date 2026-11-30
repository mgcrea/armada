import ArmadaMCP
import Foundation
import MCPKit
import MCPKitLoopback
import MCPKitUI
import Observation
import os

/// Owns the MCP listener, its token, and the decision of when it runs.
///
/// **One reconciler, `sync()`**, rather than start and stop calls scattered through views —
/// Almanac's shape. Two things decide whether the socket should be bound: the switch in
/// Settings ▸ MCP Server, and the entitlement. A second place that could bind the socket
/// would be a second place that could leave it bound after the switch was turned off.
///
/// **Off by default, and never constructed until switched on.** An Armada nobody has pointed
/// at this has no listener object at all, the same property the updater has. The listener
/// binds 127.0.0.1 and nothing else — the kit makes the interface unconfigurable. Eleven tools
/// read. The nine that act (`Tools.writeTools`) sit behind the kit's write gate, and `allowWrites` is the
/// Allow writes switch in Settings ▸ MCP Server, read from defaults on every request so the
/// switch needs no restart and cannot drift from the listener.
///
/// **Drive other agents is different.** The four tools that start, close, message or bring
/// forward a session are registered or not when the listener starts, because the kit's listing
/// only knows the write gate. Turning the switch moves the listener, so a client reconnects
/// onto a server that does not name those tools. Schedules and rooms stay behind Allow writes.
///
/// **Threading.** The listener serves each request on a connection thread of its own. The
/// only door from there to the main actor is `FleetBridge`, which hops once. Never call the
/// server from the main actor, and never read this object from a tool.
@MainActor
@Observable
final class MCPServerController {
  static let shared = MCPServerController()

  static let enabledKey = "armada.mcpEnabled"
  static let portKey = "armada.mcpPort"
  static let defaultPort = 8790

  /// Off by default. `nonisolated` because the listener asks on its connection threads, and
  /// `UserDefaults` is safe to read from any of them.
  nonisolated static let allowWritesKey = "armada.mcpAllowWrites"
  nonisolated static var allowsWrites: Bool {
    UserDefaults.standard.bool(forKey: allowWritesKey)
  }

  /// On when the key has never been set. Driving a session used to arrive with Allow writes,
  /// and a missing key must not take those tools off a server that already allows writes.
  nonisolated static let driveAgentsKey = "armada.mcpDriveAgents"
  nonisolated static var drivesAgents: Bool {
    let defaults = UserDefaults.standard
    guard defaults.object(forKey: driveAgentsKey) != nil else { return true }
    return defaults.bool(forKey: driveAgentsKey)
  }

  private(set) var state: LoopbackListener.State = .stopped
  private(set) var tokenError: String?
  /// What the listener running now has heard, for the toolbar's light. Started afresh with each
  /// listener, so a warning about an old token outlives neither a restart nor a port.
  private(set) var activity = MCPActivity()

  /// Per bundle identifier, so the Debug build and the installed one each keep their own
  /// Keychain item. One shared item would put a Keychain consent prompt in front of whichever
  /// build did not create it, since the two are signed differently.
  @ObservationIgnored private let tokens = KeychainTokenStore(
    service: Bundle.main.bundleIdentifier ?? "io.mgcrea.armada")
  @ObservationIgnored private var listener: LoopbackListener?
  @ObservationIgnored private var boundPort: Int?
  /// Whether the running listener registered the four tools that drive a session. Nil while
  /// nothing is listening, so the next start reads the switch again.
  @ObservationIgnored private var servesDriving: Bool?

  private init() {}

  static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

  /// The stored port, or the default for anything unset or outside the unprivileged range.
  static var port: Int {
    let stored = UserDefaults.standard.integer(forKey: portKey)
    return (1024...65_535).contains(stored) ? stored : defaultPort
  }

  var runningPort: Int? {
    if case .running(let port) = state { return port }
    return nil
  }

  /// The token, minted on first read. Empty when the Keychain refused, which the pane shows
  /// rather than hiding behind a blank field.
  ///
  /// The error is only written when it changes: this is read from view bodies, and an
  /// `@Observable` write on every read would invalidate the view that is reading it.
  var token: String {
    do {
      let value = try tokens.current()
      if tokenError != nil { tokenError = nil }
      return value
    } catch {
      let message = error.localizedDescription
      if tokenError != message { tokenError = message }
      return ""
    }
  }

  func regenerateToken() {
    do {
      try tokens.regenerate()
      tokenError = nil
      // Every client configured with the old token stopped working the moment it was replaced.
      MCPClientWiring.shared.rewire()
    } catch {
      tokenError = error.localizedDescription
    }
  }

  /// Bring the listener into line with the switch and the entitlement. Safe to call on every
  /// change; `EntitlementMonitor.apply()` calls it at launch and whenever a licence or trial
  /// changes, and the pane calls it when a switch or the port moves.
  func sync() {
    // An unlicensed Armada has stopped its watchers and holds nothing, so a server would
    // answer every question with an empty fleet. Off is the honest state.
    guard Self.isEnabled, EntitlementMonitor.shared.current.isEntitled else {
      stop()
      return
    }
    let wanted = Self.port
    let driving = Self.drivesAgents
    if listener != nil, boundPort == wanted, servesDriving == driving { return }
    stop()
    start(port: wanted)
    // A port changed while the server was off leaves every configured client dialling the old
    // one. A no-op for a config already current.
    MCPClientWiring.shared.rewire()
  }

  private func start(port: Int) {
    let driving = Self.drivesAgents
    let server = MCPServer(
      info: ServerInfo(
        name: NewSession.Supervisor.serverName, version: AppInfo.shortVersion, title: "Armada"),
      instructions: Tools.instructions(drivingAgents: driving),
      tools: Tools.table(
        source: FleetBridge(), starter: SessionStarterBridge(), closer: SessionCloserBridge(),
        sender: MessageSenderBridge(), focuser: SessionFocuserBridge(),
        schedules: ScheduleStoreBridge(), rooms: RoomStoreBridge.makeDefault(),
        drivingAgents: driving))

    let listener = LoopbackListener(
      server: server,
      gate: RequestGate(port: port) { [tokens] presented in tokens.verdict(for: presented) },
      allowWrites: { MCPServerController.allowsWrites },
      // One line per request into the unified log. Never the arguments: `AuditEntry` cannot
      // carry them, which is the point of it being a type rather than a closure over the frame.
      audit: { [weak self] entry in
        MCPLog.request(entry)
        // On the connection's thread: the light is the main actor's.
        guard let kind = MCPActivity.Kind(entry.outcome) else { return }
        let date = Date.now
        Task { @MainActor in self?.activity.record(kind, at: date) }
      })
    activity = MCPActivity()
    listener.start(port: port)
    self.listener = listener
    boundPort = port
    servesDriving = driving
    state = listener.state
    switch listener.state {
    case .running: MCPLog.logger.info("mcp server listening on 127.0.0.1:\(port, privacy: .public)")
    case .failed(let message):
      MCPLog.logger.error("mcp server failed: \(message, privacy: .public)")
    case .stopped: break
    }
  }

  private func stop() {
    listener?.stop()
    listener = nil
    boundPort = nil
    servesDriving = nil
    state = .stopped
  }
}

/// The audit log, reachable from the listener's connection threads.
nonisolated enum MCPLog {
  static let logger = Logger(subsystem: "io.mgcrea.armada", category: "mcp")

  static func request(_ entry: AuditEntry) {
    // Composed first, then logged as one interpolation: `OSLogMessage` is not a `String`.
    let line =
      "\(entry.method ?? "?") \(entry.name ?? "-") \(String(describing: entry.outcome)) "
      + "\(entry.durationMs)ms"
    logger.info("mcp \(line, privacy: .public)")
  }
}
