import AppKit
import NailgunCore
import NailgunKit

/// Adds a reminder to Reminders with a simple natural language due date.
///
/// Actions: `reminders.add` (its arguments, when given, the text, then the title and URL of where it comes from, e.g.
/// a clip's), `reminders.addTodo` (straight to the dotfiles todos, see `DotfilesTodo`, from an empty prompt, keeping
/// the focused window's context and selection in its notes),
/// `reminders.fix-permissions`. Setting: `remindersLists`' `default`, see `Settings.remindersList`.
package final class RemindersModule: Module {
  package static let name = "reminders"

  private let context: ModuleContext

  package required init(context: ModuleContext) {
    self.context = context
  }

  private var shortcutsTimer: DispatchSourceTimer?

  package func start() {
    checkShortcuts()
    context.automation.register("reminders.add") { [weak self] arguments in
      let texts = arguments.compactMap { argument -> String? in
        if case .string(let text) = argument {
          return text
        }
        return nil
      }
      guard let text = texts.first else {
        self?.add()
        return
      }
      self?.add(text: text, title: texts.count > 1 ? texts[1] : "", url: texts.count > 2 ? texts[2] : "")
    }
    context.automation.register("reminders.addImage") { [weak self] arguments in
      guard case .string(let image)? = arguments.first else {
        Alert.show("reminders.addImage takes the path of an image")
        return
      }
      self?.prompt(window: Window.focused(), appContext: nil, selected: "", image: image)
    }
    context.automation.register("reminders.addPage") { [weak self] _ in
      self?.addPage()
    }
    context.automation.register("reminders.addTodo") { [weak self] _ in
      self?.add(list: DotfilesTodo.list)
    }
    context.automation.register("reminders.tags") { [weak self] _ in
      self?.tagHashtags()
    }
    context.automation.register("reminders.fix-permissions") { [weak self] _ in
      self?.fixPermissions()
    }
  }

  /// Tags the open reminders with their `#words` (`RemindersCommand.tagHashtags`), off the main thread.
  private func tagHashtags() {
    Alert.show("Tagging the reminders…")
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let message: String
      do {
        let tagged = try RemindersCommand.tagHashtags()
        message = tagged.isEmpty ? "No reminder with #words" : "Tagged:\n" + tagged.joined(separator: "\n")
      } catch {
        self?.context.log("Could not tag the reminders: \(error)", level: "error", logger: Self.name)
        message = "Could not tag the reminders: \(error)"
      }
      DispatchQueue.main.async { Alert.show(message) }
    }
  }

  /// Resets Nailgun's Reminders approval and asks for it again, opening Privacy & Security → Reminders when refused.
  private func fixPermissions() {
    let bundleID = Bundle.main.bundleIdentifier ?? "ca.jmartin.nailgun"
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
    /// The list it goes to, asked when nil.
    var list: String?
    /// The image file attached to it, e.g. a copied image.
    var image: String? = nil

    /// Returns the notes of the reminder typed as `text` and titled `title`, see `ReminderPrompt.notes`.
    func notes(text: String, title: String, noNote: Bool) -> String? {
      return ReminderPrompt.notes(
        text: text, title: title, raw: raw, oneLine: oneLine,
        context: context.map { ReminderPrompt.describe(title: $0.title, url: $0.url, details: $0.details) },
        noNote: noNote, bundleID: window.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleIdentifier })
    }
  }

  /// The text typed in the reminder prompt, for its preview.
  private final class Typed {
    var query = ""
  }

  /// The names of the lists, fetched while the reminder is typed.
  private final class Lists {
    var result: Result<[String], Error>?
    var waiter: (() -> Void)?
  }

  /// Prompts for a reminder, prefilled with the selected text, else the clipboard, editable, its notes keeping what the
  /// focused window shows, then for the list to add it to; given a `list`, e.g. the dotfiles todos', the prompt starts
  /// empty while still keeping the focused window's context and selection in its notes.
  private func add(list: String? = nil) {
    let clipboard = list == nil ? Pasteboard.text() : ""
    guard let window = Window.focused() else {
      Selection.text { [weak self] selected in
        self?.prompt(window: nil, appContext: nil, selected: selected.isEmpty ? clipboard : selected, list: list)
      }
      return
    }
    context.contexts.windowContext(of: window) { [weak self] appContext in
      if let selection = appContext.selection {
        self?.prompt(window: window, appContext: appContext, selected: selection, list: list)
        return
      }
      Selection.text { [weak self] selected in
        self?.prompt(
          window: window, appContext: appContext, selected: selected.isEmpty ? clipboard : selected, list: list)
      }
    }
  }

  /// Prompts for a reminder of the page the focused browser shows, prefilled with its title, editable, the page kept
  /// in its notes and as its URL; the usual prompt (`add()`) when the focused window shows no page.
  private func addPage() {
    guard let window = Window.focused() else {
      add()
      return
    }
    context.contexts.windowContext(of: window) { [weak self] appContext in
      guard let url = appContext.url, !url.isEmpty else {
        self?.add()
        return
      }
      let title = appContext.title.trimmingCharacters(in: .whitespacesAndNewlines)
      self?.prompt(window: window, appContext: appContext, selected: title.isEmpty ? url : title)
    }
  }

  /// Prompts for a reminder prefilled with `text`, e.g. a clip, its notes keeping the page `title` and `url` it comes
  /// from when set.
  private func add(text: String, title: String, url: String) {
    let source = title.isEmpty && url.isEmpty ? nil : AppContext(title: title, url: url.isEmpty ? nil : url)
    prompt(window: Window.focused(), appContext: source, selected: text)
  }

  private func prompt(
    window: Window?, appContext: AppContext?, selected: String, list: String? = nil, image: String? = nil
  ) {
    let raw = selected.trimmingCharacters(in: .whitespacesAndNewlines)
    let draft = Draft(
      window: window, context: appContext, raw: raw, oneLine: SlackText.replace(#"\s+"#, in: raw, with: " "),
      list: list, image: image)

    let lists = Lists()
    RemindersStore.lists(preferred: context.settings.remindersList) { result in
      lists.result = result
      lists.waiter?()
    }
    promptReminder(draft) { [weak self] text, noNote in
      if let list = draft.list {
        self?.chose(list: list, text: text, noNote: noNote, draft: draft)
        return
      }
      let waiting: () -> Void = {
        self?.promptList(lists, draft: draft, text: text, noNote: noNote)
      }
      if lists.result != nil {
        waiting()
      } else {
        lists.waiter = waiting
      }
    }
  }

  /// Prompts for the reminder, prefilled with the selection or the clipboard on one line, else the window's title,
  /// then calls `onText` with the typed text and whether it goes without notes.
  private func promptReminder(_ draft: Draft, onText: @escaping (String, Bool) -> Void) {
    let hasNotes = draft.context != nil || !draft.raw.isEmpty
    let todo = draft.list == DotfilesTodo.list
    let typed = Typed()
    Picker.shared.show(
      PickerRequest(
        placeholder: todo
          ? "🛠️ Dotfiles todo, e.g. \"nailgun picker remembers its last query\", its type asked next"
          : draft.image != nil
            ? "🖼️ Remind me of this image… e.g. \"fix this layout tomorrow 9am\", the image attached"
            : "Remind me to… e.g. \"call bob tomorrow 9am\", \"in 30m\", \"fri at 14:30\"",
        query: ReminderPrompt.initialQuery(
          oneLine: draft.oneLine, contextTitle: draft.context?.title, empty: draft.list != nil),
        rows: { query in
          typed.query = query
          return ReminderPrompt.preview(query: query, contextTitle: draft.context?.title, hasNotes: hasNotes)
            .enumerated().map { index, row in
              PickerRow(
                text: todo ? "🛠️ Dotfiles todo: " + row.text : row.text,
                subText: todo ? row.subText + "   ·   its type asked next" : row.subText, id: index)
            }
        },
        onChoose: { row, query in
          guard let row, !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            draft.window?.focus()
            return
          }
          onText(query, row.id == 1)
        },
        preview: { row in
          Self.notesPreview(draft: draft, text: typed.query, noNote: row.id == 1)
        },
        dictation: .listening))
  }

  /// Returns what the notes of the reminder typed as `text` will hold, the app's context included, shown beside the
  /// prompt so it is no surprise; its image instead when it has one.
  private static func notesPreview(draft: Draft, text: String, noNote: Bool) -> PickerPreview {
    if let path = draft.image, let image = NSImage(contentsOfFile: path) {
      return .image(image)
    }
    let title = NlpDate.parse(DotfilesTodo.splitTitleAndNotes(text, notes: nil).title).title
    guard let notes = draft.notes(text: text, title: title, noNote: noNote) else {
      return .text("No notes", title: "Its notes")
    }
    return .text(notes, title: "Its notes")
  }

  private func promptList(_ lists: Lists, draft: Draft, text: String, noNote: Bool) {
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
      chose(list: names[0], text: text, noNote: noNote, draft: draft)
      return
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Reminders list…",
        rows: { query in
          names.enumerated().filter { FuzzyMatcher.matches($0.element, query: query) }
            .map { PickerRow(text: $0.element, subText: nil, id: $0.offset) }
        },
        onChoose: { [weak self] row, _ in
          guard let row else {
            draft.window?.focus()
            return
          }
          self?.chose(list: names[row.id], text: text, noNote: noNote, draft: draft)
        }))
  }

  /// Adds the reminder to `list`, asking first for its type when it is the dotfiles todos' list (see `DotfilesTodo`).
  private func chose(list: String, text: String, noNote: Bool, draft: Draft) {
    guard list == DotfilesTodo.list else {
      draft.window?.focus()
      submit(text: text, noNote: noNote, draft: draft, list: list)
      return
    }
    let types = TodoCommand.types()
    Picker.shared.show(
      PickerRequest(
        placeholder: "Type of the todo, e.g. nailgun, space/herdr (⏎ on a typed one keeps it)",
        rows: { query in
          DotfilesTodo.typeChoices(types, query: query).enumerated().map { index, choice in
            switch choice {
            case .known(let type): return PickerRow(text: types[type], subText: nil, id: index)
            case .new(let typed): return PickerRow(text: typed, subText: "A new type", id: index)
            case .none: return PickerRow(text: "No type", subText: nil, id: index)
            }
          }
        },
        onChoose: { [weak self] row, query in
          draft.window?.focus()
          guard let row else {
            return
          }
          let choices = DotfilesTodo.typeChoices(types, query: query)
          var type: String?
          switch choices.indices.contains(row.id) ? choices[row.id] : .none {
          case .known(let index): type = types[index]
          case .new(let typed): type = typed
          case .none: type = nil
          }
          if let type, !type.isEmpty {
            TodoCommand.rememberType(type)
            if case .new = choices.indices.contains(row.id) ? choices[row.id] : .none {
              DispatchQueue.global().async {
                do {
                  try TodoCommand.addType(type)
                } catch {
                  DispatchQueue.main.async { Alert.show("Could not add the todo type \(type): \(error)") }
                }
              }
            }
          }
          self?.submit(text: text, noNote: noNote, draft: draft, list: list, type: type)
        }))
  }

  /// Checks the shortcuts nailgun runs are in Shortcuts at their version (`ReminderImages.check`), a minute after
  /// starting then every day, off the main thread, telling what to add or delete when not.
  private func checkShortcuts() {
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    timer.schedule(deadline: .now() + 60, repeating: 24 * 3600)
    timer.setEventHandler { [weak self] in
      guard let check = try? ReminderImages.check(), !check.isEmpty else {
        return
      }
      self?.context.log("The nailgun shortcuts are not up to date: \(check.text)", level: "warning", logger: Self.name)
      DispatchQueue.main.async { Alert.show("Nailgun shortcuts\n" + check.text, seconds: 10) }
    }
    timer.resume()
    shortcutsTimer = timer
  }

  /// Opens the shortcuts attaching images (`ReminderImages`) in Shortcuts, to be added, off the main thread.
  private func installReminderImages() {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      do {
        _ = try ReminderImages.install()
      } catch {
        self?.context.log("Could not open the Nailgun Reminders shortcut: \(error)", level: "error", logger: Self.name)
      }
    }
  }

  /// How long a reminder with an image waits for its shortcut to be added, and how often it looks.
  private static let shortcutWaitSeconds = 180.0
  private static let shortcutPollSeconds = 2.0

  /// Calls `done` on the main queue once the shortcuts attaching images are in Shortcuts (true), or after
  /// `shortcutWaitSeconds` without them (false), looking off the main thread.
  private static func waitForShortcut(_ done: @escaping (Bool) -> Void) {
    DispatchQueue.global(qos: .utility).async {
      let deadline = Date() + shortcutWaitSeconds
      while Date() < deadline {
        if (try? ReminderImages.missing())?.isEmpty == true {
          DispatchQueue.main.async { done(true) }
          return
        }
        Thread.sleep(forTimeInterval: shortcutPollSeconds)
      }
      DispatchQueue.main.async { done(false) }
    }
  }

  /// Creates the reminder from the typed text, keeping the selection and the window in its notes.
  private func submit(text: String, noNote: Bool, draft: Draft, list: String, type: String? = nil) {
    let split = DotfilesTodo.splitTitleAndNotes(text, notes: nil)
    var parsed = NlpDate.parse(split.title)
    parsed.title = DotfilesTodo.title(text: parsed.title, type: type)
    let notes = draft.notes(text: text, title: parsed.title, noNote: noNote)
    let reminder = NewReminder(
      title: parsed.title, notes: notes, due: parsed.due?.timeIntervalSince1970, alarm: true,
      url: draft.context?.url.flatMap { $0.isEmpty ? nil : $0 })
    let save: (@escaping (Result<Void, Error>) -> Void) -> Void = { [weak self] completion in
      guard let image = draft.image else {
        RemindersStore.apply(ReminderChanges(list: list, create: [reminder]), completion: completion)
        return
      }
      RemindersStore.add(reminder, image: image, list: list) { result in
        guard case .failure(let error) = result, error is ReminderImages.Missing else {
          completion(result)
          return
        }
        // Without the shortcut attaching it: offered, then the reminder added once it is, else without its image.
        Alert.show("Add the Nailgun Reminders shortcut in Shortcuts: the reminder waits for it", seconds: 8)
        self?.installReminderImages()
        Self.waitForShortcut { installed in
          if installed {
            RemindersStore.add(reminder, image: image, list: list, completion: completion)
            return
          }
          RemindersStore.apply(ReminderChanges(list: list, create: [reminder])) { result in
            completion(result)
            if case .success = result {
              Alert.show("Added without its image: \(error)", seconds: 5)
            }
          }
        }
      }
    }
    save { [weak self] result in
      switch result {
      case .success:
        let when = parsed.due.map { " — " + ReminderPrompt.format($0) } ?? ""
        Alert.show("⏰ \(parsed.title)\(when) — \(list)")
      case .failure(let error):
        self?.context.log("Failed to create reminder: \(error)", level: "error", logger: Self.name)
        Pasteboard.write(text, record: true)
        Alert.show("Failed to create reminder, copied it to the clipboard: \(error)", seconds: 5)
      }
    }
  }
}
