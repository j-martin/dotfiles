import AppKit
import NailgunCore
import NailgunKit

/// The Google Meet app: opening URLs in it.
enum GoogleMeet {
  static let appName = "Google Meet"

  /// Opens `url` in the Google Meet app by asking Google Chrome to launch it at `url`, launching Chrome when it is not
  /// running.
  static func open(_ url: String) {
    guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: GoogleChrome.bundleID) else {
      Output.log(
        "Google Chrome is not installed, cannot open in Google Meet: " + url, level: "error", logger: "google_meet")
      return
    }
    let running = !NSRunningApplication.runningApplications(withBundleIdentifier: GoogleChrome.bundleID).isEmpty
    switch GoogleMeetLinks.launch(url: url, chromeRunning: running) {
    case .handOff(let arguments):
      let process = Process()
      process.executableURL = chrome.appendingPathComponent("Contents/MacOS/Google Chrome")
      process.arguments = arguments
      do {
        try process.run()
      } catch {
        Output.log("Could not open \(url) in Google Meet: \(error)", level: "error", logger: "google_meet")
      }
    case .launchChrome(let arguments):
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.arguments = arguments
      NSWorkspace.shared.openApplication(at: chrome, configuration: configuration) { _, error in
        if let error {
          Output.log(
            "Could not launch Google Chrome to open \(url) in Google Meet: \(error)", level: "error",
            logger: "google_meet")
        }
      }
    }
  }
}

/// Google Meet.
package final class GoogleMeetModule: Module {
  package static let name = "google_meet"

  private let context: ModuleContext

  package required init(context: ModuleContext) {
    self.context = context
  }

  /// Registers `googleMeet.toggleMute`.
  package func start() {
    context.automation.register("googleMeet.toggleMute") { _ in Self.toggleMute() }
  }

  /// Toggles the microphone, even when Google Meet is not focused, by sending it Command-D.
  static func toggleMute() {
    guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == GoogleMeet.appName })
    else {
      Output.log("Google Meet is not running, not toggling the microphone.", level: "warning", logger: name)
      return
    }
    let source = CGEventSource(stateID: .privateState)
    for down in [true, false] {
      guard let event = CGEvent(keyboardEventSource: source, virtualKey: 2, keyDown: down) else {
        continue
      }
      event.flags = .maskCommand
      event.postToPid(app.processIdentifier)
    }
  }
}
