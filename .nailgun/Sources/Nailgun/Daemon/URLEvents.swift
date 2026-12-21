import AppKit
import NailgunApps
import NailgunCore
import NailgunKit

/// The app delegate receiving what is opened with Nailgun.app: links, once it is the default browser in System
/// Settings, routed with `LinkRouter`, and files, once it is their default app (see `_macos_default_apps` in `~/.config/shell/functions/macos`): executables
/// are run in their directory, the others opened with `nailgun open`.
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
    for file in files {
      if Self.isExecutableFile(file) {
        run(file)
      } else {
        open(file)
      }
    }
  }

  private static func isExecutableFile(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue
      && FileManager.default.isExecutableFile(atPath: path)
  }

  /// Runs the executable at `path` in its directory, left running on its own.
  private func run(_ path: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.currentDirectoryURL = URL(fileURLWithPath: path).deletingLastPathComponent()
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = Shell.paths.joined(separator: ":")
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      Output.log("Could not run \(path): \(error)", level: "warning")
    }
  }

  private func open(_ path: String) {
    guard let binary = Bundle.main.executablePath else {
      return
    }
    ProcessRunner.start(binary, ["open", path]) { result in
      if !result.succeeded {
        Output.log("Could not open \(path): \(result.stdout) \(result.stderr)", level: "warning")
      }
    }
  }
}
