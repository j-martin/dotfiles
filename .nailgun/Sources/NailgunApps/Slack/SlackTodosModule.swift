import AppKit
import NailgunCore
import NailgunKit
import NailgunReminders

/// Syncs the in progress to-dos of Slack's To-dos tab with Reminders, while that tab is shown.
///
/// Slack has no API for to-dos, so they are read from the Slack app with Accessibility, the same way as
/// `nailgun sync github-reviews`: each reminder note starts with the marker and the to-do key, e.g.
/// `slack-todos <C0A439Q0PNG-1793123686.123989>`. Reminders without the marker are never changed.
///
///     new to-do in Slack            -> reminder created
///     to-do gone from Slack         -> reminder completed
///     reminder completed            -> to-do marked complete in Slack, by hovering its row
///
/// Once done on both sides, the reminder is retired by renaming its marker to `slack-todos-done`, so the same message
/// becoming a to-do again gets a new reminder. Reminders are only completed when every in progress to-do was read, as
/// Slack only renders the visible part of long lists. Slack's To-dos filter applies, a filtered out to-do counts as
/// gone.
///
/// Actions: `slackTodos.focusAndSync`, `slackTodos.showAndSync`. Settings: `remindersLists` (its `slack` list, else `default`), `remindersDryRun`.
package final class SlackTodosModule: Module {
  package static let name = "slackTodos"

  /// Seconds between checks for the To-dos tab.
  private static let interval: TimeInterval = 60

  private let context: ModuleContext
  private let accessibilityQueue = DispatchQueue(label: "nailgun.slack.accessibility")
  private var timer: Timer?
  private var titleWatcher: SlackTitleWatcher?
  private var busy = false
  private var skipped: String?
  private var pending: DispatchWorkItem?
  private var pollGenerations: [String: Int] = [:]

  package required init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("slackTodos.focusAndSync") { [weak self] _ in
      self?.focusAndSync()
    }
    context.automation.register("slackTodos.showAndSync") { [weak self] _ in
      self?.showAndSync()
    }
    timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
      self?.sync()
    }
    titleWatcher = SlackTitleWatcher(appEvents: context.appEvents) { [weak self] in
      self?.syncSoon(after: 1)
    }
    sync()
  }

  private func log(_ message: String, level: String = "info") {
    context.log(message, level: level, logger: Self.name)
  }

  /// Syncs after `delay` seconds, replacing the sync scheduled.
  private func syncSoon(after delay: TimeInterval) {
    pending?.cancel()
    let item = DispatchWorkItem { [weak self] in
      self?.sync()
    }
    pending = item
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
  }

  /// Calls `check` every `interval` seconds on the accessibility queue until it returns a value, or `timeout` seconds
  /// passed, then calls `done` with the value or nil. A poll of the same `slot` replaces the previous one.
  private func poll<T>(
    slot: String, timeout: TimeInterval, interval: TimeInterval, check: @escaping () -> T?,
    done: @escaping (T?) -> Void
  ) {
    let generation = (pollGenerations[slot] ?? 0) + 1
    pollGenerations[slot] = generation
    let deadline = Date().addingTimeInterval(timeout)
    func attempt() {
      accessibilityQueue.async { [weak self] in
        let value = check()
        DispatchQueue.main.async {
          guard let self, self.pollGenerations[slot] == generation else {
            return
          }
          if value != nil || Date() > deadline {
            done(value)
          } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
              attempt()
            }
          }
        }
      }
    }
    attempt()
  }

  // MARK: Actions

  /// Focuses Slack, then switches it to its To-dos tab and syncs.
  private func focusAndSync() {
    pending?.cancel()
    AppSwitcher.launchOrFocus("Slack") { [weak self] ok in
      if ok {
        self?.showAndSync()
      }
    }
  }

  /// Focuses the main Slack window, the one with the tabs, e.g. not a thread window, and switches it to its To-dos
  /// tab, like ctrl+4, then syncs once its to-dos are shown.
  private func showAndSync() {
    accessibilityQueue.async { [weak self] in
      let found = SlackAccessibility.todosTab()
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        guard let (window, tab) = found, let pid = SlackAccessibility.pid(of: window) else {
          Alert.show("Slack To-dos tab not found")
          return
        }
        Window(element: window, pid: pid).focus()
        guard AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success else {
          Alert.show("Slack To-dos tab not found")
          return
        }
        self.pending?.cancel()
        let mapping = self.context.settings.slackTeamMapping
        self.poll(
          slot: "show", timeout: 3, interval: 0.2,
          check: {
            SlackAccessibility.todosWindow().flatMap { SlackAccessibility.todos(in: $0, teamMapping: mapping) }
              .map { _ in true }
          },
          done: { _ in
            self.syncSoon(after: 0.5)
          })
      }
    }
  }

  // MARK: Sync

  /// Syncs the to-dos when Slack shows its To-dos tab, unless a sync is running.
  private func sync() {
    guard !busy else {
      return
    }
    busy = true
    let mapping = context.settings.slackTeamMapping
    accessibilityQueue.async { [weak self] in
      let window = SlackAccessibility.todosWindow()
      let read = window.flatMap { SlackAccessibility.todos(in: $0, teamMapping: mapping) }
      DispatchQueue.main.async {
        self?.didRead(window: window, read: read)
      }
    }
  }

  private func didRead(window: AXUIElement?, read: SlackTodosRead?) {
    guard let window, let read else {
      let reason =
        window != nil ? "Could not find the In progress to-dos in Slack" : "Slack is not showing its To-dos tab"
      if reason != skipped {
        log("\(reason), skipping")
        skipped = reason
      }
      busy = false
      return
    }
    skipped = nil
    if !read.complete {
      log("Read \(read.todos.count) to-dos, fewer than Slack counts, so no reminder will be completed")
    }

    let todos = read.todos.map { SlackTodosSync.reminder(for: $0) }
    let list = context.settings.remindersList(for: .slack)
    RemindersStore.fetch(list: list, prefix: SlackTodosSync.marker + " <") { [weak self] result in
      guard let self else {
        return
      }
      guard case .success(let items) = result else {
        if case .failure(let error) = result {
          self.log("Reminders fetch failed: \(error)", level: "error")
        }
        self.busy = false
        return
      }
      let plan = SlackTodosSync.plan(
        reminders: items, todos: todos, complete: read.complete, marker: SlackTodosSync.marker, list: list)
      let done = {
        if !plan.toSlack.isEmpty || !plan.summary.hasSuffix(" 0 created, 0 completed") {
          self.log(
            "\(plan.summary), \(plan.toSlack.count) to complete in Slack"
              + ScheduleOutput.destination(list: list, dryRun: false))
        }
        self.completeInSlack(window: window, plan: plan)
      }
      if self.context.settings.remindersDryRun {
        for reminder in plan.changes.create ?? [] {
          self.log("create\(ScheduleOutput.destination(list: list, dryRun: true)): \(reminder.title)")
        }
        self.log(
          "\(plan.summary), \(plan.toSlack.count) to complete in Slack"
            + ScheduleOutput.destination(list: list, dryRun: true))
        self.busy = false
        return
      }
      if plan.changes.create?.isEmpty != false && plan.changes.update?.isEmpty != false {
        done()
        return
      }
      RemindersStore.apply(plan.changes) { applied in
        if case .failure(let error) = applied {
          self.log("Reminders apply failed: \(error)", level: "error")
          self.busy = false
          return
        }
        done()
      }
    }
  }

  /// Marks the to-dos complete in Slack one at a time, then retires the reminders of those completed.
  private func completeInSlack(window: AXUIElement, plan: SlackTodosPlan) {
    let keys = plan.toSlack.keys.sorted()
    var retired: [String] = []

    func step(_ index: Int) {
      guard index < keys.count else {
        finish()
        return
      }
      let key = keys[index]
      completeTodo(window: window, key: key) { [weak self] ok, error in
        if ok {
          self?.log("Completed \(key) in Slack")
          retired += plan.toSlack[key] ?? []
        } else {
          self?.log("Could not complete \(key) in Slack: \(error ?? "unknown error")", level: "warning")
        }
        step(index + 1)
      }
    }

    func finish() {
      guard !retired.isEmpty else {
        busy = false
        return
      }
      let updates = retired.map { ReminderUpdate(id: $0, notes: plan.retired[$0]) }
      RemindersStore.apply(ReminderChanges(list: plan.changes.list, update: updates)) { [weak self] result in
        if case .failure(let error) = result {
          self?.log("Reminders apply failed: \(error)", level: "error")
        }
        self?.busy = false
      }
    }
    step(0)
  }

  /// Marks the to-do `key` complete in the To-dos tab of `window`. Its buttons only exist while hovered, so the mouse
  /// is moved over the row for a moment, then put back. Only succeeds once the to-do left the in progress ones.
  private func completeTodo(window: AXUIElement, key: String, completion: @escaping (Bool, String?) -> Void) {
    let mapping = context.settings.slackTeamMapping
    accessibilityQueue.async { [weak self] in
      guard let row = SlackAccessibility.todoRow(in: window, key: key) else {
        DispatchQueue.main.async { completion(false, "row not found") }
        return
      }
      AXUIElementPerformAction(row, "AXScrollToVisible" as CFString)
      guard let frame = SlackAccessibility.frame(row) else {
        DispatchQueue.main.async { completion(false, "row has no frame") }
        return
      }
      let point = CGPoint(x: frame.maxX - 60, y: frame.minY + min(frame.height / 2, 15))
      guard let under = SlackAccessibility.element(at: point),
        SlackAccessibility.pid(of: under) == SlackAccessibility.pid(of: window)
      else {
        DispatchQueue.main.async { completion(false, "the row is covered by another window") }
        return
      }
      DispatchQueue.main.async {
        self?.hoverAndPress(row: row, point: point, window: window, key: key, mapping: mapping, completion: completion)
      }
    }
  }

  private func hoverAndPress(
    row: AXUIElement, point: CGPoint, window: AXUIElement, key: String, mapping: [String: String],
    completion: @escaping (Bool, String?) -> Void
  ) {
    let saved = Pointer.location
    Pointer.move(to: point)
    poll(
      slot: "hover", timeout: 1.5, interval: 0.1, check: { SlackAccessibility.markCompleteButton(in: row) },
      done: { [weak self] button in
        let pressed = button.map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false
        Pointer.move(to: saved)
        guard pressed else {
          completion(false, "Mark complete button not found")
          return
        }
        self?.poll(
          slot: "gone", timeout: 2, interval: 0.1,
          check: { () -> Bool? in
            guard let read = SlackAccessibility.todos(in: window, teamMapping: mapping),
              !read.todos.contains(where: { $0.key == key })
            else {
              return nil
            }
            return true
          },
          done: { gone in
            completion(gone != nil, gone == nil ? "still in progress after pressing Mark complete" : nil)
          })
      })
  }
}
