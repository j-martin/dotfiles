import AppKit
import ApplicationServices
import NailgunCore
import NailgunKit

/// A read of the To-dos tab of Slack.
struct SlackTodosRead {
  var todos: [SlackTodo]
  /// False when Slack counts more in progress to-dos than were read, e.g. not rendered yet.
  var complete: Bool
}

/// Reads and drives the Slack app through Accessibility. Its web page is only exposed
/// once asked to, so each entry point enables it first.
enum SlackAccessibility {
  static let bundleID = "com.tinyspeck.slackmacgap"

  private static let kAXWebAreaRole = "AXWebArea"
  private static let kAXLinkRole = "AXLink"

  /// The running Slack app.
  static var app: NSRunningApplication? {
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
  }

  // MARK: Accessibility helpers

  /// Asks the Electron app `pid` to expose its web page.
  static func enableManualAccessibility(pid: pid_t) {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 1)
    AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
  }

  static func children(_ element: AXUIElement) -> [AXUIElement] {
    return Accessibility.value(element, kAXChildrenAttribute) ?? []
  }

  static func string(_ element: AXUIElement, _ attribute: String) -> String? {
    return Accessibility.value(element, attribute)
  }

  static func role(_ element: AXUIElement) -> String? {
    return string(element, kAXRoleAttribute)
  }

  /// The `AXURL` of `element` as text.
  static func url(_ element: AXUIElement) -> String? {
    let url: URL? = Accessibility.value(element, "AXURL")
    return url?.absoluteString
  }

  /// Returns the first element, depth first, from `element` down `depth` levels, that matches `predicate`.
  static func find(_ element: AXUIElement, depth: Int, where predicate: (AXUIElement) -> Bool) -> AXUIElement? {
    if predicate(element) {
      return element
    }
    if depth <= 0 {
      return nil
    }
    for child in children(element) {
      if let found = find(child, depth: depth - 1, where: predicate) {
        return found
      }
    }
    return nil
  }

  /// The frame of `element` in global coordinates.
  static func frame(_ element: AXUIElement) -> CGRect? {
    guard let value: AXValue = Accessibility.value(element, "AXFrame") else {
      return nil
    }
    var rect = CGRect.zero
    return AXValueGetValue(value, .cgRect, &rect) ? rect : nil
  }

  /// The element at `point`, in global coordinates.
  static func element(at point: CGPoint) -> AXUIElement? {
    var element: AXUIElement?
    AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element)
    return element
  }

  static func pid(of element: AXUIElement) -> pid_t? {
    var pid: pid_t = 0
    return AXUIElementGetPid(element, &pid) == .success ? pid : nil
  }

  /// The windows of the app `pid`, hidden and minimized ones included.
  static func windows(pid: pid_t) -> [AXUIElement] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1)
    return Accessibility.value(app, kAXWindowsAttribute) ?? []
  }

  static func webArea(of window: AXUIElement) -> AXUIElement? {
    return find(window, depth: 8) { role($0) == kAXWebAreaRole }
  }

  // MARK: Context

  /// Returns the permalink of the message containing `element`, nil when it is not inside a single message.
  static func messageURL(containing element: AXUIElement) -> String? {
    var current: AXUIElement? = element
    while let candidate = current {
      let role = role(candidate)
      if role == kAXListRole || role == kAXWebAreaRole || role == kAXWindowRole {
        return nil
      }
      let found = permalinks(under: candidate, depth: 8, limit: 1, found: [:])
      if found.count > 1 {
        return nil
      }
      if let url = found.values.first {
        return url
      }
      current = Accessibility.value(candidate, kAXParentAttribute)
    }
    return nil
  }

  /// Returns the message permalinks under `element` by URL without its query, stopping once more than `limit`.
  private static func permalinks(under element: AXUIElement, depth: Int, limit: Int, found: [String: String])
    -> [String:
    String]
  {
    var found = found
    if role(element) == kAXLinkRole, let url = url(element), let permalink = SlackLinks.messagePermalink(url) {
      let key = SlackLinks.withoutQuery(permalink)
      if found[key] == nil {
        found[key] = permalink
      }
    }
    if depth <= 0 || found.count > limit {
      return found
    }
    for child in children(element) {
      found = permalinks(under: child, depth: depth - 1, limit: limit, found: found)
      if found.count > limit {
        break
      }
    }
    return found
  }

  /// The permalink of the message under the mouse, else of the keyboard focused one.
  static func selectedMessageURL(pid: pid_t) -> String? {
    if let location = CGEvent(source: nil)?.location, let hovered = element(at: location),
      Self.pid(of: hovered) == pid, let url = messageURL(containing: hovered)
    {
      return url
    }
    let app = AXUIElementCreateApplication(pid)
    guard let focused: AXUIElement = Accessibility.value(app, kAXFocusedUIElementAttribute) else {
      return nil
    }
    return messageURL(containing: focused)
  }

  /// Returns the current channel, and the permalink of the hovered or focused message, else the channel URL.
  static func context(of window: Window, app: NSRunningApplication) -> AppContext? {
    enableManualAccessibility(pid: app.processIdentifier)
    let title = SlackLinks.cleanTitle(window.title)
    if let url = selectedMessageURL(pid: app.processIdentifier) {
      return AppContext(title: title, url: url)
    }
    return AppContext(title: title, url: webArea(of: window.element).flatMap(url))
  }

  // MARK: To-dos

  /// The Slack window showing the To-dos tab, nil when none does. Its URL is checked, as the title shows the
  /// conversation instead when a to-do is opened in the side panel.
  static func todosWindow() -> AXUIElement? {
    guard let app else {
      return nil
    }
    enableManualAccessibility(pid: app.processIdentifier)
    return windows(pid: app.processIdentifier).first { window in
      webArea(of: window).flatMap(url).map(SlackLinks.isTodosURL) ?? false
    }
  }

  /// The main Slack window, the one with the tabs, e.g. not a thread window, and its To-dos tab.
  static func todosTab() -> (window: AXUIElement, tab: AXUIElement)? {
    guard let app else {
      return nil
    }
    enableManualAccessibility(pid: app.processIdentifier)
    var candidates = windows(pid: app.processIdentifier)
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    if let focused: AXUIElement = Accessibility.value(appElement, kAXFocusedWindowAttribute) {
      candidates.insert(focused, at: 0)
    }
    for window in candidates {
      let tab = find(window, depth: 20) {
        role($0) == kAXRadioButtonRole && string($0, "AXDOMIdentifier") == "later"
      }
      if let tab {
        return (window, tab)
      }
    }
    return nil
  }

  private static func isTodoRow(_ element: AXUIElement) -> Bool {
    let classes: [String] = Accessibility.value(element, "AXDOMClassList") ?? []
    return classes.contains { $0.hasPrefix("todoRow") }
  }

  /// Reads the in progress to-dos shown by the To-dos tab of `window`.
  static func todos(in window: AXUIElement, teamMapping: [String: String]) -> SlackTodosRead? {
    if let pid = pid(of: window) {
      enableManualAccessibility(pid: pid)
    }
    guard let webArea = webArea(of: window) else {
      return nil
    }
    let teamID = url(webArea).flatMap(SlackLinks.teamID(ofClientURL:))

    let toggle = find(webArea, depth: 20) { element in
      let role = role(element)
      if role == kAXListRole {
        return string(element, kAXTitleAttribute) == "In progress"
      }
      if role == kAXButtonRole {
        return SlackText.capture(#"^In progress, [0-9]+$"#, in: string(element, kAXDescriptionAttribute) ?? "") != nil
      }
      return false
    }
    guard let toggle else {
      return nil
    }
    var expected: Int?
    var list: AXUIElement?
    let parent: AXUIElement? = Accessibility.value(toggle, kAXParentAttribute)
    for child in parent.map(children) ?? [] {
      if let count = SlackText.capture(
        #"^In progress, ([0-9]+)$"#, in: string(child, kAXDescriptionAttribute) ?? "")
      {
        expected = Int(count[0])
      } else if role(child) == kAXListRole, string(child, kAXTitleAttribute) == "In progress" {
        list = child
      }
    }

    let host = SlackLinks.host(forTeam: teamID, mapping: teamMapping) ?? workspaceHost(in: webArea)
    let todos = (list.map(children) ?? []).filter(isTodoRow).map { row in
      SlackTodo.parse(
        identifier: string(row, "AXDOMIdentifier") ?? "", description: string(row, kAXDescriptionAttribute) ?? "",
        host: host, teamID: teamID)
    }
    return SlackTodosRead(todos: todos, complete: expected != nil && todos.count == expected)
  }

  private static let kAXButtonRole = "AXButton"

  /// The workspace domain from a link of the page.
  private static func workspaceHost(in webArea: AXUIElement) -> String? {
    let link = find(webArea, depth: 30) { element in
      role(element) == kAXLinkRole && (url(element).flatMap(SlackLinks.workspaceHost(ofURL:)) != nil)
    }
    return link.flatMap(url).flatMap(SlackLinks.workspaceHost(ofURL:))
  }

  /// The row of the to-do `key` in `window`.
  static func todoRow(in window: AXUIElement, key: String) -> AXUIElement? {
    return find(window, depth: 30) { element in
      guard let id = string(element, "AXDOMIdentifier"), id.hasPrefix(key + "_") else {
        return false
      }
      return isTodoRow(element)
    }
  }

  /// The button completing the to-do of `row`, which only exists while hovered.
  static func markCompleteButton(in row: AXUIElement) -> AXUIElement? {
    return find(row, depth: 10) { element in
      role(element) == kAXButtonRole && string(element, kAXDescriptionAttribute) == "Mark complete"
    }
  }
}

/// The mouse pointer, in global coordinates with the origin at the top left of the main screen.
enum Pointer {
  static var location: CGPoint {
    return CGEvent(source: nil)?.location ?? .zero
  }

  /// Posts a mouse moved event without modifiers, as warping the pointer sends none, and Slack only shows the buttons
  /// of a row on such an event.
  static func move(to point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
      .post(tap: .cghidEventTap)
  }
}
