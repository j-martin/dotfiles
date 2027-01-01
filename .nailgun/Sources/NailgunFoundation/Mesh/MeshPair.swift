import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// `mesh pair`: pairs this machine with another without passwords (see `MeshPairing`). Listening, it shows a
/// code and adds the key of the side joining with it to `~/.ssh/authorized_keys`; joining, it sends the key this
/// machine reaches the host with (`SSHHostKey`), trusts the host's ssh host keys and authorizes its user's keys for
/// the way back.
public struct MeshPair: Sendable {
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// This machine's name in the mesh.
  public var name: String
  /// Where the keys allowed to sign in here are.
  public var authorizedKeys: String
  /// Where this user's ssh keys and the system's host keys are.
  public var sshDirectory: String
  public var systemDirectory: String
  public var knownHosts: SSHKnownHosts

  public init(
    name: String = (try? MeshSettings.load())??.name ?? MeshSettings.defaultName(),
    sshDirectory: String = Paths.expand("~/.ssh"), systemDirectory: String = "/etc/ssh",
    knownHosts: SSHKnownHosts = SSHKnownHosts()
  ) {
    self.name = name
    self.sshDirectory = sshDirectory
    self.authorizedKeys = (sshDirectory as NSString).appendingPathComponent("authorized_keys")
    self.systemDirectory = systemDirectory
    self.knownHosts = knownHosts
  }

  /// Returns the command joining this machine's pairing with `code` from another, `program` being its `mesh`
  /// command, e.g. `nailgun mesh pair mac.local K7QM-2XHD-9PWA`.
  public static func joinCommand(program: String, code: String, host: String = MachineEnv.hostName()) -> String {
    return "\(program) pair \(host) \(code)"
  }

  // MARK: Listening

  /// Listens on `port` for `seconds` for one side joining with `code`, adds its key, and returns its request; nil when
  /// none came, or after `MeshPairing.maxFailures` wrong codes. `report` tells each attempt.
  public func listen(
    code: String, port: Int = MeshPairing.port, seconds: Int = MeshPairing.listenSeconds,
    report: (String) -> Void
  ) throws -> MeshPairing.Request? {
    let listener = try TCPSocket.listening(port: port)
    defer { close(listener) }
    let deadline = Date().addingTimeInterval(TimeInterval(seconds))
    var failures = 0
    while failures < MeshPairing.maxFailures, let connection = TCPSocket.accept(listener, until: deadline) {
      defer { close(connection) }
      guard let line = TCPSocket.readLine(connection),
        let request = try? JSONDecoder().decode(MeshPairing.Request.self, from: line)
      else {
        continue
      }
      guard request.isSigned(with: code) else {
        failures += 1
        report("\(request.name) tried a wrong code (\(failures) of \(MeshPairing.maxFailures))")
        try? UnixSocket.send(
          MeshPairing.line(MeshPairing.Reply(refusing: "wrong code")), to: connection, name: "the pairing")
        continue
      }
      try authorize(request.key)
      let reply = MeshPairing.Reply(
        name: name, user: NSUserName(), keys: userKeys(), hostKeys: hostKeys(), answering: request, code: code)
      try UnixSocket.send(MeshPairing.line(reply), to: connection, name: "the pairing")
      return request
    }
    return nil
  }

  /// Returns this user's public keys, `~/.ssh/id_*.pub`: what ssh signs in with by default, e.g. to come back here.
  public func userKeys() -> [String] {
    return ["id_ed25519", "id_ecdsa", "id_rsa"].compactMap { readKey(sshDirectory, $0 + ".pub", comment: true) }
  }

  /// Returns the system ssh server's host keys, as `type base64`.
  public func hostKeys() -> [String] {
    return ["ssh_host_ed25519_key", "ssh_host_ecdsa_key", "ssh_host_rsa_key"].compactMap {
      readKey(systemDirectory, $0 + ".pub", comment: false)
    }
  }

