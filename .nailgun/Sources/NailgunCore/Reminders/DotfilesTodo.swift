import Foundation
import NailgunFoundation

/// The dotfiles todos: reminders of the `Dotfiles` list, each titled with its type, e.g. `nailgun, space/herdr: pause
/// the music on F3`, and the questions for the user, reminders of the `Dotfiles - Questions` list (formerly titled
/// `Q: …` in the `Dotfiles` list). Agents read and complete them with `nailgun todo`.
public enum DotfilesTodo {
  /// The Reminders list holding the todos.
  public static let list = "Dotfiles"
  /// The Reminders list holding the questions.
  public static let questionsList = "Dotfiles - Questions"

  /// Returns the Reminders list holding the questions of the todos of `list`, e.g. `Homelab - Questions`.
  public static func questionsListName(of list: String) -> String {
    return list + " - Questions"
  }
  /// What starts the title of a question.
  public static let questionPrefix = "Q: "
  /// What starts the summary added to the notes of a todo once done.
  public static let donePrefix = "Done: "
  /// What starts the line ending the notes of a question, which the user answers after it.
  public static let answerPrefix = "Answer:"

  /// A todo or a question, as `nailgun todo list --json` prints it.
  public struct Item: Equatable, Sendable, Codable {
    public var id: String
    /// Its type, e.g. `nailgun, space/herdr`, nil for a question or a todo without one.
    public var type: String?
    public var text: String
    public var notes: String
    public var question: Bool
    public var completed: Bool
    /// The files of the images attached to it, exported by the `Nailgun Reminders` shortcut; nil when not looked for.
    public var images: [String]?
    /// The user's answer to a question, what follows its `Answer:` line; nil for a todo or a question not answered.
    public var answer: String?

    /// Returns an item, the answer of a question read from its notes.
    public init(
      id: String, type: String?, text: String, notes: String, question: Bool, completed: Bool, images: [String]? = nil
    ) {
      self.id = id
      self.type = type
      self.text = text
      self.notes = notes
      self.question = question
      self.completed = completed
      self.images = images
      self.answer = question ? DotfilesTodo.answer(in: notes) : nil
    }

    /// Its reminder's title, `<type>: <text>`.
    public var title: String {
      return DotfilesTodo.title(text: text, type: type)
    }
  }

  /// Titles longer than this are cut at their first sentence, the rest going to the notes.
  public static let longTitle = 100

  /// Returns `line` split after its first sentence when it is longer than `longTitle`, its rest empty otherwise, e.g.
  /// for a dictated todo: the first `.`, `?` or `!` followed by a space, at least 15 characters in, not after `e.g`,
  /// `i.e` or `etc`.
  static func firstSentence(of line: String) -> (sentence: String, rest: String) {
    guard line.count > longTitle else {
      return (line, "")
    }
    let pattern = #"[.?!]\s+"#
    var searchStart = line.startIndex
    while let match = line.range(of: pattern, options: .regularExpression, range: searchStart..<line.endIndex) {
      let sentence = String(line[..<match.lowerBound])
      let lastWord = sentence.split(separator: " ").last.map { $0.lowercased() } ?? ""
      if sentence.count >= 15, !["e.g", "i.e", "etc"].contains(lastWord) {
        let end = line.index(after: match.lowerBound)
        return (String(line[..<end]), String(line[match.upperBound...]))
      }
      searchStart = match.upperBound
    }
    return (line, "")
  }

  /// Splits multi-line `text` into its first line (the reminder title, its first sentence when long, see
  /// `firstSentence`) and the rest, prepended to `notes`.
  public static func splitTitleAndNotes(_ text: String, notes: String?) -> (title: String, notes: String?) {
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(
      separator: "\n", omittingEmptySubsequences: false)
    let line = lines.first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
    let (first, overflow) = firstSentence(of: line)
    let rest = ([overflow] + lines.dropFirst().map(String.init)).joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let existing = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let combined: String?
    if rest.isEmpty {
      combined = existing.isEmpty ? nil : existing
    } else if existing.isEmpty {
      combined = rest
    } else {
      combined = rest + "\n\n" + existing
    }
    return (first, combined)
  }

