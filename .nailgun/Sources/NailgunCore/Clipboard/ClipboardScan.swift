import Foundation

/// A clip `gitleaks` flags as a possible secret: its position in the history and the rules it matched.
public struct ClipboardFinding: Equatable, Sendable {
  public var index: Int
  public var rules: [String]

  public init(index: Int, rules: [String]) {
    self.index = index
    self.rules = rules
  }
}

/// The scan of the clipboard history for secrets with `gitleaks dir`, each text clip written to a file named by its
/// position in the history.
public enum ClipboardScan {
  /// Clips younger than this are reviewed one at a time, the others deleted in bulk.
  public static let recentSeconds: TimeInterval = 48 * 60 * 60

  /// Returns the arguments of `gitleaks` scanning `directory`, its report as JSON on stdout, secrets redacted.
  public static func gitleaksArguments(directory: String) -> [String] {
    return [
      "dir", directory, "--no-banner", "--redact", "--report-format", "json", "--report-path", "-", "--exit-code", "0",
    ]
  }

  /// Returns the findings of a `gitleaks` JSON report, one per clip, in history order, from the names of its files.
  public static func findings(report: Data) -> [ClipboardFinding] {
    guard let items = try? JSONSerialization.jsonObject(with: report) as? [[String: Any]] else {
      return []
    }
    var rules: [Int: [String]] = [:]
    for item in items {
      guard let file = item["File"] as? String, let index = Int((file as NSString).lastPathComponent) else {
        continue
      }
      let rule = item["RuleID"] as? String ?? "secret"
      if !(rules[index] ?? []).contains(rule) {
        rules[index, default: []].append(rule)
      }
    }
    return rules.keys.sorted().map { ClipboardFinding(index: $0, rules: rules[$0] ?? []) }
  }

  /// Splits `findings` of `entries` into the clips copied within `recentSeconds` of `now` and the older ones, leaving
  /// out the email addresses, never deleted.
  public static func split(
    _ findings: [ClipboardFinding], entries: [ClipboardEntry], now: Date
  ) -> (recent: [ClipboardFinding], older: [ClipboardFinding]) {
    let valid = findings.filter { $0.index < entries.count && !entries[$0.index].isEmailAddress }
    let isRecent = { (finding: ClipboardFinding) in
      now.timeIntervalSince(entries[finding.index].date) < recentSeconds
    }
    return (valid.filter(isRecent), valid.filter { !isRecent($0) })
  }

  /// Returns a preview of a suspicious `text` that does not show it: its first characters and its length.
  public static func maskedPreview(_ text: String) -> String {
    let line = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
    return String(line.prefix(6)) + "… (\(text.count) characters)"
  }
}
