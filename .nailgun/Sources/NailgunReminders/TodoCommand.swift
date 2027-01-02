import EventKit
import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// `nailgun todo ...`: the dotfiles todos and questions, reminders of the `Dotfiles` list (see `DotfilesTodo`), what
/// the agents' todo runs read and complete, and what `hto` and the Reminders hotkey add to.
package enum TodoCommand {
  static let usage = """
    Usage: nailgun todo <command> [--list|-L <list>]
      list [--questions|--answered] [--output|-o json|yaml] [--all]
                                               Print the open todos, each `<id>\\t<title>`, or with --questions the
                                               questions (Q: …, → and the answer's first line once answered), with
                                               --answered only those answered; --all adds the completed ones; --json
                                               adds the `images` of the open todos (see `images`) and each question's
                                               `answer`
      add [--type <type>] [--notes <text>] [--synchronous] [text...]
                                               Add a todo, titled `<type>: <text>` (asks task and type interactively
                                               when omitted)
      ask [--notes <text>] <question>...       Add a question for the user to the `Dotfiles - Questions` list, its
                                               notes ending with `Answer: `, which the user answers after
      done <id> [--summary <text>]             Complete a todo or question, the summary added to its notes as
                                               `Done: <summary>`
      images <id> | --install | --check        Export the images attached to a todo and print their paths; --install
                                               adds the shortcuts nailgun runs, missing or of
                                               another version; --check tells which to add or delete
      --list <list>                            The Reminders list of the todos, its questions in `<list> - Questions`:
                                               by default the `todos.list` of the space holding the current directory,
                                               else `Dotfiles`, its case ignored; the types offered are its `todos.types`
      types                                    Print the types offered, the last picked first, then the most common
                                               (~/.config/nailgun/todo-types.yaml)
    """

  /// The types offered when adding a todo, most common first.
  static let typesPath = Paths.expand("~/.config/nailgun/todo-types.yaml")
  static let lastTypePath = Paths.expand("~/.local/share/nailgun/todo-last-type")

  /// Runs the `todo` subcommand in `arguments`.
  package static func run(_ arguments: [String]) {
    guard let command = arguments.first, command != "help", command != "--help", command != "-h" else {
      print(usage)
      exit(arguments.isEmpty ? 1 : 0)
    }
    do {
      var parsed = try Arguments(
        Array(arguments.dropFirst()), valued: ["type", "notes", "summary", "list"],
        short: ["s": "synchronous", "L": "list"])
      let space = spaceTodos()
      let todoList = parsed.value("list") ?? space?.list ?? DotfilesTodo.list
      // The app relaunched for Reminders access runs elsewhere, so the list is passed on rather than found again.
      let arguments =
        parsed.value("list") == nil ? [command, "--list", todoList] + arguments.dropFirst() : arguments
      parsed = try Arguments(
        Array(arguments.dropFirst()), valued: ["type", "notes", "summary", "list"],
        short: ["s": "synchronous", "L": "list"])
      var lists = Lists(todos: todoList)
      if let space, space.list.caseInsensitiveCompare(todoList) == .orderedSame {
        lists.types = space.types
      }
      switch command {
      case "list":
        let links = parsed.flag("links") || isatty(STDOUT_FILENO) == 1
        var relaunch = ["todo"] + arguments
        if links, !parsed.flag("links") {
          relaunch.append("--links")
        }
        AppRelaunch.forReminders(relaunch)
        try list(
          json: parsed.flag("json"), all: parsed.flag("all"),
          questions: parsed.flag("questions") || parsed.flag("answered"), answered: parsed.flag("answered"),
          hyperlinks: links, lists: lists)
      case "add":
        try runAdd(parsed, lists: lists)
      case "ask":
        let text = parsed.positionals.joined(separator: " ")
        guard !text.isEmpty else {
          fail("Usage: nailgun todo ask [--notes <text>] <question>...")
        }
        AppRelaunch.forReminders(["todo"] + arguments)
        let store = try RemindersCommand.authorizedStore()
        print(
          try add(
            text, notes: DotfilesTodo.questionNotes(parsed.value("notes")),
            to: try questionsCalendar(lists, store: store),
            store: store))
      case "done":
        guard let id = parsed.positionals.first else {
          fail("Usage: nailgun todo done <id> [--summary <text>]")
        }
        AppRelaunch.forReminders(["todo"] + arguments)
        try complete(id, summary: parsed.value("summary"), lists: lists)
      case "images":
        if parsed.flag("check") {
          let check = try ReminderImages.check()
          print(check.isEmpty ? "The nailgun shortcuts are in Shortcuts, up to date" : check.text)
          exit(check.isEmpty ? 0 : 1)
        }
        if parsed.flag("install") {
          let opened = try ReminderImages.install()
          let message =
            opened.isEmpty
            ? "The nailgun shortcuts are in Shortcuts"
            : "Add the \(opened.joined(separator: " and ")) shortcut in Shortcuts"
          FileHandle.standardError.write(Data((message + "\n").utf8))
          return
        }
        guard let id = parsed.positionals.first else {
          fail("Usage: nailgun todo images <id> | --install | --check")
        }
        AppRelaunch.forReminders(["todo"] + arguments)
        try images(id, lists: lists)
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

  /// The Reminders lists of the todos and of their questions.
  struct Lists {
    var todos: String
    /// The types offered for its todos, those of the space's `todos`; the dotfiles' come from `todo-types.yaml`.
    var types: [String] = []
    var isDotfiles: Bool {
      return todos.caseInsensitiveCompare(DotfilesTodo.list) == .orderedSame
    }
    var questions: String {
      return isDotfiles ? DotfilesTodo.questionsList : DotfilesTodo.questionsListName(of: todos)
    }

    /// Returns them named as the Reminders list is, whatever the case typed, e.g. `Homelab` for `homelab`.
    func named(store: EKEventStore) throws -> Lists {
      var lists = self
      lists.todos = try RemindersCommand.resolveList(todos, store: store).title
      return lists
    }

    /// Whether `title` is the title of one of them, whatever its case.
    func contains(_ title: String) -> Bool {
      return [todos, questions].contains { $0.caseInsensitiveCompare(title) == .orderedSame }
    }
  }

  /// The `todos` of the space holding the current directory, nil outside one or without them.
  private static func spaceTodos() -> SpaceTodos? {
    let root = SpacesSettings.load().root
    return SpaceStore(root: root).holding(FileManager.default.currentDirectoryPath)?.config.todos
  }

  /// Resolves task, type, and notes (prompting interactively in the terminal when omitted), then saves to Reminders
  /// (relaunching as Nailgun.app if this terminal lacks Reminders access).
  private static func runAdd(_ parsed: Arguments, lists: Lists) throws {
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
      if lists.isDotfiles {
        type = try pickType(for: titleText, prompter: prompter)
      } else {
        type = try pickSpaceType(for: titleText, lists: lists, prompter: prompter)
      }
    }
    let notes = DotfilesTodo.synchronousNotes(combinedNotes, synchronous: parsed.flag("synchronous"))
    let links = parsed.flag("links") || isatty(STDERR_FILENO) == 1
    var relaunch = ["todo", "add", "--list", lists.todos]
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
    let id: String
    do {
      id = try add(title, notes: notes, list: lists.todos)
    } catch {
      Pasteboard.write(DotfilesTodo.fallbackText(title: title, notes: notes), record: true)
      throw AddFailure(description: "\(error), the todo is copied to the clipboard")
    }
    let shown = links ? DotfilesTodo.hyperlink(id: id, text: title) : title
    FileHandle.standardError.write(Data("Added to \(lists.todos): \(shown) (\(id))\n".utf8))
    print(id)
  }

  /// Picks the type of a todo of the space's list among its `todos.types`, none, or a new one added to them; nil for none.
  private static func pickSpaceType(for task: String, lists: Lists, prompter: Prompter) throws -> String? {
    let items = lists.types + ["no type", "new type…"]
    let index = try prompter.pickOne("Type for: \(task)", items: items)
    if index < lists.types.count {
      return lists.types[index]
    }
    guard index == lists.types.count + 1 else {
      return nil
    }
    let created = try prompter.text("New type (e.g. dns)", initial: "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !created.isEmpty else {
      return nil
    }
    let root = SpacesSettings.load().root
    if let space = SpaceStore(root: root).holding(FileManager.default.currentDirectoryPath),
      var todos = space.config.todos
    {
      todos.types.append(created)
      let text = (try? String(contentsOfFile: space.configPath, encoding: .utf8)) ?? ""
      try SpaceYAML.replace(todos: todos, in: text).write(toFile: space.configPath, atomically: true, encoding: .utf8)
    }
    return created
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
    try addType(created)
    rememberType(created)
    return created
  }

  /// Adds `type` to `todo-types.yaml` when it is new, and commits that file alone in the dotfiles, so a new type is
  /// never left uncommitted. Returns whether it added it; a failed commit is reported on stderr, the type kept.
  @discardableResult
  static func addType(_ type: String) throws -> Bool {
    let existing = (try? String(contentsOfFile: typesPath, encoding: .utf8)) ?? ""
    let updated = DotfilesTodo.appendingType(type, to: existing)
    guard updated != existing else {
      return false
    }
    try updated.write(toFile: typesPath, atomically: true, encoding: .utf8)
    do {
      try commitTypes(message: "todo, add the `\(type)` type")
    } catch {
      FileHandle.standardError.write(Data("Could not commit \(typesPath): \(error)\n".utf8))
    }
    return true
  }

  /// Commits `todo-types.yaml` alone in the dotfiles, whatever else is staged.
  private static func commitTypes(message: String) throws {
    let home = Paths.expand("~")
    let path = String(typesPath.dropFirst(home.count + 1))
    for arguments in [["add", "--", path], ["commit", "--quiet", "--message", message, "--only", "--", path]] {
      let captured = try Shell.capture("git", arguments, in: home, environment: GitSync.homeEnvironment)
      guard captured.status == 0 else {
        let output = String(decoding: captured.errors + captured.output, as: UTF8.self)
          .trimmingCharacters(in: .whitespacesAndNewlines)
        throw Shell.Failure(command: "git " + arguments.joined(separator: " "), status: captured.status, output: output)
      }
    }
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
  static func items(all: Bool, lists: Lists = Lists(todos: DotfilesTodo.list), store: EKEventStore) throws
    -> [DotfilesTodo.Item]
  {
    let todos = try RemindersCommand.fetch(ReminderQuery(list: lists.todos, prefix: nil), store: store)
      .map(DotfilesTodo.item)
    let lists = try lists.named(store: store)
    let hasQuestions = store.calendars(for: .reminder).contains { $0.title == lists.questions }
    let questions =
      hasQuestions
      ? try RemindersCommand.fetch(ReminderQuery(list: lists.questions, prefix: nil), store: store)
        .map(DotfilesTodo.questionItem) : []
    return (todos + questions).filter { all || !$0.completed }
  }

  /// Returns the questions list, made next to the todos' list (same account) when missing.
  private static func questionsCalendar(_ lists: Lists, store: EKEventStore) throws -> EKCalendar {
    let lists = try lists.named(store: store)
    let calendars = store.calendars(for: .reminder)
    if let found = calendars.first(where: { $0.title == lists.questions }) {
      return found
    }
    let todos = try RemindersCommand.resolveList(lists.todos, store: store)
    let calendar = EKCalendar(for: .reminder, eventStore: store)
    calendar.title = lists.questions
    calendar.source = todos.source
    try store.saveCalendar(calendar, commit: true)
    FileHandle.standardError.write(Data("Made the Reminders list \(lists.questions)\n".utf8))
    return calendar
  }

  /// Moves the open questions still in the todos' list, titled `Q: …`, to the questions list, without their prefix: new
  /// reminders there, the old ones removed.
  private static func moveQuestions(_ lists: Lists, store: EKEventStore) throws {
    let todos = try RemindersCommand.resolveList(lists.todos, store: store)
    let legacy = RemindersCommand.reminders(in: todos, store: store).filter {
      !$0.isCompleted && ($0.title ?? "").hasPrefix(DotfilesTodo.questionPrefix)
    }
    guard !legacy.isEmpty else {
      return
    }
    let questions = try questionsCalendar(lists, store: store)
    // Copied then removed: EventKit refuses to move a reminder to another list (reminderkit -3004).
    for reminder in legacy {
      let title = String((reminder.title ?? "").dropFirst(DotfilesTodo.questionPrefix.count))
      _ = try add(title, notes: reminder.notes, to: questions, store: store)
      try store.remove(reminder, commit: true)
    }
    FileHandle.standardError.write(
      Data("Moved \(legacy.count) questions to the Reminders list \(lists.questions)\n".utf8))
  }

  /// Prints the todos, or the questions with `questions`, only those answered with `answered`, the completed ones too
  /// with `all`.
  private static func list(
    json: Bool, all: Bool, questions: Bool, answered: Bool, hyperlinks: Bool, lists: Lists
  ) throws {
    let store = try RemindersCommand.authorizedStore()
    let lists = try lists.named(store: store)
    try moveQuestions(lists, store: store)
    let found = try items(all: all, lists: lists, store: store).filter {
      $0.question == questions && (!answered || $0.answer != nil)
    }
    if json {
      try RemindersCommand.printJSON(withImages(found))
      return
    }
    for line in DotfilesTodo.lines(found, hyperlinks: hyperlinks) {
      print(line)
    }
  }

  /// Returns `items` with the images of the open todos, see `ReminderImages`, told on stderr when the shortcut
  /// exporting them is missing or fails.
  private static func withImages(_ items: [DotfilesTodo.Item]) throws -> [DotfilesTodo.Item] {
    guard try !ReminderImages.missing().contains(where: { $0.name == ReminderImages.reminders.name }) else {
      FileHandle.standardError.write(
        Data("No images: \(ReminderImages.Missing(name: ReminderImages.reminders.name))\n".utf8))
      return items
    }
    return items.map { item in
      guard !item.question, !item.completed else {
        return item
      }
      var item = item
      do {
        item.images = try ReminderImages.export(id: item.id, title: item.title)
      } catch {
        FileHandle.standardError.write(Data("Could not export the images of \(item.id): \(error)\n".utf8))
      }
      return item
    }
  }

  /// Prints the paths of the images attached to the todo or question `id`, one per line.
  private static func images(_ id: String, lists: Lists) throws {
    let store = try RemindersCommand.authorizedStore()
    guard let item = try items(all: true, lists: lists, store: store).first(where: { $0.id == id }) else {
      throw RemindersCommand.Failure.reminderNotFound(id)
    }
    for path in try ReminderImages.export(id: id, title: item.question ? item.text : item.title) {
      print(path)
    }
  }

  private struct AddFailure: Error, CustomStringConvertible {
    let description: String
  }

  /// Adds a reminder titled `title` to the todos' `list`, returning its id.
  private static func add(_ title: String, notes: String?, list: String) throws -> String {
    let store = try RemindersCommand.authorizedStore()
    return try add(title, notes: notes, to: try RemindersCommand.resolveList(list, store: store), store: store)
  }

  /// Adds a reminder titled `title` to `calendar`, returning its id.
  private static func add(_ title: String, notes: String?, to calendar: EKCalendar, store: EKEventStore) throws
    -> String
  {
    let reminder = EKReminder(eventStore: store)
    reminder.calendar = calendar
    reminder.title = title
    reminder.notes = notes
    try store.save(reminder, commit: true)
    return reminder.calendarItemIdentifier
  }

  private static func complete(_ id: String, summary: String?, lists: Lists) throws {
    let store = try RemindersCommand.authorizedStore()
    guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder,
      lists.contains(reminder.calendar.title)
    else {
      throw RemindersCommand.Failure.reminderNotFound(id)
    }
    reminder.notes = DotfilesTodo.doneNotes(reminder.notes ?? "", summary: summary)
    reminder.isCompleted = true
    try store.save(reminder, commit: true)
  }
}
