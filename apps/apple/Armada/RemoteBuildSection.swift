import AppKit
import BuildSlotCore
import SwiftUI

/// Settings ▸ Build Slots ▸ Another Mac's state: the worker's SSH alias, whether it answered, and
/// the folders whose source may go to it.
///
/// **Turning it on needs a connection that worked, to the host as typed.** `RemoteBuildSettings`
/// keeps no record of one, so a saved `enabled` is the only proof that outlives the app: editing
/// the host turns the switch off, and a host that is saved but off has to connect again.
///
/// Shared rather than the section's own state, so a connection under way, which installs the
/// worker, outlives a click on another pane.
@MainActor
@Observable
final class RemoteBuildSetup {
  static let shared = RemoteBuildSetup()

  enum Connection: Equatable {
    case none
    case connecting
    /// What the worker said about itself, or nil for one that connected in an earlier launch.
    case connected(String?)
    case failed(String)
  }

  private(set) var settings: RemoteBuildSettings
  private(set) var connection: Connection
  /// Why the last change was not saved. `settings` still holds what the file does.
  private(set) var saveError: String?
  /// The folders the last pick left out, and why.
  private(set) var folderError: String?

  /// As typed. `settings.host` follows it only once it has connected.
  var host: String {
    didSet {
      guard Self.trimmed(host) != Self.trimmed(oldValue) else { return }
      invalidateConnection()
    }
  }

  @ObservationIgnored private var attempt: Task<Void, Never>?

  private init() {
    let saved = RemoteBuildSettings.load()
    settings = saved
    host = saved.host
    connection = saved.enabled ? .connected(nil) : .none
  }

  var isConnected: Bool {
    if case .connected = connection { true } else { false }
  }

  /// An alias from the SSH configuration and nothing else, as `overflow.py` takes it: what ssh
  /// would read as an option, or a user and a port, is refused before it gets there.
  var canConnect: Bool {
    connection != .connecting
      && Self.trimmed(host).wholeMatch(of: /[a-zA-Z0-9][a-zA-Z0-9._-]*/) != nil
  }

  func setEnabled(_ enabled: Bool) {
    guard !enabled || isConnected else { return }
    update { $0.enabled = enabled }
  }

  func connect() {
    guard canConnect else { return }
    let target = Self.trimmed(host)
    connection = .connecting
    attempt = Task {
      let outcome: Result<String, any Error>
      do {
        outcome = .success(try await RemoteBuildSettings.connect(host: target))
      } catch {
        outcome = .failure(error)
      }
      // Cancelled by an edit to the host, so this answer is about a Mac no longer named here.
      // `connect` itself runs on to its own timeout: only its answer is dropped.
      guard !Task.isCancelled else { return }
      switch outcome {
      case .success(let summary):
        connection = update { $0.host = target } ? .connected(summary) : .none
      case .failure(let error):
        connection = .failed(error.localizedDescription)
        if settings.enabled { update { $0.enabled = false } }
      }
    }
  }

  private func invalidateConnection() {
    attempt?.cancel()
    attempt = nil
    connection = .none
    if settings.enabled { update { $0.enabled = false } }
  }

  func chooseFolders(_ kind: RemoteBuildFolderKind) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    panel.prompt = "Add"
    panel.message = kind.pickerMessage
    guard panel.runModal() == .OK else { return }