  private func readKey(_ directory: String, _ file: String, comment: Bool) -> String? {
    let path = (directory as NSString).appendingPathComponent(file)
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
      return nil
    }
    let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let words = line.split(separator: " ", omittingEmptySubsequences: true)
    guard words.count >= 2 else {
      return nil
    }
    return comment ? line : words.prefix(2).joined(separator: " ")
  }

  /// Adds `key`, an `authorized_keys` line, to `authorizedKeys` unless its key is there, and returns whether it did.
  @discardableResult
  public func authorize(_ key: String) throws -> Bool {
    let words = key.split(whereSeparator: \.isWhitespace)
    guard words.count >= 2, words[0].hasPrefix("ssh-") || words[0].hasPrefix("ecdsa-") || words[0].hasPrefix("sk-")
    else {
      throw Failure(description: "Not a public key: \(key)")
    }
    return try authorizeLine(words.joined(separator: " "), key: String(words[1]))
  }

  /// Adds `line`, an `authorized_keys` line, maybe with options first, unless its key, the word after its type, is
  /// there, and returns whether it did.
  @discardableResult
  public func authorizeLine(_ line: String) throws -> Bool {
    let words = line.split(whereSeparator: \.isWhitespace)
    guard let type = words.firstIndex(where: { $0.hasPrefix("ssh-") || $0.hasPrefix("ecdsa-") }), type + 1 < words.count
    else {
      throw Failure(description: "Not a public key: \(line)")
    }
    return try authorizeLine(line, key: String(words[type + 1]))
  }

  private func authorizeLine(_ line: String, key body: String) throws -> Bool {
    let existing = (try? String(contentsOfFile: authorizedKeys, encoding: .utf8)) ?? ""
    if existing.split(separator: "\n").contains(where: {
      $0.split(whereSeparator: \.isWhitespace).contains { $0 == body }
    }) {
      return false
    }
    try FileManager.default.createDirectory(
      atPath: sshDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let separator = existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n"
    let text = existing + separator + line + "\n"
    try text.write(toFile: authorizedKeys, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authorizedKeys)
    return true
  }

  /// Returns whether an ssh server answers on port 22 here, the system's, which the links of the mesh sign in to.
  public static func sshServerAnswers() -> Bool {
    guard let socket = try? TCPSocket.connected(host: "127.0.0.1", port: 22, timeout: 2) else {
      return false
    }
    close(socket)
    return true
  }

  // MARK: Joining

  /// Where ssh reaches `destination` with `options`, as `ssh -G` says: its host name, port and host key alias.
  public struct Endpoint: Equatable, Sendable {
    public var hostName: String
    public var port: Int
    public var hostKeyAlias: String?

    /// How `known_hosts` names it.
    public var pattern: String {
      if let hostKeyAlias {
        return hostKeyAlias
      }
      return port == 22 ? hostName : "[\(hostName)]:\(port)"
    }

    /// Returns the endpoint `ssh -G` prints.
    public static func parse(_ text: String) -> Endpoint? {
      var values: [String: String] = [:]
      for line in text.split(separator: "\n") {
        let parts = line.split(separator: " ", maxSplits: 1)
        if parts.count == 2, values[String(parts[0])] == nil {
          values[String(parts[0])] = String(parts[1])
        }
      }
      guard let hostName = values["hostname"] else {
        return nil
      }
      let alias = values["hostkeyalias"].flatMap { $0 == "none" ? nil : $0 }
      return Endpoint(hostName: hostName, port: values["port"].flatMap(Int.init) ?? 22, hostKeyAlias: alias)
    }
  }

  /// What joining did: the reply, and the other hosts of the mesh setting that are the same machine, which got the
  /// key too.
  public struct Joined {
    public var reply: MeshPairing.Reply
    public var hosts: [MeshSettings.Host]
  }

  /// Joins the machine listening at `destination` with `code`: sends the key this machine reaches it with, made when
  /// missing, trusts its host keys, authorizes its user's keys for the way back, and gives the key to the hosts of
  /// `hosts` that are that machine under another destination (e.g. `box.local` for `box.home.example`), so the mesh
  /// links to it with the key paired, trusting its host keys at each of their addresses.
  public func join(
    destination: String, code: String, options: [String] = [],
    hosts: [MeshSettings.Host] = ((try? MeshSettings.load()) ?? nil)?.hosts ?? []
  ) throws -> Joined {
    guard let code = MeshPairing.normalized(code) else {
      throw Failure(description: "Not a pairing code: \(code), e.g. K7QM-2XHD-9PWA")
    }
    guard
      let endpoint = Endpoint.parse(
        String(decoding: try Shell.run("ssh", ["-G"] + options + [destination]), as: UTF8.self))
    else {
      throw Failure(description: "ssh cannot tell where \(destination) is")
    }
    let key = SSHHostKey(host: destination, options: options)
    try SSHHostKey.create(at: key.path, comment: "\(NSUserName())@\(SSHHostKey.shortHostName()) for \(destination)")
    guard
      let publicKey = (try? String(contentsOfFile: key.path + ".pub", encoding: .utf8))?.trimmingCharacters(
        in: .whitespacesAndNewlines)
    else {
      throw Failure(description: "No public key at \(key.path).pub")
    }
    let reply = try exchange(endpoint: endpoint, code: code, publicKey: publicKey, destination: destination)
    try key.markCopied()
    let named = Self.sameMachine(reply.name, in: hosts, destination: destination)
    let same = named.filter { !isAnotherMachine($0, hostKeys: reply.hostKeys) }
    if let other = named.first(where: { host in !same.contains { $0 == host } && host.name == reply.name }) {
      let suggested = MeshSettings.uniqueName(for: destination, taken: Set(hosts.map(\.name)))
      throw Failure(
        description:
          "\(destination) is named \(reply.name) in the mesh, as \(other.destination), another machine (other host"
          + " keys): rename it there with `nailgun-core mesh name \(suggested)`, then pair again")
    }
    for host in same {
      if host.destination != destination {
        let other = SSHHostKey(host: host.destination, options: host.options)
        try Self.copyKey(from: key.path, to: other.path)
        try other.markCopied()
      }
      for address in host.addresses where address != destination && !reply.hostKeys.isEmpty {
        if let endpoint = Endpoint.parse(
          String(decoding: try Shell.run("ssh", ["-G"] + host.options + [address]), as: UTF8.self))
        {
          try knownHosts.trust(pattern: endpoint.pattern, keys: reply.hostKeys)
        }
      }
    }
    return Joined(reply: reply, hosts: same.filter { $0.destination != destination })
  }

  /// Returns whether `host` is another machine than the one telling `hostKeys`: the keys `known_hosts` trusts at one of
  /// its addresses are none of them.
  private func isAnotherMachine(_ host: MeshSettings.Host, hostKeys: [String]) -> Bool {
    return host.addresses.contains { address in
      guard
        let endpoint = Endpoint.parse(
          String(decoding: (try? Shell.run("ssh", ["-G"] + host.options + [address])) ?? Data(), as: UTF8.self))
      else {
        return false
      }
      return Self.differs(known: knownHosts.keys(pattern: endpoint.pattern), told: hostKeys)
    }
  }

  /// Returns whether the host keys `known` for an address are none of the keys `told` by a machine, false when none is
  /// known; comments are ignored.
  static func differs(known: [String], told: [String]) -> Bool {
    let identity = { (key: String) in key.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ") }
    let toldKeys = Set(told.map(identity))
    return !known.isEmpty && !known.map(identity).contains { toldKeys.contains($0) }
  }

  /// Returns the hosts of `hosts` that are the machine named `name` in the mesh, paired at `destination`: one of
  /// their addresses, or named so, or so before their domain, by their name or destination.
  static func sameMachine(_ name: String, in hosts: [MeshSettings.Host], destination: String)
    -> [MeshSettings.Host]
  {
    let short = { (text: String) in String(text.split(separator: ".").first ?? "") }
    return hosts.filter { host in
      host.addresses.contains(destination) || [host.name, short(host.name), short(host.destination)].contains(name)
    }
  }

  /// Copies the key at `source`, and its `.pub`, to `destination`, replacing the key there.
  public static func copyKey(from source: String, to destination: String) throws {
    let files = FileManager.default
    for suffix in ["", ".pub"] {
      if files.fileExists(atPath: destination + suffix) {
        try files.removeItem(atPath: destination + suffix)
      }
      try files.copyItem(atPath: source + suffix, toPath: destination + suffix)
    }
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination)
  }

  /// Sends `publicKey` to the machine listening at `endpoint` with `code` (normalized), trusts its host keys,
  /// authorizes its user's keys, and returns its reply; `destination` names it in the errors.
  func exchange(
    endpoint: Endpoint, code: String, publicKey: String, destination: String, port: Int = MeshPairing.port
  ) throws -> MeshPairing.Reply {
    let request = MeshPairing.Request(name: name, user: NSUserName(), key: publicKey, code: code)
    let socket = try TCPSocket.connected(host: endpoint.hostName, port: port)
    defer { close(socket) }
    try UnixSocket.send(MeshPairing.line(request), to: socket, name: destination)
    guard let line = TCPSocket.readLine(socket),
      let reply = try? JSONDecoder().decode(MeshPairing.Reply.self, from: line)
    else {
      throw Failure(description: "\(destination) did not answer the pairing")
    }
    if let error = reply.error {
      throw Failure(description: "\(destination) refused the pairing: \(error)")
    }
    guard reply.answers(request, code: code) else {
      throw Failure(description: "The answer of \(destination) is not signed with the code: not trusting it")
    }
    if !reply.hostKeys.isEmpty {
      try knownHosts.trust(pattern: endpoint.pattern, keys: reply.hostKeys)
    }
    for userKey in reply.keys {
      try authorize(userKey)
    }
    return reply
  }
}
