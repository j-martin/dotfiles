import Foundation

/// A reminder, as returned by `nailgun reminders fetch`.
public struct ReminderItem: Equatable, Sendable, Codable {
  public var id: String
  public var name: String
  public var body: String
  public var completed: Bool

  public init(id: String, name: String, body: String, completed: Bool) {
    self.id = id
    self.name = name
    self.body = body
    self.completed = completed
  }
}

/// Which reminders `nailgun reminders fetch` returns.
public struct ReminderQuery: Equatable, Sendable, Codable {
  /// Name of the list, the default list when empty, see `ReminderChanges.list`.
  public var list: String?
  /// Only the reminders whose notes start with it, every reminder when empty.
  public var prefix: String?

  /// Returns a query of the reminders of `list` whose notes start with `prefix`.
  public init(list: String? = nil, prefix: String? = nil) {
    self.list = list
    self.prefix = prefix
  }
}

/// A reminder to create.
public struct NewReminder: Equatable, Sendable, Codable {
  public var title: String
  public var notes: String?
  /// Due date, in seconds since 1970.
  public var due: Double?
  /// Also alerts at the due date.
  public var alarm: Bool?
  /// Its URL, shown as a link in Reminders.
  public var url: String?

  public init(title: String, notes: String? = nil, due: Double? = nil, alarm: Bool? = nil, url: String? = nil) {
    self.title = title
    self.notes = notes
    self.due = due
    self.alarm = alarm
    self.url = url
  }
}

/// A change to an existing reminder, decoded from its id alone or `{ id, title, notes, completed }`.
public struct ReminderUpdate: Equatable, Sendable, Codable {
  public var id: String
  public var title: String?
  public var notes: String?
  public var completed: Bool?
  /// The due date, seconds since 1970, with an alarm then when `alarm`.
  public var due: Double?
  public var alarm: Bool?

  public init(
    id: String, title: String? = nil, notes: String? = nil, completed: Bool? = nil, due: Double? = nil,
    alarm: Bool? = nil
  ) {
    self.id = id
    self.title = title
    self.notes = notes
    self.completed = completed
    self.due = due
    self.alarm = alarm
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, notes, completed, due, alarm
  }

  /// Decodes an id, or an object.
  public init(from decoder: Decoder) throws {
    if let id = try? decoder.singleValueContainer().decode(String.self) {
      self.init(id: id)
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try container.decode(String.self, forKey: .id),
      title: try container.decodeIfPresent(String.self, forKey: .title),
      notes: try container.decodeIfPresent(String.self, forKey: .notes),
      completed: try container.decodeIfPresent(Bool.self, forKey: .completed),
      due: try container.decodeIfPresent(Double.self, forKey: .due),
      alarm: try container.decodeIfPresent(Bool.self, forKey: .alarm)
    )
  }
}

/// Changes applied by `nailgun reminders apply`, the JSON the reminders sync tools write.
public struct ReminderChanges: Equatable, Sendable, Codable {
  /// Name of the list, the default list when empty, or the fallback list without a default list.
  public var list: String?
  public var create: [NewReminder]?
  /// Reminders to complete, with their new notes when given.
  public var complete: [ReminderUpdate]?
  /// Reminders to reopen, with their new notes when given.
  public var reopen: [ReminderUpdate]?
  /// Reminders to rename.
  public var rename: [ReminderUpdate]?
  /// Other changes, each field set being applied.
  public var update: [ReminderUpdate]?

  public init(
    list: String? = nil, create: [NewReminder]? = nil, complete: [ReminderUpdate]? = nil,
    reopen: [ReminderUpdate]? = nil, rename: [ReminderUpdate]? = nil, update: [ReminderUpdate]? = nil
  ) {
    self.list = list
    self.create = create
    self.complete = complete
    self.reopen = reopen
    self.rename = rename
    self.update = update
  }

  /// Returns every change to an existing reminder, completing and reopening ones included.
  public var updates: [ReminderUpdate] {
    let completed = (complete ?? []).map { ReminderUpdate(id: $0.id, notes: $0.notes, completed: true) }
    let reopened = (reopen ?? []).map { ReminderUpdate(id: $0.id, notes: $0.notes, completed: false) }
    let renamed = (rename ?? []).map { ReminderUpdate(id: $0.id, title: $0.title) }
    return completed + reopened + renamed + (update ?? [])
  }
}
