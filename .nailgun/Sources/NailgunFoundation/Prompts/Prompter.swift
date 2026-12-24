import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// The prompts of the space commands, answered in a terminal or by nailgun's UI, so commands never know which.
public protocol Prompter {
  /// Returns the indices of the picked `items`, one unless `multiple`, `preselected` marked first.
  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int]
  /// Returns how a pick offering `keys` besides ⏎ ended: the picked items, or a key pressed on the highlighted one.
  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  /// Returns the index of the picked item, the highlighted one's `details` shown, as they arrive, where the prompter can,
  /// e.g. under the list in the terminal.
  func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int
  /// Returns the tab and the index in it of the item picked among `tabs`, the `selected` one shown first, with the key
  /// of its tab pressed on it, when one was.
  func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick
  /// Returns the text typed, `initial` when nothing is.
  func text(_ title: String, initial: String) throws -> String
  /// Returns whether the answer is yes.
  func confirm(_ title: String, default: Bool) throws -> Bool
}

/// A key a pick offers besides ⏎, e.g. one marking a favorite: ⌃ and it in the terminal, ⌘ and it in nailgun's picker.
public struct PromptKey: Codable, Equatable, Sendable {
  /// The letter, e.g. `f`.
  public var key: String
  /// What it does, shown in the picker, e.g. `adds or removes a favorite`.
  public var title: String
  /// Whether it also acts on a tab with no row, its highlighted item then -1, e.g. creating one.
  public var withoutRow: Bool?

  /// Returns a key.
  public init(key: String, title: String, withoutRow: Bool? = nil) {
    self.key = key
    self.title = title
    self.withoutRow = withoutRow
  }
}

/// A tab of a picker: its title, its items, optional extra searchable text per item, the highlighted one's details
/// when it has some, and the keys it offers besides ⏎.
public struct PickerTab {
  public var title: String
  public var items: [String]
  public var searchTerms: [String]?
  /// The first of the search-only items, see `PickerModel.searchOnlyFrom`.
  public var searchOnlyFrom: Int?
  public var details: PickerDetails?
  public var keys: [PromptKey]
  /// The items ranked after every other match, whatever their score, e.g. the archived spaces.
  public var last: Range<Int>?
  /// The item highlighted first, e.g. the one above an item just removed.
  public var highlighted: Int?

  /// Returns a tab.
  public init(
    title: String, items: [String], searchTerms: [String]? = nil, searchOnlyFrom: Int? = nil,
    details: PickerDetails? = nil, keys: [PromptKey] = [], last: Range<Int>? = nil, highlighted: Int? = nil
  ) {
    self.title = title
    self.items = items
    self.searchTerms = searchTerms
    self.searchOnlyFrom = searchOnlyFrom
    self.details = details
    self.keys = keys
    self.last = last
    self.highlighted = highlighted
  }
}

/// What a pick among tabs picked: the tab, the item in it, the key of the tab pressed on it (nil for ⏎), and the
/// query typed when picked.
public struct TabPick: Equatable, Sendable {
  public var tab: Int
  public var item: Int
  public var key: String?
  public var query: String?
  /// Whether the query was picked as a new item, see `TerminalPicker.run`'s `newItem`; `item` is then -1.
  public var isNew: Bool

  public init(tab: Int, item: Int, key: String? = nil, query: String? = nil, isNew: Bool = false) {
    self.tab = tab
    self.item = item
    self.key = key
    self.query = query
    self.isNew = isNew
  }
}

/// How a pick offering keys ended.
public enum PickOutcome: Equatable, Sendable {
  /// The items picked, by index.
  case picked([Int])
  /// `key` pressed on the `highlighted` item, the `marked` ones of a multiselect kept, by index.
  case key(String, highlighted: Int, marked: [Int])
}

/// Thrown when a prompt is cancelled or cannot be shown.
public struct PromptCancelled: Error, CustomStringConvertible {
  public var description: String

  /// Returns the cancellation of the prompt `title`.
  public init(_ description: String) {
    self.description = description
  }

  /// Whether the prompt could not be shown because there is no interactive terminal.
  public var isNoTerminal: Bool {
    return description.hasPrefix("No terminal")
  }
}

extension Prompter {
  /// Picks without offering the keys, for a prompter that has none.
  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  {
    return .picked(try pick(title, items: items, multiple: multiple, preselected: preselected))
  }

  /// Picks without showing the details, for a prompter that cannot.
  public func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int {
    return try pickOne(title, items: items)
  }

