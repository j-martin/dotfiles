import AppKit
import NailgunCore
import NailgunFoundation
import Yams

/// A feature, e.g. Herdr or Slack: it registers its named actions, used by
/// `hotkeys.yaml`, and starts its watchers and timers.
package protocol Module: AnyObject {
  /// Logger name of its log entries, e.g. `herdr`.
  static var name: String { get }

  init(context: ModuleContext)

  /// Registers the actions and starts the watchers, timers and other background work.
  func start()
}

/// What modules share.
package struct ModuleContext {
  package let automation: Automation
  package let settings: Settings
  package let appEvents: AppEvents
  package let contexts: AppContexts
  package let clipboard: ClipboardMonitor
  /// This Mac's node of the mesh, see `MeshService`.
  package let mesh: MeshService
  /// The commands of the menu bar, its submenus included, e.g. for the launcher to list them too.
  package let commands: () -> [NSMenuItem]

  package init(
    automation: Automation,
    settings: Settings,
    appEvents: AppEvents,
    contexts: AppContexts,
    clipboard: ClipboardMonitor,
    mesh: MeshService,
    commands: @escaping () -> [NSMenuItem]
  ) {
    self.automation = automation
    self.settings = settings
    self.appEvents = appEvents
    self.contexts = contexts
    self.clipboard = clipboard
    self.mesh = mesh
    self.commands = commands
  }

  /// Logs `message` under `logger`.
  package func log(_ message: String, level: String = "info", logger: String) {
    Output.log(message, level: level, logger: logger)
  }
}

/// Settings of the modules: `~/.config/nailgun/nailgun.yaml`, public, and `~/.config/private/nailgun.yaml`, kept out of the
/// repository, whose top level keys win. Both are read again when they change.
package final class Settings {
  package static let publicPath = YAMLSettings.publicPath
  package static let privatePath = YAMLSettings.privatePath

  /// Written to `privatePath` when it does not exist.
  static let privateTemplate = """
    # nailgun settings kept out of the public repository, merged over ~/.config/nailgun/nailgun.yaml.
    # Phone number or email of the iMessage recipient of `messages.sendSelection`.
    iMessageRecipient: ""
    # The machines of the mesh, see nailgun.yaml, e.g. hosts: [{name: studio}, {name: box, destination: jm@box}].
    # mesh:
    #   hosts: []
    # The Macs of the mesh beyond each edge of this Mac's displays, when not placed with Mesh › Place a Mac…, see nailgun.yaml.
    # meshInput:
    #   neighbors: {right: studio}
    # Slack domain, with or without .slack.com, to team ID.
    slackTeamMapping: {}
    # Wi-Fi networks matched by SSID and address, `tailscale` being whether Tailscale is up on them, e.g.
    # - {ssid: Office, cidrs: [192.168.1.0/24], tailscale: false}
    networks: []
    # Jira site whose copied issue URLs, and issue keys of `projects`, are Jira clips, looked up with the `jira` keyring
    # service, its URLs under `confluencePath` (`/wiki` by default) Confluence clips, and the statuses whose issues
    # `nailgun sync jira` gives no reminder, e.g. {url: https://example.atlassian.net, projects: [ABC]}.
    # atlassian: {url: "", projects: [], confluencePath: /wiki, ignoredStatuses: []}

    """

  private var values: [String: Node] = [:]
  private var watcher: FileWatcher?
  private var observers: [() -> Void] = []

  package init() {
    if !FileManager.default.fileExists(atPath: Self.privatePath) {
      try? FileManager.default.createDirectory(
        atPath: (Self.privatePath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try? Self.privateTemplate.write(toFile: Self.privatePath, atomically: true, encoding: .utf8)
    }
    reload()
    let directories = [Self.publicPath, Self.privatePath].map { ($0 as NSString).deletingLastPathComponent }
    watcher = FileWatcher(paths: Array(Set(directories))) { [weak self] changed in
      let names: Set<String> = ["nailgun.yaml"]
      guard let self, changed.contains(where: { names.contains(($0 as NSString).lastPathComponent) }) else {
        return
      }
      self.refresh()
    }
  }

  /// Reads the settings again, then calls the observers, as a change of their files does.
  package func refresh() {
    reload()
    for observer in observers {
      observer()
    }
  }

  /// Calls `observer` after the settings are read again.
  package func onChange(_ observer: @escaping () -> Void) {
    observers.append(observer)
  }

  /// Returns the setting `key` decoded as `T`, nil when missing or invalid, logging why.
  package func value<T: Decodable>(_ key: String, as type: T.Type) -> T? {
    guard let node = values[key] else {
      return nil
    }
    do {
      return try YAMLDecoder().decode(T.self, from: node)
    } catch {
      Output.log("Invalid setting \(key): \(error)", level: "error", logger: "settings")
      return nil
    }
  }

  private func reload() {
    values = YAMLSettings.merged(paths: [Self.publicPath, Self.privatePath]) { path, error in
      Output.log("Could not read \(path): \(error)", level: "error", logger: "settings")
    }
  }
}

/// App launches, terminations and activations.
package final class AppEvents {
  package enum Event {
    case launched, terminated, activated, deactivated, hidden, unhidden
  }

  private var handlers: [(Event, NSRunningApplication) -> Void] = []
  private var observers: [NSObjectProtocol] = []

  package init() {
    let center = NSWorkspace.shared.notificationCenter
    let events: [(Notification.Name, Event)] = [
      (NSWorkspace.didLaunchApplicationNotification, .launched),
      (NSWorkspace.didTerminateApplicationNotification, .terminated),
      (NSWorkspace.didActivateApplicationNotification, .activated),
      (NSWorkspace.didDeactivateApplicationNotification, .deactivated),
      (NSWorkspace.didHideApplicationNotification, .hidden),
      (NSWorkspace.didUnhideApplicationNotification, .unhidden),
    ]
    for (name, event) in events {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
          guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
          }
          for handler in self?.handlers ?? [] {
            handler(event, app)
          }
        })
    }
  }

  /// Calls `handler` on the main queue on every app event.
  package func subscribe(_ handler: @escaping (Event, NSRunningApplication) -> Void) {
    handlers.append(handler)
  }
}

