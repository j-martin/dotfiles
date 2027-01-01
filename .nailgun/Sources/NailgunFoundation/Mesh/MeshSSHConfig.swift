import Foundation
import MeshCore

/// The ssh config reaching every machine of the mesh as `<machine>.mesh`, even one only reachable through its reverse
/// tunnel open on another machine: `ssh box.mesh`, `scp`, editors and Herdr (`hc machine add box.mesh`) alike.
/// Included at the top of `~/.ssh/config`, the tunnels' host keys in a `known_hosts` of its own.
public enum MeshSSHConfig {
  /// What `ssh -G` resolves a host of the setting to, its destination possibly an alias of `~/.ssh/config`.
  public struct Direct: Equatable, Sendable {
    public var hostName: String
    public var port: Int
    public var user: String?
    public var proxyJump: String?
    public var identityFile: String
    public var hostKeyAlias: String?

    public init(
      hostName: String, port: Int = 22, user: String? = nil, proxyJump: String? = nil, identityFile: String,
      hostKeyAlias: String? = nil
    ) {
      self.hostName = hostName
      self.port = port
      self.user = user
      self.proxyJump = proxyJump
      self.identityFile = identityFile
      self.hostKeyAlias = hostKeyAlias
    }
  }

  public static let path = Paths.expand("~/.local/share/nailgun/mesh-ssh-config")
  public static let knownHostsPath = Paths.expand("~/.local/share/nailgun/mesh-known-hosts")
  static let userConfig = Paths.expand("~/.ssh/config")
  static let include = "Include ~/.local/share/nailgun/mesh-ssh-config"

  /// The alias of `machine`, e.g. `box.mesh`.
  public static func alias(_ machine: String) -> String {
    return "\(machine).mesh"
  }

  /// The config of the machines other than `here`: each through its tunnel open here, else its `direct` host of the
  /// setting, else its tunnel on its hub, jumping through the hub's alias (a hub without one leaves it out). Returns
  /// the config and the `known_hosts` lines of the tunnels.
  public static func text(here: String, direct: [String: Direct], routes: [String: MeshRoute]) -> (
    config: String, knownHosts: String
  ) {
    var blocks: [String: [String]] = [:]
    var known: [String] = []
    func tunnel(_ machine: String, _ route: MeshRoute, jump: String?) {
      var lines = ["HostName 127.0.0.1", "Port \(route.port)"]
      if let user = route.user {
        lines.append("User \(user)")
      }
      lines += [
        "HostKeyAlias \(alias(machine))", "UserKnownHostsFile ~/.ssh/known_hosts \(Paths.abbreviate(knownHostsPath))",
      ]
      if let jump {
        lines.append("ProxyJump \(jump)")
      }
      blocks[machine] = lines
      if let key = route.hostKey {
        known.append("\(alias(machine)) \(key)")
      }
    }
    for (machine, route) in routes where route.hub == here && machine != here {
      tunnel(machine, route, jump: nil)
    }
    for (machine, host) in direct where blocks[machine] == nil && machine != here {
      var lines = ["HostName \(host.hostName)", "Port \(host.port)"]
      if let user = host.user {
        lines.append("User \(user)")
      }
      lines += ["IdentityFile \(host.identityFile)", "IdentitiesOnly yes"]
      if let jump = host.proxyJump {
        lines.append("ProxyJump \(jump)")
      }
      if let keyAlias = host.hostKeyAlias {
        lines.append("HostKeyAlias \(keyAlias)")
      }
      blocks[machine] = lines
    }
    var pending = routes.filter { blocks[$0.key] == nil && $0.key != here }
    while true {
      let ready = pending.filter { blocks[$0.value.hub] != nil }
      guard !ready.isEmpty else {
        break
      }
      for (machine, route) in ready {
        tunnel(machine, route, jump: alias(route.hub))
        pending[machine] = nil
      }
    }
    let config = blocks.keys.sorted().map { machine in
      (["Host \(alias(machine))"] + blocks[machine, default: []].map { "  " + $0 }).joined(separator: "\n")
    }
    let header = "# Written by nailgun's mesh node: every machine of the mesh as <machine>.mesh."
    return (
      ([header] + config).joined(separator: "\n\n") + "\n",
      known.sorted().joined(separator: "\n") + (known.isEmpty ? "" : "\n")
    )
  }

