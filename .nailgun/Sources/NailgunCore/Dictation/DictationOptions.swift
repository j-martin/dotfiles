import Foundation

/// How the first word of a dictation is cased, the model capitalizing it always: `dictation.casing`, ⌥C going through
/// them while dictating.
public enum DictationCasingMode: String, Decodable, Equatable, Sendable, CaseIterable {
  /// Lowercased in the `commandLineApps`, else capitalized only when the text before the cursor ends a sentence.
  case automatic
  /// Lowercased, as on a command line.
  case commandLine
  /// As the model heard it, capitalized.
  case heard

  /// The next one, for ⌥C.
  public var next: DictationCasingMode {
    switch self {
    case .automatic: return .commandLine
    case .commandLine: return .heard
    case .heard: return .automatic
    }
  }

  /// How the hint and the options show it.
  public var label: String {
    switch self {
    case .automatic: return "auto"
    case .commandLine: return "command line"
    case .heard: return "as heard"
    }
  }
}

/// The dictation options the options picker (`dictation.options`) changes: those of `nailgun.yaml`'s `dictation`, with
/// the overrides picked there, kept apart (see `overrides` and `applying`) so the file keeps its comments.
public struct DictationOptions: Equatable, Sendable {
  public var casing: DictationCasingMode
  public var numbers: DictationNumbers
  public var spelling: DictationSpelling
  public var deleteWords: Bool
  public var quotes: Bool
  public var speechCheck: Bool
  public var replacePasted: Bool

  /// One of the options.
  public enum Option: String, CaseIterable, Sendable {
    case casing, numbers, spelling, deleteWords, quotes, speechCheck, replacePasted

    /// What the picker calls it.
    public var title: String {
      switch self {
      case .casing: return "First word casing (⌥C while dictating)"
      case .numbers: return "Numbers (⌥N while dictating)"
      case .spelling: return "Words in capitals lowercased, \"spell\" always (⌥S while dictating)"
      case .deleteWords: return "⌫ drops the last word while dictating (⌥⌫)"
      case .quotes: return "\"quote unquote\" writes quotes"
      case .speechCheck: return "Drop what was heard when no voice is in the clip"
      case .replacePasted: return "Correcting the last dictation replaces what it pasted"
      }
    }
  }

  /// Returns the options of `settings`.
  public init(settings: DictationSettings) {
    casing = settings.casing
    numbers = settings.numbers
    spelling = settings.spelling
    deleteWords = settings.deleteWords
    quotes = settings.quotes
    speechCheck = settings.speechThreshold > 0
    replacePasted = settings.replacePasted
  }

  /// Returns how `option` is set, e.g. `on` or `digits`.
  public func value(_ option: Option) -> String {
    switch option {
    case .casing: return casing.rawValue
    case .numbers: return numbers.rawValue
    case .spelling: return spelling.rawValue
    case .deleteWords: return Self.text(deleteWords)
    case .quotes: return Self.text(quotes)
    case .speechCheck: return Self.text(speechCheck)
    case .replacePasted: return Self.text(replacePasted)
    }
  }

  /// Returns how the picker shows `option`'s value.
  public func label(_ option: Option) -> String {
    switch option {
    case .casing: return casing.label
    case .numbers: return numbers.label
    case .spelling: return spelling.label
    default: return value(option)
    }
  }

  /// Returns the options with `option` turned to its next value.
  public func changing(_ option: Option) -> DictationOptions {
    var changed = self
    switch option {
    case .casing: changed.casing = casing.next
    case .numbers: changed.numbers = numbers.next
    case .spelling: changed.spelling = spelling.next
    case .deleteWords: changed.deleteWords.toggle()
    case .quotes: changed.quotes.toggle()
    case .speechCheck: changed.speechCheck.toggle()
    case .replacePasted: changed.replacePasted.toggle()
    }
    return changed
  }

  /// Returns the values of `options` that differ from `base`, by option name.
  public static func overrides(_ options: DictationOptions, from base: DictationOptions) -> [String: String] {
    var result: [String: String] = [:]
    for option in Option.allCases where options.value(option) != base.value(option) {
      result[option.rawValue] = options.value(option)
    }
    return result
  }

  /// Returns `base` with `overrides` applied, those naming no option or value left out.
  public static func applying(_ overrides: [String: String], to base: DictationOptions) -> DictationOptions {
    var options = base
    for (name, value) in overrides {
      switch Option(rawValue: name) {
      case .casing: options.casing = DictationCasingMode(rawValue: value) ?? options.casing
      case .numbers: options.numbers = DictationNumbers(rawValue: value) ?? options.numbers
      case .spelling: options.spelling = DictationSpelling(rawValue: value) ?? options.spelling
      case .deleteWords: options.deleteWords = flag(value) ?? options.deleteWords
      case .quotes: options.quotes = flag(value) ?? options.quotes
      case .speechCheck: options.speechCheck = flag(value) ?? options.speechCheck
      case .replacePasted: options.replacePasted = flag(value) ?? options.replacePasted
      case nil: continue
      }
    }
    return options
  }

  private static func text(_ flag: Bool) -> String {
    return flag ? "on" : "off"
  }

  private static func flag(_ text: String) -> Bool? {
    switch text {
    case "on": return true
    case "off": return false
    default: return nil
    }
  }
}
