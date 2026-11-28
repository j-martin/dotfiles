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

  /// Returns the position after `current` among `positions`: the first one unless `current` is one of them, skipping
  /// the ones equal to `current`.
  public static func next(after current: [Double], in positions: [[Double]]) -> [Double] {
    guard let index = positions.firstIndex(where: { same($0, current) }) else {
      return positions[0]
    }
    for offset in 1...positions.count {
      let candidate = positions[(index + offset) % positions.count]
      if !same(candidate, current) {
        return candidate
      }
    }
    return positions[index]
  }

  /// Returns whether two unit rects are equal to a tenth.
  public static func same(_ lhs: [Double], _ rhs: [Double]) -> Bool {
    return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0 - $1) < 0.05 }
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
