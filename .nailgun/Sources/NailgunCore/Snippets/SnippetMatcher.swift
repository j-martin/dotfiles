import Foundation

/// Values of the placeholders replaced by `SnippetMatcher.render`.
public struct SnippetValues: Sendable {
  /// Replaces `{date:short}`.
  public var date: String
  /// Replaces `{time:short}`.
  public var time: String
  /// Replaces `{clipboard}`, `{clipboard:quote}` as a Markdown quote, `{clipboard:code}` as a code block,
  /// `{clipboard:inline}` as inline code (as is over several lines), `{clipboard:details}` in a collapsible block, its
  /// summary at the cursor, and `{clipboard:link}` as a link to it without `clipboardLink`.
  public var clipboard: String
  /// The text clips of the clipboard history, the latest first: `{clipboard:1}` is the first, `{clipboard:2}` the next.
  public var clips: [String]
  /// Replaces `{clipboard:link}`: the Markdown link of the clipboard from its metadata, as ⌘M pastes it in the
  /// clipboard picker, or for text copied from a page, the page's link then the text quoted
  /// (`ClipMarkdown.linkOrQuote`); nil when unknown, then `[{cursor}](clipboard)`.
  public var clipboardLink: String?
  /// Whether `{clipboard:code}` and `{clipboard:inline}` are also pasted as rich text, for the apps of
  /// `SnippetsConfig.richTextApps`.
  public var richText: Bool

  public init(
    date: String, time: String, clipboard: String, clips: [String] = [], clipboardLink: String? = nil,
    richText: Bool = false
  ) {
    self.date = date
    self.time = time
    self.clipboard = clipboard
    self.clips = clips
    self.clipboardLink = clipboardLink
    self.richText = richText
  }

  /// Returns the values for `now`, e.g. `2026-11-28` and `14:30`.
  public static func current(
    now: Date = Date(), clipboard: String, clips: [String] = [], clipboardLink: String? = nil, richText: Bool = false
  ) -> SnippetValues {
    let date = DateFormatter()
    date.dateFormat = "yyyy-MM-dd"
    let time = DateFormatter()
    time.dateFormat = "HH:mm"
    return SnippetValues(
      date: date.string(from: now), time: time.string(from: now), clipboard: clipboard, clips: clips,
      clipboardLink: clipboardLink, richText: richText)
  }
}

/// Rendered snippet text, see `SnippetMatcher.render`.
public struct RenderedSnippet: Equatable, Sendable {
  /// Pasted text, without its trailing spaces.
  public var text: String
  /// Characters to move the cursor left by after typing `trailing`, to put it where `{cursor}` was.
  public var cursorBack: Int
  /// Trailing spaces and tabs, typed after pasting since apps trim them.
  public var trailing: String
  /// Rich text pasted along with `text`, its code monospaced and followed by a plain space; nil for plain text only.
  public var html: String?

  /// Returns the paste of `text`, typing `trailing` after it, then moving the cursor `cursorBack` characters left.
  public init(text: String, cursorBack: Int = 0, trailing: String = "", html: String? = nil) {
    self.text = text
    self.cursorBack = cursorBack
    self.trailing = trailing
    self.html = html
  }
}

/// Summary of a snippet group in the group picker.
public struct SnippetGroupSummary: Equatable, Sendable {
  public var name: String
  public var count: Int
  public var keywords: [String]
}

/// Flattening, matching and rendering of snippets, free of AppKit so it can be tested.
public enum SnippetMatcher {
  /// Suffix lists a group or snippet can use by name, e.g. `suffix: sentence`.
  public static let namedSuffixes: [String: [String]] = [
    "sentence": [" ", ".", ",", ":", ";", "!", "?", ")", "]", "}", "\""]
  ]

  /// Name of the group of the snippets without one, in the group picker.
  public static let ungrouped = "Ungrouped"

  /// Returns whether `character` is whitespace for the matcher: space, tab, newline, return, vertical tab or form feed.
  static func isSpace(_ character: Character) -> Bool {
    return character == " " || character == "\t" || character == "\n" || character == "\r" || character == "\r\n"
      || character == "\u{0B}" || character == "\u{0C}"
  }

  /// Returns whether `text` is not empty and only whitespace.
  static func isBlank(_ text: String) -> Bool {
    return !text.isEmpty && text.allSatisfy(isSpace)
  }

