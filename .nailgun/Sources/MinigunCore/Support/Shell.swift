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

  /// Runs `program` with `arguments`, in `directory` when given, writing `input` to its stdin, and returns its stdout.
  /// Throws with its stderr when it fails or is not found.
  @discardableResult
  public static func run(_ program: String, _ arguments: [String], input: Data? = nil, in directory: String? = nil)
    throws -> Data
  {
    let command = ([program] + arguments).joined(separator: " ")
    guard let path = which(program) else {
      throw Failure(command: command, status: 127, output: "\(program) not found in \(paths.joined(separator: ":"))")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if let directory {
      process.currentDirectoryURL = URL(fileURLWithPath: directory)
    }
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = paths.joined(separator: ":")
    process.environment = environment
    let stdout = Pipe()
    let stderr = Pipe()
    let stdin = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = input == nil ? FileHandle.nullDevice : stdin
    try process.run()
    if let input {
      stdin.fileHandleForWriting.write(input)
      try? stdin.fileHandleForWriting.close()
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
    let errors = errorsBox.data
    process.waitUntilExit()
    if process.terminationStatus != 0 {
      let message = String(decoding: errors.isEmpty ? output : errors, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw Failure(command: command, status: process.terminationStatus, output: message)
    }
    return output
  }

  /// Runs `program` with `arguments` in `directory`, sharing this process's stdin, stdout and stderr, `environment`
  /// added to this process's, and returns its exit status. Throws when it is not found.
  public static func runAttached(
    _ program: String, _ arguments: [String], in directory: String, environment added: [String: String] = [:]
  ) throws -> Int32 {
    guard let path = which(program) else {
      throw Failure(
        command: ([program] + arguments).joined(separator: " "), status: 127,
        output: "\(program) not found in \(paths.joined(separator: ":"))")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.currentDirectoryURL = URL(fileURLWithPath: directory)
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = paths.joined(separator: ":")
    environment.merge(added) { _, new in new }
    process.environment = environment
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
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
