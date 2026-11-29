import CoreGraphics

/// Where the alerts go: centered at the top of the screen, just under the menu bar and the notch, stacked downward.
public enum AlertLayout {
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
}