  /// Returns the title of a todo: `<type>: <text>`, the text alone without a type.
  public static func title(text: String, type: String?) -> String {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let type = type?.trimmingCharacters(in: .whitespaces), !type.isEmpty else {
      return text
    }
    return type + ": " + text
  }

  /// Returns the title of a question.
  public static func question(_ text: String) -> String {
    return questionPrefix + text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Returns the item of `reminder`: a question when titled `Q: …`, else a todo whose type is what its title has
  /// before `: `, when that looks like a type (lowercase words, commas and slashes).
  public static func item(_ reminder: ReminderItem) -> Item {
    let title = reminder.name
    if title.hasPrefix(questionPrefix) {
      return Item(
        id: reminder.id, type: nil, text: String(title.dropFirst(questionPrefix.count)), notes: reminder.body,
        question: true, completed: reminder.completed)
    }
    if let colon = title.range(of: ": "), isType(String(title[..<colon.lowerBound])) {
      return Item(
        id: reminder.id, type: String(title[..<colon.lowerBound]), text: String(title[colon.upperBound...]),
        notes: reminder.body, question: false, completed: reminder.completed)
    }
    return Item(
      id: reminder.id, type: nil, text: title, notes: reminder.body, question: false, completed: reminder.completed)
  }

  /// Returns the item of `reminder` of the questions list, its title without the `Q: ` it may still have.
  public static func questionItem(_ reminder: ReminderItem) -> Item {
    let title = reminder.name
    let text = title.hasPrefix(questionPrefix) ? String(title.dropFirst(questionPrefix.count)) : title
    return Item(
      id: reminder.id, type: nil, text: text, notes: reminder.body, question: true, completed: reminder.completed)
  }

  /// Returns whether `text` looks like a type, e.g. `nailgun, space/herdr`.
  static func isType(_ text: String) -> Bool {
    return !text.isEmpty && text.range(of: #"^[a-z0-9][a-z0-9 ,/._-]*$"#, options: .regularExpression) != nil
  }

  /// Returns the notes of a new question: `notes`, then the `Answer: ` line the user answers after.
  public static func questionNotes(_ notes: String?) -> String {
    let kept = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return (kept.isEmpty ? "" : kept + "\n\n") + answerPrefix + " "
  }

  /// Returns the answer in the notes of a question: what follows its last line starting with `Answer:`, that line's
  /// rest and the lines after it, trimmed; nil when there is no such line or nothing follows it.
  public static func answer(in notes: String) -> String? {
    let lines = notes.replacingOccurrences(of: "\r\n", with: "\n").split(
      separator: "\n", omittingEmptySubsequences: false)
    guard let index = lines.lastIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(answerPrefix) })
    else {
      return nil
    }
    let first = lines[index].trimmingCharacters(in: .whitespaces).dropFirst(answerPrefix.count)
    let answer = ([String(first)] + lines[(index + 1)...].map(String.init)).joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return answer.isEmpty ? nil : answer
  }

  /// Returns the notes of a todo once done: its notes, then a `Done: ` paragraph with `summary`, when given.
  public static func doneNotes(_ notes: String, summary: String?) -> String {
    guard let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty else {
      return notes
    }
    let kept = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    return (kept.isEmpty ? "" : kept + "\n\n") + donePrefix + summary
  }

  /// Returns the macOS Reminders deep-link URL for the reminder `id`.
  public static func url(id: String) -> String {
    return "x-apple-reminderkit://REMCDReminder/\(id.trimmingCharacters(in: .whitespacesAndNewlines))"
  }

  /// Returns `text` wrapped in an OSC 8 terminal hyperlink opening the reminder `id` in Reminders.
  public static func hyperlink(id: String, text: String) -> String {
    return "\u{1B}]8;;\(url(id: id))\u{1B}\\\(text)\u{1B}]8;;\u{1B}\\"
  }

