import Foundation
import Yams

/// The `mesh` setting of `nailgun.yaml`, in the private file as it names the hosts: this machine's name in the mesh
/// and the hosts it connects to over ssh, each with this machine's key for it (see `SSHHostKey`).
public struct MeshSettings: Decodable, Equatable, Sendable {
  /// A machine of the mesh this one connects to.
  public struct Host: Decodable, Equatable, Sendable {
    /// Its name in the mesh, the `name` its own setting gives it (else its short host name).
    public var name: String
    /// The ssh destination, e.g. an alias of `~/.ssh/config` holding a jump host; `name` by default. Its key is named
    /// after it, whichever address the link uses.
    public var destination: String
    /// Other host names or IP addresses of the same machine, tried in turn after `destination` while the link fails,
    /// e.g. its Tailscale name away from home; `destination` given as a list in the setting.
    public var alternatives: [String]
    /// More ssh options, e.g. `["-p", "2200"]`.
    public var options: [String]
    /// What ssh runs there, bridging the connection to the mesh node there.
    public var command: String
    /// The port `ssh reverse` (sshr) opens on it for the way back here, `SSHReverse.defaultPort` by default: each
    /// machine opening a tunnel to the same host needs its own.
    public var reversePort: Int?

    public static let defaultCommand = "~/bin/nailgun-core daemon mesh serve"

    /// Returns the arguments of the ssh linking to it, after `connectOptions` (its key's): with a `reversePort`, the
    /// link also forwards that port there to the ssh server here on `sshPort`, and saves it there for `sshr`
    /// (`SSHReverse.back`) as `user`; it is then the master of `controlPath`, through which `forwardArguments` asks
    /// for the port again.
    /// `address` is the one of `addresses` to link to, `destination` by default.
    public func linkArguments(
      connectOptions: [String], user: String, controlPath: String? = nil, sshPort: Int = 22, address: String? = nil
    ) -> [String] {
      let destination = address ?? destination
      var arguments =
        connectOptions + [
          "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15",
          "-o", "ServerAliveCountMax=3",
        ]
      guard let reversePort else {
        return arguments + [destination, command]
      }
      if let controlPath {
        arguments += ["-o", "ControlMaster=yes", "-o", "ControlPath=\(controlPath)"]
      }
      arguments += ["-R", "\(reversePort):127.0.0.1:\(sshPort)", destination]
      let save = "mkdir -p ~/.cache && echo \(Shell.quote("\(reversePort) \(user)")) > ~/.cache/sshr-back"
      return arguments + ["\(save); exec \(command)"]
    }

    /// Returns the arguments of the ssh running `command` (`cancel`, then `forward`) on the reverse port of the link's
    /// master at `controlPath`, to ask for the port again after it failed (e.g. held there by a session not ended
    /// yet) without ending the link, or `cancel` alone for the link of a node gone to give it up; nil without a
    /// `reversePort`. A forward the master has, failed or not, is only asked for again once cancelled: until then the
    /// master says it is there.
    public func forwardArguments(_ command: String, connectOptions: [String], controlPath: String, sshPort: Int = 22)
      -> [String]?
    {
      guard let reversePort else {
        return nil
      }
      return connectOptions + [
        "-o", "BatchMode=yes", "-o", "ControlPath=\(controlPath)", "-O", command, "-R",
        "\(reversePort):127.0.0.1:\(sshPort)", destination,
      ]
    }

    /// Returns the control socket of the link to the host named `name`, next to the mesh's own `socketPath`.
    public static func controlPath(name: String, socketPath: String = MeshSettings.socketPath) -> String {
      return ((socketPath as NSString).deletingLastPathComponent as NSString).appendingPathComponent(
        "mesh-\(name).ctl")
    }

    /// Returns the line of ssh's `errors` saying the reverse port could not be opened, e.g. taken there.
    public static func forwardFailure(_ errors: String) -> String? {
      return errors.split(separator: "\n").first { $0.contains("forwarding failed") }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Its destination, then its alternatives, in the order the links try them.
    public var addresses: [String] {
      return [destination] + alternatives
    }

    /// The port its ssh server listens on, as its `options` give it (`-p 2200`, `-oPort=2200`), else 22.
    public var sshPort: Int {
      for (index, option) in options.enumerated() {
        if option == "-p", index + 1 < options.count, let port = Int(options[index + 1]) {
          return port
        }
        if option.hasPrefix("-p"), let port = Int(option.dropFirst(2)) {
          return port
        }
        let lowered = option.lowercased()
        for prefix in ["-oport=", "port="] where lowered.hasPrefix(prefix) {
          if let port = Int(lowered.dropFirst(prefix.count)) {
            return port
          }
        }
      }
      return 22
    }

    public init(
      name: String, destination: String? = nil, alternatives: [String] = [], options: [String] = [],
      command: String? = nil, reversePort: Int? = nil
    ) {
      self.name = name
      self.destination = destination ?? name
      self.alternatives = alternatives.filter { $0 != (destination ?? name) }
      self.options = options
      self.command = command ?? Self.defaultCommand
      self.reversePort = reversePort
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let single = try? container.decodeIfPresent(String.self, forKey: .destination)
      let destinations =
        try single.map { [$0] } ?? container.decodeIfPresent([String].self, forKey: .destination) ?? []
      self.init(
        name: try container.decode(String.self, forKey: .name),
        destination: destinations.first, alternatives: Array(destinations.dropFirst()),
        options: try container.decodeIfPresent([String].self, forKey: .options) ?? [],
        command: try container.decodeIfPresent(String.self, forKey: .command),
        reversePort: try container.decodeIfPresent(Int.self, forKey: .reversePort))
    }

    private enum CodingKeys: String, CodingKey {
      case name, destination, options, command, reversePort
    }
  }

