import Foundation

/// Requests to Herdr core's socket, the API `hc` and `hc connect` speak: JSON-RPC 2.0, one object per line.
public enum HcRpc {
  /// An error Herdr core answered, e.g. `not_found` for an unknown terminal.
  public struct Failure: Error, Equatable, CustomStringConvertible {
    public var message: String
    public var description: String { "Herdr core answered: \(message)" }

    public init(message: String) {
      self.message = message
    }
  }

  private struct Response<Result: Decodable>: Decodable {
    struct Error: Decodable {
      var message: String
    }

    var result: Result?
    var error: Error?
  }

  /// Returns the line requesting `method` with `params`, e.g. `terminal.list`.
  public static func request(_ method: String, params: [String: Any] = [:]) throws -> Data {
    let object: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": method, "params": params]
    return try JSONSerialization.data(withJSONObject: object) + Data("\n".utf8)
  }

  /// Returns the result of `response` as `type`, throwing `Failure` when it is an error.
  public static func result<Result: Decodable>(_ type: Result.Type, of response: Data) throws -> Result {
    let decoded = try JSONDecoder().decode(Response<Result>.self, from: response)
    if let error = decoded.error {
      throw Failure(message: error.message)
    }
    guard let result = decoded.result else {
      throw Failure(message: "no result")
    }
    return result
  }

  /// Returns the path of the socket of the `session` (`HC_SESSION`, else `default`) in `stateHome`
  /// (`XDG_STATE_HOME`, else `~/.local/state`), where `hc` finds it.
  public static func socketPath(session: String?, stateHome: String?, home: String) -> String {
    let name = session.flatMap { $0.isEmpty ? nil : $0 } ?? "default"
    let state = stateHome.flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.local/state"
    return "\(state)/herdr-core/\(name)/\(name).sock"
  }
}

/// Herdr core's socket, the API `hc` speaks (see `HcRpc`), reached without starting `hc`. Blocks: only call it off
/// the main thread.
public enum HcSocket {
  /// Path of the socket of the `HC_SESSION` session, where `hc` finds it.
  public static var path: String {
    let environment = ProcessInfo.processInfo.environment
    return HcRpc.socketPath(
      session: environment["HC_SESSION"], stateHome: environment["XDG_STATE_HOME"], home: NSHomeDirectory())
  }

  /// Whether Herdr core's socket is there, e.g. false on a machine without Herdr.
  public static var isAvailable: Bool {
    return FileManager.default.fileExists(atPath: path)
  }

  /// A result without fields, for a method only acknowledging, e.g. `terminal.label`.
  public struct Ignored: Decodable {}

  /// Calls `method` with `params` and returns its result as `type`, waiting `timeout` seconds at most for each read.
  public static func call<Result: Decodable>(
    _ method: String, params: [String: Any] = [:], as type: Result.Type, timeout: Int = 5
  ) throws -> Result {
    let payload = try HcRpc.request(method, params: params)
    let response: Data
    do {
      response = try UnixSocket.exchange(path: path, payload: payload, timeout: timeout) {
        $0.last == UInt8(ascii: "\n")
      }
    } catch {
      throw UnixSocket.Failure(description: "Herdr core did not answer, is `hc server` running? \(error)")
    }
    return try HcRpc.result(type, of: response)
  }

  /// Calls `method` with `params`, ignoring its result.
  public static func call(_ method: String, params: [String: Any] = [:], timeout: Int = 5) throws {
    _ = try call(method, params: params, as: Ignored.self, timeout: timeout)
  }

  /// Returns the terminals, live ones only unless `all`, carrying every one of `labels` when given, like `hc ls`
  /// with what `hc get` shows of each.
  public static func terminals(all: Bool = false, labels: [String: String] = [:]) throws -> [HcCoreTerminal] {
    var params: [String: Any] = [:]
    if all {
      params["all"] = true
    }
    if !labels.isEmpty {
      params["labels"] = labels
    }
    return try call("terminal.list", params: params, as: HcCoreList.self).terminals
  }

