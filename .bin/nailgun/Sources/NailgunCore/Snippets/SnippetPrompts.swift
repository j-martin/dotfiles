import Foundation

/// Filling in snippets with prompts: each prompt is a picker taking typed text and/or predefined choices.
public enum SnippetPrompts {
  nonisolated(unsafe) private static let templatePattern: Regex<AnyRegexOutput> = try! Regex(
    "\\{\\{\\s*([A-Za-z0-9_]+)\\s*\\}\\}")

  /// Returns `text` with its `{{ name }}` placeholders replaced by `values`, keeping the names of no value, e.g. for
  /// Helm templates.
  public static func fill(_ text: String, values: [String: String]) -> String {
    return text.replacing(templatePattern) { match in
      guard let name = match.output[1].substring, let value = values[String(name)] else {
        return String(match.output[0].substring ?? "")
      }
      return value
    }
  }

  /// Returns the text of `snippet` with the answers of its prompts.
  public static func text(of snippet: Snippet, values: [String: String]) -> String {
    guard snippet.prompts != nil else {
      return snippet.text
    }
    return fill(snippet.text, values: values)
  }

  /// Returns the answer of a picked `choice`, its value filled with the previous answers.
  public static func answer(_ choice: SnippetChoice, values: [String: String]) -> String {
    return fill(choice.value, values: values)
  }

  /// Returns the picker rows of `prompt` for `query`: the choices matching it, then the typed text,
  /// unless the prompt is strict, the query is empty while there are choices, or a choice is exactly the query.
  public static func rows(_ prompt: SnippetPrompt, query: String) -> [SnippetChoice] {
    let choices = prompt.choices ?? []
    var rows: [SnippetChoice] = []
    var exact = false
    for choice in choices
    where SnippetMatcher.matchesWords(choice.text + " " + (choice.subText ?? ""), query: query) {
      rows.append(choice)
      exact = exact || choice.text == query
    }
    if prompt.strict != true && !exact && (!query.isEmpty || choices.isEmpty) {
      rows.append(SnippetChoice(text: query, subText: "Use the typed text, ⏎ to confirm", value: query))
    }
    return rows
  }

  /// Returns the placeholder of the picker of `prompt`, e.g. `Repository (1/2)`.
  public static func placeholder(_ prompt: SnippetPrompt, index: Int, count: Int) -> String {
    let label = prompt.label ?? prompt.name
    if count > 1 {
      return "\(label) (\(index)/\(count))"
    }
    return label
  }
}
