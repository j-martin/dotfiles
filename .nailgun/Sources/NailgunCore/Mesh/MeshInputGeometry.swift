import CoreGraphics
import Foundation
import NailgunFoundation

/// The displays of a Mac in its global coordinates (the main display's top left the origin, y growing down), for the
/// keyboard and mouse sharing: when a push of the pointer crosses an edge to the machine beyond it, where along that
/// edge, and where a pointer moved by the machine lending its mouse goes.
public struct MeshInputGeometry: Equatable, Sendable {
  public typealias Side = MeshInputSettings.Side

  /// Where a pointer moved from another machine goes.
  public enum Move: Equatable, Sendable {
    /// To this point, on a display.
    case to(CGPoint)
    /// Out through the edge toward the machine that lent the mouse, at this position along it (0 to 1): the pointer
    /// goes back there.
    case back(Double)
  }

  /// The corners of an edge within which a push does not cross, with `MeshInputSettings.blockCorners`.
  static let corner: CGFloat = 20

  public let displays: [CGRect]

  public init(displays: [CGRect]) {
    self.displays = displays.isEmpty ? [CGRect(x: 0, y: 0, width: 1440, height: 900)] : displays
  }

  /// The rectangle holding every display.
  public var union: CGRect {
    return displays.reduce(CGRect.null) { $0.union($1) }
  }

  /// Returns the display holding `point`, nil when it is on none.
  public func display(containing point: CGPoint) -> CGRect? {
    return displays.first { point.x >= $0.minX && point.x < $0.maxX && point.y >= $0.minY && point.y < $0.maxY }
  }

  /// Returns the display holding `point`, else the one closest to it.
  public func nearest(to point: CGPoint) -> CGRect {
    if let display = display(containing: point) {
      return display
    }
    return displays.min { distance($0, point) < distance($1, point) }!
  }

  /// Whether another display touches `display` beyond its `side` edge, at `point`'s height or width.
  public func hasNeighbor(of display: CGRect, side: Side, at point: CGPoint) -> Bool {
    let probe: CGPoint
    switch side {
    case .left: probe = CGPoint(x: display.minX - 1, y: point.y)
    case .right: probe = CGPoint(x: display.maxX, y: point.y)
    case .top: probe = CGPoint(x: point.x, y: display.minY - 1)
    case .bottom: probe = CGPoint(x: point.x, y: display.maxY)
    }
    return self.display(containing: probe) != nil
  }

  /// Returns where `point` is along the `side` edge of all the displays, from 0 (top or left) to 1.
  public func position(of point: CGPoint, side: Side) -> Double {
    let union = union
    let fraction =
      side.isVertical ? (point.y - union.minY) / max(union.height, 1) : (point.x - union.minX) / max(union.width, 1)
    return Double(min(max(fraction, 0), 1))
  }

  /// Returns the point at `position` (0 to 1) along the outermost `side` edge, `inset` points in.
  public func point(on side: Side, at position: Double, inset: CGFloat = 1) -> CGPoint {
    let union = union
    if side.isVertical {
      let y = union.minY + CGFloat(position) * (union.height - 1)
      let candidates = displays.filter { y >= $0.minY && y < $0.maxY }
      let list = candidates.isEmpty ? displays : candidates
      let display = side == .left ? list.min { $0.minX < $1.minX }! : list.max { $0.maxX < $1.maxX }!
      let x = side == .left ? display.minX + inset : display.maxX - 1 - inset
      return clamp(CGPoint(x: x, y: y), to: display)
    }
    let x = union.minX + CGFloat(position) * (union.width - 1)
    let candidates = displays.filter { x >= $0.minX && x < $0.maxX }
    let list = candidates.isEmpty ? displays : candidates
    let display = side == .top ? list.min { $0.minY < $1.minY }! : list.max { $0.maxY < $1.maxY }!
    let y = side == .top ? display.minY + inset : display.maxY - 1 - inset
    return clamp(CGPoint(x: x, y: y), to: display)
  }

  /// Returns the edge of its display the pointer at `point`, moved by `delta`, is pushed against, nil when none.
  public func pushed(at point: CGPoint, delta: CGVector) -> Side? {
    let display = nearest(to: point)
    let pushed: [Side: Bool] = [
      .left: delta.dx < 0 && point.x <= display.minX + 0.5,
      .right: delta.dx > 0 && point.x >= display.maxX - 1.5,
      .top: delta.dy < 0 && point.y <= display.minY + 0.5,
      .bottom: delta.dy > 0 && point.y >= display.maxY - 1.5,
    ]
    return Side.allCases.first { pushed[$0] == true }
  }

  /// Returns the side whose machine the pointer at `point`, moved by `delta`, is pushed to, nil when it stays: pushed
  /// against an edge of its display that has a neighbor in `neighbors` and no display beyond, out of its corners when
  /// `blockCorners`.
  public func crossing(
    at point: CGPoint, delta: CGVector, neighbors: Set<Side>, blockCorners: Bool
  ) -> Side? {
    let display = nearest(to: point)
    guard let side = pushed(at: point, delta: delta), neighbors.contains(side),
      !hasNeighbor(of: display, side: side, at: point)
    else {
      return nil
    }
    guard blockCorners else {
      return side
    }
    let clear =
      side.isVertical
      ? point.y >= display.minY + Self.corner && point.y <= display.maxY - 1 - Self.corner
      : point.x >= display.minX + Self.corner && point.x <= display.maxX - 1 - Self.corner
    return clear ? side : nil
  }

  /// Returns where the pointer at `point` goes, moved by `delta` by the machine beyond `back`: off the displays through
  /// that edge, with no button held and no display beyond, it goes back there; elsewhere it stays on the displays.
  public func move(from point: CGPoint, by delta: CGVector, back: Side, buttonsHeld: Bool) -> Move {
    let target = CGPoint(x: point.x + delta.dx, y: point.y + delta.dy)
    if display(containing: target) != nil {
      return .to(target)
    }
    let display = nearest(to: point)
    var exited: Side?
    if target.x < display.minX {
      exited = .left
    } else if target.x >= display.maxX {
      exited = .right
    }
    if exited == nil, target.y < display.minY {
      exited = .top
    } else if exited == nil, target.y >= display.maxY {
      exited = .bottom
    }
    if exited == back, !buttonsHeld, !hasNeighbor(of: display, side: back, at: point) {
      return .back(position(of: point, side: back))
    }
    return .to(clamp(target, to: display))
  }

  /// Returns `point` moved onto `display`.
  public func clamp(_ point: CGPoint, to display: CGRect) -> CGPoint {
    return CGPoint(
      x: min(max(point.x, display.minX), display.maxX - 1), y: min(max(point.y, display.minY), display.maxY - 1))
  }

  private func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
    let dx = max(rect.minX - point.x, 0, point.x - (rect.maxX - 1))
    let dy = max(rect.minY - point.y, 0, point.y - (rect.maxY - 1))
    return dx * dx + dy * dy
  }
}
