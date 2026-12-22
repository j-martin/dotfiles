import Foundation

/// A machine of Herdr (`hc machine ls --json`), or one `HerdrMachines` removed and keeps to add it back.
public struct HerdrMachine: Codable, Equatable, Sendable {
  /// What Herdr calls it, e.g. `box`.
  public var name: String
  /// How ssh reaches it, e.g. `jm@localhost:2222`, or the command reaching it when `via`.
  public var target: String
  /// Whether `target` is a command (`hc machine add --via`) rather than an ssh target.
  public var via: Bool?
  /// The hc session there, its default when nil.
  public var session: String?
  /// Herdr's state of it, e.g. `connected` or `unreachable`; nil for a machine removed.
  public var state: String?
  /// Whether Herdr marks it short-lived (`--temp`), never offered.
  public var temporary: Bool?
  /// Its host name, as it tells Herdr, e.g. `box`.
  public var host: String?
  /// Whether `HerdrMeshSync` removed it for being out of the mesh, to add it back once in it again.
  public var automatic: Bool?

  /// Returns a machine.
  public init(
    name: String, target: String, via: Bool? = nil, session: String? = nil, state: String? = nil,
    temporary: Bool? = nil, host: String? = nil, automatic: Bool? = nil
  ) {
    self.name = name
    self.target = target
    self.via = via
    self.session = session
    self.state = state
    self.temporary = temporary
    self.host = host
    self.automatic = automatic
  }

  /// The arguments of `hc machine add` adding it back.
  public var addArguments: [String] {
    var arguments = ["machine", "add", "--name", name]
    if let session {
      arguments += ["--session", session]
    }
    return arguments + (via == true ? ["--via", target] : [HerdrMachines.plain(target)])
  }

  /// Returns it as kept once removed, by `HerdrMeshSync` when `automatic`: how to reach it, not its state.
  func forgotten(automatic: Bool) -> HerdrMachine {
    return HerdrMachine(
      name: name, target: target, via: via, session: session, host: host, automatic: automatic ? true : nil)
  }
}

/// The Herdr machines to add or remove (`daemon mesh herdr`): those added, those removed here, kept to add them back
/// (their terminals keep running there), and the machines of the mesh reached through their tunnels open here.
public struct HerdrMachines {
  /// A machine offered, as it is now.
  public enum Row: Equatable {
    /// Added to Herdr: removing it keeps it to add it back.
    case added(HerdrMachine)
    /// Removed here: adding it back with how it was reached.
    case forgotten(HerdrMachine)
    /// A machine of the mesh never added, reached through its tunnel open here: `name` and its ssh `target`.
    case mesh(name: String, target: String)

    /// Its name in Herdr.
    public var name: String {
      switch self {
      case .added(let machine), .forgotten(let machine): return machine.name
      case .mesh(let name, _): return name
      }
    }

    /// Its state, e.g. `connected`, `removed` or `not added`.
    public var state: String {
      switch self {
      case .added(let machine): return machine.state ?? "added"
      case .forgotten: return "removed"
      case .mesh: return "not added"
      }
    }

    /// How it is reached.
    public var target: String {
      switch self {
      case .added(let machine), .forgotten(let machine): return machine.target
      case .mesh(_, let target): return target
      }
    }
  }

  /// The document of the removed machines in `NailgunStore`.
  static let document = "herdr-forgotten-machines"
  /// The document of the names of the machines seen in the mesh, to know a Herdr machine of it once out of it.
  static let meshDocument = "herdr-mesh-machines"
  /// The JSON Lines file the shell's `_herdr_machine_toggle` kept them in, imported once.
  public static let legacyPath = Paths.expand("~/.local/share/herdr/forgotten-machines.jsonl")

  private let storePath: String
  private let legacyPath: String
  private let hc: ([String]) throws -> Data

  /// Returns the machines kept in the store at `storePath`, Herdr reached by running `hc` with its arguments.
  public init(
    storePath: String = NailgunStore.defaultPath, legacyPath: String = Self.legacyPath,
    hc: @escaping ([String]) throws -> Data = { try Shell.run("hc", $0) }
  ) {
    self.storePath = storePath
    self.legacyPath = legacyPath
    self.hc = hc
  }

  /// Returns the machines added to Herdr, the short-lived ones left out.
  public func added() throws -> [HerdrMachine] {
    struct Listing: Decodable {
      var machines: [HerdrMachine]
    }
    let listing = try JSONDecoder().decode(Listing.self, from: try hc(["machine", "ls", "--json"]))
    return listing.machines.filter { $0.temporary != true }
  }

  /// Returns the machines removed here, kept to add them back.
  public func forgotten() throws -> [HerdrMachine] {
    let store = try NailgunStore(path: storePath)
    if let machines = store.read(Self.document, as: [HerdrMachine].self) {
      return machines
    }
    guard let text = try? String(contentsOfFile: legacyPath, encoding: .utf8) else {
      return []
    }
    let machines = text.split(separator: "\n").compactMap {
      try? JSONDecoder().decode(HerdrMachine.self, from: Data($0.utf8))
    }
    try store.write(Self.document, machines)
    try? FileManager.default.moveItem(atPath: legacyPath, toPath: legacyPath + ".migrated")
    return machines
  }

