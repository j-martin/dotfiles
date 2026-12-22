import Foundation
import NailgunFoundation
import NailgunKit

/// Runs programs in the background with a timeout, for the schedules.
enum ScheduleProcess {
  /// How a program ended.
  struct Result {
    var status: Int32
    /// Its stdout and stderr.
    var output: String
    var timedOut: Bool
  }

  /// Runs `executable` with `arguments` on a background queue, terminating it after `timeout` seconds, and calls
  /// `completion` on the main queue. `environment` is added to the environment of nailgun, with the PATH of `Shell`.
  static func run(
    executable: String, arguments: [String], environment: [String: String] = [:], timeout: TimeInterval,
    completion: @escaping (Result) -> Void
  ) {
    DispatchQueue.global(qos: .utility).async {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: executable)
      process.arguments = arguments
      var env = ProcessInfo.processInfo.environment
      env["PATH"] = Shell.paths.joined(separator: ":")
      process.environment = env.merging(environment) { _, new in new }
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = pipe
      process.standardInput = FileHandle.nullDevice
      var timedOut = false
      do {
        try process.run()
      } catch {
        DispatchQueue.main.async {
          completion(Result(status: 127, output: "\(error)", timedOut: false))
        }
        return
      }
      let watchdog = DispatchWorkItem {
        if process.isRunning {
          timedOut = true
          process.terminate()
        }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      watchdog.cancel()
      let result = Result(
        status: process.terminationStatus, output: String(decoding: data, as: UTF8.self), timedOut: timedOut)
      DispatchQueue.main.async {
        completion(result)
      }
    }
  }
}
