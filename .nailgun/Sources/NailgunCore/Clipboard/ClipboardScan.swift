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
}
