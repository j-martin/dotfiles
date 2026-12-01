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

  /// Returns the frames of the `preview` overlay, when shown, and of a details overlay of content `detailsSize` plus
  /// `padding` under it, `gap` apart, both moved up when the details would leave the `screen` at the bottom. Without
  /// preview, the details are vertically centered on the `picker`, `gap` right of it.
  public static func stacked(
    preview: CGRect?, detailsSize: CGSize, picker: CGRect, screen: CGRect, padding: CGFloat, gap: CGFloat
  ) -> (preview: CGRect?, details: CGRect) {
    let width = detailsSize.width + 2 * padding
    let height = detailsSize.height + 2 * padding
    let x = picker.maxX + gap
    guard var preview else {
      let y = min(max(screen.minY, (picker.midY - height / 2).rounded()), screen.maxY - height)
      return (nil, CGRect(x: x, y: y, width: width, height: height))
    }
    var y = preview.minY - gap - height
    if y < screen.minY {
      let shift = min(screen.minY - y, max(0, screen.maxY - preview.maxY))
      preview.origin.y += shift
      y += shift
    }
    return (preview, CGRect(x: preview.minX, y: y, width: width, height: height))
  }
}
