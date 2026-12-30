import Foundation

/// The actions of the clipboard picker's ⌘S picker: what a clip can do with the spaces.
public enum ClipSpaceAction: CaseIterable, Equatable, Sendable {
  case createSpace
  case addTask
  case addPullRequest
  case review
  case checkOut
  case addContext
  case intake
  case promptAgent
  case scratch

  /// The row of the action in the picker.
  public var title: String {
    switch self {
    case .createSpace: return "Create its space"
    case .addTask: return "Add it to a space's tasks"
    case .addPullRequest: return "Add it to a space's pull requests"
    case .review: return "Make its review space"
    case .checkOut: return "Check it out in a space or a new one"
    case .addContext: return "Add it to a space's contexts"
    case .intake: return "Start work from it: ticket, space and agent (space intake)"
    case .promptAgent: return "Prompt an agent with it, picked as with hyper+shift+i"
    case .scratch: return "Start an agent on it in a new scratch space"
    }
  }

  /// Returns the actions that apply to `entry`, in the order the picker lists them: a Jira issue makes or joins a
  /// space, a pull request (fetched or not yet, see `ClipboardEntry.pullRequestURL`) makes its space, is added to one,
  /// reviewed or checked out, another URL (a Slack link included) is a context, and any text can start work (`space
  /// intake`), prompt a running or new agent (`herdr.promptWith`), or be the prompt of a scratch agent. An image can
  /// only be pasted into a running agent with a prompt (`herdr.promptWithImage`).
  public static func applying(to entry: ClipboardEntry) -> [ClipSpaceAction] {
    if entry.image != nil, !entry.redacted {
      return [.promptAgent]
    }
    guard entry.isText, !entry.redacted else {
      return []
    }
    return allCases.filter { action in
      switch action {
      case .createSpace: return entry.jiraIssue != nil || entry.pullRequestURL != nil
      case .addTask: return entry.jiraIssue != nil
      case .addPullRequest, .review, .checkOut: return entry.pullRequestURL != nil
      case .addContext: return entry.webURL != nil && entry.jiraIssue == nil && entry.pullRequestURL == nil
      case .intake, .promptAgent, .scratch: return true
      }
    }
  }
}

/// The actions of the clipboard picker's ⌘M picker: the ways a clip can be pasted besides as it is.
public enum ClipPasteAction: CaseIterable, Equatable, Sendable {
  case link
  case markdown
  case codeBlock
  case quote
  case quoteAsCode
  case unwrapped
  case csv
  case plainQuote
  case plainCodeBlock
  case inlineCode
  case details
  case richCode

  /// Returns the row of the action in the picker for `entry`.
  public func title(for entry: ClipboardEntry) -> String {
    switch self {
    case .link: return "Markdown link"
    case .markdown: return entry.hasTable ? "Markdown table" : "Markdown"
    case .codeBlock: return "Terminal output as a code block"
    case .quote: return entry.comment != nil ? "Quote the comment" : "Quote under its page link"
    case .quoteAsCode: return "Quote as code under its page link"
    case .unwrapped: return "Unwrapped, the terminal's line breaks joined"
    case .csv: return "CSV"
    case .plainQuote: return "Quote"
    case .plainCodeBlock: return "Code block"
    case .inlineCode: return "Inline code"
    case .details: return "Collapsible details"
    case .richCode: return "Rich text in a monospace font, as code"
    }
  }

  /// Whether it is a plain Markdown action, see `plainText`.
  public var isPlain: Bool {
    return plainText("x") != nil
  }

  /// Returns the text of the plain Markdown actions, every text clip's whatever it knows about it, nil for the others
  /// (they need the clip's metadata or files).
  public func plainText(_ text: String) -> String? {
    switch self {
    case .plainQuote: return Markdown.quote(text)
    case .plainCodeBlock: return Markdown.codeBlock(text)
    case .inlineCode: return Markdown.inlineCode(text)
    case .details: return Markdown.details(text)
    default: return nil
    }
  }

  /// Returns the actions that apply to `entry`, in the order the picker lists them: a link to what it refers to, its
  /// HTML or table as Markdown, a terminal's text as a code block or unwrapped, a quote under its page, a table as CSV,
  /// then, for any text, a quote, a code block, inline code (one line) and collapsible details.
  public static func applying(to entry: ClipboardEntry) -> [ClipPasteAction] {
    guard entry.isText, !entry.redacted else {
      return []
    }
    return allCases.filter { action in
      switch action {
      case .link: return ClipMarkdown.link(entry) != nil
      case .markdown: return entry.html != nil || entry.hasTable
      case .codeBlock: return TerminalLog.isTerminal(entry) && TerminalLog.markdown(entry.text) != nil
      case .quote: return entry.canQuote
      case .quoteAsCode: return entry.canQuote && entry.comment == nil
      case .unwrapped: return TerminalLog.isTerminal(entry) && TerminalLog.unwrapped(entry.text) != nil
      case .csv: return entry.hasTable || entry.hasMarkdownTable
      case .plainQuote, .plainCodeBlock, .inlineCode, .details: return action.plainText(entry.text) != nil
      case .richCode: return entry.text.contains { !$0.isWhitespace }
      }
    }
  }

  /// Returns what the action pastes of `entry`, `html` being the content of its HTML file, nil when there is nothing
  /// to paste so: a link to what it refers to, its HTML or table as Markdown, its terminal text as a code block or
  /// unwrapped, a quote under its page (as code when asked or when its HTML is monospaced, see `HTMLCode`), a pull
  /// request comment quoted with its author, its table as CSV, or the plain Markdown of `plainText`.
  public func output(for entry: ClipboardEntry, html: String?) -> String? {
    switch self {
    case .link: return ClipMarkdown.link(entry)
    case .markdown: return HTMLMarkdown.markdown(html: html, text: entry.text)
    case .codeBlock: return TerminalLog.markdown(entry.text)
    case .quote, .quoteAsCode: return quote(entry, html: html)
    case .unwrapped: return TerminalLog.unwrapped(entry.text)
    case .csv: return CSVTable.csv(html: html, text: entry.text)
    case .plainQuote, .plainCodeBlock, .inlineCode, .details: return plainText(entry.text)
    case .richCode: return entry.text
    }
  }

  /// Returns the rich text the action pastes along its text, nil for an action pasting text only: `text` in a
  /// monospace font for `richCode`, a `<code>` on one line, else a `<pre>` keeping its lines and spaces.
  public func html(_ text: String) -> String? {
    guard self == .richCode else {
      return nil
    }
    let escaped = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
    let style = "font-family: Menlo, Monaco, 'Courier New', Courier, monospace;"
    if !text.contains("\n") {
      return "<code style=\"\(style)\">\(escaped)</code>"
    }
    return "<pre style=\"\(style) white-space: pre;\">\(escaped)</pre>"
  }

  /// Returns the quote of `entry` under a link to its page, see `output(for:html:)`.
  private func quote(_ entry: ClipboardEntry, html: String?) -> String? {
    if let comment = entry.comment, self == .quote {
      return ClipMarkdown.commentQuote(comment, pullRequest: entry.pullRequest, url: entry.text)
    }
    guard let source = entry.source else {
      return nil
    }
    if self == .quoteAsCode || html.map(HTMLCode.isMonospaced(html:)) == true {
      return ClipMarkdown.codeQuote(entry.text, source: source)
    }
    return ClipMarkdown.quote(html.flatMap(HTMLMarkdown.markdown(html:)) ?? entry.text, source: source)
  }
}
