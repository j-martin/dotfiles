import Foundation

/// A structured entry of the JSON Lines log: the fields are top level
/// keys next to `type`.
public enum LogEvent {
  /// Returns the JSON line of an `eventType` event of `logger` at `timestamp`, with the optional `fields`.
  public static func line(logger: String, type eventType: String, timestamp: String, fields: [String: Any] = [:])
    -> String?
  {
    var entry = fields
    entry["level"] = "info"
    entry["logger"] = logger
    entry["type"] = eventType
    entry["timestamp"] = timestamp
    guard
      let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys, .withoutEscapingSlashes])
    else {
      return nil
    }
    return String(decoding: data, as: UTF8.self)
  }
}
