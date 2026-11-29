import Foundation

/// Slack links and titles.
public enum SlackLinks {
  private static let prefixes = [("C", "channel"), ("DA", "user")]

  /// Converts a `https://<domain>.slack.com/archives/...` URL to a `slack://` deep link carrying `encodedParams`, nil
  /// when the workspace or the channel cannot be inferred. `teamMapping` maps a Slack domain, with or without
  /// `.slack.com`, to its team ID.
  public static func deepLink(_ url: String, teamMapping: [String: String], encodedParams: String = "") -> String? {
    let teamID = teamMapping.keys.sorted().last { url.hasPrefix("https://" + $0) }.flatMap { teamMapping[$0] }

    var kind: String?
    var itemID: String?
    for (prefix, name) in prefixes {
      if let groups = SlackText.capture("slack\\.com/archives/(\(prefix)[A-Za-z0-9]+)", in: url) {
        kind = name
        itemID = groups[0]
        break
      }
    }

    var messageID = SlackText.capture("/p([0-9]+)", in: url)?[0]
    if let id = messageID {
      messageID = String(id.prefix(10)) + "." + String(id.dropFirst(10))
    }

    guard let kind, let teamID, let itemID else {
      return nil
    }
    return "slack://\(kind)?team=\(teamID)&id=\(itemID)&message=\(messageID ?? "")&\(encodedParams)"
  }

  /// Returns the title of a Slack window without Slack's decorations, e.g. `* Mike (DM) - Workspace - 2 new items -
  /// Slack` gives `Mike (DM) - Workspace`.
  public static func cleanTitle(_ title: String) -> String {
    var result = SlackText.replace(#"^\*\s*"#, in: title)
    result = SlackText.replace(#"\s+\[Main\]$"#, in: result)
    result = SlackText.replace(#"\s+-\s+Slack$"#, in: result)
    result = SlackText.replace(#"\s+-\s+[0-9]+ new items?$"#, in: result)
    return result
  }

  /// Returns `url` when it is the permalink of a message, nil otherwise.
  public static func messagePermalink(_ url: String) -> String? {
    let pattern = #"^https://[A-Za-z0-9-]+\.slack\.com/archives/[A-Za-z0-9]+/p[0-9]+"#
    return url.range(of: pattern, options: .regularExpression) == nil ? nil : url
  }

  /// Returns `url` without its query, which identifies a permalink.
  public static func withoutQuery(_ url: String) -> String {
    return String(url.prefix { $0 != "?" })
  }

  /// Returns whether `url` is the To-dos tab of the Slack client.
  public static func isTodosURL(_ url: String) -> Bool {
    return SlackText.capture(#"^https://app\.slack\.com/client/[A-Za-z0-9]+/to-dos"#, in: url) != nil
  }

  /// Returns the team ID of the client URL `url`, e.g. `T00000000` of `https://app.slack.com/client/T00000000/...`.
  public static func teamID(ofClientURL url: String) -> String? {
    return SlackText.capture("/client/(T[A-Za-z0-9]+)/", in: url)?[0]
  }

  /// Returns the `<workspace>.slack.com` host of a Slack URL, nil for other URLs.
  public static func workspaceHost(ofURL url: String) -> String? {
    return SlackText.capture("^https://([A-Za-z0-9-]+\\.slack\\.com)/", in: url)?[0]
  }

  /// Returns the host of the workspace of `teamID` in `teamMapping`, with `.slack.com`.
  public static func host(forTeam teamID: String?, mapping teamMapping: [String: String]) -> String? {
    guard let teamID, let domain = teamMapping.keys.sorted().first(where: { teamMapping[$0] == teamID }) else {
      return nil
    }
    return domain.hasSuffix(".slack.com") ? domain : domain + ".slack.com"
  }

  /// Returns the link of a message: https when the workspace `host` is known, else a `slack://` one, nil when neither
  /// is. `ts` is the message timestamp, e.g. `1793123686.123989`.
  public static func todoURL(host: String?, teamID: String?, channel: String, ts: String) -> String? {
    if let host {
      return "https://\(host)/archives/\(channel)/p\(ts.replacingOccurrences(of: ".", with: ""))"
    }
    if let teamID {
      return "slack://channel?team=\(teamID)&id=\(channel)&message=\(ts)"
    }
    return nil
  }
}