    var accepted = settings[keyPath: kind.paths]
    var refused: [String] = []
    for url in panel.urls {
      guard let path = Self.physicalPath(url), kind.accepts(path) else {
        refused.append(url.lastPathComponent)
        continue
      }
      if !accepted.contains(path) { accepted.append(path) }
    }
    folderError =
      refused.isEmpty ? nil : "Not added: \(refused.formatted()). \(kind.requirement)"
    if accepted != settings[keyPath: kind.paths] {
      update { $0[keyPath: kind.paths] = accepted }
    }
  }

  func remove(_ path: String, from kind: RemoteBuildFolderKind) {
    folderError = nil
    update { $0[keyPath: kind.paths].removeAll { $0 == path } }
  }

  /// Saves first and keeps the change only if that worked, so the pane never shows a switch or a
  /// folder the build tools don't see.
  @discardableResult
  private func update(_ change: (inout RemoteBuildSettings) -> Void) -> Bool {
    var next = settings
    change(&next)
    do {
      try next.save()
      settings = next
      saveError = nil
      return true
    } catch {
      saveError = error.localizedDescription
      return false
    }
  }

  private static func trimmed(_ host: String) -> String {
    host.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// `realpath`, not `resolvingSymlinksInPath`, which drops `/private`: the helper looks folders
  /// up by the path Python's `resolve()` gives, and that keeps it.
  private static func physicalPath(_ url: URL) -> String? {
    guard let resolved = realpath(url.path(percentEncoded: false), nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }
}

/// The two lists of folders that may be sent, each in every worktree of its repository
/// (`approved` in `overflow.py`). A package covers itself alone. A repository covers its Xcode
/// project and every package inside it.
enum RemoteBuildFolderKind: CaseIterable {
  case package
  case project

  var title: String {
    switch self {
    case .package: "Swift packages"
    case .project: "Repositories"
    }
  }

  var paths: WritableKeyPath<RemoteBuildSettings, [String]> {
    switch self {
    case .package: \.packages
    case .project: \.projects
    }
  }

  var pickerMessage: String {
    switch self {
    case .package:
      "Choose standalone Swift packages: the folders holding Package.swift, with no dependency on a folder beside them."
    case .project:
      "Choose the root folders of Git repositories. Their Xcode project and every Swift package inside can be sent."
    }
  }

  var requirement: String {
    switch self {
    case .package: "Choose the folder that holds Package.swift."
    case .project: "Choose the root of the Git repository."
    }
  }

  /// `.git` is a folder in a clone and a file in a worktree, so either counts.
  func accepts(_ path: String) -> Bool {
    let marker =
      switch self {
      case .package: "Package.swift"
      case .project: ".git"
      }
    return FileManager.default.fileExists(atPath: path + "/" + marker)
  }
}

/// Another Mac to send tests to when every slot here is taken: its host, the switch, and the
/// folders it may be sent.
struct RemoteBuildSection: View {
  /// The shims do the sending, so without them the switch has no effect.
  let queuesBuilds: Bool

  @State private var setup = RemoteBuildSetup.shared

  var body: some View {
    Section {
      LabeledContent("SSH host") {
        HStack {
          TextField("SSH host", text: $setup.host, prompt: Text("mac-mini"))
            .labelsHidden()
            .autocorrectionDisabled()
            .disabled(setup.connection == .connecting)
            .onSubmit { setup.connect() }
          Button("Connect") { setup.connect() }
            .disabled(!setup.canConnect)
        }
      }
      connectionStatus

      Toggle(isOn: Binding(get: { setup.settings.enabled }, set: { setup.setEnabled($0) })) {
        Text("Send tests when every slot is taken")
        Text(
          "Eligible `swift test` and macOS `xcodebuild test` commands can run there. Unsigned Xcode build checks also need `ARMADA_BUILD_MODE=verify`. Products stay on the worker."
        )
      }
      .disabled(!setup.isConnected && !setup.settings.enabled)
      if setup.settings.enabled && !queuesBuilds {
        Label("Nothing is sent while Queue builds is off.", systemImage: "exclamationmark.triangle")
          .foregroundStyle(.orange)
      }

      ForEach(RemoteBuildFolderKind.allCases, id: \.self) { kind in
        LabeledContent(kind.title) {
          Button("Add…") { setup.chooseFolders(kind) }
            .accessibilityLabel("Add \(kind.title)")
        }
        ForEach(setup.settings[keyPath: kind.paths], id: \.self) { path in
          RemoteBuildFolderRow(path: path) { setup.remove(path, from: kind) }
        }
      }
      if let error = setup.folderError {
        Text(error)
          .font(.caption)
          .foregroundStyle(.orange)
      }
      if let error = setup.saveError {
        Text("Armada could not save these settings: \(error)")
          .font(.caption)
          .foregroundStyle(.red)
      }
    } header: {
      Text("Another Mac")
    } footer: {
      Text(
        "Enter a trusted SSH alias that works without a password. Connect installs the worker and checks Xcode and Swift. What you add is also sent from every other worktree of its repository, including new ones, as long as the folder you added exists. The worker keeps a copy of the selected source and runs it as your SSH account. Check for secrets first, including uncommitted changes and untracked files that Git doesn't ignore."
      )
    }
  }

  @ViewBuilder private var connectionStatus: some View {
    switch setup.connection {
    case .none:
      if !setup.host.isEmpty {
        Text("Connect to this Mac before sending tests to it.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    case .connecting:
      HStack(spacing: 6) {
        ProgressView().controlSize(.small)
        Text("Installing the worker and checking its tools…")
      }
      .font(.caption)
      .foregroundStyle(.secondary)
    case .connected(let summary):
      Label {
        Text(summary.flatMap { $0.isEmpty ? nil : $0 } ?? "Set up earlier.")
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
      } icon: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
      }
      .font(.caption)
    case .failed(let message):
      Label(message, systemImage: "xmark.octagon")
        .font(.caption)
        .foregroundStyle(.red)
        .textSelection(.enabled)
    }
  }
}

private struct RemoteBuildFolderRow: View {
  let path: String
  let remove: () -> Void

  private var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }

  var body: some View {
    HStack {
      Text(displayPath)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(path)
      Spacer()
      Button(action: remove) {
        Image(systemName: "minus.circle")
      }
      .buttonStyle(.borderless)
      .help(
        "Remove this folder. It can still be sent if its repository, or its copy in another worktree, is listed."
      )
      .accessibilityLabel("Remove \(displayPath)")
    }
  }
}
