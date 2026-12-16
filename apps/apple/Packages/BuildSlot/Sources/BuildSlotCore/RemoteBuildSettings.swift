import Foundation

/// Separate from the queue limits so changing slots never rewrites project approvals.
public struct RemoteBuildSettings: Codable, Equatable, Sendable {
  public var enabled = false
  public var host = ""
  public var packages: [String] = []
  public var projects: [String] = []

  public init() {}

  public static var file: URL {
    BuildSlotPaths.standard().settingsFile.deletingLastPathComponent()
      .appendingPathComponent("remote.json")
  }

  public static func load() -> Self {
    guard let data = try? Data(contentsOf: file),
      let settings = try? JSONDecoder().decode(Self.self, from: data)
    else { return Self() }
    return settings
  }

  public func save() throws {
    try FileManager.default.createDirectory(
      at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
  }

  private struct ConnectionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  public static func connect(host: String) async throws -> String {
    try await Task.detached {
      guard let script = Bundle.main.url(forResource: "overflow", withExtension: "py") else {
        throw ConnectionError(message: "Armada’s worker installer is missing.")
      }
      let process = Process()
      let pipe = Pipe()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
      process.arguments = ["-I", script.path, "--connect", host]
      process.standardOutput = pipe
      process.standardError = pipe
      process.standardInput = FileHandle.nullDevice
      try process.run()
      let result = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      process.waitUntilExit()
      guard process.terminationStatus == 0 else {
        throw ConnectionError(message: result.isEmpty ? "Could not connect to the worker." : result)
      }
      return result
    }.value
  }
}
