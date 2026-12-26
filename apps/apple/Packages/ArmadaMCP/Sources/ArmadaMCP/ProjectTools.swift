import Foundation
import MCPKit

extension Tools {
  // MARK: - armada_get_projects

  static func add(projects table: inout ToolTable, source: any FleetSource) {
    table.add(
      MCPTool(
        name: "armada_get_projects",
        title: "Saved projects",
        description:
          "The folders the person saved as projects in Armada: the agent and account each one "
          + "starts on, the live sessions inside it, and the tokens used there over 7 days, 30 "
          + "days and all time, with session counts. Sessions in a subfolder count toward the "
          + "deepest saved project. Pass one project for its split by model and account.",
        properties: [
          "project": [
            "type": "string",
            "description": .string(
              "A project id, its first 8 or more characters, its path, or its exact name. "
                + "Default every project."),
          ]
        ],
        annotations: .readOnly)
    ) { arguments in
      let snapshot = await source.projects()
      var shown = snapshot.projects
      let single = arguments["project"]?.stringValue != nil
      if single {
        switch lookupProject(
          arguments["project"], in: snapshot.projects, isEntitled: snapshot.isEntitled)
        {
        case .refused(let refusal): return refusal
        case .found(let project): shown = [project]
        }
      }

      var lede: String
      if snapshot.projects.isEmpty {
        lede = "The person has saved no projects. They add them in Armada's sidebar."
      } else {
        let named = shown.prefix(5).map(projectLine)
        let more = shown.count > 5 ? "; and \(shown.count - 5) more" : ""
        lede =
          (single ? "" : "\(plural(shown.count, "project")). ")
          + named.joined(separator: "; ") + more + "."
      }
      lede = indexNote(snapshot.index) + lede

      return envelope(
        [
          "projects": .array(shown.map { projectRow($0, detailed: single) }),
          "index": indexRow(snapshot.index),
          "tokenNote": .string(
            "total adds fresh input, cache writes, cache reads and output. Codex reasoning is "
              + "already part of output."),
        ], takenAt: snapshot.takenAt, isEntitled: snapshot.isEntitled, lede: lede)
    }
  }

  /// How far the ledger has read, as both tools over it answer.
  static func indexRow(_ index: ProjectsSnapshot.Index) -> JSONValue {
    object([
      "complete": .bool(index.complete),
      "filesRead": index.filesRead.map { .int($0) },
      "filesTotal": index.filesTotal.map { .int($0) },
      "filesSkipped": index.filesSkipped > 0 ? .int(index.filesSkipped) : .none,
      "since": index.earliestDay.map { .string(localDay($0)) },
    ])
  }

  /// "Armada is still reading older transcripts (412 of 2290 files), so totals are low. ", or
  /// how many transcripts could not be read, or nothing once every one has been.
  static func indexNote(_ index: ProjectsSnapshot.Index) -> String {
    guard !index.complete else {
      guard index.filesSkipped > 0 else { return "" }
      return "Armada could not read \(plural(index.filesSkipped, "transcript")), so totals leave "
        + "\(index.filesSkipped == 1 ? "it" : "them") out. "
    }
    let counted =
      if let read = index.filesRead, let total = index.filesTotal {
        " (\(read) of \(total) files)"
      } else {
        ""
      }
    return "Armada is still reading older transcripts\(counted), so totals are low. "
  }

  enum ProjectLookup<P> {
    case found(P)
    case refused(ToolResult)
  }

  /// The same contract as `lookup`: an exact id wins outright, otherwise a prefix of at least
  /// `minimumPrefix` characters, the project's path or its exact name — and exactly one match.
  static func lookupProject<P: ProjectNaming>(
    _ raw: JSONValue?, in projects: [P], isEntitled: Bool
  ) -> ProjectLookup<P> {
    guard let query = raw?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
      !query.isEmpty
    else {
      return .refused(
        .failure(
          "Pass `project`: an id from armada_get_projects, its first \(minimumPrefix) or more "
            + "characters, its path, or its exact name."))
    }
    if let exact = projects.first(where: { $0.id == query }) { return .found(exact) }

    let lowered = query.lowercased()
    let path = normalizedPath(query)
    let matches = projects.filter { project in
      (query.count >= minimumPrefix && project.id.lowercased().hasPrefix(lowered))
        || (path.hasPrefix("/") && project.path == path)
        || project.name.lowercased() == lowered
    }

    switch matches.count {
    case 1:
      return .found(matches[0])
    case 0:
      if !isEntitled { return .refused(.failure(notEntitled)) }
      let known = projects.prefix(12).map { "\($0.name) (\($0.path))" }
      return .refused(
        .failure(
          "No project matches \"\(query)\". "
            + (known.isEmpty
              ? "The person has saved no projects."
              : "Saved projects: \(known.joined(separator: ", ")).")))
    default:
      return .refused(
        ToolResult(
          content: [
            .text("\"\(query)\" matches \(matches.count) projects. Pass one of these ids instead.")
          ],
          structuredContent: [
            "candidates": .array(
              matches.map {
                ["id": .string($0.id), "name": .string($0.name), "path": .string($0.path)]
              })
          ],
          isError: true))
    }
  }

