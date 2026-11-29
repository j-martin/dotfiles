import Foundation

/// Severity of a log entry, ordered from the most to the least severe.
public enum LogLevel: Int, CaseIterable, Comparable, Sendable {
  case error = 1
  case warning
  case info
  case debug
  case verbose

  /// Returns the level named `name`, info for an unknown name.
  public init(name: String) {
    self = LogLevel.allCases.first { "\($0)" == name } ?? .info
  }

  public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
    return lhs.rawValue < rhs.rawValue
  }
}

/// A line of the JSON Lines log written by nailgun.
public struct LogEntry: Equatable, Sendable {
  public var timestamp: String
  public var level: LogLevel
  public var logger: String
  public var message: String

  public init(timestamp: String, level: LogLevel, logger: String, message: String) {
    self.timestamp = timestamp
    self.level = level
    self.logger = logger
    self.message = message
  }

  private static let knownKeys: Set<String> = ["timestamp", "level", "logger", "message", "type"]

  /// Returns the entry of a JSON `line`, nil when it is not a JSON object. An event without message shows its type and
  /// fields, e.g. `unlock {"screen":"built-in"}`.
  public static func parse(_ line: some StringProtocol) -> LogEntry? {
    guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
      return nil
    }
    var message = object["message"].map { "\($0)" }
    if message == nil {
      let fields = object.filter { !knownKeys.contains($0.key) }
      let encoded = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])).map {
        String(decoding: $0, as: UTF8.self)
      }
      message = [object["type"].map { "\($0)" }, fields.isEmpty ? nil : encoded].compactMap { $0 }
        .joined(separator: " ")
    }
    return LogEntry(
      timestamp: object["timestamp"] as? String ?? "", level: LogLevel(name: object["level"] as? String ?? ""),
      logger: object["logger"] as? String ?? "", message: message ?? "")
  }

  /// Returns the entry on one line: month, day, time, level, logger and message.
  public var formatted: String {
    let parts = timestamp.split(separator: "T")
    let time =
      parts.count == 2 ? "\(parts[0].suffix(5)) \(parts[1].prefix(8))" : timestamp
    let level = "\(self.level)".uppercased().padding(toLength: 7, withPad: " ", startingAt: 0)
    return "\(time) \(level) [\(logger)] \(message)"
  }
}

/// Selects log entries by severity, logger and words.
public struct LogFilter: Equatable, Sendable {
  /// Least severe level shown.
  public var level: LogLevel = .verbose
  /// Logger shown, nil for all of them.
  public var logger: String? = nil
  /// Words that must all appear in the logger or message, ignoring case.
  public var query: String = ""

  public init(level: LogLevel = .verbose, logger: String? = nil, query: String = "") {
    self.level = level
    self.logger = logger
    self.query = query
  }

  /// Returns whether `entry` is shown.
  public func matches(_ entry: LogEntry) -> Bool {
    if entry.level > level {
      return false
    }
    if let logger, entry.logger != logger {
      return false
    }
    let text = (entry.logger + " " + entry.message).lowercased()
    return query.lowercased().split(separator: " ").allSatisfy { text.contains($0) }
  }
}

/// Splits data appended to a file into complete lines, keeping a partial last line until its end is read.
public struct LineSplitter: Sendable {
  private var pending = Data()

  public init() {}

  /// Returns the complete lines of `pending` and `data`.
  public mutating func append(_ data: Data) -> [String] {
    pending.append(data)
    guard let last = pending.lastIndex(of: UInt8(ascii: "\n")) else {
      return []
    }
    let complete = pending[pending.startIndex..<last]
    pending = Data(pending[pending.index(after: last)...])
    return String(decoding: complete, as: UTF8.self).split(separator: "\n").map(String.init)
  }
}
