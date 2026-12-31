import AppKit
import NailgunKit

/// The Finder context, the name and URL of its first selected file, and its directory.
package final class FinderModule: Module {
  package static let name = "Finder"

  static let bundleID = "com.apple.finder"

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.contexts.register(bundleID: Self.bundleID) { _, _ in
      guard let file = try? AppsCommand.finderSelection(), let title = file["title"], let url = file["url"] else {
        return nil
      }
      return AppContext(title: title, url: url)
    }
    context.automation.register("finder.revealFile") { [weak self] _ in
      self?.revealFile()
    }
  }

  /// Opens the directory of the file the focused window shows in Finder, the file selected.
  private func revealFile() {
    guard let window = Window.focused() else {
      Alert.show("No focused window")
      return
    }
    if let path = context.contexts.filePath(of: window) {
      reveal(path)
      return
    }
    // Apps like Herdr tell their path asynchronously: the focused terminal's directory.
    context.contexts.windowContext(of: window) { [weak self] found in
      self?.reveal(found.path.map { ($0 as NSString).expandingTildeInPath })
    }
  }

  /// Opens `path` in Finder: a directory shown, a file selected in its directory.
  private func reveal(_ path: String?) {
    var isDirectory: ObjCBool = false
    guard let path, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
      Alert.show("No file in this window")
      return
    }
    if isDirectory.boolValue {
      NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    } else {
      NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
  }

  /// Returns the directory of the front window, or the desktop without windows, with a trailing `/`.
  static func directory() -> String? {
    return try? AppsCommand.finderDirectory()
  }
}
