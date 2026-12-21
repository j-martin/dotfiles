import AppKit
import NailgunCore
import NailgunKit

/// Quits the apps left unused, warning first for the ones with `warnSeconds`.
///
/// Settings: `autoQuitApps` (a list of `bundleId`, `ttlSeconds` and `warnSeconds`), `autoQuitDefaultTtlSeconds` and
/// `autoQuitAskAgainSeconds`.
package final class AutoQuitModule: Module {
  package static let name = "autoQuit"

  private let context: ModuleContext
  private var timer: Timer?
  private var lastUsed: [String: Date] = [:]
  private var warnedAt: [String: Date] = [:]
  private var askAgainAt: [String: Date] = [:]
  private var neverQuit: Set<String> = []

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.appEvents.subscribe { [weak self] event, app in
      self?.handle(event, app)
    }
    timer = Timer.scheduledTimer(withTimeInterval: AutoQuit.checkInterval, repeats: true) { [weak self] _ in
      self?.check()
    }
    check()
  }

  private var apps: [AutoQuitApp] {
    return context.settings.value("autoQuitApps", as: [AutoQuitApp].self) ?? AutoQuit.defaultApps
  }

  private var defaultTtl: Double {
    return context.settings.value("autoQuitDefaultTtlSeconds", as: Double.self) ?? AutoQuit.defaultTtlSeconds
  }

  private var askAgainSeconds: Double {
    return context.settings.value("autoQuitAskAgainSeconds", as: Double.self) ?? AutoQuit.askAgainSeconds
  }

  private func handle(_ event: AppEvents.Event, _ app: NSRunningApplication) {
    guard let bundleId = app.bundleIdentifier, apps.contains(where: { $0.bundleId == bundleId }) else {
      return
    }
    switch event {
    case .terminated:
      forget(bundleId)
    case .launched:
      forget(bundleId)
      resetTimer(bundleId)
    case .activated, .deactivated:
      resetTimer(bundleId)
    default:
      break
    }
  }

  private func clearWarning(_ bundleId: String) {
    warnedAt[bundleId] = nil
    askAgainAt[bundleId] = nil
  }

  private func resetTimer(_ bundleId: String) {
    lastUsed[bundleId] = Date()
    clearWarning(bundleId)
  }

  private func forget(_ bundleId: String) {
    clearWarning(bundleId)
    lastUsed[bundleId] = nil
    neverQuit.remove(bundleId)
  }

  private func quit(_ app: NSRunningApplication, _ bundleId: String, ttl: Double) {
    StructuredLog.event(
      logger: Self.name, type: "autoQuit",
      fields: [
        "app": app.localizedName ?? bundleId, "bundleId": bundleId, "ttlSeconds": ttl,
        "unusedSeconds": Int(Date().timeIntervalSince(lastUsed[bundleId] ?? Date())),
      ])
    app.terminate()
    forget(bundleId)
  }

  private func warn(_ app: NSRunningApplication, _ bundleId: String, warnSeconds: Double) {
    warnedAt[bundleId] = Date()
    askAgainAt[bundleId] = nil
    let name = app.localizedName ?? bundleId
    let options = [
      PickerRow(text: "Ask again in an hour", subText: "Keep \(name) open for now", id: 0),
      PickerRow(text: "Never quit", subText: "Keep \(name) open until it is quit", id: 1),
      PickerRow(text: "Quit now", subText: nil, id: 2),
    ]
    Picker.shared.show(
      PickerRequest(
        placeholder: "\(name) unused, quitting it in \(Int(warnSeconds) / 60) minutes",
        rows: { query in options.filter { FuzzyMatcher.matches($0.text, query: query) } },
        onChoose: { [weak self] row, _ in
          guard let self, let row, self.warnedAt[bundleId] != nil else {
            return
          }
          switch row.id {
          case 0:
            self.clearWarning(bundleId)
            self.askAgainAt[bundleId] = Date().addingTimeInterval(self.askAgainSeconds)
          case 1:
            self.clearWarning(bundleId)
            self.neverQuit.insert(bundleId)
          default:
            for running in NSRunningApplication.runningApplications(withBundleIdentifier: bundleId) {
              self.quit(running, bundleId, ttl: 0)
            }
          }
        }))
  }

  private func quitIfUnused(_ config: AutoQuitApp) {
    let bundleId = config.bundleId
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
    guard let first = running.first else {
      forget(bundleId)
      return
    }
    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleId || neverQuit.contains(bundleId) {
      resetTimer(bundleId)
      return
    }
    // Apps already running when nailgun starts have their TTL start now.
    let now = Date()
    let used = lastUsed[bundleId] ?? now
    lastUsed[bundleId] = used
    let action = AutoQuit.action(
      config, unusedSeconds: now.timeIntervalSince(used),
      sinceWarnedSeconds: warnedAt[bundleId].map { now.timeIntervalSince($0) },
      untilAskAgainSeconds: askAgainAt[bundleId].map { $0.timeIntervalSince(now) }, defaultTtl: defaultTtl)
    switch action {
    case .warn:
      warn(first, bundleId, warnSeconds: config.warnSeconds ?? 0)
    case .quit:
      for app in running {
        quit(app, bundleId, ttl: config.ttlSeconds ?? defaultTtl)
      }
    case .none:
      break
    }
  }

  private func check() {
    for config in apps {
      quitIfUnused(config)
    }
  }
}
