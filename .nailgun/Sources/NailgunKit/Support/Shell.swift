import Foundation
import NailgunFoundation

extension Shell {
  /// Starts `program` with `arguments` without waiting for it, e.g. for a program that never exits, calling `onLine`
  /// on the main queue with every line it prints, and `onExit` with its exit status and stderr. Throws when it is not
  /// found or does not start.
  package static func stream(
    _ program: String, _ arguments: [String], onLine: @escaping (String) -> Void,
    onExit: @escaping (Int32, String) -> Void
  ) throws -> Process {
    guard let path = which(program) else {
      throw Failure(
        command: ([program] + arguments).joined(separator: " "), status: 127,
        output: "\(program) not found in \(paths.joined(separator: ":"))")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = paths.joined(separator: ":")
    process.environment = environment
    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    process.standardInput = FileHandle.nullDevice
    var buffer = Data()
    stdout.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      guard !data.isEmpty else {
        handle.readabilityHandler = nil
        return
      }
      buffer.append(data)
      while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
        let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
        buffer.removeSubrange(buffer.startIndex...newline)
        DispatchQueue.main.async { onLine(line) }
      }
    }
    process.terminationHandler = { process in
      let errors = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      DispatchQueue.main.async { onExit(process.terminationStatus, errors) }
    }
    try process.run()
    return process
  }
}

/// Command line options, `--name value` or `-name value`, and `--flag` for booleans, like Go's `flag` package.
package struct Options {
  package private(set) var values: [String: String] = [:]
  package private(set) var flags: Set<String> = []
  /// Arguments that are not options, in order.
  package private(set) var positional: [String] = []

  /// Parses `arguments`, `boolean` being the names of the options without a value.
  package init(_ arguments: [String], boolean: Set<String> = []) throws {
    var index = 0
    while index < arguments.count {
      let argument = arguments[index]
      guard argument.hasPrefix("-"), argument != "-" else {
        positional.append(argument)
        index += 1
        continue
      }
      var name = String(argument.drop(while: { $0 == "-" }))
      var inline: String? = nil
      if let equal = name.firstIndex(of: "=") {
        inline = String(name[name.index(after: equal)...])
        name = String(name[..<equal])
      }
      if boolean.contains(name) {
        if inline != "false" {
          flags.insert(name)
        }
        index += 1
        continue
      }
      if let inline {
        values[name] = inline
        index += 1
        continue
      }
      guard index + 1 < arguments.count else {
        throw Failure(message: "\(argument) needs a value")
      }
      values[name] = arguments[index + 1]
      index += 2
    }
  }

  struct Failure: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
  }

  /// Returns the value of the option `name`, or `fallback`.
  package func value(_ name: String, default fallback: String = "") -> String {
    return values[name] ?? fallback
  }

  /// Returns whether the boolean option `name` is set.
  package func flag(_ name: String) -> Bool {
    return flags.contains(name)
  }
}

/// Logs to stderr with a timestamp, like Go's `log` package.
package func log(_ message: String) {
  let formatter = DateFormatter()
  formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
  FileHandle.standardError.write(Data("\(formatter.string(from: Date())) \(message)\n".utf8))
}
