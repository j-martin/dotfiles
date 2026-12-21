import EventKit
import Foundation

/// Runs a command needing Reminders again as the Nailgun app when it was started from a terminal without access:
/// macOS checks the permissions of the app a process belongs to, which for a command run in a terminal is the
/// terminal (e.g. Herdr), not Nailgun. The copy `open` launches belongs to Nailgun; it runs the command as its child,
/// which belongs to it too, and sends back its status through a FIFO, the original printing its output.
package enum AppRelaunch {
  /// Set in the copy `open` launches: the FIFO its command's status goes to.
  static let statusVariable = "NAILGUN_RELAUNCH_STATUS"
  /// Set in the command the copy runs, so it never relaunches again.
  static let relaunchedVariable = "NAILGUN_RELAUNCHED"
  /// How long to wait for the copy's answer.
  static let timeout: DispatchTimeInterval = .seconds(300)

  /// Runs `arguments` as the app and exits with their status when this process has no Reminders access, or, in the
  /// copy `open` launched, runs them as its child and sends back their status; returns when the command can run here.
  package static func forReminders(_ arguments: [String]) {
    let environment = ProcessInfo.processInfo.environment
    if let statusPath = environment[statusVariable] {
      exit(runAsChild(arguments, statusPath: statusPath))
    }
    guard environment[relaunchedVariable] == nil, arguments.count > 1,
      !arguments.contains(where: { ["help", "--help", "-h"].contains($0) }),
      EKEventStore.authorizationStatus(for: .reminder) != .fullAccess, let app = app()
    else {
      return
    }
    do {
      exit(try relaunch(arguments, app: app))
    } catch {
      FileHandle.standardError.write(Data("Could not run it as the Nailgun app: \(error)\n".utf8))
      exit(1)
    }
  }

  /// The real path of this executable, `~/bin/nailgun` linking to it.
  private static var executable: URL? {
    return Bundle.main.executableURL?.resolvingSymlinksInPath()
  }

  /// Returns the app bundle holding this executable (`<app>/Contents/MacOS/nailgun`), nil outside one, e.g. a
  /// `swift run`.
  private static func app() -> String? {
    guard let bundle = executable?.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(),
      bundle.pathExtension == "app"
    else {
      return nil
    }
    return bundle.path
  }

  /// Runs this executable with `arguments` as a child, marked relaunched, its standard streams this process's, then
  /// writes its status to the FIFO at `statusPath`; returns its status.
  private static func runAsChild(_ arguments: [String], statusPath: String) -> Int32 {
    var environment = ProcessInfo.processInfo.environment
    environment[statusVariable] = nil
    environment[relaunchedVariable] = "1"
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = environment
    var status: Int32 = 1
    do {
      try process.run()
      process.waitUntilExit()
      status = process.terminationStatus
    } catch {
      FileHandle.standardError.write(Data("Could not run nailgun \(arguments.joined(separator: " ")): \(error)\n".utf8))
    }
    if let fifo = FileHandle(forWritingAtPath: statusPath) {
      fifo.write(Data("\(status)\n".utf8))
      try? fifo.close()
    }
    return status
  }

  /// Runs `arguments` in a new copy of the app at `app` with `open`, its input this process's when piped, waits for
  /// its status, then prints its output and error; returns its status.
  private static func relaunch(_ arguments: [String], app: String) throws -> Int32 {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
      "nailgun-relaunch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let status = directory.appendingPathComponent("status").path
    let output = directory.appendingPathComponent("stdout").path
    let errors = directory.appendingPathComponent("stderr").path
    guard mkfifo(status, 0o600) == 0 else {
      throw Failure(description: "mkfifo \(status) failed")
    }
    var options = ["-n", "--env", "\(statusVariable)=\(status)", "--stdout", output, "--stderr", errors]
    if isatty(STDIN_FILENO) == 0 {
      let input = directory.appendingPathComponent("stdin")
      try FileHandle.standardInput.readDataToEndOfFile().write(to: input)
      options += ["--stdin", input.path]
    }
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = options + [app, "--args"] + arguments
    try open.run()
    open.waitUntilExit()
    guard open.terminationStatus == 0 else {
      throw Failure(description: "open exited with \(open.terminationStatus)")
    }
    let answered = DispatchSemaphore(value: 0)
    var answer: Int32?
    DispatchQueue.global().async {
      let data = FileHandle(forReadingAtPath: status)?.readDataToEndOfFile() ?? Data()
      let text = String(decoding: data, as: UTF8.self)
      answer = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
      answered.signal()
    }
    guard answered.wait(timeout: .now() + timeout) == .success, let answer else {
      throw Failure(description: "the Nailgun app did not answer")
    }
    FileHandle.standardOutput.write((try? Data(contentsOf: URL(fileURLWithPath: output))) ?? Data())
    FileHandle.standardError.write((try? Data(contentsOf: URL(fileURLWithPath: errors))) ?? Data())
    return answer
  }

  struct Failure: Error, CustomStringConvertible {
    var description: String
  }
}
