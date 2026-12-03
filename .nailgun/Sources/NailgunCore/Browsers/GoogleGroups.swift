import Foundation

/// The email address of a Google Group from the URL of one of its pages, so visiting a group records its address.
public enum GoogleGroups {
  /// Start of the URLs of the Google Groups pages.
  public static let urlPrefix = "https://groups.google.com/"

  nonisolated(unsafe) private static let workspacePattern =
    /https:\/\/groups\.google\.com\/a\/([A-Za-z0-9.\-]+)\/g\/([A-Za-z0-9._\-+]+)(?:[\/?#].*)?/
  nonisolated(unsafe) private static let publicPattern =
    /https:\/\/groups\.google\.com\/g\/([A-Za-z0-9._\-+]+)(?:[\/?#].*)?/

  /// Returns the address of the group of `url`: `<group>@<domain>` for a Google Workspace group,
  /// `https://groups.google.com/a/<domain>/g/<group>/...`, `<group>@googlegroups.com` for a public one,
  /// `https://groups.google.com/g/<group>/...`; nil for another URL.
  public static func email(fromURL url: String) -> String? {
    if let match = url.wholeMatch(of: workspacePattern) {
      return "\(match.output.2)@\(match.output.1)"
    }
    if let match = url.wholeMatch(of: publicPattern) {
      return "\(match.output.1)@googlegroups.com"
    }
    return nil
  }
}
