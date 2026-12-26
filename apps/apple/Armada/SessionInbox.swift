import Darwin
import Foundation

/// One session's inbox: where `armada_send_message` writes, and how it tells whether the hook is
/// waiting.
nonisolated enum SessionInbox {
  /// Written as `.tmp` and renamed, so the hook never claims half a message. The name sorts by
  /// time, which is the order the hook prints several in.
  static func write(
    _ text: String, session: String, in root: URL, at date: Date = Date()
  ) throws -> URL {
    let directory = root.appending(path: session, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let stamp = String(format: "%015lld", Int64(date.timeIntervalSince1970 * 1000))
    let name = "\(stamp)-\(UUID().uuidString.lowercased())"
    let temporary = directory.appending(path: name + ".tmp", directoryHint: .notDirectory)
    let final = directory.appending(path: name + ".msg", directoryHint: .notDirectory)
    guard
      FileManager.default.createFile(
        atPath: temporary.path(percentEncoded: false), contents: Data(text.utf8),
        attributes: [.posixPermissions: 0o600])
    else { throw CocoaError(.fileWriteUnknown) }
    guard rename(temporary.path(percentEncoded: false), final.path(percentEncoded: false)) == 0
    else {
      unlink(temporary.path(percentEncoded: false))
      throw CocoaError(.fileWriteUnknown)
    }
    return final
  }

  /// Whether a hook run is waiting for `session`: the pid in `listening` is alive and is a child
  /// of the session's own `claude`. The parent check is what keeps a recycled pid from reading as
  /// a listener.
  static func isListening(session: String, sessionPID: pid_t, in root: URL) -> Bool {
    let marker = root.appending(path: session, directoryHint: .isDirectory)
      .appending(path: "listening", directoryHint: .notDirectory)
    guard let text = try? String(contentsOf: marker, encoding: .utf8),
      let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1
    else { return false }
    return ProcessAncestry.parent(of: pid) == sessionPID
  }
}
