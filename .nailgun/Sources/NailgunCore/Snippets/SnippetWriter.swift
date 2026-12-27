import Foundation
import Yams

/// Writes snippets as YAML, with their keys in a stable order, short snippets on one line, multiline texts as literal
/// blocks and characters such as emojis kept as typed.
public enum SnippetWriter {
  /// Errors writing snippet files.
  public enum WriteError: Error, CustomStringConvertible {
    case notAList(String)
    case roundTrip(String)

    public var description: String {
      switch self {
      case .notAList(let path): return "\(path) is neither a list of snippets nor a group with a snippets list"
      case .roundTrip(let what): return "the YAML written for \(what) does not read back the same"
      }
    }
  }

  // Plain scalars YAML 1.1 reads as something else than a string.
  private static let reservedWords: Set<String> = [
    "y", "n", "yes", "no", "on", "off", "true", "false", "null", "~",
  ]

  /// Returns whether `value` can be written without quotes.
  static func isPlain(_ value: String) -> Bool {
    guard let first = value.unicodeScalars.first, let last = value.unicodeScalars.last else {
      return false
    }
    if reservedWords.contains(value.lowercased()) || Double(value) != nil || Int(value) != nil {
      return false
    }
    if !(CharacterSet.letters.contains(first) || first == "_") || last == " " {
      return false
    }
    if value.contains(": ") || value.contains(" #") || value.hasSuffix(":") {
      return false
    }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _-.!?()/+=@$%^&*'\""))
      .union(CharacterSet(charactersIn: Unicode.Scalar(0x80)!...Unicode.Scalar(0x10FFFF)!))
      .subtracting(CharacterSet(charactersIn: Unicode.Scalar(0x2028)!...Unicode.Scalar(0x2029)!))
    return value.unicodeScalars.allSatisfy { allowed.contains($0) && !CharacterSet.controlCharacters.contains($0) }
  }

