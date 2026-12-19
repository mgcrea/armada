import Foundation

/// Holds the power assertion `KeepAwake` describes, and gives it back.
///
/// On its own tick rather than the watchers', for the reason `PromptCacheNotifier`
/// gives: the condition has to be re-read when nothing is written, because the
/// `.runningTool` cap expires in silence. Thirty seconds is nothing against an idle
/// timer measured in minutes, either way: a turn that starts is covered long before
/// the Mac would have slept, and one that ends hands sleep back half a minute late.
///
/// A refused licence needs no check here. `EntitlementMonitor` stops the watchers,
/// every count goes to zero, and the assertion goes with them on the next tick.
@MainActor
final class KeepAwakeController {
  static let shared = KeepAwakeController()
  static let interval: TimeInterval = 30

  private var timer: DispatchSourceTimer?
  private var activity: NSObjectProtocol?
  /// What `activity` was taken with and why, so a change of setting swaps the
  /// assertion rather than keeping the old one until the work stops.
  private var held: Held?

  private struct Held: Equatable {
    let options: ProcessInfo.ActivityOptions
    let reason: String
  }

  func start() {
    guard timer == nil else { return }
    KeepAwake.migrate()
    let tick = DispatchSource.makeTimerSource(queue: .main)
    tick.schedule(deadline: .now(), repeating: Self.interval)
    tick.setEventHandler { MainActor.assumeIsolated { self.evaluate() } }
    tick.resume()
    timer = tick
  }

  /// Re-reads at once. The settings pane calls this, so a setting chosen while an
  /// agent is working shows up in `pmset -g assertions` before the person goes to look.
  func evaluate() {
    let sessions = Accounts.shared.all.flatMap(\.sessions.sessions)
    let working = KeepAwake.isWorking(
      claudeWriting: sessions.count { $0.state == .working },
      claudeToolCalls: sessions.filter { $0.state == .runningTool }.map(\.lastWrite),
      codexWorking: CodexAccounts.shared.workingCount,
      grokWorking: GrokAccounts.shared.workingCount,
      antigravityWorking: AntigravityAccounts.shared.workingCount,
      now: Date())
    let system = KeepAwake.read(KeepAwake.systemKey)
    let display = KeepAwake.read(KeepAwake.displayKey)
    // The reason is what `pmset -g assertions` prints beside Armada's name, so it says
    // why rather than what: an agent, when one working is what tips it, else the setting.
    let idle = KeepAwake.options(system: system, display: display, working: false)
    let now = KeepAwake.options(system: system, display: display, working: working)
    hold(
      now.map {
        Held(
          options: $0,
          reason: $0 == idle
            ? "Set to stay awake in Armada's settings" : "An agent session is working")
      })
  }

  private func hold(_ wanted: Held?) {
    guard wanted != held else { return }
    if let activity { ProcessInfo.processInfo.endActivity(activity) }
    activity = wanted.map {
      ProcessInfo.processInfo.beginActivity(options: $0.options, reason: $0.reason)
    }
    held = wanted
  }
}
