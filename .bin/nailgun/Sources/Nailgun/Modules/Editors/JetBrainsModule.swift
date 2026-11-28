import AppKit
import ApplicationServices
import NailgunCore

/// The context of the IntelliJ based IDEs, their class search, and the dismissal of the `File Cache Conflict` dialog.
final class JetBrainsModule: Module {
  static let name = "jetbrains"

  private static let conflictTitle = "File Cache Conflict"
  private static let keyL: CGKeyCode = 37
  private static let keyO: CGKeyCode = 31

  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("jetbrains.omni") { _ in
      KeyPoster.press(Self.keyO, flags: .maskCommand)
    }
    let provider: AppContexts.Provider = { [weak self] window, app in
      return self?.context(of: window, app: app)
    }
    context.contexts.register(matching: { JetBrains.matches(bundleID: $0) }, provider)
    context.appEvents.subscribe { event, app in
      guard event == .activated, JetBrains.matches(bundleID: app.bundleIdentifier) else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        if Window.focused()?.title == Self.conflictTitle {
          KeyPoster.press(Self.keyL, flags: .maskAlternate)
        }
      }
    }
  }

  // MARK: Context

  private func context(of window: Window, app: NSRunningApplication) -> AppContext {
    let title = window.title
    let parts = JetBrains.splitTitle(title)
    AXUIElementSetMessagingTimeout(window.element, 1)
    let editor = Self.findEditor(of: window, app: app)
    var file = parts?.file
    if let description: String = editor.flatMap({ Accessibility.value($0, kAXDescriptionAttribute) }),
      description.hasPrefix(Self.editorPrefix)
    {
      file = String(description.dropFirst(Self.editorPrefix.count))
    }
    guard let file else {
      return AppContext(title: title)
    }
    let home = NSHomeDirectory()
    let root = Self.projectRoot(of: window, home: home)
    var path = JetBrains.titlePath(title: title, home: home, mode: Self.mode)
    if path == nil, let root {
      path =
        JetBrains.navigationPath(
          root: root, components: Self.navigationBar(of: window), file: file, mode: Self.mode)
        ?? Self.gitPath(root: root, file: file)
    }
    let lines = editor.flatMap(Self.selectedLines)
    let location = path ?? file
    return AppContext(
      title: file, url: lines.map { "\(location):\($0.first)" } ?? location, path: path, line: lines?.first,
      endLine: lines?.last, details: ["\(app.localizedName ?? "") project: \(root ?? parts?.project ?? "?")"],
      selection: editor.flatMap { Accessibility.value($0, kAXSelectedTextAttribute) })
  }

  private static let editorPrefix = "Editor for "

  private static func mode(_ path: String) -> JetBrains.FileMode? {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
      return nil
    }
    return isDirectory.boolValue ? .directory : .file
  }

  private static func children(of element: AXUIElement) -> [AXUIElement] {
    return Accessibility.value(element, kAXChildrenAttribute) ?? []
  }

  private static func find(in element: AXUIElement, depth: Int, where predicate: (AXUIElement) -> Bool)
    -> AXUIElement?
  {
    if predicate(element) {
      return element
    }
    guard depth > 0 else {
      return nil
    }
    for child in children(of: element) {
      if let found = find(in: child, depth: depth - 1, where: predicate) {
        return found
      }
    }
    return nil
  }

  private static func role(_ element: AXUIElement) -> String? {
    return Accessibility.value(element, kAXRoleAttribute)
  }

  private static func isEditor(_ element: AXUIElement) -> Bool {
    let description: String? = Accessibility.value(element, kAXDescriptionAttribute)
    return role(element) == kAXTextAreaRole && description?.hasPrefix(editorPrefix) == true
  }

  private static func isFocusedEditor(_ element: AXUIElement) -> Bool {
    return isEditor(element) && (Accessibility.value(element, kAXFocusedAttribute) as Bool?) == true
  }

  // The focused element of the IDE is sometimes an invalid reference, or not focused when the window is not, so
  // search the window as a fallback.
  private static func findEditor(of window: Window, app: NSRunningApplication) -> AXUIElement? {
    let application = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(application, 1)
    if let focused: AXUIElement = Accessibility.value(application, kAXFocusedUIElementAttribute),
      isFocusedEditor(focused)
    {
      return focused
    }
    return find(in: window.element, depth: 8, where: isFocusedEditor)
      ?? find(in: window.element, depth: 8, where: isEditor)
  }

  // The project widget of the toolbar has the project directory as its tooltip, e.g. `~/src/project`.
  private static func projectRoot(of window: Window, home: String) -> String? {
    let widget = find(in: window.element, depth: 6) { element in
      guard role(element) == kAXButtonRole, let help: String = Accessibility.value(element, kAXHelpAttribute) else {
        return false
      }
      return JetBrains.projectRoot(tooltip: help, home: home) != nil
    }
    guard let help: String = widget.flatMap({ Accessibility.value($0, kAXHelpAttribute) }) else {
      return nil
    }
    return JetBrains.projectRoot(tooltip: help, home: home)
  }

  // The navigation bar of the status bar lists the project folder name, the folders and the file, then its symbols.
  private static func navigationBar(of window: Window) -> [String] {
    let bar = find(in: window.element, depth: 8) { element in
      let description: String? = Accessibility.value(element, kAXDescriptionAttribute)
      return role(element) == kAXGroupRole && description == "Navigation Bar"
    }
    guard let bar else {
      return []
    }
    return children(of: bar).map { Accessibility.value($0, kAXDescriptionAttribute) ?? "" }
  }

  // The editor only exposes the file name, so look for it in the project.
  private static func gitPath(root: String, file: String) -> String? {
    if FileManager.default.fileExists(atPath: root + "/" + file) {
      return root + "/" + file
    }
    let listing = ProcessRunner.run("git", ["-C", root, "ls-files", "--full-name", "--", "*/" + file], timeout: 1)
    let matches = listing.stdout.split(separator: "\n")
    guard listing.succeeded, matches.count == 1 else {
      return nil
    }
    let top = ProcessRunner.run("git", ["-C", root, "rev-parse", "--show-toplevel"], timeout: 1)
    guard top.succeeded else {
      return nil
    }
    return top.stdout.trimmingCharacters(in: .whitespacesAndNewlines) + "/" + matches[0]
  }

  // 1-based first and last lines of the selection, the caret line without one.
  private static func selectedLines(of editor: AXUIElement) -> (first: Int, last: Int)? {
    var range = CFRange()
    guard let value: AXValue = Accessibility.value(editor, kAXSelectedTextRangeAttribute),
      AXValueGetValue(value, .cfRange, &range)
    else {
      guard let line: Int = Accessibility.value(editor, kAXInsertionPointLineNumberAttribute) else {
        return nil
      }
      return (line + 1, line + 1)
    }
    guard let first = line(at: range.location, in: editor) else {
      return nil
    }
    // The last selected character, so a selection ending with a line break stays on its line.
    let last = line(at: range.location + max(range.length - 1, 0), in: editor) ?? first
    return (first + 1, last + 1)
  }

  private static func line(at index: Int, in editor: AXUIElement) -> Int? {
    var value: CFTypeRef?
    let error = AXUIElementCopyParameterizedAttributeValue(
      editor, kAXLineForIndexParameterizedAttribute as CFString, index as CFNumber, &value)
    return error == .success ? value as? Int : nil
  }
}