  /// Returns `text` without its trailing whitespace, and that whitespace.
  static func splitTrailingSpace(_ text: String) -> (String, String) {
    var end = text.endIndex
    while end > text.startIndex {
      let previous = text.index(before: end)
      if !isSpace(text[previous]) {
        break
      }
      end = previous
    }
    return (String(text[..<end]), String(text[end...]))
  }

  /// Returns `suffix` as a list, a named suffix replaced by its list, e.g. `sentence`.
  static func suffixList(_ suffix: SnippetSuffix) -> [String] {
    switch suffix {
    case .any(let values): return values
    case .one(let value): return namedSuffixes[value] ?? [value]
    }
  }

  /// Returns copies of `snippets` with every trigger and alias wrapped by `prefix` and `suffix`,
  /// e.g. `lgtm` -> `;lgtm `. With a list of suffixes, e.g. `sentence`, each one ends a trigger: `suod `, `suod.`, ...
  /// See `appendFor` for the suffix added back after the text.
  public static func withSeparators(_ snippets: [Snippet], prefix: String, suffix: SnippetSuffix) -> [Snippet] {
    return snippets.map { snippet in
      let snippetPrefix = snippet.prefix ?? prefix
      let snippetSuffix = snippet.suffix ?? suffix
      let suffixes = suffixList(snippetSuffix)
      var triggers: [String] = []
      var shown: [String] = []
      for trigger in snippet.triggers {
        shown.append(snippetPrefix + trigger + (suffixes.first ?? ""))
        for end in suffixes {
          triggers.append(snippetPrefix + trigger + end)
        }
      }
      var addedBack: [String]? = nil
      switch snippetSuffix {
      case .any(let values):
        addedBack = values
      case .one(let value):
        if let named = namedSuffixes[value] {
          addedBack = named
        } else if isBlank(value) {
          addedBack = [value]
        }
      }
      return Snippet(
        trigger: triggers.first,
        text: snippet.text,
        prompts: snippet.prompts,
        description: snippet.description,
        aliases: triggers.count > 1 ? Array(triggers.dropFirst()) : nil,
        suffixes: addedBack,
        shown: shown.isEmpty ? nil : shown,
        source: snippet.source,
        sourceIndex: snippet.sourceIndex
      )
    }
  }

  /// Returns what to type after the text of `snippet` when `trigger` expanded it, empty for nothing.
  /// The suffix that ended the trigger is added back, except a whitespace one longer than a character:
  /// `lgtm ` -> ` `, `np  ` -> ``, `suod.` -> `.`.
  public static func appendFor(_ snippet: Snippet, trigger: String) -> String {
    var best = ""
    for suffix in snippet.suffixes ?? [] where suffix.count > best.count && trigger.hasSuffix(suffix) {
      best = suffix
    }
    if best.count > 1 && isBlank(best) {
      return ""
    }
    return best
  }

  /// Returns the snippets of `groups`, each wrapped by its group prefix and suffix or the defaults. Snippets with the
  /// same wrapped trigger are all kept, see `matches`.
  public static func flatten(_ groups: [SnippetGroup], prefix: String, suffix: String) -> [Snippet] {
    var snippets: [Snippet] = []
    for group in groups {
      var wrapped = withSeparators(group.snippets, prefix: group.prefix ?? prefix, suffix: group.suffix ?? .one(suffix))
      for index in wrapped.indices {
        wrapped[index].group = group.name
        wrapped[index].keywords = group.aliases
      }
      snippets += wrapped
    }
    return snippets
  }

  /// Returns the text of `snippet`, shown in the picker.
  public static func preview(_ snippet: Snippet) -> String {
    return snippet.text
  }

  /// Returns `text` with its whitespace runs collapsed to a space, and trimmed.
  public static func singleLine(_ text: String) -> String {
    return text.split(whereSeparator: isSpace).joined(separator: " ")
  }

  /// Returns the label of `snippet` in the picker, e.g. `GitHub - Re-review`, or `Re-review` when `withoutGroup`.
  public static func label(_ snippet: Snippet, withoutGroup: Bool = false) -> String {
    let name = snippet.description ?? singleLine(preview(snippet))
    if let group = snippet.group, !withoutGroup {
      return group + " - " + name
    }
    return name
  }

