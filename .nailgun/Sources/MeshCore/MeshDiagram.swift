import Foundation

/// The mesh as a node graph to draw (`MeshGraph` routes): this machine in the middle, the others on a circle around it, reachable first, each
/// link a line between two of them.
public struct MeshDiagram: Equatable, Sendable {
  /// How a machine stands from this one.
  public enum State: String, Equatable, Sendable {
    /// This machine.
    case here
    /// A machine this one has a link to.
    case linked
    /// A machine reached through others.
    case reachable
    /// A machine known but not reachable now.
    case unreachable
  }

  /// A machine, placed in a square from -1 to 1 on each axis, y pointing down.
  public struct Node: Equatable, Sendable {
    public var name: String
    public var state: State
    public var x: Double
    public var y: Double
  }

  /// A link between two machines, named in order.
  public struct Edge: Equatable, Hashable, Sendable {
    public var from: String
    public var to: String
    /// Whether it is one of this machine's own links.
    public var isHere: Bool

    public init(from: String, to: String, isHere: Bool) {
      self.from = from
      self.to = to
      self.isHere = isHere
    }
  }

  public var nodes: [Node]
  public var edges: [Edge]

  /// Returns the graph of `status`, with the machines of `unreachable` (known, not reachable now) added unlinked.
  public init(status: MeshStatus, unreachable: [String] = []) {
    let here = status.name
    let linked = Set(status.links)
    let reachable = Set(status.machines.keys).union(linked).subtracting([here])
    let around =
      reachable.sorted()
      + Set(unreachable).subtracting(reachable).subtracting([here]).sorted()
    var nodes = [Node(name: here, state: .here, x: 0, y: 0)]
    for (index, name) in around.enumerated() {
      // From the top, clockwise; one machine alone sits above this one.
      let angle = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(around.count)
      let state: State =
        linked.contains(name) ? .linked : reachable.contains(name) ? .reachable : .unreachable
      nodes.append(Node(name: name, state: state, x: cos(angle), y: sin(angle)))
    }
    let names = Set(nodes.map(\.name))
    var links = status.machines
    links[here] = Array(Set(links[here] ?? []).union(status.links))
    var edges = Set<Edge>()
    for (machine, peers) in links {
      for peer in peers where peer != machine && names.contains(machine) && names.contains(peer) {
        let (from, to) = machine < peer ? (machine, peer) : (peer, machine)
        edges.insert(Edge(from: from, to: to, isHere: from == here || to == here))
      }
    }
    self.nodes = nodes
    self.edges = edges.sorted { ($0.from, $0.to) < ($1.from, $1.to) }
  }
}
