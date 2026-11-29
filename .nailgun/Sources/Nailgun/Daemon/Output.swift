import Foundation
import NailgunCore

/// Events sent to the program that started the daemon, one JSON object per line on stdout, and the log of nailgun.
enum Output {
  private static let lock = NSLock()

  /// Writes `event` with its `fields` as a JSON line.
  static func send(_ event: String, _ fields: [String: Any] = [:]) {
    var object = fields
    object["event"] = event
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else {
      return
    }
    lock.lock()
    defer { lock.unlock() }
    FileHandle.standardOutput.write(data + Data("\n".utf8))
  }

  /// Appends `message` to the nailgun log, `level` being `error`, `warning`, `info` or `debug`, `logger` the module.
  static func log(_ message: String, level: String = "info", logger: String = "nailgun") {
    Log.write(message, level: level, logger: logger)
  }

  /// Shows `message` in an alert.
  static func alert(_ message: String) {
    DispatchQueue.main.async {
      Alert.show(message)
    }
  }
}

/// The JSON Lines log of nailgun, shown by the log viewer.
enum Log {
  static let path = Paths.expand("~/Library/Logs/nailgun/logs.jsonl")

  private static let queue = DispatchQueue(label: "nailgun.log")
  private static let formatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = .current
    return formatter
  }()

  /// Appends an entry, and mirrors it on stderr for `nailgun daemon` run in a terminal.
  static func write(_ message: String, level: String, logger: String) {
    let entry: [String: Any] = [
      "timestamp": formatter.string(from: Date()), "level": level, "logger": logger, "message": message,
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else {
      return
    }
    queue.async {
      let manager = FileManager.default
      try? manager.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      if !manager.fileExists(atPath: path) {
        manager.createFile(atPath: path, contents: nil)
      }
      guard let handle = FileHandle(forWritingAtPath: path) else {
        return
      }
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      handle.write(data + Data("\n".utf8))
      FileHandle.standardError.write(Data("[\(logger)] \(level): \(message)\n".utf8))
    }
  }
}
