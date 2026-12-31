import AppKit
import NailgunCore

/// Writes to the general pasteboard, and saves and restores its content around a paste.
package enum Pasteboard {
  /// Marks content the clipboard history must not record, see http://nspasteboard.org.
  package static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

  /// Copied content of every item, by type.
  package typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

  package static var general: NSPasteboard { NSPasteboard.general }
  /// Change count of the pasteboard after nailgun's last recorded write, e.g. ⌘C in a picker, which shows its own
  /// alert.
  nonisolated(unsafe) static var ownChangeCount = -1

  /// Returns the text of the pasteboard, empty without text.
  package static func text() -> String {
    return general.string(forType: .string) ?? ""
  }

  /// Returns a copy of the content of the pasteboard.
  package static func snapshot() -> Snapshot {
    return (general.pasteboardItems ?? []).map { item in
      var data: [NSPasteboard.PasteboardType: Data] = [:]
      for type in item.types {
        data[type] = item.data(forType: type)
      }
      return data
    }
  }

  /// Replaces the content of the pasteboard with `snapshot`, marked transient so the history does not record it again.
  package static func restore(_ snapshot: Snapshot) {
    if snapshot.isEmpty {
      return
    }
    general.clearContents()
    let items = snapshot.map { data -> NSPasteboardItem in
      let item = NSPasteboardItem()
      for (type, value) in data {
        item.setData(value, forType: type)
      }
      return item
    }
    items.first?.setData(Data(), forType: transient)
    general.writeObjects(items)
  }

  /// Replaces the content of the pasteboard with the copy of `entry`: its text, image or files, recorded again so it
  /// moves to the top of the history.
  package static func write(_ entry: ClipboardEntry) {
    if let files = entry.files {
      general.clearContents()
      general.writeObjects(files.map { NSURL(fileURLWithPath: $0) })
    } else if let path = entry.image, let image = NSImage(contentsOfFile: path) {
      general.clearContents()
      general.writeObjects([image])
    } else {
      write(entry.text, record: true)
    }
    ownChangeCount = general.changeCount
  }

  /// Replaces the content of the pasteboard with `text`, marked transient unless `record` is true.
  @discardableResult
  package static func write(_ text: String, record: Bool) -> Bool {
    general.clearContents()
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    if !record {
      item.setData(Data(), forType: transient)
    }
    var ok = general.writeObjects([item])
    if !ok {
      general.clearContents()
      ok = general.setString(text, forType: .string)
    }
    if record {
      ownChangeCount = general.changeCount
    }
    return ok
  }

  /// Replaces the content of the pasteboard with `html`, `text` its plain version, marked transient.
  package static func write(html: String, text: String) {
    general.clearContents()
    let item = NSPasteboardItem()
    item.setString(html, forType: .html)
    item.setString(text, forType: .string)
    item.setData(Data(), forType: transient)
    general.writeObjects([item])
  }

  /// Replaces the content of the pasteboard with the selected `text`, marked so the history flags it.
  package static func writeSelection(_ text: String) {
    general.clearContents()
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    item.setData(Data(), forType: NSPasteboard.PasteboardType(AutoCopySelection.pasteboardType))
    general.writeObjects([item])
  }

  /// Pastes `text` into the focused app, then restores the previous content after `restoreDelay` seconds (only if the
  /// pasteboard has not changed since). Typed after the paste, `trailing` spaces are kept by apps trimming pasted text,
  /// and `cursorBack` left presses put the cursor back where `{cursor}` was.
  package static func paste(_ rendered: RenderedSnippet, pasteDelay: Double, restoreDelay: Double) {
    let previous = snapshot()
    let before = general.changeCount
    var ok = true
    if let html = rendered.html {
      write(html: html, text: rendered.text)
    } else {
      ok = write(rendered.text, record: false)
    }
    let wrote = general.changeCount
    Output.log(
      "Pasteboard.paste wrote \(rendered.text.count) chars (ok=\(ok), changeCount \(before)->\(wrote))",
      level: "debug", logger: "snippets")
    // Give the app a moment to finish the trigger backspaces and see the updated pasteboard before ⌘V.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
      KeyPoster.paste()
      // Apps paste asynchronously, keys sent right away can land before the text.
      if rendered.cursorBack > 0 || !rendered.trailing.isEmpty {
        DispatchQueue.main.asyncAfter(deadline: .now() + pasteDelay) {
          KeyPoster.typeSpaces(rendered.trailing)
          KeyPoster.press(KeyPoster.left, count: rendered.cursorBack)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) {
        if general.changeCount == wrote {
          restore(previous)
        } else {
          Output.log(
            "Pasteboard.paste skipped restore (changeCount \(wrote)->\(general.changeCount))",
            level: "debug", logger: "snippets")
        }
      }
    }
  }
}
