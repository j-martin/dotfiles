import CoreGraphics

/// Where the picker shows the preview of its highlighted row, an overlay beside it.
public enum PreviewPlacement {
  /// Returns the frame of the overlay showing an image of `imageSize` beside the `picker` frame, nil for an empty
  /// image: the image scaled down to fit `maxImageSize` plus `padding` around it, top aligned with the picker, `gap`
  /// away from its right, or from its left when the right of `screen` lacks room. Frames use AppKit's coordinates, y
  /// going up.
  public static func frame(
    picker: CGRect, imageSize: CGSize, screen: CGRect, maxImageSize: CGSize, padding: CGFloat, gap: CGFloat
  ) -> CGRect? {
    guard imageSize.width > 0, imageSize.height > 0 else {
      return nil
    }
    let scale = min(1, maxImageSize.width / imageSize.width, maxImageSize.height / imageSize.height)
    let width = (imageSize.width * scale).rounded() + 2 * padding
    let height = (imageSize.height * scale).rounded() + 2 * padding
    let right = picker.maxX + gap
    let x = right + width <= screen.maxX ? right : picker.minX - gap - width
    let y = max(screen.minY, picker.maxY - height)
    return CGRect(x: x, y: y, width: width, height: height)
  }
}
