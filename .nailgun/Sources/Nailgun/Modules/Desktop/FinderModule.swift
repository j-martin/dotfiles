import AppKit
import NailgunKit

/// The Finder context, the name and URL of its first selected file, and its directory.
final class FinderModule: Module {
  static let name = "Finder"

  static let bundleID = "com.apple.finder"

  private let context: ModuleContext

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.contexts.register(bundleID: Self.bundleID) { _, _ in
      guard let file = try? AppsCommand.finderSelection(), let title = file["title"], let url = file["url"] else {
        return nil
      }
      return AppContext(title: title, url: url)
    }
  }

  /// Returns the directory of the front window, or the desktop without windows, with a trailing `/`.
  static func directory() -> String? {
    return try? AppsCommand.finderDirectory()
  }
}
