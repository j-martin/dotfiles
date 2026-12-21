import AppKit
import NailgunCore
import NailgunKit

/// Slack's message shortcuts and its window context.
///
/// Actions: `slack.todoAndAcknowledge`. The private setting `slackTeamMapping` maps a Slack domain, with or without
/// `.slack.com`, to its team ID, see `Settings.slackTeamMapping`.
package final class SlackModule: Module {
  package static let name = "slack"

  /// Seconds to wait for the hotkey's modifiers to be released.
  private static let modifiersTimeout: TimeInterval = 3
  /// Seconds between the keys sent to Slack, which handles each shortcut asynchronously.
  private static let keyDelay: TimeInterval = 0.3

  private let context: ModuleContext
  private var modifiersTimer: Timer?

  package required init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("slack.todoAndAcknowledge") { [weak self] _ in
      self?.todoAndAcknowledge()
    }
    context.contexts.register(bundleID: SlackAccessibility.bundleID) { window, app in
      SlackAccessibility.context(of: window, app: app)
    }
    let settings = context.settings
    LinkRouter.slackDeepLink = { url, params in
      SlackLinks.deepLink(url, teamMapping: settings.slackTeamMapping, encodedParams: params)
    }
  }

  /// Adds the selected message to the to-dos and reacts to it with 👀, with Slack's message shortcuts. They act on the
  /// keyboard selected message, the one with the blue outline, not the hovered one. Waits for the hotkey's modifiers
  /// to be released, for up to 3 seconds.
  private func todoAndAcknowledge() {
    modifiersTimer?.invalidate()
    let deadline = Date().addingTimeInterval(Self.modifiersTimeout)
    modifiersTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
      let released = Self.modifiersReleased
      guard released || Date() > deadline else {
        return
      }
      timer.invalidate()
      if released {
        self?.sendTodoAndAcknowledge()
      } else {
        Alert.show("Slack - Modifiers still held, to-do not added")
      }
    }
  }

  private static var modifiersReleased: Bool {
    let held = CGEventSource.flagsState(.combinedSessionState)
      .intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
    return held.isEmpty
  }

  /// Sends `a` (add to-do), then `r` and `eyes` (react), then return, with a pause after each.
  private func sendTodoAndAcknowledge() {
    let steps: [() -> Void] = [
      { KeyPoster.press(0) },
      { KeyPoster.press(15) },
      {
        for code in "eyes".compactMap({ KeyCodes.code(for: String($0)) }) {
          KeyPoster.press(CGKeyCode(code))
        }
      },
      { KeyPoster.press(36) },
    ]
    for (index, step) in steps.enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.keyDelay * Double(index)) {
        step()
      }
    }
  }
}

extension Settings {
  /// Slack domain, with or without `.slack.com`, to team ID, from the private settings.
  var slackTeamMapping: [String: String] {
    return value("slackTeamMapping", as: [String: String].self) ?? [:]
  }
}
