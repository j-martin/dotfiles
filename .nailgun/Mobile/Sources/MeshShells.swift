import Foundation
import MeshCore

extension MeshClient {
  /// How long the machines have to tell their tunnels, and to accept the device's key.
  static let shellSeconds = 5.0

  /// The machines a shell may open on: the hosts the device links to, then every other machine of the mesh, sorted.
  var shellMachines: [String] {
    let direct = hosts.filter(\.isComplete).map(\.name)
    let others = status.machines.keys.filter { $0 != name && !direct.contains($0) }
    return Array(Set(direct + others)).sorted()
  }

  /// How often the agents are asked again while the app runs.
  static let agentsSeconds = 10.0

  /// Returns the agents running in Herdr on every machine of the mesh (`space.agents`), in the board's order.
  func fetchAgents() async -> [MeshAgent] {
    return await withCheckedContinuation { continuation in
      request("space.agents", arguments: [], to: nil, timeout: Self.shellSeconds) { replies in
        let agents = replies.flatMap { reply in reply.arguments.compactMap { MeshAgent.parse($0, machine: reply.from) }
        }
        continuation.resume(returning: MeshAgent.board(agents))
      }
    }
  }

  /// Returns the panes of `machine`'s Herdr window (`HerdrPanes.event`).
  func panes(of machine: String) async -> [HerdrPanes.Pane] {
    return await withCheckedContinuation { continuation in
      request(HerdrPanes.event, arguments: [], to: machine, timeout: Self.shellSeconds) { replies in
        let panes = replies.filter { $0.from == machine }.flatMap { reply in
          reply.arguments.compactMap { HerdrPanes.parse($0, machine: machine) }
        }
        continuation.resume(returning: panes)
      }
    }
  }

  /// Returns the last lines of the screen of `pane` (`HerdrPanes.readEvent`).
  func screen(of pane: HerdrPanes.Pane) async -> [String] {
    return await withCheckedContinuation { continuation in
      request(HerdrPanes.readEvent, arguments: [pane.terminal], to: pane.machine, timeout: Self.shellSeconds) {
        replies in
        continuation.resume(returning: replies.first { $0.from == pane.machine }?.arguments ?? ["No answer"])
      }
    }
  }

  /// Finds the way to `machine`: a host the device links to, else the tunnel it opens on a machine reached the same
  /// way, each machine reached through a tunnel asked first to accept the device's key from it
  /// (`mesh.authorize`). Calls `done` with the hops, else why there is none.
  func shellHops(to machine: String, done: @escaping @MainActor (Result<[SSHShell.Hop], MeshShellFailure>) -> Void) {
    if let host = directHop(machine) {
      done(.success([host]))
      return
    }
    request(MeshRouter.accessEvent, arguments: [], to: nil, timeout: Self.shellSeconds) { replies in
      let messages = replies.map { MeshMessage(kind: .reply, from: $0.from, arguments: $0.arguments) }
      let routes = MeshStatus.routes(from: messages)
      var hops: [SSHShell.Hop] = []
      var current = machine
      while self.directHop(current) == nil {
        guard let route = routes[current], hops.count < 8 else {
          done(.failure(MeshShellFailure(description: "No way to reach \(current): no tunnel of it is open")))
          return
        }
        let endpoint = "\(current).mesh"
        if let key = route.hostKey {
          self.knownHosts.pair([key], for: endpoint)
        }
        hops.insert(
          SSHShell.Hop(
            name: current, address: "127.0.0.1", port: route.port, user: route.user ?? "jm", endpoint: endpoint),
          at: 0)
        current = route.hub
      }
      guard let first = self.directHop(current), let publicKey = self.devicePublicKey else {
        done(.failure(MeshShellFailure(description: "This device has no key")))
        return
      }
      self.authorize(publicKey, on: hops.map(\.name)) { failure in
        if let failure {
          done(.failure(failure))
        } else {
          done(.success([first] + hops))
        }
      }
    }
  }

  /// Asks each of `machines` to accept `publicKey` from its tunnels, then calls `done` with the first failure.
  private func authorize(
    _ publicKey: String, on machines: [String], done: @escaping @MainActor (MeshShellFailure?) -> Void
  ) {
    guard let machine = machines.first else {
      done(nil)
      return
    }
    request("mesh.authorize", arguments: [publicKey], to: machine, timeout: Self.shellSeconds) { replies in
      guard let reply = replies.first(where: { $0.from == machine }) else {
        done(MeshShellFailure(description: "\(machine) did not answer: its nailgun may be too old to accept the key"))
        return
      }
      guard reply.arguments.first != "failed" else {
        done(MeshShellFailure(description: "\(machine) refused the key: \(reply.arguments.dropFirst().joined())"))
        return
      }
      self.authorize(publicKey, on: Array(machines.dropFirst()), done: done)
    }
  }

  /// The hop of the host named `machine` the device links to, at the address it links to.
  private func directHop(_ machine: String) -> SSHShell.Hop? {
    guard let host = hosts.first(where: { $0.name == machine && $0.isComplete }) else {
      return nil
    }
    let address = linkedAddress(of: host)
    return SSHShell.Hop(
      name: host.name, address: address, port: host.port, user: host.user, endpoint: host.endpoint(of: address))
  }
}
