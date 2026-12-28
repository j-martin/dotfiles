import Foundation
import MeshCore

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

extension MeshPairInvite {
  /// Refuses `session` for `reason`.
  public static func refuse(_ session: MeshSession, _ reason: String) {
    session.reply(Answer.refused(reason).arguments)
  }

  /// Authorizes the keys `session` sent, once its user confirmed here, and replies what the side asking needs; returns
  /// how many keys were new.
  @discardableResult
  public static func accept(_ session: MeshSession, settings: MeshSettings?, pair: MeshPair = MeshPair()) throws -> Int
  {
    guard !session.arguments.isEmpty else {
      refuse(session, "no key sent")
      throw MeshPair.Failure(description: "\(session.from) sent no key")
    }
    do {
      let added = try session.arguments.reduce(0) { $0 + (try pair.authorize($1) ? 1 : 0) }
      let paired = Paired(
        name: pair.name, user: NSUserName(), keys: pair.userKeys(), hostKeys: pair.hostKeys(),
        addresses: MeshAddresses.own(settings))
      session.reply(Answer.paired(paired).arguments)
      return added
    } catch {
      refuse(session, "\(error)")
      throw error
    }
  }

  /// What pairing with a machine of the mesh did.
  public struct Joined {
    public var paired: Paired
    /// Where ssh reaches it with the key paired: an address answering ssh, else its `.mesh` alias through the
    /// tunnels.
    public var destination: String
    /// Whether `destination` is an address of its own, a host the mesh may link to.
    public var direct: Bool
  }

  /// Asks `machine` to pair through the node at `socketPath`, sending a key made for it and this user's keys, then
  /// trusts its host keys at each of its addresses, lets its user's keys come back, and picks the first of its
  /// addresses answering ssh, else its `.mesh` alias.
  public static func join(
    _ machine: String, pair: MeshPair = MeshPair(), socketPath: String = MeshSettings.socketPath
  ) throws -> Joined {
    let staged = SSHHostKey(host: machine)
    try SSHHostKey.create(at: staged.path, comment: "\(NSUserName())@\(SSHHostKey.shortHostName()) for \(machine)")
    guard
      let publicKey = (try? String(contentsOfFile: staged.path + ".pub", encoding: .utf8))?.trimmingCharacters(
        in: .whitespacesAndNewlines)
    else {
      throw MeshPair.Failure(description: "No public key at \(staged.path).pub")
    }
    let replies = try MeshCLI.request(
      event, arguments: [publicKey] + pair.userKeys(), to: machine, socketPath: socketPath,
      timeout: confirmSeconds + 10)
    guard let reply = replies.first(where: { $0.from == machine }), let answer = Answer(reply.arguments ?? []) else {
      throw MeshPair.Failure(description: "\(machine) did not answer: is its nailgun up to date, and its user there?")
    }
    let paired: Paired
    switch answer {
    case .refused(let reason):
      throw MeshPair.Failure(description: "\(machine) refused: \(reason)")
    case .paired(let value):
      paired = value
    }
    try staged.markCopied()
    for key in paired.keys {
      try pair.authorize(key)
    }
    var destination: String?
    for address in paired.addresses {
      guard
        let endpoint = MeshPair.Endpoint.parse(
          String(decoding: try Shell.run("ssh", ["-G", address]), as: UTF8.self))
      else {
        continue
      }
      if !paired.hostKeys.isEmpty {
        try pair.knownHosts.trust(pattern: endpoint.pattern, keys: paired.hostKeys)
      }
      if destination == nil, answersSSH(endpoint) {
        destination = address
      }
    }
    guard let destination else {
      return Joined(paired: paired, destination: MeshSSHConfig.alias(machine), direct: false)
    }
    if destination != machine {
      let key = SSHHostKey(host: destination)
      try MeshPair.copyKey(from: staged.path, to: key.path)
      try key.markCopied()
    }
    return Joined(paired: paired, destination: destination, direct: true)
  }

  private static func answersSSH(_ endpoint: MeshPair.Endpoint) -> Bool {
    guard let socket = try? TCPSocket.connected(host: endpoint.hostName, port: endpoint.port, timeout: 3) else {
      return false
    }
    close(socket)
    return true
  }
}
