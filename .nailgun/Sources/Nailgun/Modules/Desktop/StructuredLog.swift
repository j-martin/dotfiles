import Foundation
import NailgunCore

/// Appends structured events to the nailgun log.
enum StructuredLog {
  private static let queue = DispatchQueue(label: "nailgun.structured-log")
  private static let formatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = .current
    return formatter
  }()

  /// Records an `eventType` event of `logger` that happened at `date`, with `fields` as top level keys.
  static func event(logger: String, type eventType: String, date: Date = Date(), fields: [String: Any] = [:]) {
    let timestamp = formatter.string(from: date)
    queue.async {
      guard let line = LogEvent.line(logger: logger, type: eventType, timestamp: timestamp, fields: fields) else {
        return
      }
      let manager = FileManager.default
      try? manager.createDirectory(
        atPath: (Log.path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      if !manager.fileExists(atPath: Log.path) {
        manager.createFile(atPath: Log.path, contents: nil)
      }
      guard let handle = FileHandle(forWritingAtPath: Log.path) else {
        return
      }
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      handle.write(Data((line + "\n").utf8))
    }
  }
}
