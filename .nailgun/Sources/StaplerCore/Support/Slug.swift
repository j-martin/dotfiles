import Foundation

/// Kebab-case slugs for directory and branch names.
public enum Slug {
  /// Returns `text` lowercased, without accents, with every run of other characters than letters and digits replaced by
  /// `-`, e.g. `Fix the login: redirect!` → `fix-the-login-redirect`. When longer than `maxLength`, it is cut at the last
  /// `-` within the limit, or at the limit without one.
  public static func make(_ text: String, maxLength: Int? = nil) -> String {
    let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
    var slug = ""
    var pendingDash = false
    for scalar in folded.unicodeScalars {
      if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
        if pendingDash, !slug.isEmpty {
          slug.append("-")
        }
        pendingDash = false
        slug.unicodeScalars.append(scalar)
      } else {
        pendingDash = true
      }
    }
    slug = slug.lowercased()
    guard let maxLength, slug.count > maxLength else {
      return slug
    }
    let cut = String(slug.prefix(maxLength))
    if let dash = cut.lastIndex(of: "-"), dash > cut.startIndex {
      return String(cut[..<dash])
    }
    return cut
  }
}
