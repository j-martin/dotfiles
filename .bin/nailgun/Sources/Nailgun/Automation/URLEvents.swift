import AppKit
import NailgunCore

/// The app delegate receiving what is opened with Nailgun.app: links, once it is the default browser in System
/// Settings, routed with `LinkRouter`, and files, once it is their default app (see `~/.setup/setup.sh`), opened with
/// `~/.bin/editor --finder`, which edits them in Emacs or runs them when executable.
final class URLEvents: NSObject, NSApplicationDelegate {
  static let shared = URLEvents()

  /// Makes this the app delegate, before the app runs so the URLs it was launched with are received.
  func start() {
    NSApplication.shared.delegate = self
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    let files = urls.filter(\.isFileURL).map(\.path)
    for url in urls where !url.isFileURL {
      LinkRouter.handle(url.absoluteString)
    }
    guard !files.isEmpty else {
      return
    }
    ProcessRunner.start(Paths.expand("~/.bin/editor"), ["--finder"] + files) { result in
      if !result.succeeded {
        Output.log("editor failed to open \(files): \(result.stdout) \(result.stderr)", level: "warning")
      }
    }
  }
}
