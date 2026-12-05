import CoreGraphics

/// Where the alerts go: centered at the top of the screen, just under the menu bar and the notch, stacked downward,
/// or at its bottom, just above the Dock, stacked upward, out of the way of the text being typed.
public enum AlertLayout {
  /// The edge of the screen the alerts stack from.
  public enum Edge: Equatable, Sendable {
    case top
    case bottom
  }

  /// Returns the bottom-left origin of each alert of `sizes`, in order, on a screen of `frame` whose usable top is
  /// `visibleTop`, the bottom of the menu bar, and whose `safeTop` inset clears the notch, `gap` points apart.
  public static func origins(
    sizes: [CGSize], frame: CGRect, visibleTop: CGFloat, safeTop: CGFloat, gap: CGFloat
  ) -> [CGPoint] {
    var top = min(visibleTop, frame.maxY - safeTop) - gap
    return sizes.map { size in
      top -= size.height
      defer { top -= gap }
      return CGPoint(x: (frame.midX - size.width / 2).rounded(), y: top)
    }
  }

  /// Returns the bottom-left origin of each alert of `sizes`, in order, stacked upward from `visibleBottom`, the top
  /// of the Dock, `gap` points apart, centered on a screen of `frame`.
  public static func bottomOrigins(sizes: [CGSize], frame: CGRect, visibleBottom: CGFloat, gap: CGFloat)
    -> [CGPoint]
  {
    var bottom = visibleBottom + gap
    return sizes.map { size in
      defer { bottom += size.height + gap }
      return CGPoint(x: (frame.midX - size.width / 2).rounded(), y: bottom)
    }
  }

  /// Returns the edge away from the text cursor at `caretY` (screen coordinates, the origin at the bottom) on a
  /// screen of `frame`: the top when the cursor is in its lower half, else the bottom, also when it is unknown.
  public static func edge(awayFromCaretY caretY: CGFloat?, frame: CGRect) -> Edge {
    guard let caretY, caretY < frame.midY else {
      return .bottom
    }
    return .top
  }
}
