import MeshCore
import SwiftUI

/// The mesh as a node graph: this device in the middle, the other machines around it, a line for each link, this
/// device's own in the accent color, the machines not reachable dimmed.
struct MeshDiagramView: View {
  let diagram: MeshDiagram

  /// The room a machine's dot and name take, so they stay inside the view.
  private let inset = CGSize(width: 56, height: 28)

  var body: some View {
    GeometryReader { geometry in
      let place = placer(geometry.size)
      let points = Dictionary(uniqueKeysWithValues: diagram.nodes.map { ($0.name, place($0)) })
      ZStack {
        ForEach(diagram.edges, id: \.self) { edge in
          if let from = points[edge.from], let to = points[edge.to] {
            Path { path in
              path.move(to: from)
              path.addLine(to: to)
            }
            .stroke(edge.isHere ? Color.accentColor : Color.secondary, lineWidth: edge.isHere ? 2 : 1)
          }
        }
        ForEach(diagram.nodes, id: \.name) { node in
          VStack(spacing: 4) {
            Circle()
              .fill(color(node.state))
              .overlay {
                if node.state == .unreachable {
                  Circle().strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                }
              }
              .frame(width: node.state == .here ? 18 : 14, height: node.state == .here ? 18 : 14)
            Text(node.name)
              .font(.caption)
              .lineLimit(1)
              .foregroundStyle(node.state == .unreachable ? .secondary : .primary)
          }
          .fixedSize()
          // The dot, not the name under it, sits on the point.
          .position(x: points[node.name]?.x ?? 0, y: (points[node.name]?.y ?? 0) + 10)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(node.name), \(label(node.state))")
        }
      }
    }
    .frame(height: 240)
  }

  /// Returns where a node goes in a view of `size`, its square from -1 to 1 scaled to fit inside the insets.
  private func placer(_ size: CGSize) -> (MeshDiagram.Node) -> CGPoint {
    let radius = max(0, min(size.width / 2 - inset.width, size.height / 2 - inset.height))
    return { node in
      CGPoint(x: size.width / 2 + node.x * radius, y: size.height / 2 + node.y * radius)
    }
  }

  private func color(_ state: MeshDiagram.State) -> Color {
    switch state {
    case .here: return .accentColor
    case .linked: return .green
    case .reachable: return .teal
    case .unreachable: return .clear
    }
  }

  private func label(_ state: MeshDiagram.State) -> String {
    switch state {
    case .here: return "this device"
    case .linked: return "linked"
    case .reachable: return "reached through another machine"
    case .unreachable: return "not reachable"
    }
  }
}
