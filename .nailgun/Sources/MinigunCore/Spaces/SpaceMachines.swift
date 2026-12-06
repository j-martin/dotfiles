import Foundation

/// A space of another machine, from its `space list --json`.
public struct MachineSpace: Codable, Equatable, Sendable {
  public var path: String
  public var folder: String
  public var name: String
  public var kind: SpaceKind
  public var ticket: String?

  public init(path: String, folder: String, name: String, kind: SpaceKind = .task, ticket: String? = nil) {
    self.path = path
    self.folder = folder
    self.name = name
    self.kind = kind
    self.ticket = ticket
  }
}

/// The spaces of the other machines `hc` reaches (`hc machine ls`), each running `space` there through
/// `hc exec --on <machine>`: `nailgun space` on a Mac, else `minigun space`.
public struct SpaceMachines: Sendable {
  /// Puts `~/bin` on `PATH`, which `hc exec` lacks, then runs `nailgun space`, else `minigun space`.
  public static let spaceScript =
    #"PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1 && nailgun space list > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec minigun space "$@""#
  /// Seconds a listing gets before its machine counts as unreachable.
  public static let listTimeout = 20

  struct Listing: Decodable {
    struct Machine: Decodable {
      var name: String
      var state: String?
    }

    var machines: [Machine]
  }

  private let hc: @Sendable ([String]) throws -> Data

  /// Returns the machines helper, `hc` running `hc` with its arguments.
  public init(hc: @escaping @Sendable ([String]) throws -> Data = { try Shell.run("hc", $0) }) {
    self.hc = hc
  }

  /// Returns the names of the machines connected now; none without `hc`.
  public func connected() -> [String] {
    guard let data = try? hc(["machine", "ls", "--json"]),
      let listing = try? JSONDecoder().decode(Listing.self, from: data)
    else {
      return []
    }
    return listing.machines.filter { $0.state == "connected" }.map(\.name)
  }

  /// Runs `space <arguments>` on `machine`, returning what it printed.
  @discardableResult
  public func run(on machine: String, _ arguments: [String], timeout: Int) throws -> Data {
    return try hc(
      ["exec", "--on", machine, "--timeout", String(timeout), "--", "sh", "-c", Self.spaceScript, "space"] + arguments)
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
