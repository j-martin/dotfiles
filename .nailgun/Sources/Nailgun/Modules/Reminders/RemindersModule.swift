import AppKit
import NailgunCore

/// Adds a reminder to Reminders with a simple natural language due date.
///
/// Actions: `reminders.add`, `reminders.fix-permissions`. Setting: `remindersList`, see `Settings.remindersList`.
final class RemindersModule: Module {
  static let name = "reminders"

  private let context: ModuleContext

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("reminders.add") { [weak self] _ in
      self?.add()
    }
    context.automation.register("reminders.fix-permissions") { [weak self] _ in
      self?.fixPermissions()
    }
  }

  /// Resets Nailgun's Reminders approval and asks for it again, opening Privacy & Security → Reminders when refused.
  private func fixPermissions() {
    let bundleID = Bundle.main.bundleIdentifier ?? "dev.nailgun"
    RemindersStore.resetAccess(bundleID: bundleID) { [weak self] result in
      switch result {
      case .success:
        Alert.show("Reminders access granted")
      case .failure(let error):
        self?.context.log("Failed to fix the Reminders access: \(error)", level: "error", logger: Self.name)
        Alert.show("Reminders access not granted: \(error)", seconds: 5)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
          NSWorkspace.shared.open(url)
        }
      }
    }
  }

  /// What was typed and selected when the prompt opened.
  private struct Draft {
    var window: Window?
    var context: AppContext?
    var raw: String
    var oneLine: String
  }

  /// The names of the lists, fetched while the reminder is typed.
  private final class Lists {
    var result: Result<[String], Error>?
    var waiter: (() -> Void)?
  }

  /// Prompts for a reminder, prefilled with the selected text, else the clipboard, editable, then for more context,
  /// put in its notes with what the focused window shows, then for the list to add it to.
  private func add() {
    let clipboard = Pasteboard.text()
    guard let window = Window.focused() else {
      Selection.text { [weak self] selected in
        self?.prompt(window: nil, appContext: nil, selected: selected.isEmpty ? clipboard : selected)
      }
      return
    }
    context.contexts.windowContext(of: window) { [weak self] appContext in
      if let selection = appContext.selection {
        self?.prompt(window: window, appContext: appContext, selected: selection)
        return
      }
      Selection.text { [weak self] selected in
        self?.prompt(window: window, appContext: appContext, selected: selected.isEmpty ? clipboard : selected)
      }
    }
  }

  private func prompt(window: Window?, appContext: AppContext?, selected: String) {
    let raw = selected.trimmingCharacters(in: .whitespacesAndNewlines)
    let draft = Draft(
      window: window, context: appContext, raw: raw, oneLine: SlackText.replace(#"\s+"#, in: raw, with: " "))

    let lists = Lists()
    RemindersStore.lists(preferred: context.settings.remindersList) { result in
      lists.result = result
      lists.waiter?()
    }
    promptReminder(draft) { [weak self] text, noNote in
      let proceed: (String) -> Void = { extra in
        let waiting: () -> Void = {
          self?.promptList(lists, draft: draft, text: text, extra: extra, noNote: noNote)
        }
        if lists.result != nil {
          waiting()
        } else {
          lists.waiter = waiting
        }
      }
      if noNote {
        proceed("")
      } else {
        self?.promptContext(draft, title: NlpDate.parse(text).title, onText: proceed)
      }
    }
  }

  /// Prompts for the reminder, prefilled with the selection or the clipboard on one line, else the window's title,
  /// then calls `onText` with the typed text and whether it goes without notes.
  private func promptReminder(_ draft: Draft, onText: @escaping (String, Bool) -> Void) {
    let hasNotes = draft.context != nil || !draft.raw.isEmpty
    Picker.shared.show(
      PickerRequest(
        placeholder: "Remind me to… e.g. \"call bob tomorrow 9am\", \"in 30m\", \"fri at 14:30\"",
        query: draft.oneLine.isEmpty ? (draft.context?.title ?? "") : draft.oneLine,
        rows: { query in
          ReminderPrompt.preview(query: query, contextTitle: draft.context?.title, hasNotes: hasNotes)
            .enumerated().map { index, row in PickerRow(text: row.text, subText: row.subText, id: index) }
        },
        onChoose: { row, query in
          guard let row, !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            draft.window?.focus()
            return
          }
          onText(query, row.id == 1)
        }))
  }

  /// Prompts for more context, put at the top of the notes, then calls `onText` with it, empty when skipped.
  private func promptContext(_ draft: Draft, title: String, onText: @escaping (String) -> Void) {
    Picker.shared.show(
      PickerRequest(
        placeholder: "More context for the notes… ⏎ to skip",
        rows: { query in
          let added = query.trimmingCharacters(in: .whitespaces)
          return [PickerRow(text: title, subText: added.isEmpty ? "No more context" : "📝 " + added, id: 0)]
        },
        onChoose: { row, query in
          guard row != nil else {
            draft.window?.focus()
            return
          }
          onText(query.trimmingCharacters(in: .whitespaces))
        }))
  }

  private func promptList(_ lists: Lists, draft: Draft, text: String, extra: String, noNote: Bool) {
    let names: [String]
    switch lists.result {
    case .success(let found) where !found.isEmpty:
      names = found
    case .failure(let error):
      context.log("Failed to fetch the Reminders lists: \(error)", level: "error", logger: Self.name)
      draft.window?.focus()
      Alert.show("Failed to fetch the Reminders lists, see logs", seconds: 5)
      return
    default:
      draft.window?.focus()
      Alert.show("No Reminders list", seconds: 5)
      return
    }
    if names.count == 1 {
      draft.window?.focus()
      submit(text: text, extra: extra, noNote: noNote, draft: draft, list: names[0])
      return
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Reminders list…",
        rows: { query in
          names.enumerated().filter { query.isEmpty || $0.element.localizedCaseInsensitiveContains(query) }
            .map { PickerRow(text: $0.element, subText: nil, id: $0.offset) }
        },
        onChoose: { [weak self] row, _ in
          draft.window?.focus()
          if let row {
            self?.submit(text: text, extra: extra, noNote: noNote, draft: draft, list: names[row.id])
          }
        }))
  }

  /// Creates the reminder from the typed text, keeping the extra context, the selection and the window in its notes.
  private func submit(text: String, extra: String, noNote: Bool, draft: Draft, list: String) {
    let parsed = NlpDate.parse(text)
    let notes =
      noNote
      ? nil
      : ReminderPrompt.notes(
        extra: extra, raw: draft.raw, oneLine: draft.oneLine, title: parsed.title,
        context: draft.context.map { ReminderPrompt.describe(title: $0.title, url: $0.url, details: $0.details) })
    let reminder = NewReminder(
      title: parsed.title, notes: notes, due: parsed.due?.timeIntervalSince1970, alarm: true)
    RemindersStore.apply(ReminderChanges(list: list, create: [reminder])) { [weak self] result in
      switch result {
      case .success:
        let when = parsed.due.map { " — " + ReminderPrompt.format($0) } ?? ""
        Alert.show("⏰ \(parsed.title)\(when) — \(list)")
      case .failure(let error):
        self?.context.log("Failed to create reminder: \(error)", level: "error", logger: Self.name)
        Alert.show("Failed to create reminder: \(error)", seconds: 5)
      }
    }
  }
}
