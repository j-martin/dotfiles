import Foundation

/// Text-level edits of `space.yaml` that keep the other keys and the comments as written.
public enum SpaceYAML {
  /// A YAML value written by `replace`.
  public indirect enum Value: Equatable, Sendable {
    case scalar(String)
    case list([Value])
    /// Keys in order; nil values are left out.
    case object([(String, String?)])

    public static func == (lhs: Value, rhs: Value) -> Bool {
      return SpaceYAML.render(lhs, indent: 0) == SpaceYAML.render(rhs, indent: 0)
    }
  }

  /// Returns `text` with the top-level `key` set to `value`: its block (the key line and the indented or `- ` lines
  /// after it) replaced in place, or when missing inserted after the block of the `after` key if there is one, else
  /// appended at the end.
  public static func replace(key: String, with value: Value, in text: String, after: String? = nil) -> String {
    var lines = text.components(separatedBy: "\n")
    let hadNewline = text.hasSuffix("\n")
    if hadNewline {
      lines.removeLast()
    }
    let block = render(key: key, value: value)
    if let range = blockRange(of: key, in: lines) {
      lines.replaceSubrange(range, with: block)
    } else if let after, let range = blockRange(of: after, in: lines) {
      lines.insert(contentsOf: block, at: range.upperBound)
    } else {
      while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty || last == "..." {
        lines.removeLast()
      }
      lines.append(contentsOf: block)
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// Returns `text` without the top-level `key`'s block, as it was when the key is missing.
  /// Returns `text` with its `todos` block set to `todos`, the former `todo_list` removed.
  public static func replace(todos: SpaceTodos, in text: String) -> String {
    var lines = ["todos:", "  list: " + quote(todos.list)]
    if !todos.types.isEmpty {
      lines += ["  types:"] + todos.types.map { "    - " + quote($0) }
    }
    let rest = remove(key: "todo_list", in: remove(key: "todos", in: text))
    let body = rest.hasSuffix("\n") || rest.isEmpty ? rest : rest + "\n"
    return body + lines.joined(separator: "\n") + "\n"
  }

  public static func remove(key: String, in text: String) -> String {
    var lines = text.components(separatedBy: "\n")
    guard let range = blockRange(of: key, in: lines) else {
      return text
    }
    lines.removeSubrange(range)
    return lines.joined(separator: "\n")
  }

  /// Returns the lines of the top-level `key`'s block, trailing blank and unindented comment lines left out, nil when
  /// the key is missing.
  static func blockRange(of key: String, in lines: [String]) -> Range<Int>? {
    guard
      let start = lines.firstIndex(where: {
        $0.hasPrefix(key + ":") && ($0.count == key.count + 1 || $0.dropFirst(key.count + 1).first == " ")
      })
    else {
      return nil
    }
    var end = start + 1
    while end < lines.count, belongsToBlock(lines[end]) {
      end += 1
    }
    while end > start + 1, let line = Optional(lines[end - 1]),
      line.trimmingCharacters(in: .whitespaces).isEmpty || line.hasPrefix("#")
    {
      end -= 1
    }
    return start..<end
  }

  private static func belongsToBlock(_ line: String) -> Bool {
    return line.isEmpty || line.hasPrefix(" ") || line.hasPrefix("\t") || line.hasPrefix("- ") || line == "-"
      || line.hasPrefix("#")
  }

  /// Returns the lines of `key: value`, lists indented by two spaces.
  static func render(key: String, value: Value) -> [String] {
    switch value {
    case .scalar(let text):
      return ["\(key): \(quote(text))"]
    case .list(let items) where items.isEmpty:
      return ["\(key): []"]
    case .object(let pairs) where pairs.allSatisfy({ $0.1 == nil }):
      return ["\(key): {}"]
    default:
      return ["\(key):"] + render(value, indent: 2)
    }
  }

  static func render(_ value: Value, indent: Int) -> [String] {
    let pad = String(repeating: " ", count: indent)
    switch value {
    case .scalar(let text):
      return [pad + quote(text)]
    case .object(let pairs):
      return pairs.compactMap { key, value in value.map { pad + "\(key): \(quote($0))" } }
    case .list(let items):
      return items.flatMap { item -> [String] in
        let lines = render(item, indent: indent + 2)
        guard let first = lines.first else {
          return []
        }
        return [pad + "- " + first.dropFirst(indent + 2)] + lines.dropFirst()
      }
    }
  }

  /// Returns `text` as a plain scalar when YAML reads it back as the same string, else double-quoted.
  static func quote(_ text: String) -> String {
    let reserved: Set<String> = ["", "~", "null", "true", "false", "yes", "no", "on", "off", "y", "n"]
    let first = text.first.map(String.init) ?? ""
    let needsQuotes =
      reserved.contains(text.lowercased()) || Double(text) != nil || "-?:,[]{}#&*!|>'\"%@`".contains(first)
      || text.contains(": ") || text.contains(" #") || text.hasSuffix(":") || text.hasPrefix(" ")
      || text.hasSuffix(" ") || text.contains("\n") || text.contains("\t")
    guard needsQuotes else {
      return text
    }
    let escaped = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t")
    return "\"\(escaped)\""
  }

  /// Returns `tasks` as written by sync: objects, keeping a bare key when only the key is known.
  public static func value(of tasks: [SpaceTask]) -> Value {
    return .list(
      tasks.map { task in
        if task.tracker == nil, task.title == nil, task.status == nil, task.url == nil {
          return .scalar(task.key)
        }
        return .object([
          ("tracker", task.tracker), ("key", task.key), ("title", task.title), ("status", task.status),
          ("url", task.url),
        ])
      })
  }

  /// Returns `repositories` as written by sync.
  public static func value(of repositories: [SpaceRepository]) -> Value {
    return .list(
      repositories.map {
        .object([
          ("path", $0.path), ("repository", $0.repository), ("branch", $0.branch), ("ticket", $0.ticket),
        ])
      })
  }

  /// Returns `prs` as written by sync.
  public static func value(of prs: [SpacePullRequest]) -> Value {
    return .list(
      prs.map { .object([("url", $0.url), ("state", $0.state), ("title", $0.title), ("branch", $0.branch)]) })
  }

  /// Returns `contexts`, bare when there is no note.
  public static func value(of contexts: [SpaceContext]) -> Value {
    return .list(
      contexts.map { context in
        guard let note = context.note else {
          return .scalar(context.url ?? context.path ?? "")
        }
        return .object([("path", context.path), ("url", context.url), ("note", note)])
      })
  }
}
