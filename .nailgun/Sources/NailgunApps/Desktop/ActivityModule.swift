import AppKit
import NailgunCore
import NailgunKit

/// Records login, logout, screen lock, unlock, sleep and shutdown events in the nailgun log under the logger
/// `activity`, for `nailgun utils activity-hours`. Logging in emits no unlock, so a login is logged when the daemon starts
/// in an unlocked session, dated at the console login, once per login.
package final class ActivityModule: Module {
  package static let name = "activity"
  private static let loggedLoginKey = "activity.loggedLogin"

  private var observers: [NSObjectProtocol] = []

  package init(context: ModuleContext) {}

  package func start() {
    let distributed = DistributedNotificationCenter.default()
    let workspace = NSWorkspace.shared.notificationCenter
    let sources: [(NotificationCenter, Notification.Name, String)] = [
      (distributed, Notification.Name("com.apple.screenIsLocked"), "lock"),
      (distributed, Notification.Name("com.apple.screenIsUnlocked"), "unlock"),
      (workspace, NSWorkspace.willSleepNotification, "sleep"),
      (workspace, NSWorkspace.willPowerOffNotification, "shutdown"),
      (workspace, NSWorkspace.sessionDidBecomeActiveNotification, "login"),
      (workspace, NSWorkspace.sessionDidResignActiveNotification, "logout"),
    ]
    for (center, name, type) in sources {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
          StructuredLog.event(logger: Self.name, type: type)
        })
    }
    logLogin()
  }

  /// Logs the console login of this session unless it was logged already, e.g. before a restart of the daemon.
  private func logLogin() {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    guard session?[kCGSessionOnConsoleKey as String] as? Bool ?? false,
      !(session?["CGSSessionScreenIsLocked"] as? Bool ?? false)
    else {
      return
    }
    let login = ActivityHours.consoleLogin(user: NSUserName(), records: Self.loginRecords()) ?? Date()
    let logged = UserDefaults.standard.double(forKey: Self.loggedLoginKey)
    guard login.timeIntervalSince1970.rounded() != logged.rounded() else {
      return
    }
    UserDefaults.standard.set(login.timeIntervalSince1970, forKey: Self.loggedLoginKey)
    StructuredLog.event(logger: Self.name, type: "login", date: login)
  }

  /// Returns the login records of the `utmpx` database.
  private static func loginRecords() -> [(user: String, line: String, date: Date)] {
    var records: [(user: String, line: String, date: Date)] = []
    setutxent()
    defer { endutxent() }
    while let entry = getutxent() {
      guard entry.pointee.ut_type == USER_PROCESS else {
        continue
      }
      var record = entry.pointee
      let user = withUnsafeBytes(of: &record.ut_user) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      let line = withUnsafeBytes(of: &record.ut_line) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      let date = Date(
        timeIntervalSince1970: TimeInterval(record.ut_tv.tv_sec) + TimeInterval(record.ut_tv.tv_usec) / 1_000_000)
      records.append((user: user, line: line, date: date))
    }
    return records
  }
}
