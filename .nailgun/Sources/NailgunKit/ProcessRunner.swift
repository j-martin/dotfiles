import Foundation
import NailgunFoundation

/// Runs programs and reports their exit status and output without throwing, with a timeout, for the modules that read
/// what a program printed even when it failed.
package enum ProcessRunner {
  package struct Result {
    package var status: Int32
    package var stdout: String
    package var stderr: String
    var timedOut = false

    package var succeeded: Bool { status == 0 && !timedOut }
  }

  /// Runs `program` and waits for it, terminating it after `timeout` seconds. Short timeouts only on the main thread.
  package static func run(_ program: String, _ arguments: [String], timeout: TimeInterval = 30) -> Result {
    guard let path = Shell.which(program) else {
      return Result(status: 127, stdout: "", stderr: "\(program) not found")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = Shell.paths.joined(separator: ":")
    process.environment = environment
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      return Result(status: 126, stdout: "", stderr: "\(error)")
    }
    var timedOut = false
    let killer = DispatchWorkItem {
      timedOut = true
      process.terminate()
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    var errors = Data()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
      errors = stderr.fileHandleForReading.readDataToEndOfFile()
      group.leave()
    }
    let output = stdout.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    process.waitUntilExit()
    killer.cancel()
    return Result(
      status: process.terminationStatus, stdout: String(decoding: output, as: UTF8.self),
      stderr: String(decoding: errors, as: UTF8.self), timedOut: timedOut)
  }

  /// Runs `program` on a background queue and calls `completion` on the main queue with the result.
  package static func start(
    _ program: String, _ arguments: [String], timeout: TimeInterval = 30,
    completion: @escaping (Result) -> Void = { _ in }
  ) {
    DispatchQueue.global().async {
      let result = run(program, arguments, timeout: timeout)
      DispatchQueue.main.async {
        completion(result)
      }
    }
  }
}
