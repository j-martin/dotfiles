import Foundation
import Yams

/// Settings of the snippet expander and the clipboard history, read from the `snippets`, `clipboard` and `logFiles`
/// keys of `nailgun.yaml`.
public struct SnippetsConfig: Equatable, Sendable, Codable {
  /// Typed before a trigger, unless its group or snippet sets its own.
  public var prefix: String = ";"
  /// Typed after a trigger to expand it, unless its group or snippet sets its own.
  public var suffix: String = " "
  /// System sound played after an expansion, e.g. `Tink`, nil for none.
  public var sound: String? = "Tink"
  /// Bundle IDs of apps with vim bindings, where snippets also expand right after an insert command.
  public var vimApps: [String] = []
  /// Directories of snippet files, loaded in order. Snippets sharing a trigger are all kept, to pick from.
  public var directories: [String] = []
  /// File the snippets added from the selection or clipboard are appended to, the first choice when its directory has
  /// other files.
  public var newSnippetsFile: String? = nil
  /// Seconds between pasting a snippet and typing its trailing spaces and moving the cursor.
  public var pasteDelay: Double = 0.1
  /// Seconds before the clipboard is restored after pasting a snippet.
  public var restoreDelay: Double = 0.5
  /// Group listed by the emoji picker.
  public var emojiGroup: String = "Emoji"
  public var vocabulary: VocabularyConfig? = nil
  public var clipboard: ClipboardConfig = ClipboardConfig()
  /// Logs shown by the log viewer of the menu bar: SQLite (`LogDatabase`, `.sqlite`) or JSON Lines files.
  public var logFiles: [String] = ["~/Library/Logs/nailgun/logs.sqlite"]

  /// Directory of the public snippets, the first of `directories`, nil when it holds the private ones.
  public var publicDirectory: String? {
    return directories.first.flatMap { $0 == privateDirectory ? nil : $0 }
  }

  /// Directory of the private snippets, the one of `newSnippetsFile`.
  public var privateDirectory: String? {
    return newSnippetsFile.map { ($0 as NSString).deletingLastPathComponent }
  }

  /// The MacParakeet vocabulary written from the snippets of a file and optional anchor words.
  public struct VocabularyConfig: Equatable, Sendable, Codable {
    /// Snippet file whose descriptions are the spoken words, e.g. the emojis.
    public var source: String
    /// Vocabulary JSON file, only rewritten when its words change.
    public var path: String
    /// Recognition-time anchor words (no replacement) for MacParakeet custom vocabulary boosting.
    public var words: [String] = []

    public init(source: String, path: String, words: [String] = []) {
      self.source = source
      self.path = path
      self.words = words
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      source = try container.decode(String.self, forKey: .source)
      path = try container.decode(String.self, forKey: .path)
      words = try container.decodeIfPresent([String].self, forKey: .words) ?? []
    }
  }

  /// The clipboard history.
  public struct ClipboardConfig: Equatable, Sendable, Codable {
    /// Number of entries kept at most, 0 to disable the history.
    public var size: Int = 1000
    /// Days an entry is kept.
    public var retentionDays: Double = 7
    /// SQLite database the history is saved to, the `.yaml` file used before being migrated into it once.
    public var path: String = "~/.local/share/nailgun/clipboard.sqlite"
    /// Seconds between checks of the clipboard.
    public var interval: Double = 0.5
    /// Copies never recorded, e.g. from password managers.
    public var exceptions = ClipboardExceptions()
    /// Whether and how selecting text copies it.
    public var autoCopySelection = AutoCopySelectionConfig()

    /// Seconds an entry is kept.
    public var maxAge: TimeInterval { retentionDays * 24 * 60 * 60 }

    public init() {}

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let defaults = ClipboardConfig()
      size = try container.decodeIfPresent(Int.self, forKey: .size) ?? defaults.size
      path = try container.decodeIfPresent(String.self, forKey: .path) ?? defaults.path
      interval = try container.decodeIfPresent(Double.self, forKey: .interval) ?? defaults.interval
      retentionDays = try container.decodeIfPresent(Double.self, forKey: .retentionDays) ?? defaults.retentionDays
      exceptions = try container.decodeIfPresent(ClipboardExceptions.self, forKey: .exceptions) ?? defaults.exceptions
      autoCopySelection =
        try container.decodeIfPresent(AutoCopySelectionConfig.self, forKey: .autoCopySelection)
        ?? defaults.autoCopySelection
    }
  }

  /// The config file holding these settings among the other modules'.
  public static let defaultPath = "~/.config/nailgun/nailgun.yaml"

  /// The keys of `nailgun.yaml` read, its other keys being the other modules' settings.
  private struct File: Decodable {
    var snippets: SnippetsConfig?
    var clipboard: ClipboardConfig?
    var logFiles: [String]?
  }

  public init() {}

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let defaults = SnippetsConfig()
    prefix = try container.decodeIfPresent(String.self, forKey: .prefix) ?? defaults.prefix
    suffix = try container.decodeIfPresent(String.self, forKey: .suffix) ?? defaults.suffix
    sound = try container.decodeIfPresent(String.self, forKey: .sound)
    vimApps = try container.decodeIfPresent([String].self, forKey: .vimApps) ?? defaults.vimApps
    directories = try container.decodeIfPresent([String].self, forKey: .directories) ?? defaults.directories
    newSnippetsFile = try container.decodeIfPresent(String.self, forKey: .newSnippetsFile)
    pasteDelay = try container.decodeIfPresent(Double.self, forKey: .pasteDelay) ?? defaults.pasteDelay
    restoreDelay = try container.decodeIfPresent(Double.self, forKey: .restoreDelay) ?? defaults.restoreDelay
    emojiGroup = try container.decodeIfPresent(String.self, forKey: .emojiGroup) ?? defaults.emojiGroup
    vocabulary = try container.decodeIfPresent(VocabularyConfig.self, forKey: .vocabulary)
    clipboard = try container.decodeIfPresent(ClipboardConfig.self, forKey: .clipboard) ?? defaults.clipboard
    logFiles = try container.decodeIfPresent([String].self, forKey: .logFiles) ?? defaults.logFiles
  }

  /// Reads the `snippets`, `clipboard` and `logFiles` keys of the `nailgun.yaml` at `path`, relative paths in them
  /// resolved against its directory and `~` expanded.
  public static func read(path: String) throws -> SnippetsConfig {
    let url = URL(fileURLWithPath: Paths.expand(path))
    let content = try String(contentsOf: url, encoding: .utf8)
    let file = try YAMLDecoder().decode(File.self, from: content)
    var config = file.snippets ?? SnippetsConfig()
    config.clipboard = file.clipboard ?? config.clipboard
    config.logFiles = file.logFiles ?? config.logFiles
    let base = url.deletingLastPathComponent().path
    config.directories = config.directories.map { Paths.resolve($0, base: base) }
    config.newSnippetsFile = config.newSnippetsFile.map { Paths.resolve($0, base: base) }
    config.vocabulary = config.vocabulary.map {
      VocabularyConfig(
        source: Paths.resolve($0.source, base: base),
        path: Paths.resolve($0.path, base: base),
        words: $0.words)
    }
    config.clipboard.path = Paths.resolve(config.clipboard.path, base: base)
    config.logFiles = config.logFiles.map { Paths.resolve($0, base: base) }
    return config
  }
}
