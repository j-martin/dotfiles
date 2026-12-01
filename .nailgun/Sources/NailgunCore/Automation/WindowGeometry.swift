import CoreGraphics

/// Window positions as unit rects of their screen.
public enum WindowGeometry {
  /// Returns `unit`, `[x, y, w, h]` in fractions of `screen`, as a frame in the same coordinates as `screen`.
  public static func frame(unit: [Double], in screen: CGRect) -> CGRect {
    return CGRect(
      x: screen.minX + unit[0] * screen.width, y: screen.minY + unit[1] * screen.height,
      width: unit[2] * screen.width, height: unit[3] * screen.height
    ).integral
  }

  /// Returns `frame` as a unit rect of `screen`, each value rounded up to a tenth.
  public static func unit(of frame: CGRect, in screen: CGRect) -> [Double] {
    let values = [
      (frame.minX - screen.minX) / screen.width, (frame.minY - screen.minY) / screen.height,
      frame.width / screen.width, frame.height / screen.height,
    ]
    return values.map { (Double($0) * 10).rounded(.up) / 10 }
  }

  /// Returns whether `screen` is ultra wide, wider than twice its height.
  public static func isUltraWide(_ screen: CGRect) -> Bool {
    return screen.width / screen.height > 2
  }

  /// The position a press applied to a window, and the frame the app gave the window then, which may differ from the
  /// position's when the app snaps its size or has a minimum one.
  public struct AppliedPosition: Equatable {
    public let positions: [[Double]]
    public let index: Int
    public let frame: CGRect

    public init(positions: [[Double]], index: Int, frame: CGRect) {
      self.positions = positions
      self.index = index
      self.frame = frame
    }
  }

  /// Returns the index among `positions` of the one a window at `frame` is at on `screen`: the `applied` one while the
  /// window still has the frame it got then, else the one overlapping it most, by at least 80% of their union.
  public static func index(of frame: CGRect, among positions: [[Double]], in screen: CGRect, applied: AppliedPosition?)
    -> Int?
  {
    if let applied, applied.positions == positions, applied.index < positions.count, near(frame, applied.frame) {
      return applied.index
    }
    let overlaps = positions.map { overlap(frame, self.frame(unit: $0, in: screen)) }
    guard let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[best] >= 0.8 else {
      return nil
    }
    return best
  }

  /// Returns the index of the position after the one at `index` among `count`, the first one when none.
  public static func nextIndex(after index: Int?, count: Int) -> Int {
    guard let index else {
      return 0
    }
    return (index + 1) % count
  }

  /// Returns whether the frames are the same to a couple of pixels.
  private static func near(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
    let edges = [lhs.minX - rhs.minX, lhs.minY - rhs.minY, lhs.maxX - rhs.maxX, lhs.maxY - rhs.maxY]
    return edges.allSatisfy { abs($0) <= 2 }
  }

  /// Returns the area the frames share over the area they cover together.
  private static func overlap(_ lhs: CGRect, _ rhs: CGRect) -> Double {
    let shared = lhs.intersection(rhs)
    if shared.isNull {
      return 0
    }
    let sharedArea = shared.width * shared.height
    let union = lhs.width * lhs.height + rhs.width * rhs.height - sharedArea
    return union > 0 ? Double(sharedArea / union) : 0
  }

  /// Returns `frame` moved by one cell of a `columns` by `rows` grid of `screen` in direction `dx`, `dy`, kept inside
  /// the screen.
  public static func push(_ frame: CGRect, in screen: CGRect, dx: Int, dy: Int, columns: Int = 10, rows: Int = 4)
    -> CGRect
  {
    let cellWidth = screen.width / CGFloat(columns)
    let cellHeight = screen.height / CGFloat(rows)
    var moved = frame.offsetBy(dx: CGFloat(dx) * cellWidth, dy: CGFloat(dy) * cellHeight)
    moved.origin.x = min(max(moved.minX, screen.minX), screen.maxX - moved.width)
    moved.origin.y = min(max(moved.minY, screen.minY), screen.maxY - moved.height)
    return moved.integral
  }
}
