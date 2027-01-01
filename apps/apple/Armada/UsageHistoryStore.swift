import Foundation

/// The recorded history on disk: a file with everything in it, and a journal of the readings
/// taken since that file was last written.
///
/// **Why two.** The whole file used to be written again for each reading. Measured 2027-01-01
/// with five accounts: 79,000 readings in 3.3 MB, replaced 2,253 times in a day to add 90 bytes
/// each time. Now a reading is one line appended to `usage-history.journal`, and `fold` puts the
/// journal into `usage-history.json` once in a while.
///
/// **`usage-history.json` has not changed**, so a version from before the journal still reads
/// it, and is only missing the readings since the last fold. It leaves the journal alone, and
/// the next version to know it merges the two. So do readings deleted in that older version,
/// whose Delete knows only the whole file: the ones still in the journal come back.
///
/// **Reading is a union, by account and second.** So a fold that stopped between writing the
/// file and removing the journal, or a line written twice, adds nothing twice.
///
/// Foundation only, so `make unit` compiles it.
nonisolated final class UsageHistoryStore: @unchecked Sendable {
  static let fileName = "usage-history.json"
  static let journalName = "usage-history.journal"

  /// Readings to journal before they are folded: about a day of them at the rate above, and
  /// about 200 KB.
  static let foldEvery = 2_000
  /// And the longest a reading waits for it, which bounds how long an expired one stays on disk.
  static let foldInterval: TimeInterval = 24 * 60 * 60

  struct Loaded {
    /// Per account, oldest first.
    var samples: [String: [UsageSample]] = [:]
    /// The journal held something, or there is no whole file yet: worth a `fold`.
    var wantsFold = false
    /// Files this build could not read, moved here.
    var setAside: [URL] = []
    /// Set when one could not be moved either. Nothing is written this session.
    var unreadable: StoreFile.Unreadable?
  }

  let fileURL: URL
  let journalURL: URL

  // Everything below is touched on `queue` only, which also keeps appends, folds and deletions
  // in the order they were asked for.
  private let queue = DispatchQueue(label: "io.mgcrea.armada.usage-history", qos: .utility)
  private var unreadable: StoreFile.Unreadable?
  /// Lines an append could not write (a full disk), tried again with the next one.
  private var unwritten = Data()

  init(folder: URL) {
    fileURL = folder.appending(path: Self.fileName)
    journalURL = folder.appending(path: Self.journalName)
  }

  // MARK: - Reading

  func load(now: Date = .now) -> Loaded {
    queue.sync {
      var loaded = Loaded()
      switch StoreFile.load(fileURL, now: now, decode: Self.decodeFile) {
      case .absent: loaded.wantsFold = true
      case .decoded(let accounts): loaded.samples = accounts
      case .setAside(let aside):
        loaded.setAside.append(aside)
        loaded.wantsFold = true
      case .unreadable(let file): loaded.unreadable = file
      }
      // Kept outside the decode, which throws for a journal with another build's lines in it:
      // the journal is then set aside whole, and what this build could read of it still counts.
      var lines: [Line] = []
      let journal = StoreFile.load(journalURL, now: now) { data in
        let read = Self.readJournal(data)
        lines = read.lines
        if read.hasForeign { throw Foreign() }
      }
      Self.merge(lines, into: &loaded.samples)
      switch journal {
      case .absent: break
      case .decoded: loaded.wantsFold = true
      case .setAside(let aside):
        loaded.setAside.append(aside)
        loaded.wantsFold = true
      case .unreadable(let file): loaded.unreadable = loaded.unreadable ?? file
      }
      loaded.samples = loaded.samples.mapValues { $0.sorted { $0.t < $1.t } }
      unreadable = loaded.unreadable
      return loaded
    }
  }

  // MARK: - Writing

  /// Add one reading to the journal.
  func append(_ sample: UsageSample, for accountID: String) {
    queue.async { [self] in
      guard unreadable == nil,
        let line = try? Self.encoder().encode(
          Line(a: accountID, t: sample.t, h: sample.h, w: sample.w))
      else { return }
      // The newline comes first, so a line cut short by a crash or a full disk spoils itself
      // and not the one after it.
      unwritten.append(UInt8(ascii: "\n"))
      unwritten.append(line)
      do {
        try Self.append(unwritten, to: journalURL)
        unwritten = Data()
      } catch {}
    }
  }

  /// Write everything to the whole file, then drop the journal it now contains.
  ///
  /// `samples` must hold every reading appended so far. The journal goes only once the file is
  /// written, so a fold that fails loses nothing.
  func fold(_ samples: [String: [UsageSample]]) {
    queue.async { [self] in
      guard let data = try? Self.encoder().encode(File(accounts: samples)),
        (try? StoreFile.write(data, to: fileURL, blockedBy: unreadable)) != nil
      else { return }
      unwritten = Data()
      try? FileManager.default.removeItem(at: journalURL)
    }
  }

  /// Delete both files, and say whether they are gone.
  ///
  /// Waits for it, behind any fold still running: a person who deletes their history and quits
  /// must not find it back.
  func clear() -> Bool {
    queue.sync {
      guard unreadable == nil else { return false }
      unwritten = Data()
      for url in [fileURL, journalURL] { try? FileManager.default.removeItem(at: url) }
      return ![fileURL, journalURL].contains {
        FileManager.default.fileExists(atPath: $0.path(percentEncoded: false))
      }
    }
  }

  /// Wait for everything asked for so far.
  func drain() { queue.sync {} }

  // MARK: - Formats

  private struct File: Codable {
    static let current = 1
    var version = current
    var accounts: [String: [UsageSample]]
  }

  /// A reading and whose it is, flat to keep the line short.
  private struct Line: Codable {
    let a: String
    let t: Date
    let h: Int?
    let w: Int?
  }

  /// Written by a build this one does not understand.
  private struct Foreign: Error {}

  /// ISO dates rather than epoch numbers: being able to read these files in a text editor is
  /// worth more than the bytes when the question is "why does the chart show that".
  private static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }

  private static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  private static func decodeFile(_ data: Data) throws -> [String: [UsageSample]] {
    let file = try decoder().decode(File.self, from: data)
    // Read as this version it would be written back as this version, without what it added.
    guard file.version <= File.current else { throw Foreign() }
    return file.accounts
  }

  /// Every line that reads, and whether any is another build's: whole JSON, but not a `Line`.
  /// One that is not whole was cut short by a crash or a full disk, and is skipped.
  private static func readJournal(_ data: Data) -> (lines: [Line], hasForeign: Bool) {
    let decoder = decoder()
    var lines: [Line] = []
    var hasForeign = false
    for row in data.split(separator: UInt8(ascii: "\n")) {
      if let line = try? decoder.decode(Line.self, from: row) {
        lines.append(line)
      } else if (try? JSONSerialization.jsonObject(with: row, options: .fragmentsAllowed)) != nil {
        hasForeign = true
      }
    }
    return (lines, hasForeign)
  }

  private static func merge(_ lines: [Line], into samples: inout [String: [UsageSample]]) {
    var seen: [String: Set<Date>] = [:]
    for line in lines {
      if seen[line.a] == nil { seen[line.a] = Set((samples[line.a] ?? []).map(\.t)) }
      guard seen[line.a]?.insert(line.t).inserted == true else { continue }
      samples[line.a, default: []].append(UsageSample(t: line.t, h: line.h, w: line.w))
    }
  }

  private static func append(_ data: Data, to url: URL) throws {
    let path = url.path(percentEncoded: false)
    if !FileManager.default.fileExists(atPath: path) {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: url, options: .withoutOverwriting)
    }
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: data)
  }
}