  /// Returns the names of the machines seen in the mesh.
  public func meshNames() throws -> Set<String> {
    return Set(try NailgunStore(path: storePath).read(Self.meshDocument, as: [String].self) ?? [])
  }

  /// Records `names` as machines seen in the mesh.
  func addMeshNames(_ names: some Sequence<String>) throws {
    let known = try meshNames()
    let all = known.union(names)
    if all != known {
      try NailgunStore(path: storePath).write(Self.meshDocument, all.sorted())
    }
  }

  private func setForgotten(_ machines: [HerdrMachine]) throws {
    try NailgunStore(path: storePath).write(Self.document, machines)
  }

  /// Returns the rows to offer: the machines `added`, then those `forgotten` not added again, then the machines of the
  /// mesh `reach` names (machine to ssh target) that neither holds by name or target.
  public static func rows(added: [HerdrMachine], forgotten: [HerdrMachine], reach: [String: String]) -> [Row] {
    var rows = added.map(Row.added)
    rows += forgotten.filter { machine in !added.contains { $0.name == machine.name } }.map(Row.forgotten)
    for (name, target) in reach.sorted(by: { $0.key < $1.key })
    where !rows.contains(where: { $0.name == name || plain($0.target) == plain(target) }) {
      rows.append(.mesh(name: name, target: target))
    }
    return rows
  }

  /// Removes the unreachable machines, kept to add them back, and returns their names.
  public func removeUnreachable() throws -> [String] {
    let unreachable = try added().filter { $0.state == "unreachable" }
    for machine in unreachable {
      try remove(machine)
    }
    return unreachable.map(\.name)
  }

  /// Returns the rows to offer, see `rows(added:forgotten:reach:)`.
  public func rows(reach: [String: String]) throws -> [Row] {
    return Self.rows(added: try added(), forgotten: try forgotten(), reach: reach)
  }

  /// Deletes the machine of `row`: removed from Herdr when added (its terminals keep running there) and no longer kept
  /// to add it back, a machine of the mesh then added again by `HerdrMeshSync` while its tunnel opens here; returns
  /// what was done.
  public func delete(_ row: Row) throws -> String {
    try setForgotten(try forgotten().filter { $0.name != row.name })
    if case .added(let machine) = row {
      _ = try hc(["machine", "rm", machine.name])
      return "Deleted the machine \(machine.name): its terminals keep running there."
    }
    return "Deleted the machine \(row.name)."
  }

  /// Adds the machine of `row` to Herdr, or removes it when added, and returns what was done.
  public func toggle(_ row: Row) throws -> String {
    switch row {
    case .added(let machine):
      try remove(machine)
      return "Removed the machine \(machine.name): its terminals keep running there. Pick it again to add it back."
    case .forgotten(let machine):
      try addBack(machine)
      return "Added the machine \(machine.name) back."
    case .mesh(let name, let target):
      try addMesh(name: name, target: target)
      return "Added the machine \(name), reached at \(target)."
    }
  }

  /// Removes `machine` from Herdr, kept to add it back, by itself once in the mesh again when `automatic`.
  func remove(_ machine: HerdrMachine, automatic: Bool = false) throws {
    try setForgotten(
      try forgotten().filter { $0.name != machine.name } + [machine.forgotten(automatic: automatic)])
    _ = try hc(["machine", "rm", machine.name])
  }

  /// Adds the machine of the mesh `name`, reached at `target`, to Herdr, no longer kept as removed.
  func addMesh(name: String, target: String) throws {
    _ = try hc(HerdrMachine(name: name, target: target).addArguments + ["--install"])
    try setForgotten(try forgotten().filter { $0.name != name })
  }

  /// Returns `target` without the `ssh://` Herdr lists it with, e.g. `jm@localhost:2222`.
  static func plain(_ target: String) -> String {
    return target.hasPrefix("ssh://") ? String(target.dropFirst("ssh://".count)) : target
  }

  /// Adds `machine`, one removed, back to Herdr.
  func addBack(_ machine: HerdrMachine) throws {
    _ = try hc(machine.addArguments + ["--install"])
    try setForgotten(try forgotten().filter { $0.name != machine.name })
  }

  /// Returns the Herdr state of each machine of the mesh Herdr has, or `HerdrMeshSync` removed, by name, e.g. `in
  /// Herdr` or `removed from Herdr while unreachable`; `isMesh` tells whether a Herdr machine is of the mesh.
  public func states(isMesh: (HerdrMachine) -> Bool) throws -> [String: String] {
    var states: [String: String] = [:]
    for machine in try forgotten() where machine.automatic == true {
      states[machine.name] = "removed from Herdr while unreachable"
    }
    for machine in try added() where isMesh(machine) {
      states[machine.name] = machine.state.map { $0 == "connected" ? "in Herdr" : "in Herdr, \($0)" } ?? "in Herdr"
    }
    return states
  }

  /// Returns the rows as aligned lines for a picker: name, state and target.
  public static func lines(_ rows: [Row]) -> [String] {
    let nameWidth = rows.map(\.name.count).max() ?? 0
    let stateWidth = rows.map(\.state.count).max() ?? 0
    return rows.map {
      $0.name.padding(toLength: nameWidth, withPad: " ", startingAt: 0) + "  "
        + $0.state.padding(toLength: stateWidth, withPad: " ", startingAt: 0) + "  " + $0.target
    }
  }
}
