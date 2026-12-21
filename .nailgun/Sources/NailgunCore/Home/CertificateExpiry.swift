import Foundation

/// When the TLS certificates of the home hosts expire, checked at most once a day as home automations run.
public enum CertificateExpiry {
  /// A host to check, `host` or `host:port` (443 by default), e.g. `home.example.com:5001`.
  public struct Endpoint: Equatable, Sendable {
    public var host: String
    public var port: Int

    public init(host: String, port: Int) {
      self.host = host
      self.port = port
    }

    /// Parses `host` or `host:port`, returning nil for an empty host or a port that is not a number.
    public init?(_ text: String) {
      let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
      guard let host = parts.first, !host.isEmpty, parts.count <= 2 else {
        return nil
      }
      guard parts.count == 2 else {
        self.init(host: String(host), port: 443)
        return
      }
      guard let port = Int(parts[1]), (1...65535).contains(port) else {
        return nil
      }
      self.init(host: String(host), port: port)
    }

    /// `host`, with `:port` when it is not 443.
    public var name: String { port == 443 ? host : "\(host):\(port)" }

    /// The HTTPS URL of its root.
    public var url: URL { URL(string: "https://\(name)/")! }
  }

  /// Seconds between two checks.
  public static let interval: TimeInterval = 24 * 60 * 60

  /// Whether a check is due, the last one done at `last` (never when nil).
  public static func isDue(last: Date?, now: Date) -> Bool {
    guard let last else {
      return true
    }
    return now.timeIntervalSince(last) >= interval
  }

  /// The warning for a certificate of `endpoint` expiring at `expires`, nil when it expires in more than `warnDays`.
  public static func warning(endpoint: Endpoint, expires: Date, now: Date, warnDays: Int) -> String? {
    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US_POSIX")
    day.dateFormat = "yyyy-MM-dd"
    let date = day.string(from: expires)
    let left = expires.timeIntervalSince(now)
    guard left > 0 else {
      return "The certificate of \(endpoint.name) expired on \(date)"
    }
    let days = Int(left / (24 * 60 * 60))
    guard days < warnDays else {
      return nil
    }
    let when = days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
    return "The certificate of \(endpoint.name) expires \(when), on \(date)"
  }
}