  /// Returns the alert shown when the typed `trigger` expands `snippet`: the trigger, then its label.
  public static func expandedAlert(_ snippet: Snippet, trigger: String) -> String {
    "Snippets - " + trigger.trimmingCharacters(in: .whitespacesAndNewlines) + " → " + label(snippet)
  }

  /// Returns the log line of the typed `trigger` expanding `snippet`: the trigger, its group and its file, never its
  /// text, which may be private.
  public static func expandedLog(_ snippet: Snippet, trigger: String) -> String {
    var line = "Expanded " + trigger.trimmingCharacters(in: .whitespacesAndNewlines)
    if let group = snippet.group {
      line += " of " + group
    }
    if let source = snippet.source {
      line += " from " + (source as NSString).lastPathComponent
    }
    return line
  }

  /// Returns the groups of `snippets`, in order of first appearance.
  public static func groups(_ snippets: [Snippet]) -> [SnippetGroupSummary] {
    var result: [SnippetGroupSummary] = []
    var indexByName: [String: Int] = [:]
    for snippet in snippets {
      let name = snippet.group ?? ungrouped
      if let index = indexByName[name] {
        result[index].count += 1
        continue
      }
      indexByName[name] = result.count
      result.append(SnippetGroupSummary(name: name, count: 1, keywords: snippet.keywords ?? []))
    }
    return result
  }

  /// Name of the snippet picker's first tab, listing every group's snippets.
  public static let allTab = "All"

  /// Returns the tabs of the snippet picker: `allTab`, then the groups of `snippets` in order of first appearance.
  public static func tabs(_ snippets: [Snippet]) -> [String] {
    return [allTab] + groups(snippets).map(\.name)
  }

  /// Returns the snippets listed by the picker tab named `tab`: all of them for `allTab`, else its group's.
  public static func inTab(_ snippets: [Snippet], tab: String) -> [Snippet] {
    return tab == allTab ? snippets : inGroup(snippets, name: tab)
  }

  /// Returns the snippets of the group named `name`, the ones without a group for `ungrouped`.
  public static func inGroup(_ snippets: [Snippet], name: String) -> [Snippet] {
    return snippets.filter { ($0.group ?? ungrouped) == name }
  }

  /// Returns whether `query` matches the label, triggers, group aliases and text of `snippet` with the shared picker
  /// matcher.
  public static func matchesQuery(_ snippet: Snippet, query: String) -> Bool {
    return FuzzyMatcher.matches(searchText(snippet), query: query)
  }

  /// Returns the indices of the `snippets` matching `query` (see `matchesQuery`) in tiers (`FuzzyMatcher.exactTiers`):
  /// those whose label, triggers or group aliases hold the query exactly, the other exact matches (in their text),
  /// then the others, each in the order of `snippets`.
  public static func matchingTiers(_ snippets: [Snippet], query: String) -> [[Int]] {
    return FuzzyMatcher.exactTiers(
      Array(snippets.indices), query: query, text: { searchText(snippets[$0]) }, own: { name(snippets[$0]) })
  }

  /// The label, triggers and group aliases of `snippet`, what names it.
  private static func name(_ snippet: Snippet) -> String {
    return [label(snippet), snippet.triggers.joined(separator: " "), (snippet.keywords ?? []).joined(separator: " ")]
      .joined(separator: " ")
  }

  /// The text the pickers search for `snippet`: its name, then its text.
  private static func searchText(_ snippet: Snippet) -> String {
    return name(snippet) + " " + preview(snippet)
  }

  /// Returns the length, in characters, of the longest trigger or alias.
  public static func maxTriggerLength(_ snippets: [Snippet]) -> Int {
    return snippets.flatMap(\.triggers).map(\.count).max() ?? 0
  }

  /// Returns how many typed characters to keep: the longest trigger plus the character before it.
  public static func bufferLength(_ snippets: [Snippet]) -> Int {
    return maxTriggerLength(snippets) + 1
  }

  /// Returns `buffer` with `characters` appended, keeping only its last `maxLength` characters.
  public static func push(_ buffer: String, _ characters: String, maxLength: Int) -> String {
    let result = buffer + characters
    let excess = result.count - maxLength
    if excess > 0 {
      return String(result.dropFirst(excess))
    }
    return result
  }

