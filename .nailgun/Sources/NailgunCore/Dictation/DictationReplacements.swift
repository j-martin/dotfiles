import Foundation
import NailgunFoundation

/// The vocabulary replacements applied to a transcript before pasting it, e.g. "crying emoji" -> 😭, from the snippets
/// of `snippets.vocabulary.source`.
public struct DictationReplacements: Equatable, Sendable {
  /// Spoken words and their replacement, the longest words first so they win over the words they contain.
  public private(set) var words: [(word: String, replacement: String)]

  /// Returns the replacements of `words`, the empty ones dropped.
  public init(_ words: [(word: String, replacement: String)]) {
    self.words =
      words
      .filter { !$0.word.trimmingCharacters(in: .whitespaces).isEmpty }
      .sorted { $0.word.count > $1.word.count }
  }

  /// Returns the replacements of the vocabulary snippets: each description and `spoken` word by its text, except the
  /// snippets with `skipVocabulary`.
  public init(snippets: [Snippet]) {
    self.init(
      snippets.flatMap { snippet -> [(word: String, replacement: String)] in
        guard snippet.skipVocabulary != true else {
          return []
        }
        return ([snippet.description].compactMap { $0 } + (snippet.spoken ?? [])).map { ($0, snippet.text) }
      })
  }

  /// Returns `text` with each spoken word, matched whole and ignoring case, replaced.
  public func apply(to text: String) -> String {
    var result = text
    for (word, replacement) in words {
      let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        continue
      }
      result = regex.stringByReplacingMatches(
        in: result, range: NSRange(result.startIndex..., in: result),
        withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }
    return result
  }

  public static func == (lhs: DictationReplacements, rhs: DictationReplacements) -> Bool {
    return lhs.words.elementsEqual(rhs.words) { $0.word == $1.word && $0.replacement == $1.replacement }
  }
}

/// The `dictation` settings of `nailgun.yaml`.
public struct DictationSettings: Decodable, Equatable, Sendable {
  /// Whether the daemon loads the model and listens to `key`.
  public var enabled: Bool
  /// Virtual key code held to dictate, or tapped twice to keep dictating until pressed again or Escape: 99 is F3.
  public var key: Int
  /// Root of the history, clips, training data and fine-tuned model.
  public var dataDir: String
  /// Whether ⌫ drops the last word while dictating, cutting the clip before it; ⌥⌫ turns it on or off meanwhile.
  public var deleteWords: Bool
  /// The bundle identifiers of the apps a dictation goes to as a command line, its first word not capitalized:
  /// terminals and Emacs, which do not expose the text before the cursor.
  public var commandLineApps: [String]

  /// Whether correcting the last dictation (`dictation.correctLast`) replaces what it pasted, when the same app is in
  /// front and the text is still before the cursor; in the `commandLineApps`, which do not expose it, ⌫ erases it.
  public var replacePasted: Bool
  /// The voice probability (0 to 1) a 256 ms chunk of the clip must reach for the transcript to be kept, so the words
  /// the model makes up from noise when nothing was said are dropped (see `DictationSpeech`); 0 keeps every transcript.
  public var speechThreshold: Float
  /// How many of the latest dictations keep their clip without what was said, to replay and correct them from
  /// `dictation.pick`; the corrected ones always keep theirs.
  public var keepClips: Int
  /// How numbers are written, see `DictationNumbers`.
  public var numbers: DictationNumbers
  /// How the first word is cased, see `DictationCasingMode`.
  public var casing: DictationCasingMode
  /// Whether "quote unquote" and "quote … unquote" write quotes, see `DictationQuotes`.
  public var quotes: Bool
  /// Whether the words in capitals are lowercased, see `DictationSpelling`.
  public var spelling: DictationSpelling

  /// The terminals and Emacs.
  public static let defaultCommandLineApps = [
    "dev.herdr.app", "com.mitchellh.ghostty", "com.apple.Terminal", "com.googlecode.iterm2", "net.kovidgoyal.kitty",
    "com.github.wez.wezterm", "org.alacritty", "dev.warp.Warp-Stable", "org.gnu.Emacs",
  ]

  public init(
    enabled: Bool = false, key: Int = 99, dataDir: String? = nil, deleteWords: Bool = false,
    commandLineApps: [String] = DictationSettings.defaultCommandLineApps, replacePasted: Bool = true,
    speechThreshold: Float = DictationSpeech.defaultThreshold, keepClips: Int = 20, numbers: DictationNumbers = .heard,
    casing: DictationCasingMode = .automatic, quotes: Bool = true, spelling: DictationSpelling = .automatic
  ) {
    self.enabled = enabled
    self.key = key
    self.dataDir = dataDir ?? DictationPaths.defaultDataDir
    self.deleteWords = deleteWords
    self.commandLineApps = commandLineApps
    self.replacePasted = replacePasted
    self.speechThreshold = speechThreshold
    self.keepClips = keepClips
    self.numbers = numbers
    self.casing = casing
    self.quotes = quotes
    self.spelling = spelling
  }

  enum CodingKeys: String, CodingKey {
    case enabled, key, dataDir, deleteWords, commandLineApps, replacePasted, speechThreshold, keepClips, numbers,
      casing, quotes, spelling
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false,
      key: try container.decodeIfPresent(Int.self, forKey: .key) ?? 99,
      dataDir: try container.decodeIfPresent(String.self, forKey: .dataDir).map(Paths.expand),
      deleteWords: try container.decodeIfPresent(Bool.self, forKey: .deleteWords) ?? false,
      commandLineApps: try container.decodeIfPresent([String].self, forKey: .commandLineApps)
        ?? DictationSettings.defaultCommandLineApps,
      replacePasted: try container.decodeIfPresent(Bool.self, forKey: .replacePasted) ?? true,
      speechThreshold: try container.decodeIfPresent(Float.self, forKey: .speechThreshold)
        ?? DictationSpeech.defaultThreshold,
      keepClips: try container.decodeIfPresent(Int.self, forKey: .keepClips) ?? 20,
      numbers: try container.decodeIfPresent(DictationNumbers.self, forKey: .numbers) ?? .heard,
      casing: try container.decodeIfPresent(DictationCasingMode.self, forKey: .casing) ?? .automatic,
      quotes: try container.decodeIfPresent(Bool.self, forKey: .quotes) ?? true,
      spelling: try container.decodeIfPresent(DictationSpelling.self, forKey: .spelling) ?? .automatic)
  }
}