/// What a window shows: its title, URL, file and lines, details, and the
/// selection when the app knows it better than the clipboard.
package struct AppContext: Equatable {
  package var title: String
  package var url: String? = nil
  package var path: String? = nil
  package var line: Int? = nil
  package var endLine: Int? = nil
  package var details: [String] = []
  package var selection: String? = nil

  package init(
    title: String,
    url: String? = nil,
    path: String? = nil,
    line: Int? = nil,
    endLine: Int? = nil,
    details: [String] = [],
    selection: String? = nil
  ) {
    self.title = title
    self.url = url
    self.path = path
    self.line = line
    self.endLine = endLine
    self.details = details
    self.selection = selection
  }
}

/// The context providers of the apps, by bundle ID, registered by their modules, e.g. browsers give the URL of the
/// tab and editors the file and line.
package final class AppContexts {
  package typealias Provider = (Window, NSRunningApplication) -> AppContext?
  /// A provider that must not block the main thread, e.g. one asking Herdr: it calls its completion on the main queue.
  package typealias AsyncProvider = (Window, NSRunningApplication, @escaping (AppContext?) -> Void) -> Void

  private var providers: [(matches: (String) -> Bool, provide: Provider)] = []
  private var asyncProviders: [String: AsyncProvider] = [:]

  package init() {}

  /// Registers `provider` for the apps whose bundle ID `matches`.
  package func register(matching matches: @escaping (String) -> Bool, _ provider: @escaping Provider) {
    providers.append((matches, provider))
  }

  /// Registers `provider` for the app with `bundleID`.
  package func register(bundleID: String, _ provider: @escaping Provider) {
    register(matching: { $0 == bundleID }, provider)
  }

  /// Returns what `window` shows when its app has a provider.
  package func context(of window: Window) -> AppContext? {
    guard let app = NSRunningApplication(processIdentifier: window.pid), let bundleID = app.bundleIdentifier,
      let provider = providers.first(where: { $0.matches(bundleID) })
    else {
      return nil
    }
    return provider.provide(window, app)
  }

  /// Returns the file `window` shows: its provider's path, e.g. an editor's, else the window's document
  /// (`AXDocument`), which most document apps give, e.g. Preview.
  package func filePath(of window: Window) -> String? {
    if let path = context(of: window)?.path, path.hasPrefix("/") || path.hasPrefix("~") {
      return (path as NSString).expandingTildeInPath
    }
    guard let document: String = Accessibility.value(window.element, kAXDocumentAttribute),
      let url = URL(string: document), url.isFileURL
    else {
      return nil
    }
    return url.path
  }

  /// Like `context(of:)`, falling back to `<app> — <window title>`.
  package func windowContext(of window: Window) -> AppContext {
    if let context = context(of: window) {
      return context
    }
    let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? ""
    return AppContext(title: app + " — " + window.title)
  }

  /// Registers `provider` for the app with `bundleID`, used only by `windowContext(of:completion:)`.
  package func register(bundleID: String, async provider: @escaping AsyncProvider) {
    asyncProviders[bundleID] = provider
  }

  /// Like `windowContext(of:)`, also asking the async providers: calls `completion` on the main queue.
  package func windowContext(of window: Window, completion: @escaping (AppContext) -> Void) {
    guard let app = NSRunningApplication(processIdentifier: window.pid), let bundleID = app.bundleIdentifier,
      let provider = asyncProviders[bundleID]
    else {
      completion(windowContext(of: window))
      return
    }
    provider(window, app) { [weak self] found in
      completion(found ?? self?.windowContext(of: window) ?? AppContext(title: window.title))
    }
  }
}