  /// Returns `buffer` without its last character.
  public static func pop(_ buffer: String) -> String {
    return String(buffer.dropLast())
  }

  // Vim normal-mode commands entering insert mode, matched at the end of the keys typed before a trigger.
  // The buffer only resets on escape, so it also holds the normal-mode keys typed before them, e.g. `kkjciw`.
  nonisolated(unsafe) private static let vimInsertCommands: [Regex<Substring>] = [
    try! Regex("[iaIAoOsSC]$", as: Substring.self),  // i, a, o, gi, ...
    try! Regex("c[ia]?[A-Za-z]$", as: Substring.self),  // cc, cw, ciw, caw, cb, ...
    try! Regex("c[tTfF].$", as: Substring.self),  // ct., cf), ...
    try! Regex("[vV]\\S*[cs]$", as: Substring.self),  // Vjc, v$s, vi(c, ... in visual mode, S and C are above.
  ]

  /// Returns whether `keys` end with a vim command entering insert mode, e.g. `kkciw` or `Vj}c`.
  public static func endsWithVimInsert(_ keys: String) -> Bool {
    return vimInsertCommands.contains { keys.firstMatch(of: $0) != nil }
  }

  /// Returns whether `character` is part of a word: an ASCII letter or digit, `_`, or any non-ASCII character, e.g. `é`.
  static func isWordCharacter(_ character: Character) -> Bool {
    guard character.isASCII else {
      return true
    }
    return character == "_" || character.isLetter || character.isNumber
  }

  /// Returns whether `trigger` ends `buffer` as its own word, at the start of the buffer or after a non-word character.
  /// This keeps emoticons like `:/` from expanding inside words, e.g. `https://`, but allows `(suod `.
  /// With `vim`, it also matches after the normal-mode keys of a vim command entering insert mode, e.g. `ciw;lgtm `.
  static func endsWithWord(_ buffer: String, trigger: String, vim: Bool) -> Bool {
    if trigger.isEmpty || !buffer.hasSuffix(trigger) {
      return false
    }
    let before = buffer.dropLast(trigger.count)
    guard let last = before.last, isWordCharacter(last) else {
      return true
    }
    if !vim {
      return false
    }
    // Visual motions are not all word characters, e.g. `V}c`, so the keys since the last whitespace are checked.
    let keys = before.reversed().prefix { !isSpace($0) }.reversed()
    return endsWithVimInsert(String(keys))
  }

  /// Returns the snippets with the longest trigger or alias that ends `buffer` as its own word, in order, and that
  /// trigger. Several snippets share it when it is a duplicate, to pick from.
  public static func findMatches(_ buffer: String, in snippets: [Snippet], vim: Bool = false) -> (
    snippets: [Snippet], trigger: String
  )? {
    guard let match = findMatch(buffer, in: snippets, vim: vim) else {
      return nil
    }
    return (snippets.filter { $0.triggers.contains(match.trigger) }, match.trigger)
  }

  /// Returns the snippet with the longest trigger or alias that ends `buffer` as its own word, and that trigger.
  public static func findMatch(_ buffer: String, in snippets: [Snippet], vim: Bool = false) -> (
    snippet: Snippet, trigger: String
  )? {
    var best: (snippet: Snippet, trigger: String)? = nil
    for snippet in snippets {
      for trigger in snippet.triggers
      where endsWithWord(buffer, trigger: trigger, vim: vim) && trigger.utf8.count > (best?.trigger.utf8.count ?? -1) {
        best = (snippet, trigger)
      }
    }
    return best
  }

  /// Returns `text` as a Markdown quote, without its trailing newlines: `a\n\nb\n` -> `> a\n>\n> b`.
  public static func markdownQuote(_ text: String) -> String {
    var normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
    while normalized.hasSuffix("\n") {
      normalized.removeLast()
    }
    return normalized.components(separatedBy: "\n")
      .map { $0.isEmpty ? ">" : "> " + $0 }
      .joined(separator: "\n")
  }

  /// Returns `text` without its trailing blank lines, e.g. the final newline of a file snippet: `a \n\n` -> `a `.
  static func withoutTrailingLines(_ text: String) -> String {
    let (content, trailing) = splitTrailingSpace(text)
    guard let newline = trailing.firstIndex(where: { $0 == "\n" || $0 == "\r\n" }) else {
      return text
    }
    return content + trailing[..<newline]
  }

