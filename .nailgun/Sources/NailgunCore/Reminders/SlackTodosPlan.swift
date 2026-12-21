import Foundation

/// A Slack to-do as a reminder to create.
public struct SlackTodoReminder: Equatable, Sendable {
  public var key: String
  public var title: String
  public var notes: String
  /// Due date, in seconds since 1970.
  public var due: Double?

  public init(key: String, title: String, notes: String, due: Double? = nil) {
    self.key = key
    self.title = title
    self.notes = notes
    self.due = due
  }
}

/// What a sync of the to-dos does.
public struct SlackTodosPlan: Equatable, Sendable {
  /// Applied to Reminders.
  public var changes: ReminderChanges
  public var summary: String
  /// To-do key to the IDs of its completed reminders, the to-dos to complete in Slack.
  public var toSlack: [String: [String]]
  /// Reminder ID to its notes with the retired marker, once done in Slack.
  public var retired: [String: String]
}

/// Plans the Reminders changes of the Slack to-dos sync.
public enum SlackTodosSync {
  /// Starts the notes of the reminders of the to-dos.
  public static let marker = "slack-todos"
  /// Ends the title of its reminders: Reminders turns hashtags in titles into tags, not those in notes.
  public static let tag = "#slack"

  /// Returns `body` with its `<marker> <` replaced by `<marker>-done <`, so the reminder is no longer synced.
  public static func retire(_ body: String, marker: String) -> String {
    guard let range = body.range(of: marker + " <") else {
      return body
    }
    return body.replacingCharacters(in: range, with: marker + "-done <")
  }

  /// Returns the to-do key of a reminder `body`, from its first line `<marker> <key>`, nil when it has none.
  public static func key(ofBody body: String, marker: String) -> String? {
    let prefix = marker + " <"
    let line = (body.components(separatedBy: "\n").first ?? "").trimmingCharacters(in: .whitespaces)
    guard line.hasPrefix(prefix), line.hasSuffix(">"), line.count > prefix.count else {
      return nil
    }
    return String(line.dropFirst(prefix.count).dropLast())
  }

  /// Returns the reminder of `todo`: its title is its text up to 100 characters, its notes the marker, link, author,
  /// due date when Slack's cannot be parsed, and the whole text when cut.
  public static func reminder(for todo: SlackTodo, now: Date = Date(), calendar: Calendar = .current)
    -> SlackTodoReminder
  {
    let text = SlackText.replace(#"\s+"#, in: todo.text, with: " ")
    let isCut = text.count > 100
    let title = "💬 " + (isCut ? String(text.prefix(100)) + "…" : text) + " " + tag
    var lines = ["\(marker) <\(todo.key)>", ""]
    if let url = todo.url {
      lines.append(url)
    }
    if let author = todo.author, let location = todo.location {
      lines.append("\(author) in \(location)")
    }
    let due = todo.due.flatMap { NlpDate.parseSlack($0, now: now, calendar: calendar) }
    if let slackDue = todo.due, due == nil {
      lines.append("Due " + slackDue)
    }
    if isCut {
      lines += ["", text]
    }
    return SlackTodoReminder(
      key: todo.key, title: title, notes: lines.joined(separator: "\n"), due: due?.timeIntervalSince1970)
  }

  /// Returns the changes syncing the `reminders` of the marker with the `todos`: a reminder created per new to-do and,
  /// when `complete` says every to-do was read, the reminders of the gone ones completed and retired. To-dos whose
  /// reminders are all completed are returned to be completed in Slack.
  public static func plan(
    reminders: [ReminderItem], todos: [SlackTodoReminder], complete: Bool, marker: String, list: String
  ) -> SlackTodosPlan {
    var byKey: [String: [ReminderItem]] = [:]
    var keys: [String] = []
    for reminder in reminders {
      guard let key = key(ofBody: reminder.body, marker: marker) else {
        continue
      }
      if byKey[key] == nil {
        keys.append(key)
      }
      byKey[key, default: []].append(reminder)
    }

    var create: [NewReminder] = []
    var update: [ReminderUpdate] = []
    var toSlack: [String: [String]] = [:]
    var retired: [String: String] = [:]
    var wanted: Set<String> = []
    var completed = 0
    for todo in todos {
      wanted.insert(todo.key)
      let existing = byKey[todo.key] ?? []
      if existing.isEmpty {
        create.append(NewReminder(title: todo.title, notes: todo.notes, due: todo.due))
      } else if existing.allSatisfy(\.completed) {
        toSlack[todo.key] = existing.map(\.id)
        for reminder in existing {
          retired[reminder.id] = retire(reminder.body, marker: marker)
        }
      }
    }
    if complete {
      for key in keys where !wanted.contains(key) {
        for reminder in byKey[key] ?? [] {
          var change = ReminderUpdate(id: reminder.id, notes: retire(reminder.body, marker: marker))
          if !reminder.completed {
            completed += 1
            change.completed = true
          }
          update.append(change)
        }
      }
    }
    return SlackTodosPlan(
      changes: ReminderChanges(list: list, create: create, update: update),
      summary: "\(todos.count) to-dos, \(create.count) created, \(completed) completed", toSlack: toSlack,
      retired: retired)
  }
}