  /// This machine's name, its short host name in lowercase by default.
  public var name: String
  public var hosts: [Host]
  /// The port of the ssh server the reverse ports of the links lead to: the node's own (`MeshSSHD`) on
  /// `MeshSSHD.defaultPort` by default, the system's (Remote Login) with 22.
  public var sshPort: Int
  /// Host names and addresses this machine tells the others to reach it at, before those found here
  /// (`MeshAddresses`), e.g. a name of a router's port forward.
  public var addresses: [String]

  public init(name: String? = nil, hosts: [Host] = [], sshPort: Int? = nil, addresses: [String] = []) {
    self.name = name ?? Self.defaultName()
    self.hosts = hosts
    self.sshPort = sshPort ?? MeshSSHD.defaultPort
    self.addresses = addresses
  }

  /// Whether the node runs its own ssh server: some link opens a reverse port, and `sshPort` is not the system's.
  public var runsSSHD: Bool {
    return sshPort != 22 && hosts.contains { $0.reversePort != nil }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      name: try container.decodeIfPresent(String.self, forKey: .name),
      hosts: try container.decodeIfPresent([Host].self, forKey: .hosts) ?? [],
      sshPort: try container.decodeIfPresent(Int.self, forKey: .sshPort),
      addresses: try container.decodeIfPresent([String].self, forKey: .addresses) ?? [])
  }

  private enum CodingKeys: String, CodingKey {
    case name, hosts, sshPort, addresses
  }

  /// The setting's key in `nailgun.yaml`.
  public static let settingKey = "mesh"
  /// Where the node of this machine listens, for `mesh serve`, `mesh status` and `mesh send`.
  public static let socketPath = Paths.expand("~/.local/share/nailgun/mesh.sock")

  /// The document keeping the name this machine first had, `defaultName`.
  static let nameDocument = "mesh-name"

  /// Returns this machine's name in the mesh without a `name` setting: its short host name in lowercase, as it was the
  /// first time, kept in the `mesh-name` document, as macOS changes it with the network (`mac` on one, `mac1624` on
  /// another), which made one machine two in the mesh.
  public static func defaultName() -> String {
    return keptName
  }

  private static let keptName = defaultName(storePath: NailgunStore.defaultPath)

  /// Returns the name `defaultName` keeps in the store at `storePath`, keeping it there the first time.
  static func defaultName(storePath: String) -> String {
    let store = try? NailgunStore(path: storePath)
    if let kept = store?.read(nameDocument, as: String.self), !kept.isEmpty {
      return kept
    }
    let name = hostShortName()
    if !name.isEmpty, let data = try? JSONEncoder().encode(name) {
      try? store?.setDocument(nameDocument, data)
    }
    return name
  }

  /// Makes `name` this machine's name in the mesh without a `name` setting, kept in the `mesh-name` document of the
  /// store at `storePath`.
  public static func setDefaultName(_ name: String, storePath: String = NailgunStore.defaultPath) throws {
    let store = try NailgunStore(path: storePath)
    try store.setDocument(nameDocument, try JSONEncoder().encode(name))
  }

  /// Returns a name for the machine at `destination` none of `taken` has: its host name's labels joined with `-` until
  /// free (`a-pve` for `root@a.pve.example.com` when `a` is taken), else numbered (`a-2`).
  public static func uniqueName(for destination: String, taken: Set<String>) -> String {
    let host = destination.split(separator: "@").last.map(String.init) ?? destination
    let labels = (host.split(separator: ":").first ?? "").split(separator: ".").map { $0.lowercased() }
    let first = labels.first ?? "machine"
    if labels.allSatisfy({ Int($0) != nil }) {
      return numbered(labels.joined(separator: "-"), taken: taken)
    }
    for count in 1...max(labels.count, 1) {
      let name = labels.prefix(count).joined(separator: "-")
      if !taken.contains(name) {
        return name
      }
    }
    return numbered(first, taken: taken)
  }

  private static func numbered(_ base: String, taken: Set<String>) -> String {
    if !taken.contains(base) {
      return base
    }
    var index = 2
    while taken.contains("\(base)-\(index)") {
      index += 1
    }
    return "\(base)-\(index)"
  }

  /// Returns this machine's short host name in lowercase, as it is now.
  public static func hostShortName() -> String {
    return String(MachineEnv.hostName().split(separator: ".").first ?? "").lowercased()
  }

  /// Returns the setting of `paths`, nil when there is none; an invalid one throws.
  public static func load(paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath]) throws
    -> MeshSettings?
  {
    var errors: [String] = []
    let settings = YAMLSettings.merged(paths: paths) { path, error in errors.append("\(path): \(error)") }
    guard errors.isEmpty else {
      throw MeshFailure(description: "Could not read the settings, " + errors.joined(separator: ", "))
    }
    guard let node = settings[settingKey] else {
      return nil
    }
    do {
      return try YAMLDecoder().decode(MeshSettings.self, from: node)
    } catch {
      throw MeshFailure(description: "Invalid \(settingKey) setting: \(error)")
    }
  }
}
