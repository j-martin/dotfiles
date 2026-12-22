import Foundation

/// Keeps the Herdr machines of the mesh to those it reaches: one Herdr has is removed once out of the mesh for
/// `unreachableSeconds`, then added back once in it again. A machine Herdr never had, or that was removed by hand, is
/// left alone. Call it from one queue.
public final class HerdrMeshSync {
  /// How long a machine stays out of the mesh before it leaves Herdr, so a link starting again does not remove it.
  public static let unreachableSeconds: TimeInterval = 60
  /// How often the daemon checks, besides when the links change.
  public static let checkSeconds: TimeInterval = 30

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

  /// Removes the Herdr machines out of the mesh of `status` long enough, and adds back those it removed once in it.
  public func check(_ status: MeshStatus, now: Date = Date()) throws {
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
    for machine in try machines.forgotten() where machine.automatic == true && reachable.contains(machine.name) {
      do {
        try machines.addBack(machine)
        log("Added the machine \(machine.name) back to Herdr: in the mesh again")
      } catch {
        log("Could not add the machine \(machine.name) back to Herdr: \(error)")
      }
    }
  }
}
