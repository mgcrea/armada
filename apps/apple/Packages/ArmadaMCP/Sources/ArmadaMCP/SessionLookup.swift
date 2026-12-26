import Foundation
import MCPKit

extension Tools {
  // MARK: - Finding a session

  enum Lookup {
    case claude(FleetSnapshot.ClaudeSession, FleetSnapshot.ClaudeAccount)
    case codex(FleetSnapshot.CodexSession, FleetSnapshot.CodexAccount)
    case grok(FleetSnapshot.GrokSession, FleetSnapshot.GrokAccount)
    case antigravity(FleetSnapshot.AntigravitySession, FleetSnapshot.AntigravityAccount)
    case refused(ToolResult)
  }

  private struct Candidate {
    let id: String
    let names: [String]
    let vendor: String
    let lookup: Lookup
  }

  /// An exact id wins outright. Otherwise a prefix of at least `minimumPrefix` characters or
  /// an exact name, and exactly one match — never the first of several.
  static func lookup(_ raw: JSONValue?, in snapshot: FleetSnapshot) -> Lookup {
    guard let query = raw?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
      !query.isEmpty
    else {
      return .refused(
        .failure(
          "Pass `session`: an id from armada_get_fleet, its first \(minimumPrefix) or more "
            + "characters, or its exact name."))
    }

    var candidates: [Candidate] = []
    for account in snapshot.claude {
      for session in account.sessions {
        candidates.append(
          Candidate(
            id: session.id, names: [session.name, session.title].compactMap { $0 },
            vendor: "claude", lookup: .claude(session, account)))
      }
    }
    for account in snapshot.codex {
      for session in account.sessions {
        candidates.append(
          Candidate(
            id: session.id, names: [session.name, session.title].compactMap { $0 },
            vendor: "codex", lookup: .codex(session, account)))
      }
    }
    for account in snapshot.grok {
      for session in account.sessions {
        candidates.append(
          Candidate(
            id: session.id, names: [session.name, session.title].compactMap { $0 },
            vendor: "grok", lookup: .grok(session, account)))
      }
    }
    for account in snapshot.antigravity {
      for session in account.sessions {
        candidates.append(
          Candidate(
            id: session.id, names: [session.name, session.title].compactMap { $0 },
            vendor: "antigravity", lookup: .antigravity(session, account)))
      }
    }

    if let exact = candidates.first(where: { $0.id == query }) { return exact.lookup }
    let lowered = query.lowercased()
    let matches = candidates.filter { candidate in
      (query.count >= minimumPrefix && candidate.id.lowercased().hasPrefix(lowered))
        || candidate.names.contains { $0.lowercased() == lowered }
    }

    switch matches.count {
    case 1:
      return matches[0].lookup
    case 0:
      if !snapshot.isEntitled {
        return .refused(.failure(notEntitled))
      }
      let known = candidates.prefix(12).map { "\($0.names.first ?? $0.id) (\($0.id.prefix(8)))" }
      return .refused(
        .failure(
          "No session matches \"\(query)\". "
            + (known.isEmpty
              ? "Armada is watching no sessions."
              : "Some it is watching: \(known.joined(separator: ", ")).")))
    default:
      return .refused(
        ToolResult(
          content: [
            .text("\"\(query)\" matches \(matches.count) sessions. Pass one of these ids instead.")
          ],
          structuredContent: [
            "candidates": .array(
              matches.map {
                [
                  "id": .string($0.id), "name": .string($0.names.first ?? ""),
                  "vendor": .string($0.vendor),
                ]
              })
          ],
          isError: true))
    }
  }
}