  /// Returns the terminal at `address`, like `hc get`.
  public static func terminal(_ address: String) throws -> HcCoreTerminal {
    return try call("terminal.get", params: ["terminal": address], as: HcCoreTerminal.self)
  }

  /// Sets `labels` on the terminal at `address`, like `hc label`; an empty value removes its label.
  public static func label(_ address: String, _ labels: [String: String]) throws {
    try call("terminal.label", params: ["terminal": address, "labels": labels])
  }

  /// Ends the program of the terminal at `address`, like `hc kill`.
  public static func kill(_ address: String) throws {
    try call("terminal.kill", params: ["terminal": address], timeout: 30)
  }

  /// Removes the finished terminal at `address`, like `hc rm`.
  public static func remove(_ address: String) throws {
    try call("terminal.rm", params: ["terminal": address])
  }

  /// Pastes `text` into the terminal at `address` and presses Enter, like `hc send`: Herdr core waits for the user to
  /// stop typing in it, a minute at most.
  public static func send(_ address: String, _ text: String) throws {
    var params: [String: Any] = ["terminal": address, "text": text]
    params["caller"] = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"]
    try call("terminal.send", params: params, timeout: 90)
  }

  /// Starts `argv` in a new terminal in `cwd` without waiting for it, like `hc run --bg`, under the terminal running
  /// this process when there is one, and returns its address.
  public static func run(_ argv: [String], cwd: String, name: String? = nil, labels: [String: String] = [:]) throws
    -> String
  {
    struct Started: Decodable {
      var address: String
    }
    var params: [String: Any] = ["argv": argv, "cwd": cwd, "labels": labels]
    params["name"] = name
    params["caller"] = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"]
    return try call("terminal.run", params: params, as: Started.self, timeout: 30).address
  }

  /// A machine added to Herdr core, as `hc machine ls` lists it.
  public struct Machine: Decodable, Sendable {
    public var name: String
    public var state: String?

    public init(name: String, state: String?) {
      self.name = name
      self.state = state
    }
  }

  /// Returns the machines added to Herdr core, like `hc machine ls`.
  public static func machines() throws -> [Machine] {
    struct Listing: Decodable {
      var machines: [Machine]
    }
    return try call("machine.list", as: Listing.self).machines
  }

  /// Runs `argv` on `machine` without a terminal, like `hc exec --on`, ending it after `timeout` seconds, and returns
  /// what it printed; throws when it fails, with what it wrote to stderr.
  public static func exec(on machine: String, _ argv: [String], timeout: Int) throws -> Data {
    struct Executed: Decodable {
      var code: Int?
      var stdout: String?
      var stderr: String?
      var timedOut: Bool?

      enum CodingKeys: String, CodingKey {
        case code, stdout, stderr
        case timedOut = "timed_out"
      }
    }
    let params: [String: Any] = ["on": machine, "argv": argv, "timeout": timeout]
    let executed = try call("machine.exec", params: params, as: Executed.self, timeout: timeout + 10)
    let output = executed.stdout.flatMap { Data(base64Encoded: $0) } ?? Data()
    guard executed.code == 0 else {
      let error = executed.stderr.flatMap { Data(base64Encoded: $0) }.map { String(decoding: $0, as: UTF8.self) }
      let reason = executed.timedOut == true ? "timed out after \(timeout) seconds" : "exited \(executed.code ?? -1)"
      throw UnixSocket.Failure(
        description: "\(argv.joined(separator: " ")) on \(machine) \(reason): \(error ?? "")".trimmingCharacters(
          in: .whitespaces))
    }
    return output
  }

  /// Subscribes with `events.subscribe` and its `params`, calling `line` with each event line, until Herdr core closes
  /// the connection.
  public static func subscribe(params: [String: Any] = [:], line: (Data) -> Void) throws {
    try UnixSocket.stream(path: path, payload: try HcRpc.request("events.subscribe", params: params), line: line)
  }
}
