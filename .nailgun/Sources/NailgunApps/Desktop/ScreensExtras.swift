import AppKit
import NailgunCore
import NailgunKit

extension Screens {
  /// The visible frame of the laptop screen, in the coordinates of `Window`.
  static var builtIn: CGRect? {
    let height = NSScreen.screens.first?.frame.height ?? 0
    let screen = NSScreen.screens.first { screen in
      guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
        return false
      }
      return CGDisplayIsBuiltin(number.uint32Value) != 0
    }
    guard let visible = screen?.visibleFrame else {
      return nil
    }
    return CGRect(x: visible.minX, y: height - visible.maxY, width: visible.width, height: visible.height)
  }

  /// Returns whether any connected screen is ultra wide.
  static var hasUltraWide: Bool {
    return visibleFrames.contains(where: WindowGeometry.isUltraWide)
  }
}
