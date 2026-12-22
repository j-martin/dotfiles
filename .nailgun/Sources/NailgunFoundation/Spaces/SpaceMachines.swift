import Foundation

/// A space of another machine, from its `space list --json`.
public struct MachineSpace: Codable, Equatable, Sendable {
  public var path: String
  public var directory: String
  public var name: String
  public var kind: SpaceKind
  public var ticket: String?

  public init(path: String, directory: String, name: String, kind: SpaceKind = .task, ticket: String? = nil) {
    self.path = path
    self.directory = directory
    self.name = name
    self.kind = kind
    self.ticket = ticket
  }

  private enum LegacyKeys: String, CodingKey {
    case folder
  }

  /// Decodes a space, its `directory` read from `folder` when an older `space` printed it.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    path = try container.decode(String.self, forKey: .path)
    directory =
      try container.decodeIfPresent(String.self, forKey: .directory)
      ?? decoder.container(keyedBy: LegacyKeys.self).decode(String.self, forKey: .folder)
    name = try container.decode(String.self, forKey: .name)
    kind = try container.decode(SpaceKind.self, forKey: .kind)
    ticket = try container.decodeIfPresent(String.self, forKey: .ticket)
  }
}

/// The spaces of the other machines `hc` reaches (`hc machine ls`), each running `space` there through
/// `hc exec --on <machine>`: `nailgun space` on a Mac, else `nailgun-core space`.
public struct SpaceMachines: Sendable {
  /// Puts `~/bin` on `PATH`, which `hc exec` lacks, then runs `nailgun space`, else `nailgun-core space`.
  public static let spaceScript =
    #"PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1 && nailgun space list > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@""#
  /// Seconds a listing gets before its machine counts as unreachable.
  public static let listTimeout = 20

  private let machines: @Sendable () throws -> [HcSocket.Machine]
  private let exec: @Sendable (String, [String], Int) throws -> Data

  /// Returns the machines helper: `machines` lists the machines added to Herdr core, `exec` runs a program on one with
  /// a timeout in seconds, both through Herdr core's socket by default.
  public init(
    machines: @escaping @Sendable () throws -> [HcSocket.Machine] = {
      HcSocket.isAvailable ? try HcSocket.machines() : []
    },
    exec: @escaping @Sendable (String, [String], Int) throws -> Data = { try HcSocket.exec(on: $0, $1, timeout: $2) }
  ) {
    self.machines = machines
    self.exec = exec
  }

  /// Returns the names of the machines connected now; none without Herdr core.
  public func connected() -> [String] {
    return ((try? machines()) ?? []).filter { $0.state == "connected" }.map(\.name)
  }

  /// Runs `space <arguments>` on `machine`, returning what it printed.
  @discardableResult
  public func run(on machine: String, _ arguments: [String], timeout: Int) throws -> Data {
    return try exec(machine, ["sh", "-c", Self.spaceScript, "space"] + arguments, timeout)
  }

  /// Returns the spaces of `machine`.
  public func spaces(on machine: String) throws -> [MachineSpace] {
    let data = try run(on: machine, ["list", "--json"], timeout: Self.listTimeout)
    return try JSONDecoder().decode([MachineSpace].self, from: data)
  }

  /// Returns the spaces of every connected machine, listed at once, nil for a machine that did not answer.
  public func all() -> [(machine: String, spaces: [MachineSpace]?)] {
    let machines = connected()
    let results = Results(count: machines.count)
    DispatchQueue.concurrentPerform(iterations: machines.count) { index in
      results.set(index, try? spaces(on: machines[index]))
    }
    return machines.enumerated().map { ($1, results.get($0)) }
  }

  /// The listings of the machines, filled from several threads.
  private final class Results: @unchecked Sendable {
    private var values: [[MachineSpace]?]
    private let lock = NSLock()

    init(count: Int) {
      values = Array(repeating: nil, count: count)
    }

    func set(_ index: Int, _ value: [MachineSpace]?) {
      lock.lock()
      defer { lock.unlock() }
      values[index] = value
    }

    func get(_ index: Int) -> [MachineSpace]? {
      lock.lock()
      defer { lock.unlock() }
      return values[index]
    }
  }
}
