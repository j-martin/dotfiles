import CoreGraphics
import Foundation

/// Where the picker shows the preview of its highlighted row, an overlay beside it.
public enum PreviewPlacement {
  /// Returns the widest content the overlay can show right of the `picker` frame, up to `maxWidth`, so it stays
  /// within `screen`, e.g. to wrap a text to.
  public static func maxContentWidth(
    picker: CGRect, screen: CGRect, maxWidth: CGFloat, padding: CGFloat, gap: CGFloat
  ) -> CGFloat {
    return max(0, min(maxWidth, screen.maxX - picker.maxX - gap - 2 * padding))
  }

  /// Returns the frame of the overlay showing an image of `imageSize` right of the `picker` frame, nil for an empty
  /// image or no room: the image scaled down to fit `maxImageSize` and the `screen` right of the picker, plus
  /// `padding` around it, `gap` away from the picker and vertically centered on it. Frames use AppKit's coordinates, y
  /// going up.
  public static func frame(
    picker: CGRect, imageSize: CGSize, screen: CGRect, maxImageSize: CGSize, padding: CGFloat, gap: CGFloat
  ) -> CGRect? {
    let x = picker.maxX + gap
    let maxWidth = maxContentWidth(
      picker: picker, screen: screen, maxWidth: maxImageSize.width, padding: padding, gap: gap)
    let maxHeight = min(maxImageSize.height, screen.height - 2 * padding)
    guard imageSize.width > 0, imageSize.height > 0, maxWidth >= 1, maxHeight >= 1 else {
      return nil
    }
    let scale = min(1, maxWidth / imageSize.width, maxHeight / imageSize.height)
    let width = (imageSize.width * scale).rounded(.down) + 2 * padding
    let height = (imageSize.height * scale).rounded(.down) + 2 * padding
    let y = min(max(screen.minY, (picker.midY - height / 2).rounded()), screen.maxY - height)
    return CGRect(x: x, y: y, width: width, height: height)
  }

  /// Returns the frames of the `header` overlay of content `header` plus `padding`, of the `preview` overlay, and of
  /// the details overlays of content `details` plus `padding`, stacked in that order `gap` apart beside the picker:
  /// the block's top aligned with the `picker`'s, moved up when its bottom would leave the `screen`. The overlays keep
  /// the preview's left edge, else start `gap` right of the picker.
  public static func stacked(
    header: CGSize? = nil, preview: CGRect?, details: [CGSize], picker: CGRect, screen: CGRect, padding: CGFloat,
    gap: CGFloat
  ) -> (header: CGRect?, preview: CGRect?, details: [CGRect]) {
    let headerHeight = header.map { $0.height + 2 * padding }
    let heights = details.map { $0.height + 2 * padding }
    let overlays = (headerHeight.map { [$0] } ?? []) + (preview.map { [$0.height] } ?? []) + heights
    let total = overlays.reduce(0, +) + gap * CGFloat(max(0, overlays.count - 1))
    var top = min(picker.maxY, screen.maxY)
    if top - total < screen.minY {
      top = min(screen.maxY, screen.minY + total)
    }
    let x = preview?.minX ?? picker.maxX + gap
    var placedHeader: CGRect?
    if let header, let headerHeight {
      placedHeader = CGRect(x: x, y: top - headerHeight, width: header.width + 2 * padding, height: headerHeight)
      top -= headerHeight + gap
    }
    var placed = preview
    if let shown = preview {
      placed = CGRect(x: shown.minX, y: top - shown.height, width: shown.width, height: shown.height)
      top -= shown.height + gap
    }
    var frames: [CGRect] = []
    for (size, height) in zip(details, heights) {
      frames.append(CGRect(x: x, y: top - height, width: size.width + 2 * padding, height: height))
      top -= height + gap
    }
    return (placedHeader, placed, frames)
  }

  /// Returns whether each overlay of `texts`, in stacking order, is shown: not when its text, trimmed, is the one of an
  /// overlay above it. A nil text, e.g. an image, is always shown.
  public static func shown(_ texts: [String?]) -> [Bool] {
    var seen: Set<String> = []
    return texts.map { text in
      guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else {
        return true
      }
      return seen.insert(text).inserted
    }
  }
}
