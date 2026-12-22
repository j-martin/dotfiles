import Foundation
import NailgunFoundation

/// What is known about an agent, shown beside the agent picker (hyper+shift+i), one field a line, since its row has no
/// room for all of it.
public enum HerdrAgentMetadata {
  /// Returns the fields known of `agent`, `details` its `hc get`, `cwd` its live directory, `description` its summary,
  /// `space` the name of its space, `nowMs` the current time: `Name: value` lines, the empty ones left out, its
  /// labels last.
  public static func text(
    agent: HcTerminal, details: HcDetails?, cwd: String?, description: String?, space: String?, nowMs: Int
  ) -> String {
    let started = details?.createdMs.map { HerdrFinder.age(createdMs: $0, nowMs: nowMs) + " ago" }
    let foreground = details?.foreground
    var fields: [(String, String?)] = [
      ("Summary", description),
      ("Agent", agent.agent),
      ("Terminal", [agent.address, details?.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")),
      ("Status", agent.status),
      ("Started", started),
      ("Herdr", agent.location),
      ("Space", space),
      ("Directory", cwd.map { Paths.abbreviate($0) }),
      ("Started in", agent.cwd.flatMap { $0 == cwd ? nil : Paths.abbreviate($0) }),
      ("Parent", agent.parent),
      ("Command", foreground?.argv?.joined(separator: " ")),
      ("Process", foreground?.pid.map { "\($0)" + (foreground?.name.map { " (\($0))" } ?? "") }),
    ]
    for (key, value) in (details?.labels ?? [:]).sorted(by: { $0.key < $1.key }) {
      fields.append(("Label \(key)", value))
    }
    return fields.compactMap { name, value in
      guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
      }
      return "\(name): \(value)"
    }.joined(separator: "\n")
  }
}