  nonisolated(unsafe) private static let placeholderPattern = try! Regex("\\{[A-Za-z0-9:]+\\}", as: Substring.self)

  /// Returns `text` with its placeholders replaced, without `{cursor}`, trailing blank lines and trailing spaces.
  /// Apps trim trailing spaces when pasting, so they are typed after the text instead.
  public static func render(_ text: String, values: SnippetValues) -> RenderedSnippet {
    let replacements = [
      "{date:short}": values.date,
      "{time:short}": values.time,
      "{clipboard}": values.clipboard,
      "{clipboard:quote}": markdownQuote(values.clipboard),
      "{clipboard:code}": Markdown.codeBlock(values.clipboard),
      "{clipboard:inline}": Markdown.inlineCode(values.clipboard) ?? values.clipboard,
      "{clipboard:details}": Markdown.details(values.clipboard, summary: "{cursor}"),
      "{clipboard:link}": values.clipboardLink ?? "[{cursor}](\(values.clipboard))",
    ]
    var rendered = text.replacing(placeholderPattern) { match in
      let placeholder = String(match.output)
      if let replacement = replacements[placeholder] {
        return replacement
      }
      if placeholder.hasPrefix("{clipboard:"), let index = Int(placeholder.dropFirst(11).dropLast()), index >= 1 {
        return index <= values.clips.count ? values.clips[index - 1] : ""
      }
      return placeholder
    }
    var cursorBack = 0
    if let cursor = rendered.range(of: "{cursor}") {
      let before = String(rendered[..<cursor.lowerBound])
      rendered = withoutTrailingLines(before + rendered[cursor.upperBound...])
      cursorBack = max(0, rendered.count - before.count)
    } else {
      rendered = withoutTrailingLines(rendered)
    }
    let (content, trailing) = splitTrailingSpace(rendered)
    let html = values.richText && cursorBack == 0 ? richText(text, values: values, replacements: replacements) : nil
    return RenderedSnippet(text: content, cursorBack: cursorBack, trailing: html == nil ? trailing : "", html: html)
  }

  /// Returns the HTML of `text` whose `{clipboard:code}` and `{clipboard:inline}` are code, followed by a plain space so
  /// the text typed after it is not code; nil without either placeholder.
  static func richText(_ text: String, values: SnippetValues, replacements: [String: String]) -> String? {
    let source = splitTrailingSpace(withoutTrailingLines(text)).0
    guard source.contains("{clipboard:code}") || source.contains("{clipboard:inline}") else {
      return nil
    }
    let monospace = "font-family: monospace"
    let html = source.replacing(placeholderPattern) { match in
      let placeholder = String(match.output)
      switch placeholder {
      case "{clipboard:code}":
        return "<pre style=\"\(monospace)\"><code>\(escapeHTML(values.clipboard))</code></pre>"
      case "{clipboard:inline}":
        return "<code style=\"\(monospace)\">\(escapeHTML(values.clipboard))</code>"
      default:
        return escapeHTML(replacements[placeholder] ?? placeholder)
      }
    }
    return html + "<span>&nbsp;</span>"
  }

  /// Returns `text` with its HTML special characters escaped.
  static func escapeHTML(_ text: String) -> String {
    return text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
  }

  /// Returns the YAML flow mapping header of a file snippet and its content without the header line, or nil without a header.
  /// The header is the first `# {...}` line of the `#` comment block starting the file, e.g. after a shebang.
  public static func splitHeader(_ content: String) -> (header: String, text: String)? {
    let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    for (index, rawLine) in lines.enumerated() {
      let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
      let trimmed = line.drop(while: isSpace)
      if !trimmed.hasPrefix("#") {
        return nil
      }
      let comment = trimmed.dropFirst().drop(while: isSpace)
      let (header, _) = splitTrailingSpace(String(comment))
      if header.hasPrefix("{") && header.hasSuffix("}") {
        let before = lines[..<index].map { $0 + "\n" }.joined()
        return (header, before + lines[(index + 1)...].joined(separator: "\n"))
      }
    }
    return nil
  }
}
