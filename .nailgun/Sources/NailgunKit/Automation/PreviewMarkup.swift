import AppKit

/// Opens an image in Preview with an arrow placed on it, ready to move: Tools › Annotate › Arrow, which also shows the
/// markup toolbar.
package enum PreviewMarkup {
  /// How long Preview has to show the image before its arrow is placed.
  private static let previewWaitSeconds = 5.0
  private static let previewPollSeconds = 0.2
  /// Preview's menu item placing an arrow.
  private static let arrowMenu = ["Tools", "Annotate", "Arrow"]

  /// Opens `path` in Preview, then picks its arrow once Preview shows it.
  package static func open(_ path: String) {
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
          Alert.show("Could not open it in Preview: \(error.localizedDescription)")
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
      Alert.show("Pick the arrow in Preview: Tools › Annotate › Arrow")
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
}
