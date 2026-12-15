import Foundation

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
  /// Returns the tab and the index in it of the item picked among `tabs`, the first one shown first, with the key of
  /// its tab pressed on it, when one was.
  func pickOne(_ title: String, tabs: [PickerTab]) throws -> TabPick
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

  /// Returns a key.
  public init(key: String, title: String) {
    self.key = key
    self.title = title
  }
}

/// A tab of a picker: its title, its items, the highlighted one's details when it has some, and the keys it offers
/// besides ⏎.
public struct PickerTab {
  public var title: String
  public var items: [String]
  public var details: PickerDetails?
  public var keys: [PromptKey]

  /// Returns a tab.
  public init(title: String, items: [String], details: PickerDetails? = nil, keys: [PromptKey] = []) {
    self.title = title
    self.items = items
    self.details = details
    self.keys = keys
  }
}

/// What a pick among tabs picked: the tab, the item in it, and the key of the tab pressed on it, nil for ⏎.
public struct TabPick: Equatable, Sendable {
  public var tab: Int
  public var item: Int
  public var key: String?

  public init(tab: Int, item: Int, key: String? = nil) {
    self.tab = tab
    self.item = item
    self.key = key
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

  /// Picks among the items of every tab at once, each item after its tab's title, for a prompter without tabs.
  public func pickOne(_ title: String, tabs: [PickerTab]) throws -> TabPick {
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
public struct TerminalPrompter: Prompter {
  /// Returns the prompter.
  public init() {}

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
    return try TerminalPicker.run(title: title, items: items, multiple: multiple, preselected: preselected, keys: keys)
  }

  public func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int {
    guard
      case .picked(let picked) = try TerminalPicker.run(
        title: title, items: items, multiple: false, preselected: [], details: details),
      let first = picked.first
    else {
      throw PromptCancelled(title)
    }
    return first
  }

  public func pickOne(_ title: String, tabs: [PickerTab]) throws -> TabPick {
    return try TerminalPicker.run(title: title, tabs: tabs)
  }

  public func text(_ title: String, initial: String) throws -> String {
    let answer = try read(initial.isEmpty ? "\(title): " : "\(title) [\(initial)]: ")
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
