import Foundation

/// A Herdr agent needing the user (`blocked`) or done, as logged by nailgun since Herdr keeps no history.
public struct HerdrNotification: Codable, Equatable, Sendable {
  public var date: Date
  /// `blocked` (needs you) or `done`.
  public var status: String
  public var terminal: String
  public var title: String
  public var folder: String

  public init(date: Date, status: String, terminal: String, title: String, folder: String) {
    self.date = date
    self.status = status
    self.terminal = terminal
    self.title = title
    self.folder = folder
  }

  /// What the picker shows of the status.
  public var label: String {
    return status == "blocked" ? "Needs you" : "Done"
  }
}

/// Turns the `hc events --json` lines into notifications: the terminals turning `blocked` or `done`.
public struct HerdrNotifications: Sendable {
  /// The statuses logged.
  public static let logged: Set<String> = ["blocked", "done"]

  /// Last status of each terminal by address, empty for none; a terminal seen the first time is only remembered.
  private var statuses: [String: String] = [:]

  public init() {}

  /// Returns the notifications of an `hc events --json` line, remembering the statuses it reports.
  public mutating func notifications(line: String, now: Date = Date()) -> [HerdrNotification] {
    guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
      let terminals = object["terminals"] as? [[String: Any]]
    else {
      return []
    }
    var found: [HerdrNotification] = []
    for terminal in terminals {
      guard let address = terminal["address"] as? String else {
        continue
      }
      let status = terminal["status"] as? String ?? ""
      let previous = statuses[address]
      statuses[address] = status
      guard let previous, previous != status, Self.logged.contains(status) else {
        continue
      }
      let milliseconds = terminal["status_ms"] as? Double
      let title = [terminal["title"], terminal["name"]].compactMap { $0 as? String }.first { !$0.isEmpty }
      found.append(
        HerdrNotification(
          date: milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now, status: status,
          terminal: address, title: title ?? address, folder: terminal["cwd"] as? String ?? ""))
    }
    return found
  }

  /// Returns the JSON line of `notification` for the log file.
  public static func line(_ notification: HerdrNotification) throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(notification), as: UTF8.self)
  }

  /// Returns the notifications of the log `content`, the latest first, skipping invalid lines.
  public static func parse(_ content: String) -> [HerdrNotification] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return content.split(separator: "\n").compactMap {
      try? decoder.decode(HerdrNotification.self, from: Data($0.utf8))
    }
    .reversed()
  }
}
