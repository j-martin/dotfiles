import AppKit
import NailgunCore
import NailgunKit

/// The actions on the selected text: `selection.search` opens a URL, shows how long ago an epoch
/// is, or searches the web, and `selection.paste` types the clipboard.
package final class SelectionModule: Module {
  package static let name = "selection"

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("selection.search") { [weak self] _ in self?.search() }
    context.automation.register("selection.paste") { [weak self] _ in self?.paste() }
  }

  private func search() {
    Selection.text { [context] text in
      switch SelectionActions.classify(text) {
      case .openURL(let url):
        Self.open(url)
      case .epoch(let value):
        Alert.show(SelectionActions.ageDescription(epoch: value, now: Date().timeIntervalSince1970))
      case .search(let query):
        let engine = context.settings.value("selectionSearchUrl", as: String.self) ?? SelectionActions.defaultSearchURL
        Self.open(SelectionActions.searchURL(engine, text: query))
      }
    }
  }

  private static func open(_ url: String) {
    guard let target = URL(string: url) else {
      Output.log("Not a URL: \(url)", level: "warning", logger: name)
      return
    }
    NSWorkspace.shared.open(target)
  }

  private func paste() {
    let content = Pasteboard.text()
    Alert.show("Pasting/Typing: '\(content)'")
    Self.type(SelectionActions.lines(of: content)[...])
  }

  private static let returnKey: CGKeyCode = 36

  private static func type(_ lines: ArraySlice<String>) {
    guard let line = lines.first else {
      return
    }
    typeCharacters(line)
    KeyPoster.press(returnKey)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
      type(lines.dropFirst())
    }
  }

  private static func typeCharacters(_ line: String) {
    let source = CGEventSource(stateID: .privateState)
    for character in line {
      let units = Array(String(character).utf16)
      for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else {
          continue
        }
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        event.setIntegerValueField(.eventSourceUserData, value: KeyPoster.marker)
        event.post(tap: .cghidEventTap)
      }
    }
  }
}
