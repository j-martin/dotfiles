import Foundation
import MinigunCore

extension Shell {
  /// Starts `program` with `arguments` without waiting for it, e.g. for a program that never exits, calling `onLine`
  /// on the main queue with every line it prints, and `onExit` with its exit status and stderr. Throws when it is not
  /// found or does not start.
  static func stream(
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

/// Reads passwords of the login keychain with `/usr/bin/security`, like `go-keyring`, so the items created by it are
/// read without a keychain prompt, whatever the signature of nailgun.
enum Keyring {
  /// Returns the password of the `account` entry of `service`, e.g. `keyring get jira password`.
  static func get(service: String, account: String) throws -> String {
    let output = try Shell.run(
      "/usr/bin/security", ["find-generic-password", "-s", service, "-a", account, "-w"])
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines)
  }
}

/// Synchronous HTTP requests, for the one-shot commands.
enum HTTP {
  struct Failure: Error, CustomStringConvertible {
    var url: String
    var status: Int
    var body: String

    var description: String { "\(url) answered \(status): \(body.prefix(500))" }
  }

  /// Sends `method` to `url` with `headers` and the JSON `body`, and returns the response body, throwing on a status
  /// that is not 2xx.
  @discardableResult
  static func request(
    _ method: String, _ url: URL, headers: [String: String] = [:], json body: Any? = nil, timeout: TimeInterval = 30
  ) throws -> Data {
    let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
    return try send(method, url, headers: headers, body: data, timeout: timeout).data
  }

  /// Sends `method` to `url` with `headers` and the JSON `body`, and returns the response body and the response,
  /// throwing on a status that is not 2xx.
  static func send(
    _ method: String, _ url: URL, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 30
  ) throws -> (data: Data, response: HTTPURLResponse) {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    for (name, value) in headers {
      request.setValue(value, forHTTPHeaderField: name)
    }
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<(Data, HTTPURLResponse), Error> = .failure(URLError(.unknown))
    URLSession.shared.dataTask(with: request) { data, response, error in
      if let error {
        result = .failure(error)
      } else if let response = response as? HTTPURLResponse {
        result = .success((data ?? Data(), response))
      }
      semaphore.signal()
    }.resume()
    semaphore.wait()
    let (data, response) = try result.get()
    guard (200..<300).contains(response.statusCode) else {
      throw Failure(url: url.absoluteString, status: response.statusCode, body: String(decoding: data, as: UTF8.self))
    }
    return (data, response)
  }

  /// Returns the `Authorization` header value of a basic authentication.
  static func basic(user: String, password: String) -> String {
    return "Basic " + Data("\(user):\(password)".utf8).base64EncodedString()
  }
}

/// Command line options, `--name value` or `-name value`, and `--flag` for booleans, like Go's `flag` package.
struct Options {
  private(set) var values: [String: String] = [:]
  private(set) var flags: Set<String> = []
  /// Arguments that are not options, in order.
  private(set) var positional: [String] = []

  /// Parses `arguments`, `boolean` being the names of the options without a value.
  init(_ arguments: [String], boolean: Set<String> = []) throws {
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
  func value(_ name: String, default fallback: String = "") -> String {
    return values[name] ?? fallback
  }

  /// Returns whether the boolean option `name` is set.
  func flag(_ name: String) -> Bool {
    return flags.contains(name)
  }
}

/// Logs to stderr with a timestamp, like Go's `log` package.
func log(_ message: String) {
  let formatter = DateFormatter()
  formatter.dateFormat = "yyyy/MM/dd HH:mm:ss"
  FileHandle.standardError.write(Data("\(formatter.string(from: Date())) \(message)\n".utf8))
}
