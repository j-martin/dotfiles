import Foundation

/// Runs programs with a PATH finding the tools installed with mise, in `~/bin` or with Homebrew, since
/// launchd only provides a bare PATH.
public enum Shell {
  public struct Failure: Error, CustomStringConvertible {
    public var command: String
    public var status: Int32
    public var output: String

    public var description: String { "\(command) failed (\(status)): \(output)" }

    /// Returns the failure of `command`.
    public init(command: String, status: Int32, output: String) {
      self.command = command
      self.status = status
      self.output = output
    }
  }

  private static let home = FileManager.default.homeDirectoryForCurrentUser.path

  /// Directories searched for programs, mise shims first.
  public static let paths = [
    "\(home)/.local/share/mise/shims", "\(home)/.local/bin", "\(home)/bin", "/opt/homebrew/bin", "/usr/local/bin",
    "/usr/bin", "/bin", "/usr/sbin", "/sbin",
  ]

  /// Returns `text` single-quoted for a POSIX shell, e.g. `'it'\''s'`.
  public static func quote(_ text: String) -> String {
    return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// Returns the path of `program` in `paths`, or nil when not found. A path is returned as is.
  public static func which(_ program: String) -> String? {
    if program.contains("/") {
      return program
    }
    return paths.map { "\($0)/\(program)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  /// What a program printed and how it ended, see `capture`.
  public struct Captured: Sendable {
    public var status: Int32
    public var output: Data
    public var errors: Data
    /// Whether it was ended for running longer than its timeout.
    public var timedOut: Bool
  }

  /// Runs `program` with `arguments`, in `directory` when given, writing `input` to its stdin, and returns its stdout.
  /// Throws with its stderr when it fails or is not found.
  @discardableResult
  public static func run(_ program: String, _ arguments: [String], input: Data? = nil, in directory: String? = nil)
    throws -> Data
  {
    let captured = try capture(program, arguments, input: input, in: directory)
    if captured.status != 0 {
      let message = String(decoding: captured.errors.isEmpty ? captured.output : captured.errors, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw Failure(
        command: ([program] + arguments).joined(separator: " "), status: captured.status, output: message)
    }
    return captured.output
  }

  /// Runs `program` with `arguments` like `run`, `environment` added to this process's, ended after `timeout` seconds
  /// when given, and returns its exit status and outputs whatever the status. Throws when it is not found.
  public static func capture(
    _ program: String, _ arguments: [String], input: Data? = nil, in directory: String? = nil,
    environment added: [String: String] = [:], timeout: Double? = nil
  ) throws -> Captured {
    guard let path = which(program) else {
      throw Failure(
        command: ([program] + arguments).joined(separator: " "), status: 127,
        output: "\(program) not found in \(paths.joined(separator: ":"))")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if let directory {
      process.currentDirectoryURL = URL(fileURLWithPath: directory)
    }
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = paths.joined(separator: ":")
    environment.merge(added) { _, new in new }
    process.environment = environment
    let stdout = Pipe()
    let stderr = Pipe()
    let stdin = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = input == nil ? FileHandle.nullDevice : stdin
    try process.run()
    let timer = TimeoutBox()
    if let timeout {
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if process.isRunning {
          timer.fired = true
          process.terminate()
        }
      }
    }
    if let input {
      // A program exiting before reading it all must fail its own way, not kill this process with SIGPIPE.
      signal(SIGPIPE, SIG_IGN)
      // Written from its own thread: a program printing a lot before reading it all would otherwise block both.
      Thread {
        try? stdin.fileHandleForWriting.write(contentsOf: input)
        try? stdin.fileHandleForWriting.close()
      }.start()
    }
    // Read both pipes while it runs, so a full pipe never blocks it. The stderr reader gets its own thread: queued on
    // GCD, it never started once enough callers blocked their workers here, e.g. tests running git in parallel.
    let errorsBox = DataBox()
    let group = DispatchGroup()
    group.enter()
    Thread {
      errorsBox.data = stderr.fileHandleForReading.readDataToEndOfFile()
      group.leave()
    }.start()
    let output = stdout.fileHandleForReading.readDataToEndOfFile()
    group.wait()
    process.waitUntilExit()
    return Captured(
      status: process.terminationStatus, output: output, errors: errorsBox.data, timedOut: timer.fired)
  }

  /// Runs `program` with `arguments` in `directory`, sharing this process's terminal (see `AttachedProcess`), stdin
  /// (the file descriptor `input` when given), stdout and stderr (both to the file descriptor `output` when given),
  /// `environment` added to this process's, and returns its exit status. Throws when it is not found.
  public static func runAttached(
    _ program: String, _ arguments: [String], in directory: String, environment added: [String: String] = [:],
    input: Int32? = nil, output: Int32? = nil
  ) throws -> Int32 {
    guard let path = which(program) else {
      throw Failure(
        command: ([program] + arguments).joined(separator: " "), status: 127,
        output: "\(program) not found in \(paths.joined(separator: ":"))")
    }
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = paths.joined(separator: ":")
    environment.merge(added) { _, new in new }
    return try AttachedProcess(
      path: path, arguments: arguments, in: directory, environment: environment, input: input, output: output
    ).wait()
  }

  /// Runs `program` like `run` and decodes its JSON output.
  public static func runJSON<T: Decodable>(_ type: T.Type, _ program: String, _ arguments: [String]) throws -> T {
    return try JSONDecoder().decode(type, from: run(program, arguments))
  }

  /// Returns whether `program` is found in `paths`.
  public static func has(_ program: String) -> Bool {
    return which(program) != nil
  }
}

/// Data written by one queue and read by another after a `DispatchGroup` wait.
private final class DataBox: @unchecked Sendable {
  var data = Data()
}

/// Whether a timeout ended the program, set by its timer before ending it and read once it ended.
private final class TimeoutBox: @unchecked Sendable {
  var fired = false
}
