import CoreGraphics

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

  /// Returns the frames of the `preview` overlay, when shown, and of the details overlays of content `details` plus
  /// `padding`, stacked under it `gap` apart, all moved up when the last would leave the `screen` at the bottom.
  /// Without preview, the details are vertically centered on the `picker`, `gap` right of it.
  public static func stacked(
    preview: CGRect?, details: [CGSize], picker: CGRect, screen: CGRect, padding: CGFloat, gap: CGFloat
  ) -> (preview: CGRect?, details: [CGRect]) {
    let heights = details.map { $0.height + 2 * padding }
    let x = preview?.minX ?? picker.maxX + gap
    var top: CGFloat
    if let preview {
      top = preview.minY - gap
    } else {
      let total = heights.reduce(0, +) + gap * CGFloat(max(0, heights.count - 1))
      top = min(max(screen.minY, (picker.midY - total / 2).rounded()), screen.maxY - total) + total
    }
    var frames: [CGRect] = []
    for (size, height) in zip(details, heights) {
      frames.append(CGRect(x: x, y: top - height, width: size.width + 2 * padding, height: height))
      top -= height + gap
    }
    guard var preview, let bottom = frames.last?.minY, bottom < screen.minY else {
      return (preview, frames)
    }
    let shift = min(screen.minY - bottom, max(0, screen.maxY - preview.maxY))
    preview.origin.y += shift
    return (preview, frames.map { $0.offsetBy(dx: 0, dy: shift) })
  }
}
