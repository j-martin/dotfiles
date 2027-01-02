import EventKit
import Foundation
import NailgunCore
import NailgunKit

/// `nailgun reminders ...`: reads and changes Reminders with EventKit, without Apple Events.
package enum RemindersCommand {
  /// List used without a list name nor a default list.
  static let fallbackList = "Work"

  enum Failure: Error, CustomStringConvertible {
    case denied
    case listNotFound(String)
    case noDefaultList
    case reminderNotFound(String)
    case invalidInput(String)

    var description: String {
      switch self {
      case .denied: return "Allow Nailgun in Privacy & Security → Reminders, with full access"
      case .listNotFound(let name): return "Reminders list not found: \(name)"
      case .noDefaultList: return "No default Reminders list and no list named \(fallbackList)"
      case .reminderNotFound(let id): return "Reminder not found: \(id)"
      case .invalidInput(let reason): return "Invalid input: \(reason)"
      }
    }
  }

  static let usage = """
    Usage: nailgun reminders <command> [json]
      lists [{"list": name}]          Print the names of the lists, the one used by default first
      fetch {"list": name, "prefix": text}  Print the reminders whose notes start with prefix
      apply <changes>                 Apply {"list", "create", "complete", "reopen", "rename", "update"}
      tags                            Tag the open reminders of every list with the #words of their title and notes
    The JSON is read from stdin when given as `-`.
    """

  /// Runs the `reminders` subcommand in `arguments`, printing its JSON result.
  package static func run(_ arguments: [String]) {
    guard let command = arguments.first else {
      fail(usage)
    }
    do {
      if command == "tags" {
        for line in try tagHashtags() {
          print(line)
        }
        return
      }
      let input = try readInput(arguments.dropFirst().first)
      let store = try authorizedStore()
      switch command {
      case "lists":
        let query = try decode(ReminderQuery.self, from: input, empty: "{}")
        try printJSON(lists(store: store, preferred: query.list))
      case "fetch":
        try printJSON(try fetch(decode(ReminderQuery.self, from: input, empty: "{}"), store: store))
      case "apply":
        try apply(decode(ReminderChanges.self, from: input, empty: nil), store: store)
        print("{}")
      default:
        fail(usage)
      }
    } catch {
      fail("\(error)")
    }
  }

  /// Returns the JSON given as argument, read from stdin for `-`, empty when missing.
  static func readInput(_ argument: String?) throws -> Data {
    guard let argument else {
      return Data()
    }
    if argument == "-" {
      return FileHandle.standardInput.readDataToEndOfFile()
    }
    return Data(argument.utf8)
  }

  static func decode<T: Decodable>(_ type: T.Type, from data: Data, empty: String?) throws -> T {
    var data = data
    if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A }) {
      guard let empty else {
        throw Failure.invalidInput("expected JSON")
      }
      data = Data(empty.utf8)
    }
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw Failure.invalidInput(SnippetLoader.describe(error))
    }
  }

  static func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    OutputFormat.print(json: try encoder.encode(value))
  }

  /// Returns the event store once Reminders access is granted, asking for it the first time.
  package static func authorizedStore() throws -> EKEventStore {
    let store = EKEventStore()
    switch EKEventStore.authorizationStatus(for: .reminder) {
    case .fullAccess:
      return store
    case .notDetermined:
      let semaphore = DispatchSemaphore(value: 0)
      var granted = false
      store.requestFullAccessToReminders { allowed, _ in
        granted = allowed
        semaphore.signal()
      }
      semaphore.wait()
      if granted {
        return store
      }
      throw Failure.denied
    default:
      throw Failure.denied
    }
  }

  /// Returns the list named `name`, or the default list when empty, or `fallbackList` without a default list.
  package static func resolveList(_ name: String?, store: EKEventStore) throws -> EKCalendar {
    let calendars = store.calendars(for: .reminder)
    if let name, !name.isEmpty {
      let named =
        calendars.first { $0.title == name }
        ?? calendars.first { $0.title.caseInsensitiveCompare(name) == .orderedSame }
      guard let calendar = named else {
        throw Failure.listNotFound(name)
      }
      return calendar
    }
    if let calendar = store.defaultCalendarForNewReminders() {
      return calendar
    }
    guard let calendar = calendars.first(where: { $0.title == fallbackList }) else {
      throw Failure.noDefaultList
    }
    return calendar
  }

  /// Returns the names of the lists, the one `preferred` resolves to first.
  static func lists(store: EKEventStore, preferred: String?) throws -> [String] {
    let first = try resolveList(preferred, store: store).title
    let others = store.calendars(for: .reminder).map(\.title).filter { $0 != first }.sorted()
    return [first] + others
  }

  /// Adds the `#words` of each open reminder's title and notes to its tags (`Hashtags`, `ReminderImages.addTags`),
  /// the text left as is, and returns a line per reminder tagged. Blocks: not on the main thread.
  package static func tagHashtags() throws -> [String] {
    let store = try authorizedStore()
    let semaphore = DispatchSemaphore(value: 0)
    var open: [EKReminder] = []
    store.fetchReminders(
      matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
    ) { reminders in
      open = reminders ?? []
      semaphore.signal()
    }
    semaphore.wait()
    var lines: [String] = []
    for reminder in open {
      let title = reminder.title ?? ""
      let tags = Hashtags.tags(in: title + "\n" + (reminder.notes ?? ""))
      guard !title.isEmpty, !tags.isEmpty else {
        continue
      }
      try ReminderImages.addTags(tags, title: title)
      lines.append("\(title): \(tags.map { "#" + $0 }.joined(separator: " "))")
    }
    return lines
  }

  /// Returns every reminder of `calendar`, completed ones included.
  static func reminders(in calendar: EKCalendar, store: EKEventStore) -> [EKReminder] {
    let semaphore = DispatchSemaphore(value: 0)
    var result: [EKReminder] = []
    store.fetchReminders(matching: store.predicateForReminders(in: [calendar])) { reminders in
      result = reminders ?? []
      semaphore.signal()
    }
    semaphore.wait()
    return result
  }

  package static func fetch(_ query: ReminderQuery, store: EKEventStore) throws -> [ReminderItem] {
    let calendar = try resolveList(query.list, store: store)
    let prefix = query.prefix ?? ""
    return reminders(in: calendar, store: store)
      .filter { ($0.notes ?? "").hasPrefix(prefix) }
      .map {
        ReminderItem(
          id: $0.calendarItemIdentifier, name: $0.title ?? "", body: $0.notes ?? "", completed: $0.isCompleted)
      }
  }

  /// Sets the due date of `reminder` to `due` (seconds since 1970), with an alarm then when `alarm`.
  private static func setDue(_ due: Double, alarm: Bool, of reminder: EKReminder) {
    let date = Date(timeIntervalSince1970: due)
    reminder.dueDateComponents = Calendar.current.dateComponents(
      [.year, .month, .day, .hour, .minute, .second, .timeZone], from: date)
    if alarm {
      reminder.addAlarm(EKAlarm(absoluteDate: date))
    }
  }

  package static func apply(_ changes: ReminderChanges, store: EKEventStore) throws {
    let calendar = try resolveList(changes.list, store: store)
    for new in changes.create ?? [] {
      let reminder = EKReminder(eventStore: store)
      reminder.calendar = calendar
      reminder.title = new.title
      reminder.notes = new.notes
      reminder.url = new.url.flatMap(URL.init(string:))
      if let due = new.due {
        setDue(due, alarm: new.alarm == true, of: reminder)
      }
      try store.save(reminder, commit: false)
    }
    for update in changes.updates {
      guard let reminder = store.calendarItem(withIdentifier: update.id) as? EKReminder else {
        throw Failure.reminderNotFound(update.id)
      }
      if let title = update.title {
        reminder.title = title
      }
      if let notes = update.notes {
        reminder.notes = notes
      }
      if let completed = update.completed {
        reminder.isCompleted = completed
      }
      if let due = update.due {
        setDue(due, alarm: update.alarm == true, of: reminder)
      }
      try store.save(reminder, commit: false)
    }
    try store.commit()
  }
}
