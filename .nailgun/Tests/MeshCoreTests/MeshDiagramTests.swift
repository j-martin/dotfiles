import Foundation
import MeshCore
import Testing

struct MeshDiagramTests {
  @Test func placesThisMachineInTheMiddleAndTheOthersAroundItFromTheTop() {
    let status = MeshStatus(
      name: "phone", links: ["mac"], machines: ["phone": ["mac"], "mac": ["phone", "box"], "box": ["mac"]],
      down: [:])
    let graph = MeshDiagram(status: status, unreachable: ["pi"])
    #expect(graph.nodes.map(\.name) == ["phone", "box", "mac", "pi"])
    #expect(graph.nodes.map(\.state) == [.here, .reachable, .linked, .unreachable])
    #expect(graph.nodes[0].x == 0 && graph.nodes[0].y == 0)
    #expect(abs(graph.nodes[1].x) < 1e-9 && abs(graph.nodes[1].y + 1) < 1e-9)
    #expect(graph.nodes.dropFirst().allSatisfy { abs($0.x * $0.x + $0.y * $0.y - 1) < 1e-9 })
  }

  @Test func drawsEachLinkOnceAndMarksThisMachinesOwn() {
    let status = MeshStatus(
      name: "phone", links: ["mac"], machines: ["mac": ["phone", "box"], "box": ["mac", "gone"]], down: [:])
    let graph = MeshDiagram(status: status)
    #expect(
      graph.edges == [
        MeshDiagram.Edge(from: "box", to: "mac", isHere: false),
        MeshDiagram.Edge(from: "mac", to: "phone", isHere: true),
      ])
  }

  @Test func aMachineAloneHasNoLink() {
    let graph = MeshDiagram(status: MeshStatus(name: "phone", links: [], machines: [:], down: [:]))
    #expect(graph.nodes.map(\.name) == ["phone"])
    #expect(graph.edges.isEmpty)
  }
}
