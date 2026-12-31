import Foundation

/// The panes of a machine's Herdr window, grouped by space and tab, which the iOS app lists to attach to one
/// (`hc attach`) or preview its screen: the machine replies to `event` a line per pane (`lines`), and to
/// `readEvent` the screen of a terminal (`screen`).
public enum HerdrPanes {
  public static let event = "herdr.panes"
  public static let readEvent = "herdr.read"

  /// A pane: its space, tab, terminal, what runs in it and its status.
  public struct Pane: Equatable, Hashable, Sendable {
    public var machine: String
    public var space: String
    public var tab: String
    public var terminal: String
    public var title: String
    public var status: String

    public init(machine: String, space: String, tab: String, terminal: String, title: String, status: String) {
      self.machine = machine
      self.space = space
      self.tab = tab
      self.terminal = terminal
      self.title = title
      self.status = status
    }

    /// As an agent of the board, to attach to it.
    public var agent: MeshAgent {
      return MeshAgent(machine: machine, address: terminal, space: space, app: title, status: status)
    }
  }

  /// A line per pane of `layout`, the JSON of `space herdr layout --json`: the spaces' Herdr spaces, then those of no
  /// space, each `<space>\t<tab>\t<terminal>\t<title>\t<status>`, the title its agent, else its program, and its
  /// directory's name.
  public static func lines(layout: Data) -> [String] {
    guard let root = try? JSONSerialization.jsonObject(with: layout) as? [String: Any] else {
      return []
    }
    let managed = (root["spaces"] as? [[String: Any]] ?? []).compactMap { $0["herdr"] as? [String: Any] }
    let unmanaged = root["unmanaged"] as? [[String: Any]] ?? []
    var lines: [String] = []
    for space in managed + unmanaged {
      let name = clean(space["name"] as? String ?? "")
      for tab in space["tabs"] as? [[String: Any]] ?? [] {
        let tabName = clean(tab["name"] as? String ?? "")
        for pane in tab["panes"] as? [[String: Any]] ?? [] {
          guard let terminal = pane["terminal"] as? String, MeshAgent.isAddress(terminal) else {
            continue
          }
          let program = (pane["app"] as? String) ?? ((pane["command"] as? [String])?.first).map(basename) ?? "?"
          let directory = basename((pane["liveDirectory"] as? String) ?? (pane["directory"] as? String) ?? "")
          let title = directory.isEmpty ? program : "\(program) · \(directory)"
          let status = (pane["status"] as? String) ?? (pane["state"] as? String) ?? ""
          lines.append([name, tabName, terminal, clean(title), clean(status)].joined(separator: "\t"))
        }
      }
    }
    return lines
  }

  /// The pane of `line`, a reply line of `event` from `machine`, nil when it is not one.
  public static func parse(_ line: String, machine: String) -> Pane? {
    let fields = line.components(separatedBy: "\t")
    guard fields.count == 5, MeshAgent.isAddress(fields[2]) else {
      return nil
    }
    return Pane(
      machine: machine, space: fields[0], tab: fields[1], terminal: fields[2], title: fields[3], status: fields[4])
  }

  /// The last `count` lines of a terminal's screen `text` (`hc read`), its blank lines at the end dropped.
  public static func screen(_ text: String, count: Int = 30) -> [String] {
    var lines = text.components(separatedBy: "\n").map { String($0.reversed().drop { $0 == " " }.reversed()) }
    while lines.last?.isEmpty == true {
      lines.removeLast()
    }
    return Array(lines.suffix(count))
  }

  private static func basename(_ path: String) -> String {
    return (path as NSString).lastPathComponent
  }

  private static func clean(_ text: String) -> String {
    return text.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
  }
}
