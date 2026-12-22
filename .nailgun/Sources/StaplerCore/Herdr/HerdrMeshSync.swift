import Foundation

/// Keeps the Herdr machines of the mesh to those it reaches: a machine of the mesh whose tunnel opens here is added,
/// one Herdr has is removed once out of the mesh for `unreachableSeconds`, then added back once in it again. A machine
/// removed by hand is left alone. `MeshNode` checks it as the links change and with each try to link, from one queue.
public final class HerdrMeshSync: @unchecked Sendable {
  /// How long a machine stays out of the mesh before it leaves Herdr, so a link starting again does not remove it.
  public static let unreachableSeconds: TimeInterval = 60
  private let machines: HerdrMachines
  private let log: (String) -> Void
  /// The machines seen in the mesh, to know a Herdr machine of it once it is out of it.
  private var seen: Set<String> = []
  private var unreachableSince: [String: Date] = [:]

  /// Returns the sync of `machines`, telling what it does with `log`.
  public init(machines: HerdrMachines = HerdrMachines(), log: @escaping (String) -> Void) {
    self.machines = machines
    self.log = log
  }

  /// Returns whether the Herdr `machine` is a machine of the mesh of `status`, or one `seen` in it: by name, or by its
  /// host as a host down names it.
  public static func isMesh(_ machine: HerdrMachine, status: MeshStatus, seen: Set<String> = []) -> Bool {
    if status.machines[machine.name] != nil || seen.contains(machine.name) {
      return true
    }
    guard let host = machine.host?.split(separator: ".").first.map(String.init) else {
      return false
    }
    return status.down.keys.contains { ($0.split(separator: ".").first.map(String.init) ?? $0) == host }
  }

  /// Removes the Herdr machines out of the mesh of `status` long enough, adds back those it removed once in it, and
  /// adds the machines of `reach` (machine to ssh target, see `MeshStatus.reach`) neither added nor removed.
  public func check(_ status: MeshStatus, reach: [String: String] = [:], now: Date = Date()) throws {
    seen.formUnion(status.machines.keys)
    let reachable = Set(status.machines.keys)
    let added = try machines.added().filter { Self.isMesh($0, status: status, seen: seen) }
    for machine in added {
      if reachable.contains(machine.name) {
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
    for machine in forgotten where machine.automatic == true && reachable.contains(machine.name) {
      do {
        try machines.addBack(machine)
        log("Added the machine \(machine.name) back to Herdr: in the mesh again")
      } catch {
        log("Could not add the machine \(machine.name) back to Herdr: \(error)")
      }
    }
    let all = reach.isEmpty ? [] : try machines.added()
    for (name, target) in reach.sorted(by: { $0.key < $1.key })
    where reachable.contains(name) && !all.contains(where: { $0.name == name || $0.target == target })
      && !forgotten.contains(where: { $0.name == name })
    {
      do {
        _ = try machines.toggle(.mesh(name: name, target: target))
        log("Added the machine \(name) to Herdr, reached at \(target)")
      } catch {
        log("Could not add the machine \(name) to Herdr: \(error)")
      }
    }
  }
}
