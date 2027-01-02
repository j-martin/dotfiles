import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `screenshot.annotateWindow`: takes a screenshot of the focused window with its shadow, as ⇧⌘4 then Space does,
/// saved where macOS saves screenshots, then opens it in Preview with the arrow of its markup tools picked.
package final class ScreenshotModule: Module {
  package static let name = "screenshot"
  private let context: ModuleContext
  /// How long Preview has to show the screenshot before its arrow is picked.
  private static let previewWaitSeconds = 5.0
  private static let previewPollSeconds = 0.2
  /// Preview's menu item picking the arrow: Tools › Annotate › Arrow.
  private static let arrowMenu = ["Tools", "Annotate", "Arrow"]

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
        Self.openInPreview(path)
      }
    }
  }

  /// Opens `path` in Preview, then picks its arrow once Preview shows it.
  private static func openInPreview(_ path: String) {
    guard let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") else {
      NSWorkspace.shared.open(URL(fileURLWithPath: path))
      return
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: preview, configuration: configuration) {
      app, error in
      DispatchQueue.main.async {
        if let error {
          Alert.show("Screenshot - Could not open it in Preview: \(error.localizedDescription)")
          return
        }
        guard let pid = app?.processIdentifier else {
          return
        }
        pickArrow(pid: pid, name: (path as NSString).lastPathComponent, deadline: Date() + previewWaitSeconds)
      }
    }
  }

  /// Presses Tools › Annotate › Arrow in Preview once its window titled `name` is focused, which shows the markup
  /// toolbar with the arrow picked; tells how to do it by hand after `deadline`.
  private static func pickArrow(pid: pid_t, name: String, deadline: Date) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    let window: AXUIElement? = Accessibility.value(app, kAXFocusedWindowAttribute)
    let title: String? = window.flatMap { Accessibility.value($0, kAXTitleAttribute) }
    if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      title?.hasPrefix(
        (name as NSString).deletingPathExtension) == true, press(arrowMenu, in: app)
    {
      return
    }
    guard Date() < deadline else {
      Alert.show("Screenshot - Pick the arrow in Preview: Tools › Annotate › Arrow")
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + previewPollSeconds) {
      pickArrow(pid: pid, name: name, deadline: deadline)
    }
  }

  /// Presses the menu item of `app` at `titles`, e.g. `["Tools", "Annotate", "Arrow"]`; false when one is missing.
  private static func press(_ titles: [String], in app: AXUIElement) -> Bool {
    guard var element: AXUIElement = Accessibility.value(app, kAXMenuBarAttribute) else {
      return false
    }
    for title in titles {
      let children: [AXUIElement] = Accessibility.value(element, kAXChildrenAttribute) ?? []
      let candidates = children.flatMap { child -> [AXUIElement] in
        let role: String? = Accessibility.value(child, kAXRoleAttribute)
        return role == kAXMenuRole ? (Accessibility.value(child, kAXChildrenAttribute) ?? []) : [child]
      }
      guard
        let match = candidates.first(where: { (Accessibility.value($0, kAXTitleAttribute) as String?) == title })
      else {
        return false
      }
      element = match
    }
    let enabled: Bool = Accessibility.value(element, kAXEnabledAttribute) ?? false
    return enabled && AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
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
