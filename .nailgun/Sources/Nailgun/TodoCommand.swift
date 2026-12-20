import EventKit
import Foundation
import MinigunCore
import NailgunCore

/// `nailgun todo ...`: the dotfiles todos and questions, reminders of the `Dotfiles` list (see `DotfilesTodo`), what
/// the agents' todo runs read and complete, and what `hto` and the Reminders hotkey add to.
enum TodoCommand {
  static let usage = """
    Usage: nailgun todo <command>
      list [--json] [--all]                    Print the open todos, then the questions (Q: …), each
                                               `<id>\\t<title>`; --all adds the completed ones
      add [--type <type>] [--notes <text>] [--synchronous] [text...]
                                               Add a todo, titled `<type>: <text>` (asks task and type interactively
                                               when omitted)
      ask [--notes <text>] <question>...       Add a question for the user, titled `Q: <question>`
      done <id> [--summary <text>]             Complete a todo or question, the summary added to its notes as
                                               `Done: <summary>`
      types                                    Print the types offered, the last picked first, then the most common
                                               (~/.config/nailgun/todo-types.yaml)
    """

  /// The types offered when adding a todo, most common first.
  static let typesPath = Paths.expand("~/.config/nailgun/todo-types.yaml")
  static let lastTypePath = Paths.expand("~/.local/share/nailgun/todo-last-type")

  /// Runs the `todo` subcommand in `arguments`.
  static func run(_ arguments: [String]) {
    guard let command = arguments.first, command != "help", command != "--help", command != "-h" else {
      print(usage)
      exit(arguments.isEmpty ? 1 : 0)
    }
    do {
      let parsed = try Arguments(
        Array(arguments.dropFirst()), valued: ["type", "notes", "summary"], short: ["s": "synchronous"])
      switch command {
      case "list":
        let links = parsed.flag("links") || isatty(STDOUT_FILENO) == 1
        var relaunch = ["todo"] + arguments
        if links, !parsed.flag("links") {
          relaunch.append("--links")
        }
        AppRelaunch.forReminders(relaunch)
        try list(json: parsed.flag("json"), all: parsed.flag("all"), hyperlinks: links)
      case "add":
        try runAdd(parsed)
      case "ask":
        let text = parsed.positionals.joined(separator: " ")
        guard !text.isEmpty else {
          fail("Usage: nailgun todo ask [--notes <text>] <question>...")
        }
        AppRelaunch.forReminders(["todo"] + arguments)
        print(try add(DotfilesTodo.question(text), notes: parsed.value("notes")))
      case "done":
        guard let id = parsed.positionals.first else {
          fail("Usage: nailgun todo done <id> [--summary <text>]")
        }
        AppRelaunch.forReminders(["todo"] + arguments)
        try complete(id, summary: parsed.value("summary"))
      case "types":
        print(types().joined(separator: "\n"))
      default:
        fail(usage)
      }
    } catch let cancelled as PromptCancelled {
      fail("\(cancelled)")
    } catch {
      fail("\(error)")
    }
  }

  /// Resolves task, type, and notes (prompting interactively in the terminal when omitted), then saves to Reminders
  /// (relaunching as Nailgun.app if this terminal lacks Reminders access).
  private static func runAdd(_ parsed: Arguments) throws {
    let prompter = TerminalPrompter()
    var text = parsed.positionals.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty {
      text = try prompter.text("Task", initial: "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !text.isEmpty else {
        fail("No task given")
      }
    }
    let (titleText, combinedNotes) = DotfilesTodo.splitTitleAndNotes(text, notes: parsed.value("notes"))
    guard !titleText.isEmpty else {
      fail("No task given")
    }
    var type = parsed.value("type")?.trimmingCharacters(in: .whitespacesAndNewlines)
    if type == nil, TerminalPrompter.isInteractive() {
      type = try pickType(for: titleText, prompter: prompter)
    }
    let notes = DotfilesTodo.synchronousNotes(combinedNotes, synchronous: parsed.flag("synchronous"))
    let links = parsed.flag("links") || isatty(STDERR_FILENO) == 1
    var relaunch = ["todo", "add"]
    if let type, !type.isEmpty {
      relaunch += ["--type", type]
    }
    if let notes, !notes.isEmpty {
      relaunch += ["--notes", notes]
    }
    if links {
      relaunch.append("--links")
    }
    relaunch += ["--", titleText]
    AppRelaunch.forReminders(relaunch)
    let title = DotfilesTodo.title(text: titleText, type: type)
    let id = try add(title, notes: notes)
    let shown = links ? DotfilesTodo.hyperlink(id: id, text: title) : title
    FileHandle.standardError.write(Data("Added to \(DotfilesTodo.list): \(shown) (\(id))\n".utf8))
    print(id)
  }

  /// Picks a todo type from `todo-types.yaml` (or adds a new one to it).
  private static func pickType(for task: String, prompter: Prompter) throws -> String {
    let known = types()
    let items = known + ["new type…"]
    let index = try prompter.pickOne("Type for: \(task)", items: items)
    if index < known.count {
      rememberType(known[index])
      return known[index]
    }
    let created = try prompter.text("New type (e.g. nailgun, picker)", initial: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !created.isEmpty else {
      fail("No type given, the task was not added: \(task)")
    }
    let existing = (try? String(contentsOfFile: typesPath, encoding: .utf8)) ?? ""
    let updated = DotfilesTodo.appendingType(created, to: existing)
    if updated != existing {
      try updated.write(toFile: typesPath, atomically: true, encoding: .utf8)
    }
    rememberType(created)
    return created
  }

  /// Returns the types offered, the last one picked first, then the most common.
  static func types() -> [String] {
    let yaml = (try? String(contentsOfFile: typesPath, encoding: .utf8)) ?? ""
    let last = (try? String(contentsOfFile: lastTypePath, encoding: .utf8))?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return DotfilesTodo.types(DotfilesTodo.types(yaml: yaml), lastFirst: last)
  }

  /// Records `type` as the last one picked, so `types()` lists it first next time.
  static func rememberType(_ type: String) {
    do {
      try FileManager.default.createDirectory(
        atPath: (lastTypePath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try (type + "\n").write(toFile: lastTypePath, atomically: true, encoding: .utf8)
    } catch {
      FileHandle.standardError.write(Data("Could not record the last todo type in \(lastTypePath): \(error)\n".utf8))
    }
  }

  /// Returns the todos and questions, the completed ones only with `all`.
  static func items(all: Bool, store: EKEventStore) throws -> [DotfilesTodo.Item] {
    let reminders = try RemindersCommand.fetch(ReminderQuery(list: DotfilesTodo.list, prefix: nil), store: store)
    return reminders.map(DotfilesTodo.item).filter { all || !$0.completed }
  }

  private static func list(json: Bool, all: Bool, hyperlinks: Bool) throws {
    let found = try items(all: all, store: try RemindersCommand.authorizedStore())
    if json {
      try RemindersCommand.printJSON(found)
      return
    }
    for line in DotfilesTodo.lines(found, hyperlinks: hyperlinks) {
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
