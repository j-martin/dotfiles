import Foundation
import NailgunCore

/// The file holding the daemon's pid while one of its prompts is up (a picker, a dictation, ...), so a rebuild
/// (`scripts/nailgun-app`) waits before restarting it and losing what is typed or said. Main thread only.
package enum PromptMarker {
  private static let path = Paths.expand("~/.local/share/nailgun/picker-open")
  nonisolated(unsafe) private static var holders = Set<String>()

  /// Marks `holder`, e.g. `picker`, as busy or not: the file stays while any holder is busy.
  package static func set(_ holder: String, busy: Bool) {
    let wasBusy = !holders.isEmpty
    if busy {
      holders.insert(holder)
    } else {
      holders.remove(holder)
    }
    guard holders.isEmpty == wasBusy else {
      return
    }
    if busy {
      try? FileManager.default.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try? Data("\(ProcessInfo.processInfo.processIdentifier)".utf8).write(to: URL(fileURLWithPath: path))
    } else {
      try? FileManager.default.removeItem(atPath: path)
    }
  }
}
