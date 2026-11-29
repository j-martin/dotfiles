import CoreGraphics

/// Where the picker shows the preview of its highlighted row, an overlay beside it.
public enum PreviewPlacement {
  /// Returns the frame of the overlay showing an image of `imageSize` right of the `picker` frame, nil for an empty
  /// image or no room: the image scaled down to fit `maxImageSize` and the `screen` right of the picker, plus
  /// `padding` around it, `gap` away from the picker and vertically centered on it. Frames use AppKit's coordinates, y
  /// going up.
  public static func frame(
    picker: CGRect, imageSize: CGSize, screen: CGRect, maxImageSize: CGSize, padding: CGFloat, gap: CGFloat
  ) -> CGRect? {
    let x = picker.maxX + gap
    let maxWidth = min(maxImageSize.width, screen.maxX - x - 2 * padding)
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
}
