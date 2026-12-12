import EventKit
import Foundation
import NailgunCore

/// `nailgun todo ...`: the dotfiles todos and questions, reminders of the `Dotfiles` list (see `DotfilesTodo`), what
/// the agents' todo runs read and complete, and what `hto` and the Reminders hotkey add to.
enum TodoCommand {
  static let usage = """
    Usage: nailgun todo <command>
      list [--json] [--all]                    Print the open todos, then the questions (Q: …), each
                                               `<id>\\t<title>`; --all adds the completed ones
      add [--type <type>] [--notes <text>] <text>...
                                               Add a todo, titled `<type>: <text>`
      ask [--notes <text>] <question>...       Add a question for the user, titled `Q: <question>`
      done <id> [--summary <text>]             Complete a todo or question, the summary added to its notes as
                                               `Done: <summary>`
      types                                    Print the types offered, most common first (~/.config/nailgun/todo-types.yaml)
    """

  /// The types offered when adding a todo, most common first.
  static let typesPath = Paths.expand("~/.config/nailgun/todo-types.yaml")

  /// Runs the `todo` subcommand in `arguments`.
  static func run(_ arguments: [String]) {
    guard let command = arguments.first, command != "help" else {
      print(usage)
      exit(arguments.isEmpty ? 1 : 0)
    }
    do {
      let parsed = try Arguments(Array(arguments.dropFirst()), valued: ["type", "notes", "summary"])
      let text = parsed.positionals.joined(separator: " ")
      switch command {
      case "list":
        try list(json: parsed.flag("json"), all: parsed.flag("all"))
      case "add":
        guard !text.isEmpty else {
          fail("Usage: nailgun todo add [--type <type>] [--notes <text>] <text>...")
        }
        print(try add(DotfilesTodo.title(text: text, type: parsed.value("type")), notes: parsed.value("notes")))
      case "ask":
        guard !text.isEmpty else {
          fail("Usage: nailgun todo ask [--notes <text>] <question>...")
        }
        print(try add(DotfilesTodo.question(text), notes: parsed.value("notes")))
      case "done":
        guard let id = parsed.positionals.first else {
          fail("Usage: nailgun todo done <id> [--summary <text>]")
        }
        try complete(id, summary: parsed.value("summary"))
      case "types":
        print(types().joined(separator: "\n"))
      default:
        fail(usage)
      }
    } catch {
      fail("\(error)")
    }
  }

  /// Returns the types offered, most common first.
  static func types() -> [String] {
    let yaml = (try? String(contentsOfFile: typesPath, encoding: .utf8)) ?? ""
    return DotfilesTodo.types(yaml: yaml)
  }

  /// Returns the todos and questions, the completed ones only with `all`.
  static func items(all: Bool, store: EKEventStore) throws -> [DotfilesTodo.Item] {
    let reminders = try RemindersCommand.fetch(ReminderQuery(list: DotfilesTodo.list, prefix: nil), store: store)
    return reminders.map(DotfilesTodo.item).filter { all || !$0.completed }
  }

  private static func list(json: Bool, all: Bool) throws {
    let found = try items(all: all, store: try RemindersCommand.authorizedStore())
    if json {
      try RemindersCommand.printJSON(found)
      return
    }
    for line in DotfilesTodo.lines(found) {
      print(line)
    }
  }

  /// Adds a reminder titled `title` to the list, returning its id.
  private static func add(_ title: String, notes: String?) throws -> String {
    let store = try RemindersCommand.authorizedStore()
    let calendar = try RemindersCommand.resolveList(DotfilesTodo.list, store: store)
    let reminder = EKReminder(eventStore: store)
    reminder.calendar = calendar
    reminder.title = title
    reminder.notes = notes
    try store.save(reminder, commit: true)
    return reminder.calendarItemIdentifier
  }

  private static func complete(_ id: String, summary: String?) throws {
    let store = try RemindersCommand.authorizedStore()
    guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
      reminder.calendar.title == DotfilesTodo.list
    else {
      throw RemindersCommand.Failure.reminderNotFound(id)
    }
    reminder.notes = DotfilesTodo.doneNotes(reminder.notes ?? "", summary: summary)
    reminder.isCompleted = true
    try store.save(reminder, commit: true)
  }
}