  /// Returns the lines `nailgun todo list` prints for `items`: the todos, then the questions, each `<id>\t<title>`.
  /// When `hyperlinks` is true (a terminal), each line's id and title are OSC 8 links opening the task in Reminders.
  public static func lines(_ items: [Item], hyperlinks: Bool = false) -> [String] {
    func format(id: String, title: String) -> String {
      guard hyperlinks else {
        return "\(id)\t\(title)"
      }
      return "\(hyperlink(id: id, text: id))\t\(hyperlink(id: id, text: title))"
    }
    let todos = items.filter { !$0.question }.map { format(id: $0.id, title: title(text: $0.text, type: $0.type)) }
    let questions = items.filter(\.question).map { item in
      let answered = item.answer.map { " → " + ($0.split(separator: "\n").first.map(String.init) ?? $0) } ?? ""
      return format(id: item.id, title: question(item.text) + answered)
    }
    return todos + questions
  }

  /// What starts the notes of a synchronous todo.
  public static let synchronousPrefix = "synchronous: true"

  /// Returns the text of a todo that could not be added, to copy so it is not lost: its title, then its notes.
  public static func fallbackText(title: String, notes: String?) -> String {
    guard let notes, !notes.isEmpty else {
      return title
    }
    return title + "\n\n" + notes
  }

  /// Returns `notes` prefixed with `synchronous: true` when `synchronous` is true and not already present.
  public static func synchronousNotes(_ notes: String?, synchronous: Bool) -> String? {
    let trimmed = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard synchronous else {
      return trimmed.isEmpty ? nil : trimmed
    }
    if trimmed.hasPrefix(synchronousPrefix) {
      return trimmed
    }
    return trimmed.isEmpty ? synchronousPrefix : synchronousPrefix + "\n\n" + trimmed
  }

  /// Returns `yaml` with `- <type>` appended unless `type` is already listed (or blank).
  public static func appendingType(_ type: String, to yaml: String) -> String {
    let trimmed = type.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !types(yaml: yaml).contains(trimmed) else {
      return yaml
    }
    let separator = yaml.isEmpty || yaml.hasSuffix("\n") ? "" : "\n"
    return yaml + separator + "- \(trimmed)\n"
  }

  /// Returns `types` with `last` moved to the top, when it is one of them.
  public static func types(_ types: [String], lastFirst last: String?) -> [String] {
    guard let last, types.contains(last) else {
      return types
    }
    return [last] + types.filter { $0 != last }
  }

  /// Returns the types offered when adding a todo, from `todo-types.yaml`'s list, most common first.
  public static func types(yaml: String) -> [String] {
    return yaml.split(separator: "\n").compactMap { line in
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard trimmed.hasPrefix("- ") else {
        return nil
      }
      let type = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
      return type.isEmpty ? nil : type
    }
  }

  /// A row of the picker of a todo's type.
  public enum TypeChoice: Equatable, Sendable {
    /// The known type at this index.
    case known(Int)
    /// The type typed, a new one.
    case new(String)
    /// No type.
    case none
  }

  /// Returns the rows of the type picker for `query`: the known types matching it, the best first, then no type, then
  /// the typed one as a new type, last; first when nothing matches, so ⏎ keeps what was typed.
  public static func typeChoices(_ types: [String], query: String) -> [TypeChoice] {
    let typed = query.trimmingCharacters(in: .whitespaces)
    guard !typed.isEmpty else {
      return types.indices.map { .known($0) } + [.none]
    }
    let matching = FuzzyMatcher.rank(Array(types.enumerated()), query: FuzzyQuery(typed), text: \.element)
      .map { TypeChoice.known($0.item.offset) }
    guard !types.contains(typed) else {
      return matching + [.none]
    }
    return matching.isEmpty ? [.new(typed), .none] : matching + [.none, .new(typed)]
  }
}
