import AppKit
import NailgunCore
import NailgunKit
import SystemConfiguration

/// MeetingBar: restarts it on wake to work around its Google Calendar refresh
/// hanging when the system wakes before the network is up, see https://github.com/leits/MeetingBar/pull/974.
package final class MeetingBarModule: Module {
  package static let name = "meetingbar"

  private static let bundleID = "leits.MeetingBar"
  private static let probeHost = "www.googleapis.com"
  private static let quitPollInterval: TimeInterval = 0.5

  private let wait = NetworkWait()
  private var pending: Timer?
  private var observer: NSObjectProtocol?

  package required init(context: ModuleContext) {}

  /// Starts watching for system wake events.
  package func start() {
    observer = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.restartWhenOnline()
    }
  }

  private static func isNetworkReachable() -> Bool {
    guard let reachability = SCNetworkReachabilityCreateWithName(nil, probeHost) else {
      return false
    }
    var flags = SCNetworkReachabilityFlags()
    return SCNetworkReachabilityGetFlags(reachability, &flags) && flags.contains(.reachable)
  }

  private func restartWhenOnline() {
    pending?.invalidate()
    let startedAt = Date()
    let isDone = {
      self.wait.isDone(reachable: Self.isNetworkReachable(), elapsed: Date().timeIntervalSince(startedAt))
    }
    let finish = {
      self.pending = nil
      if !Self.isNetworkReachable() {
        Output.log(
          "Network still unreachable after wake, restarting MeetingBar anyway", level: "warning",
          logger: Self.name)
      }
      Self.restart()
    }
    if isDone() {
      finish()
      return
    }
    pending = Timer.scheduledTimer(withTimeInterval: wait.pollInterval, repeats: true) { timer in
      if isDone() {
        timer.invalidate()
        finish()
      }
    }
  }

  /// Quits MeetingBar if running, then launches it again.
  static func restart() {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
      let url = app.bundleURL
    else {
      Output.log("MeetingBar is not running, skipping restart", logger: name)
      return
    }
    Output.log("Restarting MeetingBar", logger: name)
    app.terminate()
    Timer.scheduledTimer(withTimeInterval: quitPollInterval, repeats: true) { timer in
      guard app.isTerminated else {
        return
      }
      timer.invalidate()
      NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
  }
}
