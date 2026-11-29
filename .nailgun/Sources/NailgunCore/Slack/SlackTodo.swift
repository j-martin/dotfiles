import Foundation

/// A to-do of Slack's To-dos tab.
public struct SlackTodo: Equatable, Sendable {
  /// Channel and message timestamp, e.g. `C0A439Q0PNG-1793123686.123989`, else Slack's row ID.
  public var key: String
  public var text: String
  public var author: String?
  /// Channel or conversation name.
  public var location: String?
  /// As shown by Slack, e.g. `Tomorrow at 10:54`.
  public var due: String?
  public var url: String?

  public init(
    key: String, text: String, author: String? = nil, location: String? = nil, due: String? = nil, url: String? = nil
  ) {
    self.key = key
    self.text = text
    self.author = author
    self.location = location
    self.due = due
    self.url = url
  }

  /// Parses a to-do row from its DOM identifier and accessibility description, e.g. `Reminder due Tomorrow at 10:54.
  /// jm. In ext-google-cloud. @alex To be clear…`. `host` is the workspace domain of the window, `teamID` its team.
  public static func parse(identifier: String, description: String, host: String?, teamID: String?) -> SlackTodo {
    var rest = description
    var due: String?
    if let groups = SlackText.capture(#"^Reminder due (.*?)\. (.*)$"#, in: description) {
      due = groups[0]
      rest = groups[1]
    }
    var author: String?
    var location: String?
    var text = rest
    if let groups = SlackText.capture(#"^(.*?)\. In (.*?)\. (.*)$"#, in: rest) {
      author = groups[0]
      location = groups[1]
      text = groups[2]
    }
    text = SlackText.replace(#"\s+Message from [^.]+\. At [^.]+\.$"#, in: text)

    guard let groups = SlackText.capture(#"^([A-Za-z0-9]+)-([0-9]+\.[0-9]+)"#, in: identifier) else {
      return SlackTodo(key: identifier, text: text, author: author, location: location, due: due)
    }
    return SlackTodo(
      key: groups[0] + "-" + groups[1], text: text, author: author, location: location, due: due,
      url: SlackLinks.todoURL(host: host, teamID: teamID, channel: groups[0], ts: groups[1]))
  }
}
