import Foundation

/// The agents `space herdr layout --json` shows, as the `space.agents` mesh event lists them.
public enum SpaceMeshAgents {
  /// One line per pane running an agent (a pane with an `app` and a `status`): `<address> · <space> · <app>
  /// <status>`, the address first so `space.agents.send` takes the line as it is.
  public static func lines(layout: Data) -> [String] {
    guard let root = try? JSONSerialization.jsonObject(with: layout) as? [String: Any],
      let spaces = root["spaces"] as? [[String: Any]]
    else {
      return []
    }
    var lines: [String] = []
    for space in spaces {
      guard let herdr = space["herdr"] as? [String: Any], let tabs = herdr["tabs"] as? [[String: Any]] else {
        continue
      }
      let name = herdr["name"] as? String ?? ""
      for tab in tabs {
        for pane in tab["panes"] as? [[String: Any]] ?? [] {
          guard let terminal = pane["terminal"] as? String, let app = pane["app"] as? String,
            let status = pane["status"] as? String
          else {
            continue
          }
          lines.append("\(terminal) · \(name) · \(app) \(status)")
        }
      }
    }
    return lines
  }
}