  /// Returns the tab and the index in it of the item picked among `tabs`, the first one shown first.
  public func pickOne(_ title: String, tabs: [PickerTab]) throws -> TabPick {
    return try pickOne(title, tabs: tabs, selected: 0)
  }

  /// Picks among the items of every tab at once, each item after its tab's title, for a prompter without tabs.
  public func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick {
    let entries = tabs.indices.flatMap { tab in tabs[tab].items.indices.map { (tab: tab, item: $0) } }
    let labels = entries.map {
      tabs.count == 1 ? tabs[$0.tab].items[$0.item] : "\(tabs[$0.tab].title): \(tabs[$0.tab].items[$0.item])"
    }
    let picked = entries[try pickOne(title, items: labels)]
    return TabPick(tab: picked.tab, item: picked.item)
  }

  /// Returns the index of the picked item.
  public func pickOne(_ title: String, items: [String], preselected: Int? = nil) throws -> Int {
    let picked = try pick(title, items: items, multiple: false, preselected: preselected.map { [$0] } ?? [])
    guard let first = picked.first else {
      throw PromptCancelled(title)
    }
    return first
  }
}

/// Prompts on the terminal (`/dev/tty`): the terminal picker for picks, line reads for text and confirmations.
/// Fails immediately when stdin or stderr is not a TTY (stdin may be piped when `allowPipedInput` is true, e.g.
/// `space pick`), so non-interactive callers (agents, `</dev/null`, CI) never block on an inherited `/dev/tty`.
public struct TerminalPrompter: Prompter {
  /// Whether piped stdin is allowed (e.g. `space pick`, which reads items from stdin and only needs stderr on a TTY).
  public var allowPipedInput: Bool
  private let interactiveCheck: () -> Bool

  /// Returns the prompter.
  public init(allowPipedInput: Bool = false, interactive: (() -> Bool)? = nil) {
    self.allowPipedInput = allowPipedInput
    self.interactiveCheck = interactive ?? { Self.isInteractive(allowPipedInput: allowPipedInput) }
  }

  /// Returns whether this process is attached to an interactive terminal.
  public static func isInteractive(allowPipedInput: Bool = false) -> Bool {
    guard isatty(STDERR_FILENO) == 1 else {
      return false
    }
    return allowPipedInput || isatty(STDIN_FILENO) == 1
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    guard
      case .picked(let picked) = try pick(title, items: items, multiple: multiple, preselected: preselected, keys: [])
    else {
      throw PromptCancelled(title)
    }
    return picked
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  {
    guard interactiveCheck() else {
      throw PromptCancelled("No terminal for: \(title)")
    }
    return try TerminalPicker.run(
      title: title, items: items, multiple: multiple, preselected: preselected, keys: keys,
      allowPipedInput: allowPipedInput)
  }

  public func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int {
    guard interactiveCheck() else {
      throw PromptCancelled("No terminal for: \(title)")
    }
    guard
      case .picked(let picked) = try TerminalPicker.run(
        title: title, items: items, multiple: false, preselected: [], details: details,
        allowPipedInput: allowPipedInput),
      let first = picked.first
    else {
      throw PromptCancelled(title)
    }
    return first
  }

  public func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick {
    guard interactiveCheck() else {
      throw PromptCancelled("No terminal for: \(title)")
    }
    return try TerminalPicker.run(title: title, tabs: tabs, selected: selected, allowPipedInput: allowPipedInput)
  }

  public func text(_ title: String, initial: String) throws -> String {
    guard interactiveCheck() else {
      throw PromptCancelled("No terminal to ask: \(title)")
    }
    let answer = try LineEditor.read(prompt: "\(title): ", initial: initial)
    return answer.isEmpty ? initial : answer
  }

  public func confirm(_ title: String, default fallback: Bool) throws -> Bool {
    let answer = try read("\(title) [\(fallback ? "Y/n" : "y/N")]: ").lowercased()
    return answer.isEmpty ? fallback : answer.hasPrefix("y")
  }

  private func write(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
  }

  private func read(_ prompt: String) throws -> String {
    guard interactiveCheck() else {
      throw PromptCancelled("No terminal to ask: \(prompt)")
    }
    write(prompt)
    guard let tty = FileHandle(forReadingAtPath: "/dev/tty") else {
      throw PromptCancelled("No terminal to ask: \(prompt)")
    }
    defer { try? tty.close() }
    var bytes = Data()
    while true {
      let byte = tty.readData(ofLength: 1)
      guard let first = byte.first else {
        throw PromptCancelled("Cancelled: \(prompt)")
      }
      if first == UInt8(ascii: "\n") {
        break
      }
      bytes.append(first)
    }
    return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
  }
}
