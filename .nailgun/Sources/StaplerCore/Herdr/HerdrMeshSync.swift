import Foundation

/// Keeps the Herdr machines of the mesh to those it reaches: a machine of the mesh whose tunnel opens here is always
/// added, even after being removed by hand; one Herdr has is removed once out of the mesh for `unreachableSeconds`,
/// then added back once in it again. `MeshNode` checks it as the links change and with each try to link, from one queue.
public final class HerdrMeshSync: @unchecked Sendable {
  /// How long a machine stays out of the mesh before it leaves Herdr, so a link starting again does not remove it.
  public static let unreachableSeconds: TimeInterval = 20
  private let machines: HerdrMachines
  private let knownHosts: SSHKnownHosts
  private let log: (String) -> Void
  private var unreachableSince: [String: Date] = [:]

  /// Returns the sync of `machines`, telling what it does with `log`.
  public init(
    machines: HerdrMachines = HerdrMachines(), knownHosts: SSHKnownHosts = SSHKnownHosts(),
    log: @escaping (String) -> Void
  ) {
    self.machines = machines
    self.knownHosts = knownHosts
    self.log = log
  }

  /// Returns whether the Herdr `machine` is a machine of the mesh of `status`, or one `seen` in it: by name, or by its
  /// host as a host down names it.
  public static func isMesh(_ machine: HerdrMachine, status: MeshStatus, seen: Set<String> = []) -> Bool {
    if status.machines[machine.name] != nil || seen.contains(machine.name) {
      return true
    }
    guard let host = machine.host.map(short) else {
      return false
    }
    return status.machines[host] != nil || status.down.keys.contains { short($0) == host }
  }

  /// Returns whether the Herdr `machine` is in the mesh of `status`: by name, or by its host, the mesh naming the
  /// machine after it, e.g. once its setting no longer names it.
  public static func isReachable(_ machine: HerdrMachine, status: MeshStatus) -> Bool {
    return status.machines[machine.name] != nil || machine.host.map { status.machines[short($0)] != nil } == true
  }

  /// Returns the host `name` before its first `.`, e.g. `box` for `box.local`.
  static func short(_ name: String) -> String {
    return name.split(separator: ".").first.map(String.init) ?? name
  }

  /// Removes the Herdr machines out of the mesh of `status` long enough, adds back those it removed once in it, and
  /// adds the machines of `reach` (machine to ssh target, see `MeshStatus.reach`) Herdr lacks, the `hostKeys` of their
  /// targets trusted first.
  public func check(
    _ status: MeshStatus, reach: [String: String] = [:], hostKeys: [String: String] = [:], now: Date = Date()
  ) throws {
    for (target, key) in hostKeys.sorted(by: { $0.key < $1.key }) where try knownHosts.trust(target: target, key: key) {
      log("Trusted the host key of the mesh ssh server at \(target)")
    }
    try machines.addMeshNames(status.machines.keys.filter { $0 != status.name })
    let seen = try machines.meshNames()
    let reachable = Set(status.machines.keys)
    let added = try machines.added().filter { Self.isMesh($0, status: status, seen: seen) }
    for machine in added {
      if Self.isReachable(machine, status: status) {
        unreachableSince[machine.name] = nil
        continue
      }
      let since = unreachableSince[machine.name] ?? now
      unreachableSince[machine.name] = since
      if now.timeIntervalSince(since) >= Self.unreachableSeconds {
        try machines.remove(machine, automatic: true)
        unreachableSince[machine.name] = nil
        log("Removed the machine \(machine.name) from Herdr: out of the mesh")
      }
    }
    let forgotten = try machines.forgotten()
    for machine in forgotten
    where machine.automatic == true && Self.isReachable(machine, status: status) && reach[machine.name] == nil {
      do {
        try machines.addBack(machine)
        log("Added the machine \(machine.name) back to Herdr: in the mesh again")
      } catch {
        log("Could not add the machine \(machine.name) back to Herdr: \(error)")
      }
    }
    let all = reach.isEmpty ? [] : try machines.added()
    for (name, target) in reach.sorted(by: { $0.key < $1.key })
    where reachable.contains(name)
      && !all.contains(where: { $0.name == name || HerdrMachines.plain($0.target) == target })
    {
      do {
        try machines.addMesh(name: name, target: target)
        log("Added the machine \(name) to Herdr, reached at \(target)")
      } catch {
        log("Could not add the machine \(name) to Herdr: \(error)")
      }
    }
  }
}
