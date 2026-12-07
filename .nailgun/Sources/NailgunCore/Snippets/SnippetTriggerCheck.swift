import Foundation

/// Checks the trigger typed for a new snippet, e.g. in the clipboard picker's quick save.
public enum SnippetTriggerCheck {
  /// What the typed trigger of a new snippet is.
  public enum Result: Equatable {
    /// No trigger: the snippet is only in the snippet picker.
    case none
    /// A trigger with whitespace, which would never expand.
    case invalid(String)
    /// A trigger, typed as `typed`, also expanding `clashes`.
    case valid(trigger: String, typed: String, clashes: [Snippet])
  }

  /// Returns what `query` is as the trigger of a new snippet of a list file wrapped by `prefix` and `suffix`, with the
  /// snippets of `library` it also expands.
  public static func check(_ query: String, library: SnippetLibrary, prefix: String, suffix: String) -> Result {
    let trigger = query.trimmingCharacters(in: .whitespaces)
    if trigger.isEmpty {
      return .none
    }
    if trigger.contains(where: { $0.isWhitespace }) {
      return .invalid("A trigger cannot contain whitespace")
    }
    let wrapped = SnippetMatcher.withSeparators(
      [Snippet(trigger: trigger, text: "")], prefix: prefix, suffix: .one(suffix))
    let typed = Set(wrapped[0].triggers)
    let clashes = library.snippets.filter { !typed.isDisjoint(with: $0.triggers) }
    return .valid(trigger: trigger, typed: wrapped[0].shown?.first ?? trigger, clashes: clashes)
  }
}
