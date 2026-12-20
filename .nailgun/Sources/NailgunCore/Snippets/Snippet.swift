import Foundation

/// Typed after a trigger to expand it: one suffix, or any of a list, e.g. `sentence`.
public enum SnippetSuffix: Equatable, Sendable, Codable {
  case one(String)
  case any([String])

  /// Decodes a string or a list of strings.
  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let list = try? container.decode([String].self) {
      self = .any(list)
      return
    }
    self = .one(try container.decode(String.self))
  }

  /// Encodes a string or a list of strings.
  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .one(let value): try container.encode(value)
    case .any(let values): try container.encode(values)
    }
  }
}

/// A predefined answer of a prompt, decoded from a string or `{ text, subText, value }`.
public struct SnippetChoice: Equatable, Sendable, Codable {
  public var text: String
  public var subText: String?
  /// Answer given to the snippet, the text when not set. Its `{{ name }}` placeholders are replaced by the previous
  /// answers, so a choice can hold a whole template, e.g. a Markdown link to `{{ repository }}`.
  public var value: String

  public init(text: String, subText: String? = nil, value: String? = nil) {
    self.text = text
    self.subText = subText
    self.value = value ?? text
  }

  private enum CodingKeys: String, CodingKey {
    case text, subText, value
  }

  /// Decodes a string or a `{ text, subText, value }` object.
  public init(from decoder: Decoder) throws {
    if let text = try? decoder.singleValueContainer().decode(String.self) {
      self.init(text: text)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      text: try container.decode(String.self, forKey: .text),
      subText: try container.decodeIfPresent(String.self, forKey: .subText),
      value: try container.decodeIfPresent(String.self, forKey: .value)
    )
  }
}

/// Asked in a picker before inserting a snippet, its answer replaces the `{{ name }}` placeholders of the text.
public struct SnippetPrompt: Equatable, Sendable, Codable {
  public var name: String
  /// Placeholder of the picker, the name when nil.
  public var label: String?
  /// Predefined answers. Without choices, the typed text is the answer.
  public var choices: [SnippetChoice]?
  /// Only accepts one of the choices, not the typed text.
  public var strict: Bool?

  public init(name: String, label: String? = nil, choices: [SnippetChoice]? = nil, strict: Bool? = nil) {
    self.name = name
    self.label = label
    self.choices = choices
    self.strict = strict
  }
}

/// A snippet, as written in a group file, or wrapped by its group prefix and suffix once flattened.
public struct Snippet: Equatable, Sendable, Codable {
  /// Typed text that expands, nil for snippets only in the picker.
  public var trigger: String?
  /// Inserted in place of the trigger, see `SnippetMatcher.render` for its placeholders.
  public var text: String
  public var prompts: [SnippetPrompt]?
  /// Label shown in the picker, the text on a single line when nil.
  public var description: String?
  /// Overrides the group prefix, including with an empty string.
  public var prefix: String?
  /// Overrides the group suffix, including with an empty string.
  public var suffix: SnippetSuffix?
  /// Excludes the snippet from the dictation vocabulary.
  public var skipVocabulary: Bool?
  /// Other spoken words of the dictation vocabulary replaced by the text, besides the description.
  public var spoken: [String]?
  /// Other triggers for the same text, e.g. `:ss:` for `:sweat_smile:`.
  public var aliases: [String]?
  /// Suffixes added back after the text when they end the typed trigger, set by `SnippetMatcher.flatten`.
  public var suffixes: [String]?
  /// Triggers shown in the picker, without the ones for other sentence suffixes, set by `SnippetMatcher.flatten`.
  public var shown: [String]?
  /// Name of its group, set by `SnippetMatcher.flatten`.
  public var group: String?
  /// Aliases of its group, only searched in the picker, set by `SnippetMatcher.flatten`.
  public var keywords: [String]?
  /// Path of the file it was read from, set by `SnippetLoader.load`.
  public var source: String?
  /// Position in the snippets list of its `source`, nil for a file snippet, set by `SnippetLoader.load`.
  public var sourceIndex: Int?

  public init(
    trigger: String? = nil,
    text: String,
    prompts: [SnippetPrompt]? = nil,
    description: String? = nil,
    prefix: String? = nil,
    suffix: SnippetSuffix? = nil,
    skipVocabulary: Bool? = nil,
    spoken: [String]? = nil,
    aliases: [String]? = nil,
    suffixes: [String]? = nil,
    shown: [String]? = nil,
    group: String? = nil,
    keywords: [String]? = nil,
    source: String? = nil,
    sourceIndex: Int? = nil
  ) {
    self.trigger = trigger
    self.text = text
    self.prompts = prompts
    self.description = description
    self.prefix = prefix
    self.suffix = suffix
    self.skipVocabulary = skipVocabulary
    self.spoken = spoken
    self.aliases = aliases
    self.suffixes = suffixes
    self.shown = shown
    self.group = group
    self.keywords = keywords
    self.source = source
    self.sourceIndex = sourceIndex
  }

  /// The trigger followed by the aliases, empty for snippets only in the picker.
  public var triggers: [String] {
    guard let trigger else {
      return []
    }
    return [trigger] + (aliases ?? [])
  }
}

/// Snippets sharing a prefix, a suffix and a name in the picker.
public struct SnippetGroup: Equatable, Sendable {
  /// Shown before the description of every snippet in the picker, e.g. `GitHub`.
  public var name: String?
  /// Other names of the group, only searched in the picker, e.g. `gh`.
  public var aliases: [String]?
  /// Typed before every trigger of the group, the default prefix when nil.
  public var prefix: String?
  /// Typed after every trigger of the group, the default suffix when nil.
  public var suffix: SnippetSuffix?
  public var snippets: [Snippet]

  public init(
    name: String? = nil,
    aliases: [String]? = nil,
    prefix: String? = nil,
    suffix: SnippetSuffix? = nil,
    snippets: [Snippet]
  ) {
    self.name = name
    self.aliases = aliases
    self.prefix = prefix
    self.suffix = suffix
    self.snippets = snippets
  }
}
