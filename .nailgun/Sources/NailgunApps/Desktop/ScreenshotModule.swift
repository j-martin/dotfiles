import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `screenshot.annotateWindow`: takes a screenshot of the focused window with its shadow, as ⇧⌘4 then Space does,
/// saved where macOS saves screenshots, then opens it in Preview with the arrow of its markup tools picked.
package final class ScreenshotModule: Module {
  package static let name = "screenshot"
  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("screenshot.annotateWindow") { [weak self] _ in self?.annotateWindow() }
  }

  private func annotateWindow() {
    guard CGPreflightScreenCaptureAccess() else {
      CGRequestScreenCaptureAccess()
      Alert.show("Screenshot - Allow Nailgun in Screen & System Audio Recording, then try again", seconds: 6)
      return
    }
    guard let window = Window.focused(), window.id != 0 else {
      Alert.show("Screenshot - No focused window")
      return
    }
    let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "Window"
    let path = (Self.directory() as NSString).appendingPathComponent(
      "\(app) \(Self.timestamp()).png")
    let id = window.id
    DispatchQueue.global(qos: .userInitiated).async {
      let captured = try? Shell.capture("/usr/sbin/screencapture", ["-l\(id)", path], timeout: 20)
      DispatchQueue.main.async {
        guard captured?.status == 0, FileManager.default.fileExists(atPath: path) else {
          let errors = captured.map { String(decoding: $0.errors, as: UTF8.self) } ?? ""
          Alert.show("Screenshot - Could not capture the window (Screen Recording permission?) \(errors)")
          return
        }
        PreviewMarkup.open(path)
      }
    }
  }

  /// Where macOS saves screenshots (`defaults read com.apple.screencapture location`), else the desktop.
  private static func directory() -> String {
    if let location = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
      let expanded = (location as NSString).expandingTildeInPath
      var isDirectory: ObjCBool = false
      if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue {
        return expanded
      }
    }
    return Paths.expand("~/Desktop")
  }

  private static func timestamp() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
    return formatter.string(from: Date())
  }
}
