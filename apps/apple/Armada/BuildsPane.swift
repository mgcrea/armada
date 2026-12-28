import BuildSlotCore
import SwiftUI

/// The build queue: what holds a slot, what waits for one, and the session behind each.
///
/// Reads what `BuildSlotMonitor` last published and changes nothing. How many slots there are,
/// the memory rule and the other Mac are Settings ▸ Build Slots', one click away in the toolbar.
struct BuildsPaneView: View {
  @State private var buildSlots = BuildSlots.shared
  @State private var monitor = BuildSlotMonitor.shared

  var body: some View {
    Group {
      if monitor.holders.isEmpty && monitor.waiters.isEmpty {
        empty
      } else {
        queue
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .navigationTitle("Builds")
    .navigationSubtitle(subtitle)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          AppDelegate.shared?.showSettings(.buildSlots)
        } label: {
          Label("Build Slots Settings", systemImage: "gearshape")
        }
        .help("Open Settings ▸ Build Slots")
      }
    }
  }

  private var queue: some View {
    List {
      if !monitor.holders.isEmpty {
        Section("Running") {
          ForEach(monitor.holders) { BuildRow(entry: $0) }
        }
      }
      if !monitor.waiters.isEmpty {
        Section {
          ForEach(monitor.waiters) { BuildRow(entry: $0) }
        } header: {
          Text("Waiting")
        } footer: {
          // The list is longest wait first, which would otherwise read as a promise.
          Text("Longest wait first. Builds can start in any order.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  @ViewBuilder private var empty: some View {
    if buildSlots.isEnabled {
      ContentUnavailableView {
        Label("The build queue is empty", systemImage: "hammer")
      } description: {
        Text(
          "Queued `swift` and `xcodebuild` builds and tests, from an agent or a terminal, show here while they run or wait for a slot."
        )
      }
    } else {
      ContentUnavailableView {
        Label("Queue builds is off", systemImage: "hammer")
      } description: {
        Text("Turn it on to have `swift` and `xcodebuild` builds and tests take turns.")
      } actions: {
        Button("Open Build Slots Settings") { AppDelegate.shared?.showSettings(.buildSlots) }
      }
    }
  }

  /// `2 of 2 slots in use · 7 waiting · memory pressure normal`.
  private var subtitle: String {
    var parts = ["\(monitor.holders.count) of \(buildSlots.settings.slots) slots in use"]
    if !monitor.waiters.isEmpty { parts.append("\(monitor.waiters.count) waiting") }
    parts.append("memory pressure \(monitor.pressure.word)")
    return parts.joined(separator: " · ")
  }
}

/// One holder or waiter: which checkout, what it runs, for how long, and for which session. A
/// click opens that session in its account's pane; a build no session could be named for, a
/// terminal's or an ambiguous Codex one, is plain text.
///
/// The timeline wraps the age alone, so the seconds tick redraws one `Text` per entry rather than
/// the whole queue.
private struct BuildRow: View {
  let entry: MonitoredEntry

  var body: some View {
    if let session = entry.session, let pane = entry.pane {
      Button {
        MainWindowRoute.shared.open(pane, session: session.id)
      } label: {
        content(opens: true).contentShape(.rect)
      }
      .buttonStyle(.plain)
      .pointerStyle(.link)
      .help("\(invocation)\n\nClick to show \(session.title)")
    } else {
      content(opens: false).help(invocation)
    }
  }

  /// The chevron keeps its place on a row that opens nothing, so the states stay in one column.
  private func content(opens: Bool) -> some View {
    HStack(spacing: 8) {
      figures
      Image(systemName: "chevron.right")
        .font(.caption)
        .foregroundStyle(.tertiary)
        .opacity(opens ? 1 : 0)
        .accessibilityHidden(true)
    }
  }

  private var figures: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack {
        Text(entry.record.label)
          .lineLimit(1)
        Spacer()
        Text(state)
          .foregroundStyle(entry.isHolding ? .primary : .secondary)
      }
      HStack(spacing: 4) {
        Text(entry.command)
        if entry.since != nil {
          Text("·").accessibilityHidden(true)
          TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(entry.age(at: context.date)).monospacedDigit()
          }
        }
        Text("·").accessibilityHidden(true)
        Text(entry.ownerName)
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      .lineLimit(1)
    }
    .padding(.vertical, 2)
  }

  private var state: String {
    // As stored, the number the shim prints in "got slot N".
    if let slot = entry.slot { return "Slot \(slot)" }
    return entry.waitsOnMemory ? "Waiting on memory" : "Waiting"
  }

  /// The whole command, as far as its record keeps it, and the folder it runs in.
  private var invocation: String {
    "\(entry.record.argv.joined(separator: " "))\n\((entry.record.cwd as NSString).abbreviatingWithTildeInPath)"
  }
}