  /// Returns `value` as an inline scalar: plain when safe, single quoted without control characters, double quoted
  /// otherwise.
  static func inline(_ value: String, forceQuotes: Bool = false) -> String {
    if !forceQuotes && isPlain(value) {
      return value
    }
    let hasControl = value.unicodeScalars.contains {
      CharacterSet.controlCharacters.contains($0) || $0 == "\u{2028}" || $0 == "\u{2029}" || $0 == "\u{FEFF}"
    }
    if !hasControl && !forceQuotes {
      return "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
    }
    var result = "\""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      case "\n": result += "\\n"
      case "\r": result += "\\r"
      case "\t": result += "\\t"
      default:
        if CharacterSet.controlCharacters.contains(scalar) || scalar == "\u{2028}" || scalar == "\u{2029}"
          || scalar == "\u{FEFF}"
        {
          result +=
            scalar.value <= 0xFFFF ? String(format: "\\u%04X", scalar.value) : String(format: "\\U%08X", scalar.value)
        } else {
          result.unicodeScalars.append(scalar)
        }
      }
    }
    return result + "\""
  }

  /// Returns `value` as a literal block indented by `indent`, or nil when a block cannot keep it exactly.
  static func literalBlock(_ value: String, indent: String) -> String? {
    guard value.contains("\n"), !value.hasPrefix(" "), !value.hasPrefix("\n") else {
      return nil
    }
    var body = value
    var chomping = "-"
    if body.hasSuffix("\n") {
      body.removeLast()
      chomping = body.hasSuffix("\n") ? "+" : ""
      if chomping == "+" {
        return nil
      }
    }
    let lines = body.components(separatedBy: "\n")
    for line in lines {
      let (_, trailing) = SnippetMatcher.splitTrailingSpace(line)
      if !trailing.isEmpty
        || line.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\t" })
      {
        return nil
      }
    }
    return "|" + chomping + "\n" + lines.map { $0.isEmpty ? "" : indent + $0 }.joined(separator: "\n")
  }

  /// Minimum length of a single-line snippet text before `foldedBlock` wraps it into a multiline YAML folded block.
  static let foldedBlockMinLength = 100

  /// Returns `value` as a folded block (`>-`) wrapped at single spaces to at most `maxWidth` characters per line, or
  /// nil when `value` is short, multiline, has leading/trailing spaces or control characters, or has no breakable
  /// single space.
  static func foldedBlock(_ value: String, indent: String, maxWidth: Int = foldedBlockMinLength) -> String? {
    guard value.count > maxWidth, !value.contains("\n"), !value.hasPrefix(" "), !value.hasSuffix(" ") else {
      return nil
    }
    let hasControl = value.unicodeScalars.contains {
      CharacterSet.controlCharacters.contains($0) || $0 == "\u{2028}" || $0 == "\u{2029}" || $0 == "\u{FEFF}"
    }
    guard !hasControl else {
      return nil
    }
    // Split only on single spaces (not runs of spaces), so folding back to spaces preserves exact whitespace.
    var chunks: [String] = []
    var current = ""
    let characters = Array(value)
    var index = 0
    while index < characters.count {
      if characters[index] == " ", index > 0, index + 1 < characters.count,
        characters[index - 1] != " ", characters[index + 1] != " "
      {
        chunks.append(current)
        current = ""
      } else {
        current.append(characters[index])
      }
      index += 1
    }
    chunks.append(current)
    var lines: [String] = []
    var line = ""
    for chunk in chunks {
      if line.isEmpty {
        line = chunk
      } else if line.count + 1 + chunk.count <= maxWidth {
        line += " " + chunk
      } else {
        lines.append(line)
        line = chunk
      }
    }
    if !line.isEmpty {
      lines.append(line)
    }
    guard lines.count > 1 else {
      return nil
    }
    return ">-\n" + lines.map { indent + $0 }.joined(separator: "\n")
  }

  /// Returns `value` after a `key:`, a literal block when it has several lines and a block keeps it exactly, or a
  /// folded block (`>-`) when it is a long single line that wraps cleanly on spaces.
  static func value(_ value: String, indent: String) -> String {
    if let block = literalBlock(value, indent: indent + "  ") {
      return " " + block
    }
    if let block = foldedBlock(value, indent: indent + "  ") {
      return " " + block
    }
    return " " + inline(value)
  }

  /// Returns `key` with `values` as a block list indented by two spaces, or `[]` when empty.
  static func list(_ key: String, _ values: [String], quoted: Bool = false) -> [String] {
    if values.isEmpty {
      return [key + ": []"]
    }
    return [key + ":"] + values.map { "  - " + inline($0, forceQuotes: quoted) }
  }

  /// Returns the `key: value` lines of `snippet`, in a stable order, nested lines indented by two spaces.
  static func lines(_ snippet: Snippet) -> [String] {
    var lines: [String] = []
    if let trigger = snippet.trigger {
      lines.append("trigger: " + inline(trigger))
    }
    if let aliases = snippet.aliases {
      lines += list("aliases", aliases)
    }
    if let desc = snippet.description {
      lines.append("description: " + inline(desc))
    }
    if let spoken = snippet.spoken {
      lines += list("spoken", spoken)
    }
    if let prefix = snippet.prefix {
      lines.append("prefix: " + inline(prefix, forceQuotes: true))
    }
    if let suffix = snippet.suffix {
      switch suffix {
      case .one(let one):
        lines.append("suffix: " + inline(one, forceQuotes: true))
      case .any(let values):
        lines += list("suffix", values, quoted: true)
      }
    }
    if let skipVocabulary = snippet.skipVocabulary {
      lines.append("skipVocabulary: " + (skipVocabulary ? "true" : "false"))
    }
    if let prompts = snippet.prompts {
      lines.append("prompts:")
      lines += prompts.flatMap { promptLines($0) }.map { "  " + $0 }
    }
    lines += ("text:" + value(snippet.text, indent: "")).components(separatedBy: "\n")
    return lines
  }

  static func promptLines(_ prompt: SnippetPrompt) -> [String] {
    var lines = ["name: " + inline(prompt.name)]
    if let label = prompt.label {
      lines.append("label: " + inline(label))
    }
    if let strict = prompt.strict {
      lines.append("strict: " + (strict ? "true" : "false"))
    }
    if let choices = prompt.choices {
      lines.append("choices:")
      for choice in choices {
        if choice.subText == nil && choice.value == choice.text {
          lines.append("  - " + inline(choice.text))
          continue
        }
        var choiceLines = ["text: " + inline(choice.text)]
        if let subText = choice.subText {
          choiceLines.append("subText: " + inline(subText))
        }
        if choice.value != choice.text {
          choiceLines += ("value:" + value(choice.value, indent: "")).components(separatedBy: "\n")
        }
        lines += item(choiceLines).map { "  " + $0 }
      }
    }
    return item(lines)
  }

  /// Returns `lines` as a list item: `- ` before the first line, two spaces before the others.
  static func item(_ lines: [String]) -> [String] {
    return lines.enumerated().map { index, line in
      if index == 0 {
        return "- " + line
      }
      return line.isEmpty ? "" : "  " + line
    }
  }

  /// Returns `snippet` as a block list item.
  public static func item(_ snippet: Snippet) -> String {
    return item(lines(snippet)).joined(separator: "\n")
  }

  /// Returns the items of `snippets`, each preceded by its `comments`, then the `trailing` comments, indented by
  /// `indent`.
  static func items(_ snippets: [Snippet], comments: [Int: [String]], trailing: [String], indent: String) -> String {
    var output: [String] = []
    for (index, snippet) in snippets.enumerated() {
      output += (comments[index] ?? []).map { indent + $0 }
      output += item(lines(snippet)).map { $0.isEmpty ? "" : indent + $0 }
    }
    output += trailing.map { indent + $0 }
    return output.joined(separator: "\n")
  }

  static func header(_ comment: String?) -> String {
    guard let comment else {
      return ""
    }
    return comment.split(separator: "\n", omittingEmptySubsequences: false).map { "# " + $0 }.joined(separator: "\n")
      + "\n"
  }

  /// Returns `group` as a YAML document, `comment` lines first, each snippet preceded by its `comments`, checking that
  /// it reads back the same.
  public static func document(
    _ group: SnippetGroup, comment: String? = nil, comments: [Int: [String]] = [:], trailing: [String] = []
  ) throws -> String {
    var lines: [String] = []
    if let name = group.name {
      lines.append("name: " + inline(name))
    }
    if let aliases = group.aliases {
      lines += list("aliases", aliases)
    }
    if let prefix = group.prefix {
      lines.append("prefix: " + inline(prefix, forceQuotes: true))
    }
    if let suffix = group.suffix {
      switch suffix {
      case .one(let one):
        lines.append("suffix: " + inline(one, forceQuotes: true))
      case .any(let values):
        lines += list("suffix", values, quoted: true)
      }
    }
    if group.snippets.isEmpty && comments.isEmpty && trailing.isEmpty {
      lines.append("snippets: []")
    } else {
      lines.append("snippets:")
      lines.append(items(group.snippets, comments: comments, trailing: trailing, indent: "  "))
    }
    let yaml = header(comment) + lines.joined(separator: "\n") + "\n"
    let (parsed, errors) = try SnippetLoader.parse(yaml, source: "document")
    if !errors.isEmpty || parsed != group {
      throw WriteError.roundTrip(group.name ?? "the group")
    }
    return yaml
  }

  /// Returns `snippets` as a YAML list document, `comment` lines first, each snippet preceded by its `comments`,
  /// checking that it reads back the same.
  public static func listDocument(
    _ snippets: [Snippet], comment: String? = nil, comments: [Int: [String]] = [:], trailing: [String] = []
  ) throws -> String {
    let body =
      snippets.isEmpty && comments.isEmpty && trailing.isEmpty
      ? "[]" : items(snippets, comments: comments, trailing: trailing, indent: "")
    let yaml = header(comment) + body + "\n"
    let (parsed, errors) = try SnippetLoader.parse(yaml, source: "document.yaml")
    if !errors.isEmpty || parsed.snippets != snippets {
      throw WriteError.roundTrip("the snippets")
    }
    return yaml
  }

  /// Appends `snippet` to the list of snippets in the file at `path`, created when missing, keeping its content; a
  /// group file is rewritten as `snippets fmt` would, keeping its comments.
  public static func append(_ snippet: Snippet, to path: String) throws {
    let manager = FileManager.default
    if !manager.fileExists(atPath: path) {
      try manager.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try listDocument([snippet]).write(toFile: path, atomically: true, encoding: .utf8)
      return
    }
    var content = try String(contentsOfFile: path, encoding: .utf8)
    if !canAppend(content) {
      throw WriteError.notAList(path)
    }
    if (try? Yams.compose(yaml: content))??.mapping != nil {
      let updated = try SnippetFormatter.appending(snippet, to: content, source: path)
      try updated.write(toFile: path, atomically: true, encoding: .utf8)
      return
    }
    if content.trimmingCharacters(in: .whitespacesAndNewlines) == "[]" {
      content = ""
    }
    if !content.isEmpty && !content.hasSuffix("\n") {
      content += "\n"
    }
    content += try listDocument([snippet])
    try content.write(toFile: path, atomically: true, encoding: .utf8)
  }

  /// Returns whether `content` is empty, a list of snippets, or a group with a `snippets` list, that `append` can add
  /// to.
  static func canAppend(_ content: String) -> Bool {
    guard let node = try? Yams.compose(yaml: content) else {
      return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    return node.sequence != nil || node.mapping?["snippets"]?.sequence != nil
  }

  /// Returns the files a snippet can be added to: `defaultFile` first when it exists, then the other snippet files of
  /// its directory `append` can add to, lists or groups, sorted.
  public static func targetFiles(defaultFile: String) -> [String] {
    let directory = (defaultFile as NSString).deletingLastPathComponent
    let others = SnippetLoader.files(in: directory)
      .map { (directory as NSString).appendingPathComponent($0) }
      .filter { $0 != defaultFile && canAppend(to: $0) }
    let first = FileManager.default.fileExists(atPath: defaultFile) && canAppend(to: defaultFile) ? [defaultFile] : []
    return first + others
  }

  /// A file a snippet can be saved to, private or public.
  public struct Target: Equatable, Sendable {
    public var file: String
    public var isPublic: Bool

    public init(file: String, isPublic: Bool) {
      self.file = file
      self.isPublic = isPublic
    }
  }

  /// Returns the files a new snippet can be saved to: the private ones of `targetFiles(defaultFile:)` first, the
  /// default, then the list files of `publicDirectory`.
  public static func targets(defaultFile: String, publicDirectory: String?) -> [Target] {
    let privateFiles = targetFiles(defaultFile: defaultFile).map { Target(file: $0, isPublic: false) }
    let publicFiles =
      (publicDirectory.map { directory in
        SnippetLoader.files(in: directory).map { (directory as NSString).appendingPathComponent($0) }
          .filter { FileManager.default.fileExists(atPath: $0) && canAppend(to: $0) }
      } ?? []).map { Target(file: $0, isPublic: true) }
    return privateFiles + publicFiles
  }

  /// Returns the path of a new group named `name` in `directory`, a list file named in kebab case, e.g.
  /// `Work Notes` -> `work-notes.yaml`, read back as `Work Notes`; nil when the name has no letter or digit.
  public static func newGroupFile(named name: String, in directory: String) -> String? {
    let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }
    guard !words.isEmpty else {
      return nil
    }
    return (directory as NSString).appendingPathComponent(words.joined(separator: "-") + ".yaml")
  }

  /// Returns whether the file at `path` is missing, or a list of snippets that `append` can add to.
  public static func canAppend(to path: String) -> Bool {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
      return !FileManager.default.fileExists(atPath: path)
    }
    return canAppend(content)
  }
}
