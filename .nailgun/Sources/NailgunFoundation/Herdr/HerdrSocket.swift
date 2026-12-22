import Foundation

/// The Herdr app's socket, `herdr-app.sock` in its home: the API `herdr-app ls`, `status` and `do` use, without
/// starting a process per call. Blocks: only call it off the main thread.
public enum HerdrSocket {
  /// Path of the socket, in `HERDR_APP_HOME` like `herdr-app`, else `~/.config/herdr-app`.
  public static var path: String {
    let home = ProcessInfo.processInfo.environment["HERDR_APP_HOME"].map(Paths.expand)
    return (home ?? Paths.expand("~/.config/herdr-app")) + "/herdr-app.sock"
  }

  /// Whether the Herdr app's socket is there, e.g. false on a machine without the app.
  public static var isAvailable: Bool {
    return FileManager.default.fileExists(atPath: path)
  }

  /// Sends `request`, see `HerdrRequest`, and returns Herdr's answer, a line which may be an `{"error": ...}` object.
  public static func send(_ request: [String: Any]) throws -> Data {
    let payload = try JSONSerialization.data(withJSONObject: request) + Data("\n".utf8)
    do {
      return try UnixSocket.exchange(path: path, payload: payload) { $0.last == UInt8(ascii: "\n") }
    } catch {
      throw UnixSocket.Failure(description: "Herdr did not answer, is it running? \(error)")
    }
  }

  /// Runs `command` like `herdr-app do <command> <arguments>` and returns its answer, throwing the error Herdr
  /// answers.
  @discardableResult
  public static func run(_ command: String, arguments: [String: Any] = [:]) throws -> Data {
    let response = try send(HerdrRequest.run(command, arguments: arguments))
    if let error = HerdrRequest.error(of: response) {
      throw UnixSocket.Failure(description: "Herdr \(command) failed: \(error)")
    }
    return response
  }

  /// Returns the layout of the Herdr window like `herdr-app ls`, as JSON.
  public static func layout() throws -> Data {
    let response = try send(HerdrRequest.layout)
    if let error = HerdrRequest.error(of: response) {
      throw UnixSocket.Failure(description: "Herdr ls failed: \(error)")
    }
    return response
  }
}
