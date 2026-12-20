import AppKit
import NailgunCore
import Yams

/// A feature, e.g. Herdr or Slack: it registers its named actions, used by
/// `hotkeys.yaml`, and starts its watchers and timers.
protocol Module: AnyObject {
  /// Logger name of its log entries, e.g. `herdr`.
  static var name: String { get }

  init(context: ModuleContext)

  /// Registers the actions and starts the watchers, timers and other background work.
  func start()
}

/// What modules share.
struct ModuleContext {
  let automation: Automation
  let settings: Settings
  let appEvents: AppEvents
  let contexts: AppContexts
  let clipboard: ClipboardMonitor
  /// This Mac's node of the mesh, see `MeshService`.
  let mesh: MeshService
  /// The commands of the menu bar, its submenus included, e.g. for the launcher to list them too.
  let commands: () -> [NSMenuItem]

  /// Logs `message` under `logger`.
  func log(_ message: String, level: String = "info", logger: String) {
    Output.log(message, level: level, logger: logger)
  }
}

/// Settings of the modules: `~/.config/nailgun/nailgun.yaml`, public, and `~/.config/private/nailgun.yaml`, kept out of the
/// repository, whose top level keys win. Both are read again when they change.
final class Settings {
  static let publicPath = YAMLSettings.publicPath
  static let privatePath = YAMLSettings.privatePath

  /// Written to `privatePath` when it does not exist.
  static let privateTemplate = """
    # nailgun settings kept out of the public repository, merged over ~/.config/nailgun/nailgun.yaml.
    # Phone number or email of the iMessage recipient of `messages.sendSelection`.
    iMessageRecipient: ""
    # The machines of the mesh, see nailgun.yaml, e.g. hosts: [{name: studio}, {name: box, destination: jm@box}].
    # mesh:
    #   hosts: []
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

  init() {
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
  func refresh() {
    reload()
    for observer in observers {
      observer()
    }
  }

  /// Calls `observer` after the settings are read again.
  func onChange(_ observer: @escaping () -> Void) {
    observers.append(observer)
  }

  /// Returns the setting `key` decoded as `T`, nil when missing or invalid, logging why.
  func value<T: Decodable>(_ key: String, as type: T.Type) -> T? {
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
final class AppEvents {
  enum Event {
    case launched, terminated, activated, deactivated, hidden, unhidden
  }

  private var handlers: [(Event, NSRunningApplication) -> Void] = []
  private var observers: [NSObjectProtocol] = []

  init() {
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
  func subscribe(_ handler: @escaping (Event, NSRunningApplication) -> Void) {
    handlers.append(handler)
  }
}

/// What a window shows: its title, URL, file and lines, details, and the
/// selection when the app knows it better than the clipboard.
struct AppContext: Equatable {
  var title: String
  var url: String? = nil
  var path: String? = nil
  var line: Int? = nil
  var endLine: Int? = nil
  var details: [String] = []
  var selection: String? = nil
}

/// The context providers of the apps, by bundle ID, registered by their modules, e.g. browsers give the URL of the
/// tab and editors the file and line.
final class AppContexts {
  typealias Provider = (Window, NSRunningApplication) -> AppContext?
  /// A provider that must not block the main thread, e.g. one asking Herdr: it calls its completion on the main queue.
  typealias AsyncProvider = (Window, NSRunningApplication, @escaping (AppContext?) -> Void) -> Void

  private var providers: [(matches: (String) -> Bool, provide: Provider)] = []
  private var asyncProviders: [String: AsyncProvider] = [:]

  /// Registers `provider` for the apps whose bundle ID `matches`.
  func register(matching matches: @escaping (String) -> Bool, _ provider: @escaping Provider) {
    providers.append((matches, provider))
  }

  /// Registers `provider` for the app with `bundleID`.
  func register(bundleID: String, _ provider: @escaping Provider) {
    register(matching: { $0 == bundleID }, provider)
  }

  /// Returns what `window` shows when its app has a provider.
  func context(of window: Window) -> AppContext? {
    guard let app = NSRunningApplication(processIdentifier: window.pid), let bundleID = app.bundleIdentifier,
      let provider = providers.first(where: { $0.matches(bundleID) })
    else {
      return nil
    }
    return provider.provide(window, app)
  }

  /// Like `context(of:)`, falling back to `<app> — <window title>`.
  func windowContext(of window: Window) -> AppContext {
    if let context = context(of: window) {
      return context
    }
    let app = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? ""
    return AppContext(title: app + " — " + window.title)
  }

  /// Registers `provider` for the app with `bundleID`, used only by `windowContext(of:completion:)`.
  func register(bundleID: String, async provider: @escaping AsyncProvider) {
    asyncProviders[bundleID] = provider
  }

  /// Like `windowContext(of:)`, also asking the async providers: calls `completion` on the main queue.
  func windowContext(of window: Window, completion: @escaping (AppContext) -> Void) {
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

/// The ported modules, started by the daemon. Add a module here once ported.
enum Modules {
  static let all: [Module.Type] = [
    MeshModule.self, AudioModule.self, UsbModule.self, HomeAutomationModule.self, WifiModule.self,
    BraveModule.self, GoogleChromeModule.self, SafariModule.self, GoogleMeetModule.self, MeetingBarModule.self,
    DeskPadModule.self,
    LinksModule.self,
    EmacsModule.self, ObsidianModule.self, JetBrainsModule.self, FinderModule.self,
    MessagesModule.self, NotificationCenterModule.self, SiriModule.self, ActivityMonitorModule.self,
    AutoQuitModule.self, SelectionModule.self, ActivityModule.self, WindowSwitcherModule.self,
    SlackModule.self, SlackTodosModule.self, RemindersModule.self, SchedulesModule.self, JobsModule.self,
    HerdrModule.self, HerdrNotificationsModule.self, LauncherModule.self, SpacesModule.self, DictationModule.self,
  ]
}
