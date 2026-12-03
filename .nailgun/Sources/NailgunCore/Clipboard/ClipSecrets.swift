import Foundation

/// The secrets recognized in a copied text as it is recorded, by pattern, before the periodic `gitleaks` scan (see
/// `ClipboardScan`): private keys and the common API tokens.
public enum ClipSecrets {
  nonisolated(unsafe) private static let patterns: [(rule: String, pattern: Regex<Substring>)] = [
    ("private-key", /-----BEGIN[A-Z ]* PRIVATE KEY(?: BLOCK)?-----/),
    ("aws-access-key", /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/),
    ("github-token", /\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b/),
    ("slack-token", /\bxox[abposr]-[A-Za-z0-9-]{10,}/),
    ("google-api-key", /\bAIza[0-9A-Za-z_\-]{35}\b/),
    ("stripe-key", /\b[rs]k_live_[0-9A-Za-z]{20,}\b/),
    ("llm-api-key", /\bsk-(?:ant-|proj-)?[A-Za-z0-9_\-]{32,}/),
    ("jwt", /\beyJ[A-Za-z0-9_\-]{10,}\.eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}/),
  ]

  /// Returns the rules `text` matches, e.g. `private-key`, empty for none.
  public static func rules(in text: String) -> [String] {
    return patterns.filter { text.contains($0.pattern) }.map(\.rule)
  }
}