  /// `~` expanded and no trailing slash, the way the app stores a project's path.
  static func normalizedPath(_ raw: String) -> String {
    var path = raw.hasPrefix("~") ? (raw as NSString).expandingTildeInPath : raw
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    return path
  }

  static func projectRow(_ project: ProjectsSnapshot.Project, detailed: Bool) -> JSONValue {
    object([
      "id": .string(project.id), "name": .string(project.name), "path": .string(project.path),
      "missing": project.exists ? .none : .bool(true),
      "defaultAgent": object([
        "vendor": .string(project.defaultAgent.vendor),
        "accountId": .string(project.defaultAgent.accountID),
        "account": project.defaultAgent.accountName.map(JSONValue.string),
        "accountMissing": project.defaultAgent.accountName == nil ? .bool(true) : .none,
      ]),
      "live": .array(
        project.live.map {
          [
            "id": .string($0.id), "vendor": .string($0.vendor), "name": .string($0.name),
            "state": .string($0.state), "cwd": .string($0.cwd),
          ]
        }),
      "lastActive": project.lastActive.map(isoValue),
      "tokens": windows(project.windows, sessions: true),
      "byModel": detailed
        ? .array(
          project.byModel.map {
            object([
              "model": .string($0.key), "vendor": $0.vendor.map(JSONValue.string),
              "tokens": windows($0.windows, sessions: false),
            ])
          }) : .none,
      "byAccount": detailed
        ? .array(
          project.byAccount.map {
            object([
              "accountId": .string($0.key), "account": .string($0.label),
              "vendor": $0.vendor.map(JSONValue.string),
              "tokens": windows($0.windows, sessions: false),
            ])
          }) : .none,
    ])
  }

  static func windows(_ windows: [ProjectsSnapshot.Window], sessions: Bool) -> JSONValue {
    var fields: [String: JSONValue] = [:]
    for window in windows {
      fields[window.key] = object([
        "total": .int(window.tokens.total), "fresh": .int(window.tokens.fresh),
        "cacheWrite": .int(window.tokens.cacheWrite), "cacheRead": .int(window.tokens.cacheRead),
        "output": .int(window.tokens.output),
        "reasoning": window.tokens.reasoning > 0 ? .int(window.tokens.reasoning) : .none,
        "sessions": sessions ? .int(window.sessions) : .none,
      ])
    }
    return .object(fields)
  }

  /// "armada: 41.2M tokens in 7 days, 18 sessions, 2 live".
  static func projectLine(_ project: ProjectsSnapshot.Project) -> String {
    let week = project.windows.first { $0.key == "7d" }
    var parts: [String] = []
    if let week, week.tokens.total > 0 {
      parts.append(
        "\(tokenCount(week.tokens.total)) tokens in 7 days, \(plural(week.sessions, "session"))")
    } else {
      parts.append("nothing in 7 days")
    }
    if !project.live.isEmpty { parts.append("\(project.live.count) live") }
    if !project.exists { parts.append("folder missing") }
    return "\(project.name): " + parts.joined(separator: ", ")
  }

  /// `41.2M`, `900.0k`, `367`: the app's own `TokenCount.short`.
  static func tokenCount(_ tokens: Int) -> String {
    switch tokens {
    case ..<1_000: "\(tokens)"
    case ..<1_000_000: String(format: "%.1fk", Double(tokens) / 1_000)
    default: String(format: "%.1fM", Double(tokens) / 1_000_000)
    }
  }
}
