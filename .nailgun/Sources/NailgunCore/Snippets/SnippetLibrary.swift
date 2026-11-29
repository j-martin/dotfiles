import Foundation

/// The flattened snippets of every directory of a config, ready to match.
public struct SnippetLibrary: Sendable {
  public var snippets: [Snippet]
  /// Characters of typed text kept to find a trigger, see `SnippetMatcher.bufferLength`.
  public var bufferLength: Int
  /// Messages of the invalid files and snippets.
  public var errors: [String]

  public init(snippets: [Snippet], errors: [String] = []) {
    self.snippets = snippets
    self.bufferLength = SnippetMatcher.bufferLength(snippets)
    self.errors = errors
  }

  /// Loads the snippet files of `config.directories`, each wrapped by its group prefix and suffix or the defaults.
  public static func load(_ config: SnippetsConfig) -> SnippetLibrary {
    let loaded = SnippetLoader.load(directories: config.directories)
    let snippets = SnippetMatcher.flatten(loaded.groups, prefix: config.prefix, suffix: config.suffix)
    return SnippetLibrary(snippets: snippets, errors: loaded.errors)
  }
}
