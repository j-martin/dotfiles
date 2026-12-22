import AppKit
import NailgunCore
import NailgunKit

/// The `launcher` action, replacing Alfred: a picker of the apps, browser web apps, System Settings panes and nailgun's
/// own commands (those of its menu bar, listed without a query once run), ranked by match then frecency, with a calculator row when the query is arithmetic. Enter opens the app or copies the result,
/// ⌘Enter reveals the app in Finder, ⌥Enter quits it, and typing `=` after a calculation replaces it with its result.
/// Its hotkey pressed again while it shows opens Spotlight. The apps are scanned again each time it shows, its rows
/// updated when one was installed or removed, and the apps installed within the hour lead it without a query.
package final class LauncherModule: Module {
  package static let name = "launcher"

  /// Directories searched for apps, and one level of their sub directories, e.g. `Utilities` or `Brave Browser Apps`.
  private static let roots = [
    "/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
    NSHomeDirectory() + "/Applications",
  ]
  private static let extraApps = ["/System/Library/CoreServices/Finder.app"]
  private static let panesDirectory = "/System/Library/ExtensionKit/Extensions"
  private static let maxRows = 50
  private static let placeholder = "Open an app, run a nailgun command, or calculate"
  /// Opens Spotlight's search bar, on its Applications view: the only URL of the Siri AI app showing it, its agent
  /// having no shortcut once cmd+space is the launcher's.
  private static let spotlightURL = URL(string: "spotlight://apps")!
  private static let settingsAppPath = "/System/Applications/System Settings.app"
  private static let calculatorRow = -1
  /// Rows clearing the clipboard history, shown when the query starts `clear` like Alfred's, by row id: the minutes
  /// cleared, nil for all.
  private static let clearRows: [Int: (title: String, minutes: Double?)] = [
    -2: ("Clear the last 5 minutes of clipboard history", 5),
    -3: ("Clear the last 15 minutes of clipboard history", 15),
    -4: ("Clear all the clipboard history", nil),
  ]

  private let context: ModuleContext
  private var entries: [LauncherApp] = []
  private var frecency = Frecency.read()
  /// Icons by path, read once since `NSWorkspace` reads them from disk.
  private var icons: [String: NSImage] = [:]

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    refresh()
    context.automation.register("launcher") { [weak self] _ in self?.show() }
  }

  /// Scans the apps and panes in the background, then reads the rows of the launcher shown as `request` again when
  /// they changed, so a newly installed app shows in the launcher open.
  private func refresh(request: UUID? = nil) {
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let found = Self.scanApps() + Self.scanPanes()
      DispatchQueue.main.async {
        guard let self, found != self.entries else {
          return
        }
        self.entries = found
        if let request {
          Picker.shared.refresh(id: request, message: nil)
        }
      }
    }
  }

  private func show() {
    // A second press of the launcher's hotkey opens Spotlight instead.
    if Picker.shared.shownPlaceholder == Self.placeholder {
      Picker.shared.cancel()
      NSWorkspace.shared.open(Self.spotlightURL)
      return
    }
    let opening = LauncherOpening()
    NotificationCenter.default.post(name: LauncherOpening.notification, object: opening)
    guard let closeFirst = opening.closeFirst else {
      present()
      return
    }
    closeFirst { [weak self] in self?.present() }
  }

  /// Shows the launcher's picker.
  private func present() {
    let frecency = self.frecency
    let commands = Self.commands(context.commands())
    var shown: [LauncherApp] = []
    let request = PickerRequest(
      placeholder: Self.placeholder,
      rows: { [weak self] query in
        var rows: [PickerRow] = []
        if let value = Calculator.evaluate(query) {
          rows.append(
            PickerRow(
              text: "= " + Calculator.format(value), subText: "Enter copies the result, = continues from it",
              id: Self.calculatorRow))
        }
        let word = query.trimmingCharacters(in: .whitespaces).lowercased()
        if word.count >= 3, "clear".hasPrefix(word) || word.hasPrefix("clear") {
          rows += Self.clearRows.sorted { $0.key > $1.key }.map { PickerRow(text: $0.value.title, id: $0.key) }
        }
        let hidden = self?.context.settings.value("launcherHiddenApps", as: [String].self) ?? []
        let found = Launcher.commands(commands.map(\.entry), query: query, frecency: frecency, now: Date())
        let entries = Launcher.visible((self?.entries ?? []) + found, hiding: hidden)
        shown = Array(Launcher.rank(entries, query: query, frecency: frecency, now: Date()).prefix(Self.maxRows))
        rows += shown.enumerated().map { index, entry in
          PickerRow(text: entry.name, subText: Self.subText(entry, commands), id: index, icon: self?.icon(entry))
        }
        return rows
      },
      onChoose: { [weak self] row, query in
        guard let self, let row else {
          return
        }
        if row.id == Self.calculatorRow {
          self.copyResult(query)
        } else if let clear = Self.clearRows[row.id] {
          self.context.automation.run(action: "clipboard.clear", arguments: clear.minutes.map { [.number($0)] } ?? [])
        } else if let command = commands.first(where: { $0.entry == shown[row.id] }) {
          self.record(command.entry)
          command.item.run()
        } else {
          self.open(shown[row.id])
        }
      },
      onModifiedChoose: { row, modifiers in
        guard row.id >= 0, !Launcher.isCommand(shown[row.id]) else {
          return
        }
        let entry = shown[row.id]
        if modifiers.contains(.command) {
          Self.reveal(entry)
        } else {
          Self.quit(entry)
        }
      },
      rewriteQuery: { query in
        guard query.count > 1, query.hasSuffix("="), let value = Calculator.evaluate(String(query.dropLast())) else {
          return nil
        }
        return Calculator.format(value)
      })
    Picker.shared.show(request)
    refresh(request: request.id)
  }

  /// Returns the icon of `entry`, System Settings' for a pane.
  private func icon(_ entry: LauncherApp) -> NSImage {
    let path =
      Launcher.isCommand(entry)
      ? Bundle.main.bundlePath : entry.path.hasPrefix(SettingsPanes.urlPrefix) ? Self.settingsAppPath : entry.path
    if let icon = icons[path] {
      return icon
    }
    let icon = NSWorkspace.shared.icon(forFile: path)
    icons[path] = icon
    return icon
  }

  private func copyResult(_ query: String) {
    guard let value = Calculator.evaluate(query) else {
      return
    }
    let result = Calculator.format(value)
    Pasteboard.write(result, record: true)
    Alert.show("Copied \(result)")
  }

  /// Returns the enabled commands of the menu bar `items`, its submenus walked, each with its launcher entry.
  private static func commands(_ items: [NSMenuItem], in menus: [String] = []) -> [(
    entry: LauncherApp, item: ActionItem
  )] {
    return items.flatMap { item -> [(entry: LauncherApp, item: ActionItem)] in
      if let submenu = item.submenu {
        return commands(submenu.items, in: menus + [item.title])
      }
      guard let action = item as? ActionItem, action.isEnabled, !action.isAlternate else {
        return []
      }
      return [(Launcher.command(action.title, in: menus), action)]
    }
  }

  private func open(_ entry: LauncherApp) {
    record(entry)
    if entry.path.hasPrefix(SettingsPanes.urlPrefix), let url = URL(string: entry.path) {
      NSWorkspace.shared.open(url)
      return
    }
    NSWorkspace.shared.openApplication(
      at: URL(fileURLWithPath: entry.path), configuration: NSWorkspace.OpenConfiguration()
    ) { _, error in
      if let error {
        DispatchQueue.main.async { Alert.show("Could not open \(entry.name): \(error.localizedDescription)") }
      }
    }
  }

  /// Records that `entry` was opened or run, for its frecency.
  private func record(_ entry: LauncherApp) {
    frecency.record(entry.path, at: Date())
    let frecency = self.frecency
    DispatchQueue.global(qos: .utility).async {
      do {
        try frecency.write()
      } catch {
        Output.log("Could not save the launcher's frecency: \(error)", level: "error", logger: Self.name)
      }
    }
  }

  private static func reveal(_ entry: LauncherApp) {
    guard !entry.path.hasPrefix(SettingsPanes.urlPrefix) else {
      return
    }
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)])
  }

  private static func quit(_ entry: LauncherApp) {
    let url = URL(fileURLWithPath: entry.path).standardizedFileURL
    let running = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.standardizedFileURL == url }
    if running.isEmpty {
      Alert.show("\(entry.name) is not running")
    }
    for app in running {
      app.terminate()
    }
  }

  /// Returns the line under `entry`: a command's submenus and hotkey, e.g. `Nailgun › Dictation · Hyper-Shift-Y`, a
  /// pane's `System Settings`, else the app's path.
  private static func subText(_ entry: LauncherApp, _ commands: [(entry: LauncherApp, item: ActionItem)]) -> String {
    if let command = commands.first(where: { $0.entry == entry }) {
      return (["Nailgun › " + Launcher.menus(of: entry)] + [command.item.hint].compactMap { $0 }).joined(
        separator: " · ")
    }
    if entry.path.hasPrefix(SettingsPanes.urlPrefix) {
      return "System Settings"
    }
    return (entry.path as NSString).abbreviatingWithTildeInPath
  }

  private static func scanApps() -> [LauncherApp] {
    let files = FileManager.default
    var paths = extraApps
    for root in roots {
      for child in (try? files.contentsOfDirectory(atPath: root)) ?? [] where !child.hasPrefix(".") {
        let path = root + "/" + child
        if child.hasSuffix(".app") {
          paths.append(path)
        } else if Self.isDirectory(path) {
          for grandchild in (try? files.contentsOfDirectory(atPath: path)) ?? [] where grandchild.hasSuffix(".app") {
            paths.append(path + "/" + grandchild)
          }
        }
      }
    }
    var seen: Set<String> = []
    return paths.compactMap { path in
      let name = (files.displayName(atPath: path) as NSString).deletingPathExtension
      guard seen.insert(path).inserted else {
        return nil
      }
      return LauncherApp(name: name, path: path, installedAt: installedAt(path))
    }
  }

  private static func scanPanes() -> [LauncherApp] {
    let children = (try? FileManager.default.contentsOfDirectory(atPath: panesDirectory)) ?? []
    var seen: Set<String> = []
    return children.filter { $0.hasSuffix(".appex") }.compactMap { child in
      let plist = panesDirectory + "/" + child + "/Contents/Info.plist"
      guard let info = NSDictionary(contentsOfFile: plist) as? [String: Any],
        let entry = SettingsPanes.entry(info: info),
        seen.insert(entry.name).inserted
      else {
        return nil
      }
      return entry
    }
  }

  /// Returns when the app at `path` was added to its directory, i.e. installed, else created.
  private static func installedAt(_ path: String) -> Date? {
    let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
    return values?.addedToDirectoryDate ?? values?.creationDate
  }

  private static func isDirectory(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
  }
}

/// Posted as the launcher opens, for a module showing its own UI, e.g. the ⌘Tab switcher, which keeps its keys and
/// would take the focus back once closed, to close it first: the launcher's hotkey reaches the daemon, not its tap.
package final class LauncherOpening {
  package static let notification = Notification.Name("nailgun.launcher.opening")
  /// Set by the module to close: called with the showing of the launcher, to run once closed.
  package var closeFirst: ((@escaping () -> Void) -> Void)?
}
