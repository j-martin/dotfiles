import Foundation
import Yams

/// Rewrites snippet files in the style of `SnippetWriter`: block mappings and lists, two space indents, keys in a
/// stable order. The comment block starting the file is kept, and the other full line comments, e.g. commented out
/// snippets, are kept before the snippet that followed them.
public enum SnippetFormatter {
  /// Returns `content` formatted, throwing when it has invalid snippets or does not read back the same.
  public static func format(_ content: String, source: String) throws -> String {
    return try render(content, source: source, adding: nil)
  }

  /// Returns `content` with `snippet` added after its last snippet, formatted like `format`.
  public static func appending(_ snippet: Snippet, to content: String, source: String) throws -> String {
    return try render(content, source: source, adding: snippet)
  }

  /// Returns `content` without its snippet at `index`, formatted like `format`, the comments before it kept before the
  /// next one.
  public static func removing(at index: Int, from content: String, source: String) throws -> String {
    return try render(content, source: source, adding: nil, removing: index)
  }

  private static func render(
    _ content: String, source: String, adding snippet: Snippet?, removing removed: Int? = nil
  ) throws -> String {
    var (group, errors) = try SnippetLoader.parse(content, source: source)
    if !errors.isEmpty {
      throw SnippetWriter.WriteError.roundTrip(source + ": " + errors.joined(separator: ", "))
    }
    let lines = content.components(separatedBy: "\n")
    var headerEnd = 0
    while headerEnd < lines.count && isCommentOrBlank(lines[headerEnd]) {
      headerEnd += 1
    }
    var header = Array(lines[..<headerEnd])
    while let last = header.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
      header.removeLast()
    }
    var (comments, trailing) = itemComments(Array(lines[headerEnd...]))
    if let removed {
      guard group.snippets.indices.contains(removed) else {
        throw SnippetWriter.WriteError.roundTrip(source + ": no snippet \(removed + 1)")
      }
      group.snippets.remove(at: removed)
      (comments, trailing) = commentsWithout(
        removed, comments: comments, trailing: trailing, count: group.snippets.count)
    }
    if let snippet {
      group.snippets.append(snippet)
    }
    let headerText = header.isEmpty ? "" : header.joined(separator: "\n") + "\n\n"
    let isList = (try? Yams.compose(yaml: content))??.sequence != nil
    let body =
      isList
      ? try SnippetWriter.listDocument(group.snippets, comments: comments, trailing: trailing)
      : try SnippetWriter.document(group, comments: comments, trailing: trailing)
    return headerText + body
  }

  /// What `formatFiles` did.
  public struct FilesResult: Equatable, Sendable {
    /// Files not formatted, rewritten unless only checked.
    public var changed: [String] = []
    /// A message per file that could not be read, formatted or written.
    public var failures: [String] = []
  }

  /// Returns the YAML snippet files of `directories`, in order.
  public static func yamlFiles(in directories: [String]) -> [String] {
    return directories.flatMap { directory in
      SnippetLoader.files(in: directory).filter { $0.hasSuffix(".yaml") || $0.hasSuffix(".yml") }
        .map { (directory as NSString).appendingPathComponent($0) }
    }
  }

  /// Formats `files`, rewriting the ones that change unless `checkOnly`.
  public static func formatFiles(_ files: [String], checkOnly: Bool = false) -> FilesResult {
    var result = FilesResult()
    for file in files {
      do {
        let content = try String(contentsOfFile: file, encoding: .utf8)
        let formatted = try format(content, source: file)
        if formatted == content {
          continue
        }
        result.changed.append(file)
        if !checkOnly {
          try formatted.write(toFile: file, atomically: true, encoding: .utf8)
        }
      } catch {
        result.failures.append("\(file): \(error)")
      }
    }
    return result
  }

  /// Returns the item `comments` once the item at `removed` is gone: its comments move to the next item, or to the
  /// `trailing` ones when it was the last of the `count` left, and the later items' shift down.
  static func commentsWithout(
    _ removed: Int, comments: [Int: [String]], trailing: [String], count: Int
  ) -> ([Int: [String]], [String]) {
    var shifted: [Int: [String]] = [:]
    for (index, lines) in comments where index != removed {
      shifted[index > removed ? index - 1 : index] = lines
    }
    let moved = comments[removed] ?? []
    if moved.isEmpty {
      return (shifted, trailing)
    }
    if removed < count {
      shifted[removed] = moved + (shifted[removed] ?? [])
      return (shifted, trailing)
    }
    return (shifted, moved + trailing)
  }

  static func isCommentOrBlank(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty || trimmed.hasPrefix("#")
  }

  /// Returns the full line comments of `lines`, unindented, by the index of the list item they precede, and the ones
  /// after the last item.
  static func itemComments(_ lines: [String]) -> ([Int: [String]], [String]) {
    var comments: [Int: [String]] = [:]
    var pending: [String] = []
    var listIndent: Int? = nil
    var index = -1
    for line in lines {
      let indent = line.prefix(while: { $0 == " " }).count
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("#") {
        pending += expandedComment(trimmed)
        continue
      }
      guard trimmed.hasPrefix("- ") || trimmed == "-" else {
        continue
      }
      if listIndent == nil {
        listIndent = indent
      }
      if indent == listIndent {
        index += 1
        if !pending.isEmpty {
          comments[index] = pending
          pending = []
        }
      }
    }
    return (comments, pending)
  }

  /// Returns a commented out snippet, e.g. `# - {trigger: a, text: A}`, as commented out block lines, any other
  /// comment as is.
  static func expandedComment(_ comment: String) -> [String] {
    let code = String(comment.dropFirst()).trimmingCharacters(in: .whitespaces)
    guard code.hasPrefix("- {"), let (group, errors) = try? SnippetLoader.parse(code, source: "comment.yaml"),
      errors.isEmpty, group.snippets.count == 1
    else {
      return [comment]
    }
    return SnippetWriter.item(group.snippets[0]).components(separatedBy: "\n").map { "# " + $0 }
  }
}
