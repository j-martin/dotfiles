import Foundation
import NailgunCore
import NailgunKit

/// Appends structured events to the nailgun log.
enum StructuredLog {
  private static let formatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = .current
    return formatter
  }()

  /// Records an `eventType` event of `logger` that happened at `date`, with `fields` as top level keys.
  static func event(logger: String, type eventType: String, date: Date = Date(), fields: [String: Any] = [:]) {
    guard
      let line = LogEvent.line(logger: logger, type: eventType, timestamp: formatter.string(from: date), fields: fields)
    else {
      return
    }
    Log.append(line)
  }
}
