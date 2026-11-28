import AppKit
import NailgunCore

/// The `launcher` action, replacing Alfred: a picker of the apps, browser web apps and System Settings panes, ranked by
/// match then frecency, with a calculator row when the query is arithmetic. Enter opens the app or copies the result,
/// ⌘Enter reveals the app in Finder, ⌥Enter quits it, and typing `=` after a calculation replaces it with its result.
final class LauncherModule: Module {
  static let name = "launcher"

  /// Folders searched for apps, and one level of their sub folders, e.g. `Utilities` or `Brave Browser Apps`.
  private static let roots = [
    "/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
    NSHomeDirectory() + "/Applications",
  ]
  private static let extraApps = ["/System/Library/CoreServices/Finder.app"]
  private static let panesDirectory = "/System/Library/ExtensionKit/Extensions"
  private static let frecencyPath = NSHomeDirectory() + "/.local/share/nailgun/launcher.json"
  private static let maxRows = 50
  private static let calculatorRow = -1

  private let context: ModuleContext
  private var entries: [LauncherApp] = []
  private var frecency = Frecency.read(path: LauncherModule.frecencyPath)

  init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    refresh()
    context.automation.register("launcher") { [weak self] _ in self?.show() }
  }

  /// Scans the apps and panes in the background, so a newly installed app shows from the next launcher.
  private func refresh() {
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let found = Self.scanApps() + Self.scanPanes()
      DispatchQueue.main.async { self?.entries = found }
    }
  }

  private func show() {
    let entries = self.entries
    let frecency = self.frecency
    var shown: [LauncherApp] = []
    Picker.shared.show(
      PickerRequest(
        placeholder: "Open an app, or calculate",
        rows: { query in
          var rows: [PickerRow] = []
          if let value = Calculator.evaluate(query) {
            rows.append(
              PickerRow(
                text: "= " + Calculator.format(value), subText: "Enter copies the result, = continues from it",
                id: Self.calculatorRow))
          }
          shown = Array(Launcher.rank(entries, query: query, frecency: frecency, now: Date()).prefix(Self.maxRows))
          rows += shown.enumerated().map { index, entry in
            PickerRow(text: entry.name, subText: Self.subText(entry), id: index)
          }
          return rows
        },
        onChoose: { [weak self] row, query in
          guard let self, let row else {
            return
          }
          if row.id == Self.calculatorRow {
            self.copyResult(query)
          } else {
            self.open(shown[row.id])
          }
        },
        onModifiedChoose: { row, modifiers in
          guard row.id != Self.calculatorRow else {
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
        }))
    refresh()
  }

  private func copyResult(_ query: String) {
    guard let value = Calculator.evaluate(query) else {
      return
    }
    let result = Calculator.format(value)
    Pasteboard.write(result, record: true)
    Alert.show("Copied \(result)")
  }

  private func open(_ entry: LauncherApp) {
    frecency.record(entry.path, at: Date())
    let frecency = self.frecency
    DispatchQueue.global(qos: .utility).async {
      do {
        try frecency.write(path: Self.frecencyPath)
      } catch {
        Output.log("Could not save \(Self.frecencyPath): \(error)", level: "error", logger: Self.name)
      }
    }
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

  private static func subText(_ entry: LauncherApp) -> String {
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
      return LauncherApp(name: name, path: path)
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

  private static func isDirectory(_ path: String) -> Bool {
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
  }
}
