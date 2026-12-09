import CoreGraphics
import Foundation

/// A pane of the shown Herdr tab, in the order `herdr-app ls` lists them, with its terminal's size in cells.
public struct HerdrPaneSize: Equatable, Sendable {
  public var pane: String
  public var cols: Int
  public var rows: Int

  public init(pane: String, cols: Int, rows: Int) {
    self.pane = pane
    self.cols = cols
    self.rows = rows
  }
}

/// How Herdr draws a terminal pane: its cell size, the padding around its grid and the gap between panes, in points.
public struct HerdrCellMetrics: Equatable, Sendable {
  public var cellWidth: Double
  public var cellHeight: Double
  public var paddingX: Double
  public var paddingY: Double
  public var gap: Double

  public init(cellWidth: Double, cellHeight: Double, paddingX: Double, paddingY: Double, gap: Double) {
    self.cellWidth = cellWidth
    self.cellHeight = cellHeight
    self.paddingX = paddingX
    self.paddingY = paddingY
    self.gap = gap
  }
}

/// Where the panes of the shown Herdr tab are on screen, which Herdr does not tell: rebuilt from the size of each
/// pane's terminal, the panes side by side sharing their rows and those stacked sharing their columns, then anchored at
/// the bottom right of the window, the sidebar and tab bar being on its left and top.
public enum HerdrPaneGeometry {
  /// Most panes a tab can have for the split to be guessed: the guesses grow fast with them.
  public static let maxPanes = 8

  private indirect enum Node {
    case leaf(String, CGSize)
    case row([Node])
    case column([Node])

    var size: CGSize {
      switch self {
      case .leaf(_, let size):
        return size
      case .row(let children):
        return children.dropFirst().reduce(children[0].size) {
          CGSize(width: $0.width + $1.size.width, height: max($0.height, $1.size.height))
        }
      case .column(let children):
        return children.dropFirst().reduce(children[0].size) {
          CGSize(width: max($0.width, $1.size.width), height: $0.height + $1.size.height)
        }
      }
    }
  }

  /// Returns the rect of each pane by id, in global coordinates with the origin at the top left of the main screen,
  /// the panes filling a box whose bottom right is `anchor` and that fits in `window`. Nil when no split of the
  /// panes, kept in their order, fits.
  public static func rects(
    of panes: [HerdrPaneSize], metrics: HerdrCellMetrics, window: CGRect, anchor: CGPoint
  ) -> [String: CGRect]? {
    guard !panes.isEmpty, panes.count <= maxPanes else {
      return nil
    }
    let leaves = panes.map { pane in
      Node.leaf(
        pane.pane,
        CGSize(
          width: (Double(pane.cols) + 0.5) * metrics.cellWidth + 2 * metrics.paddingX + metrics.gap,
          height: (Double(pane.rows) + 0.5) * metrics.cellHeight + 2 * metrics.paddingY + metrics.gap))
    }
    let tolerance = CGSize(width: metrics.cellWidth * 1.5, height: metrics.cellHeight * 1.5)
    let fitting = trees(leaves[...], tolerance: tolerance).filter {
      $0.size.width <= window.width + tolerance.width && $0.size.height <= window.height + tolerance.height
    }
    guard let tree = fitting.first else {
      return nil
    }
    let size = tree.size
    var rects: [String: CGRect] = [:]
    place(
      tree, in: CGRect(x: anchor.x - size.width, y: anchor.y - size.height, width: size.width, height: size.height),
      into: &rects)
    return rects
  }

  /// Returns the pane of `rects` holding `point`, nil when none does.
  public static func pane(at point: CGPoint, in rects: [String: CGRect]) -> String? {
    return rects.first { $0.value.contains(point) }?.key
  }

  /// Every split of `leaves`, kept in order, whose sides line up within `tolerance`: the panes side by side the same
  /// height, those stacked the same width.
  private static func trees(_ leaves: ArraySlice<Node>, tolerance: CGSize) -> [Node] {
    guard leaves.count > 1 else {
      return Array(leaves)
    }
    var found: [Node] = []
    for split in (leaves.startIndex + 1)..<leaves.endIndex {
      for first in trees(leaves[..<split], tolerance: tolerance) {
        for rest in trees(leaves[split...], tolerance: tolerance) {
          let (a, b) = (first.size, rest.size)
          if abs(a.height - b.height) <= tolerance.height {
            found.append(.row(children(of: first, row: true) + children(of: rest, row: true)))
          }
          if abs(a.width - b.width) <= tolerance.width {
            found.append(.column(children(of: first, row: false) + children(of: rest, row: false)))
          }
        }
      }
    }
    return found
  }

  /// The children of `node` when it splits the same way as its parent, which then takes them, else `node`.
  private static func children(of node: Node, row: Bool) -> [Node] {
    switch node {
    case .row(let children) where row:
      return children
    case .column(let children) where !row:
      return children
    default:
      return [node]
    }
  }

  /// Places `node` in `box`, its children sharing it in proportion to their size.
  private static func place(_ node: Node, in box: CGRect, into rects: inout [String: CGRect]) {
    switch node {
    case .leaf(let pane, _):
      rects[pane] = box
    case .row(let children):
      let total = children.reduce(0) { $0 + $1.size.width }
      var x = box.minX
      for child in children {
        let width = box.width * child.size.width / total
        place(child, in: CGRect(x: x, y: box.minY, width: width, height: box.height), into: &rects)
        x += width
      }
    case .column(let children):
      let total = children.reduce(0) { $0 + $1.size.height }
      var y = box.minY
      for child in children {
        let height = box.height * child.size.height / total
        place(child, in: CGRect(x: box.minX, y: y, width: box.width, height: height), into: &rects)
        y += height
      }
    }
  }
}
