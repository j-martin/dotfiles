import AppKit
import MeshCore
import NailgunCore
import NailgunKit

/// Logs the Herdr agents turning blocked (needs you) or done to the `HerdrNotificationLog`,
/// following Herdr core's events, since Herdr keeps no history of its notifications, and lists them with the
/// `herdr.notifications` action, Enter focusing the agent. Also shows when an agent needs the user: a corner toast while
/// the user works, a big overlay once the computer is left alone for `herdrWaitingAlertSeconds` (`HerdrWaitingOverlay`),
/// and once that overlay stayed untouched for `apnsPushAfterSeconds`, a push to the devices for each agent still blocked.
package final class HerdrNotificationsModule: Module {
  package static let name = "herdrNotifications"

  /// Notifications kept when the log is trimmed at start.
  private static let kept = 1000
  /// Seconds before `hc events` is started again once it ended, e.g. when herdr-core restarts.
  private static let restartDelay: TimeInterval = 10
  private static let appName = "Herdr"

  private let context: ModuleContext
  private let client: HerdrClient
  private var waitingOverlay: HerdrWaitingOverlay?
  private var pusher: APNsPusher?
  /// The agents turned blocked, pushed once the user is away (`pushUnattended`).
  private var pushQueue = AgentPushQueue()

  package init(context: ModuleContext) {
    self.context = context
    client = HerdrClient { message, level in context.log(message, level: level, logger: Self.name) }
  }

  package func start() {
    context.automation.register("herdr.notifications") { [weak self] _ in self?.showPicker() }
    let overlay = HerdrWaitingOverlay(
      client: client, threshold: context.settings.value("herdrWaitingAlertSeconds", as: Double.self) ?? 30
    ) { [context] message in context.log(message, level: "info", logger: Self.name) }
    overlay.unattendedAfter = context.settings.value("apnsPushAfterSeconds", as: Double.self) ?? 30
    overlay.onUnattended = { [weak self] blocked in self?.pushUnattended(blocked) }
    overlay.start()
    waitingOverlay = overlay
    context.settings.onChange { [weak overlay, context] in
      overlay?.threshold = context.settings.value("herdrWaitingAlertSeconds", as: Double.self) ?? 30
      overlay?.unattendedAfter = context.settings.value("apnsPushAfterSeconds", as: Double.self) ?? 30
    }
    let pusher = APNsPusher(
      team: { [context] in context.settings.value("apnsTeam", as: String.self) },
      log: { [context] message, level in context.log(message, level: level, logger: Self.name) })
    self.pusher = pusher
    let register = MeshEventInfo(
      event: APNsDevices.registerEvent,
      summary: "Keeps a device's push token, to tell it when an agent needs the user.",
      arguments: [
        .init(name: "token", summary: "Its APNs token"),
        .init(name: "environment", summary: "development or production"),
      ],
      reply: "Nothing", offered: false)
    context.mesh.handle(register, quiet: true) { arguments, from, reply in
      DispatchQueue.global(qos: .utility).async { pusher.register(arguments: arguments, from: from) }
      reply([])
    }
    // `herdr.testPush [terminal]`: a test notification, opening the agent of that terminal once tapped.
    context.automation.register("herdr.testPush") { [context] arguments in
      let name = context.mesh.name
      var terminal: String?
      if case .string(let address)? = arguments.first {
        terminal = address
      }
      DispatchQueue.global(qos: .utility).async {
        pusher.push(
          title: "Test agent needs you", body: "On \(name ?? "this Mac"): a test of the push notifications",
          machine: name, terminal: terminal)
      }
    }
    let thread = Thread { [weak self] in self?.follow() }
    thread.name = "nailgun.herdr.notifications"
    thread.start()
  }

  /// Follows Herdr core's events through its socket and logs their notifications, subscribing again whenever the
  /// connection ends, e.g. when `hc server` restarts. Blocks its thread.
  private func follow() {
    trim()
    var reported = false
    while true {
      var notifications = HerdrNotifications()
      do {
        try HcSocket.subscribe { line in
          reported = false
          notifications.notifications(line: String(decoding: line, as: UTF8.self)).forEach(append)
        }
      } catch {
        if !reported {
          context.log("Could not follow the Herdr events: \(error)", level: "warning", logger: Self.name)
          reported = true
        }
      }
      Thread.sleep(forTimeInterval: Self.restartDelay)
    }
  }

  private func append(_ notification: HerdrNotification) {
    if notification.status == "blocked" {
      DispatchQueue.main.async { [weak self] in self?.pushQueue.add(notification) }
    }
    do {
      try HerdrNotificationLog().append(notification)
    } catch {
      context.log("Could not log the Herdr notification: \(error)", level: "error", logger: Self.name)
    }
  }

  /// Pushes the agents that turned blocked and still are to the devices, once the waiting overlay was left alone: the
  /// user is away from this Mac.
  private func pushUnattended(_ blocked: Set<String>) {
    let machine = context.mesh.name
    for notification in pushQueue.due(blocked: blocked) {
      let arguments = AgentAlert.arguments(
        terminal: notification.terminal, title: notification.title, directory: notification.directory)
      let alert = AgentAlert.notification(arguments: arguments, from: machine ?? "this Mac")
      DispatchQueue.global(qos: .utility).async { [pusher] in
        pusher?.push(title: alert.title, body: alert.body, machine: machine, terminal: notification.terminal)
      }
    }
  }

  /// Keeps the latest `kept` notifications.
  private func trim() {
    do {
      try HerdrNotificationLog().trim(keeping: Self.kept)
    } catch {
      context.log("Could not trim the Herdr notifications: \(error)", level: "error", logger: Self.name)
    }
  }

  private func showPicker() {
    let notifications: [HerdrNotification]
    do {
      notifications = try HerdrNotificationLog().notifications()
    } catch {
      context.log("Could not read the Herdr notifications: \(error)", level: "error", logger: Self.name)
      Alert.show("Herdr - Could not read the notifications (see logs)")
      return
    }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    Picker.shared.show(
      PickerRequest(
        placeholder: "Herdr notifications, latest first: ⏎ focuses the agent",
        rows: { query in
          notifications.enumerated().compactMap { index, notification in
            let text = notification.label + " - " + notification.title
            let directory = (notification.directory as NSString).abbreviatingWithTildeInPath
            guard FuzzyMatcher.matches(text + " " + directory, query: query) else {
              return nil
            }
            let when = formatter.localizedString(for: notification.date, relativeTo: Date())
            return PickerRow(
              text: text, subText: [when, directory].filter { !$0.isEmpty }.joined(separator: " · "), id: index)
          }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.focus(notifications[row.id].terminal)
          }
        }))
  }

  private func focus(_ terminal: String) {
    AppSwitcher.launchOrFocus(Self.appName)
    DispatchQueue.global().async { [client, context] in
      if client.doCommand("pane.focus", flags: ["--terminal", terminal]) == nil {
        DispatchQueue.main.async {
          context.log("\(terminal) is gone", level: "info", logger: Self.name)
          Alert.show("Herdr: \(terminal) is gone")
        }
      }
    }
  }
}
