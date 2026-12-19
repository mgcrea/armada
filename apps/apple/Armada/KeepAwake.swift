import Foundation

/// When Armada keeps the Mac, and separately its display, from idle-sleeping.
///
/// **What `caffeinate` does, held on a condition rather than a timer or a PID.**
/// `caffeinate -i` keeps the Mac up for as long as you guessed; `.whileWorking` keeps
/// it up for as long as a session is actually producing something, and lets it go the
/// moment the last one stops. Armada is the one app on the machine that knows that — an
/// MCP supervisor only sees tool calls, and a long turn is mostly the model thinking or
/// a Bash command running, neither of which goes through one. `.always` is plain
/// `caffeinate`, for as long as Armada runs.
///
/// **Two settings, one per assertion.** The Mac (`caffeinate -i`) and the display
/// (`caffeinate -d`) each get never / while working / always. A lit display keeps the
/// Mac up whatever the first one says — that is what `caffeinate -d` does too — so the
/// display's assertion is always taken with the system's beside it.
///
/// **Idle sleep only, never forced awake.** Every assertion is against the *idle*
/// timer: closing the lid still sleeps the Mac, as does choosing Sleep, and on battery
/// that is what you want. Cupertino measured `.idleSystemSleepDisabled` registering as
/// `PreventUserIdleSystemSleep` — `caffeinate -i` — and that it holds on battery; see
/// its `SoundCapture.swift`.
///
/// **Never by default**, because changing when somebody's Mac sleeps is not a thing an
/// update should start doing on its own.
enum KeepAwake: String, CaseIterable, Sendable {
  case never
  case whileWorking
  case always

  /// Whether the Mac stays up: `caffeinate -i`.
  static let systemKey = "armada.keepAwake.system"
  /// Whether the display stays lit: `caffeinate -d`.
  static let displayKey = "armada.keepAwake.display"
  /// The single setting before the two: `off`, `system` (`-i` while working) or
  /// `display` (`-di` while working). Read once by `migrate` and removed.
  static let legacyKey = "armada.keepAwake"

  /// How long a Claude session on an unanswered `tool_use` still counts.
  ///
  /// `.runningTool` is a guess — a long build as often as a permission prompt on a
  /// build of Claude Code too old to report `waiting` — and the cost of guessing wrong
  /// here is a Mac kept up all night for a prompt nobody will answer. An hour covers
  /// every test suite and archive in the fleet; a tool still running after that is
  /// left to the idle timer. `.working` gets no cap: it is a write inside the idle
  /// threshold, and a write is evidence that something is moving now.
  static let toolCallCap: TimeInterval = 60 * 60

  var label: String {
    switch self {
    case .never: "Never"
    case .whileWorking: "While an agent is working"
    case .always: "Always"
    }
  }

  func holds(working: Bool) -> Bool {
    switch self {
    case .never: false
    case .whileWorking: working
    case .always: true
    }
  }

  static func read(_ key: String, from defaults: UserDefaults = .standard) -> KeepAwake {
    defaults.string(forKey: key).flatMap(KeepAwake.init) ?? .never
  }

  /// The assertion the two settings take right now, or nil for none.
  static func options(system: KeepAwake, display: KeepAwake, working: Bool)
    -> ProcessInfo.ActivityOptions?
  {
    if display.holds(working: working) {
      return [.idleSystemSleepDisabled, .idleDisplaySleepDisabled]
    }
    return system.holds(working: working) ? .idleSystemSleepDisabled : nil
  }

  /// Carries the single pre-1.24 setting into the two, once. Runs before the settings
  /// window can read either key, from `KeepAwakeController.start`.
  static func migrate(_ defaults: UserDefaults = .standard) {
    guard let legacy = defaults.string(forKey: legacyKey) else { return }
    defaults.removeObject(forKey: legacyKey)
    guard defaults.object(forKey: systemKey) == nil,
      defaults.object(forKey: displayKey) == nil
    else { return }
    switch legacy {
    case "system":
      defaults.set(KeepAwake.whileWorking.rawValue, forKey: systemKey)
    case "display":
      defaults.set(KeepAwake.whileWorking.rawValue, forKey: systemKey)
      defaults.set(KeepAwake.whileWorking.rawValue, forKey: displayKey)
    default:
      break
    }
  }

  /// Whether anything is working, by the rule above.
  ///
  /// Takes counts and dates rather than the stores, as `MenuBarHalo.isLit` does, so it
  /// is a pure function the unit checks can reach. `claudeToolCalls` is each
  /// `.runningTool` session's last transcript write: the moment the `tool_use` landed.
  /// A session with no write to date it from does not count — it cannot be aged.
  /// Codex, Grok Build and Antigravity write both edges of a turn, so their `working` is a fact and
  /// needs no cap. `.waiting` and every vendor's open-but-idle state count for nothing:
  /// a session stopped on you is exactly the one that should not keep the Mac up.
  static func isWorking(
    claudeWriting: Int, claudeToolCalls: [Date?], codexWorking: Int, grokWorking: Int,
    antigravityWorking: Int = 0, now: Date
  ) -> Bool {
    if claudeWriting > 0 || codexWorking > 0 || grokWorking > 0 || antigravityWorking > 0 {
      return true
    }
    return claudeToolCalls.contains { started in
      guard let started else { return false }
      return now.timeIntervalSince(started) < toolCallCap
    }
  }
}
