import AppKit
import NailgunCore
import NailgunKit

/// A menu listing the snippets of a duplicate trigger, shown at the text cursor, 1–9 picking one.
final class SnippetMenu: NSObject {
  /// Characters of a snippet text shown under its label.
  private static let subtitleLength = 60
  private let snippets: [Snippet]
  private let onPick: (Snippet) -> Void

  init(snippets: [Snippet], onPick: @escaping (Snippet) -> Void) {
    self.snippets = snippets
    self.onPick = onPick
  }

  /// Shows the menu at `point`, in screen coordinates, until a snippet is picked or it is closed.
  func popUp(at point: NSPoint) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (index, snippet) in snippets.enumerated() {
      let item = NSMenuItem(
        title: SnippetMatcher.label(snippet), action: #selector(pick(_:)),
        keyEquivalent: index < 9 ? "\(index + 1)" : "")
      item.keyEquivalentModifierMask = []
      item.target = self
      item.tag = index
      item.toolTip = SnippetMatcher.preview(snippet)
      if #available(macOS 14.4, *) {
        item.subtitle = String(SnippetMatcher.singleLine(SnippetMatcher.preview(snippet)).prefix(Self.subtitleLength))
      }
      menu.addItem(item)
    }
    menu.popUp(positioning: nil, at: point, in: nil)
  }

  @objc private func pick(_ item: NSMenuItem) {
    onPick(snippets[item.tag])
  }
}
