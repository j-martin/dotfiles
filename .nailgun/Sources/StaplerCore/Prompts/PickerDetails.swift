import Foundation

/// The details of a picker's items, shown for the highlighted one under the list, filled in the background while the
/// picker is open: each item starts with its cached text, marked as updating, until its fresh one arrives. Safe to
/// fill from any thread.
public final class PickerDetails: @unchecked Sendable {
  /// What is known of an item: its text, when it was computed, and whether a fresh one is on its way.
  public struct Entry: Equatable, Sendable {
    public var text: String
    public var updated: Date?
    public var updating: Bool

    public init(text: String = "", updated: Date? = nil, updating: Bool = false) {
      self.text = text
      self.updated = updated
      self.updating = updating
    }
  }

  private let lock = NSLock()
  private var entries: [Entry]
  private var changes = 0
  private let request: (@Sendable (Int) -> Void)?
  private var requested: Set<Int> = []

  /// Returns the details of items starting as `entries`; `request` is called, once per item, the first time the pane
  /// shows it, e.g. to fetch it then rather than every item's at once.
  public init(_ entries: [Entry], request: (@Sendable (Int) -> Void)? = nil) {
    self.entries = entries
    self.request = request
  }

  /// Returns details already known, e.g. in tests.
  public convenience init(texts: [String], updated: Date? = nil) {
    self.init(texts.map { Entry(text: $0, updated: updated) })
  }

  /// How many times the details changed, for the picker to redraw when it moves.
  public var version: Int {
    return lock.withLock { changes }
  }

  /// Returns the entry of item `index`, an empty one when there is none.
  public func entry(_ index: Int) -> Entry {
    return lock.withLock { entries.indices.contains(index) ? entries[index] : Entry() }
  }

  /// Sets the fresh `text` of item `index`, computed at `updated`.
  public func set(_ index: Int, text: String, updated: Date = Date()) {
    lock.withLock {
      guard entries.indices.contains(index) else {
        return
      }
      entries[index] = Entry(text: text, updated: updated, updating: false)
      changes += 1
    }
  }

  /// Returns what the pane shows for item `index` at `now`: a line saying how fresh it is, then its text.
  public func text(_ index: Int, now: Date = Date()) -> String {
    let first = lock.withLock { request != nil && requested.insert(index).inserted }
    if first {
      request?(index)
    }
    return Self.render(entry(index), now: now)
  }

  /// Returns the pane of `entry` at `now`: "⟳ Loading…" before any text, "⟳ Updating… (last updated …)" while a
  /// cached one is refreshed, else "Updated …", then the text.
  public static func render(_ entry: Entry, now: Date = Date()) -> String {
    let age = entry.updated.map { RelativeTime.ago($0, now: now) }
    let status: String
    switch (entry.updating, age) {
    case (true, nil): status = "⟳ Loading…"
    case (true, let age?): status = "⟳ Updating… (last updated \(age))"
    case (false, let age?): status = "Updated \(age)"
    case (false, nil): status = ""
    }
    return [status, entry.text].filter { !$0.isEmpty }.joined(separator: "\n")
  }
}
