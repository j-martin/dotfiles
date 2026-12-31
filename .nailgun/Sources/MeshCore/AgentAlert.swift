import Foundation

/// The notification a machine pushes to the devices of the mesh (`APNsDevices`) as one of its Herdr agents turns
/// blocked (needs the user).
public enum AgentAlert {
  /// The agent's terminal, title and directory, which `notification` reads.
  public static func arguments(terminal: String, title: String, directory: String) -> [String] {
    return [terminal, title, directory]
  }

  /// The title and body of the notification for the event's `arguments` from `machine`: the agent's title, else its
  /// directory's name, then the machine.
  public static func notification(arguments: [String], from machine: String) -> (title: String, body: String) {
    let title = arguments.count > 1 ? arguments[1].trimmingCharacters(in: .whitespaces) : ""
    let directory = arguments.count > 2 ? (arguments[2] as NSString).lastPathComponent : ""
    let name = !title.isEmpty ? title : !directory.isEmpty ? directory : arguments.first ?? "An agent"
    return ("\(name) needs you", "On \(machine)")
  }
}