  /// The machines a config written by `text` reaches.
  public static func machines(in config: String) -> [String] {
    return config.split(separator: "\n").compactMap { line in
      guard line.hasPrefix("Host "), line.hasSuffix(".mesh") else {
        return nil
      }
      return String(line.dropFirst(5).dropLast(5))
    }
  }

  /// Returns `config` (the text of `~/.ssh/config`) with `include` first, nil when it has it already.
  public static func including(_ config: String) -> String? {
    guard !config.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces) == include })
    else {
      return nil
    }
    return "\(include)\n\n" + config
  }

  /// Resolves the hosts of the setting with `ssh -G`, as their destination may be an alias of `~/.ssh/config`.
  public static func resolve(_ hosts: [MeshSettings.Host]) -> [String: Direct] {
    var direct: [String: Direct] = [:]
    for host in hosts {
      let key = SSHHostKey(host: host.destination, options: host.options)
      guard let data = try? Shell.run("ssh", ["-G"] + host.options + [host.destination]) else {
        continue
      }
      let output = String(decoding: data, as: UTF8.self)
      var values: [String: String] = [:]
      for line in output.split(separator: "\n") {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 2, values[parts[0]] == nil {
          values[parts[0]] = parts[1]
        }
      }
      guard let name = values["hostname"] else {
        continue
      }
      let jump = values["proxyjump"].flatMap { $0 == "none" ? nil : $0 }
      let port = values["port"].flatMap(Int.init) ?? 22
      direct[host.name] = Direct(
        hostName: name, port: port, user: values["user"], proxyJump: jump,
        identityFile: Paths.abbreviate(key.path),
        hostKeyAlias: keyAlias(hostKeyAlias: values["hostkeyalias"], hostName: name, port: port))
    }
    return direct
  }

  /// Returns the name `known_hosts` trusts a host's keys under, as pairing does (`MeshPair.Endpoint.pattern`): its
  /// `HostKeyAlias`, else its host name, with its port unless 22; never its destination, whose user ssh would not
  /// strip (`root@box.example`).
  static func keyAlias(hostKeyAlias: String?, hostName: String, port: Int) -> String {
    return MeshPair.Endpoint(
      hostName: hostName, port: port, hostKeyAlias: hostKeyAlias == "none" ? nil : hostKeyAlias
    ).pattern
  }

  /// Writes the config and the tunnels' host keys when they changed, then includes the config in `~/.ssh/config`.
  /// Returns whether anything changed.
  @discardableResult
  public static func write(here: String, hosts: [MeshSettings.Host], routes: [String: MeshRoute]) throws -> Bool {
    let (config, knownHosts) = text(here: here, direct: resolve(hosts), routes: routes)
    var changed = try writeIfChanged(config, to: path)
    changed = try writeIfChanged(knownHosts, to: knownHostsPath) || changed
    let user = (try? String(contentsOfFile: userConfig, encoding: .utf8)) ?? ""
    if let included = including(user) {
      try FileManager.default.createDirectory(
        atPath: (userConfig as NSString).deletingLastPathComponent, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
      try included.write(toFile: userConfig, atomically: true, encoding: .utf8)
      changed = true
    }
    return changed
  }

  private static func writeIfChanged(_ text: String, to path: String) throws -> Bool {
    if (try? String(contentsOfFile: path, encoding: .utf8)) == text {
      return false
    }
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try text.write(toFile: path, atomically: true, encoding: .utf8)
    return true
  }
}
