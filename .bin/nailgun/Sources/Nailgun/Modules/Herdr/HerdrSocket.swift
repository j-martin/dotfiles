import Foundation
import NailgunCore

/// The Herdr app's socket, `herdr-app.sock` in its home: the API `herdr-app ls`, `status` and `do` use, without
/// starting a process per call. Blocks: only call it off the main thread.
enum HerdrSocket {
  /// Path of the socket, in `HERDR_APP_HOME` like `herdr-app`, else `~/.config/herdr-app`.
  static var path: String {
    let home = ProcessInfo.processInfo.environment["HERDR_APP_HOME"].map(Paths.expand)
    return (home ?? Paths.expand("~/.config/herdr-app")) + "/herdr-app.sock"
  }

  /// Sends `request`, see `HerdrRequest`, and returns Herdr's answer, a line which may be an `{"error": ...}` object.
  static func send(_ request: [String: Any]) throws -> Data {
    let payload = try JSONSerialization.data(withJSONObject: request) + Data("\n".utf8)
    do {
      return try UnixSocket.exchange(path: path, payload: payload) { $0.last == UInt8(ascii: "\n") }
    } catch {
      throw UnixSocket.Failure(description: "Herdr did not answer, is it running? \(error)")
    }
  }
}
