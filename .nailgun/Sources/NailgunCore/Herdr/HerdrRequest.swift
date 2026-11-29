import Foundation

/// Requests to the Herdr app's socket, `herdr-app.sock`: one JSON object per line, answered by one, `{"ls": {}}`,
/// `{"status": {}}`, or `{"do": "<command>", "args": {...}}` like `herdr-app do <command> --<name> <value>`.
public enum HerdrRequest {
  /// The request listing the spaces, tabs and terminals, like `herdr-app ls`.
  public static var layout: [String: Any] { ["ls": [String: Any]()] }
  /// The request reading what the window shows, like `herdr-app status`.
  public static var status: [String: Any] { ["status": [String: Any]()] }

  /// Returns the request running `command` with `arguments`.
  public static func run(_ command: String, arguments: [String: Any] = [:]) -> [String: Any] {
    return ["do": command, "args": arguments]
  }

  /// Returns the arguments of `herdr-app do` flags, e.g. `["--pane", "p1"]` -> `["pane": "p1"]`, a flag without a
  /// value being `true`.
  public static func arguments(flags: [String]) -> [String: Any] {
    var arguments: [String: Any] = [:]
    var index = 0
    while index < flags.count {
      let name = String(flags[index].drop { $0 == "-" })
      if index + 1 < flags.count, !flags[index + 1].hasPrefix("--") {
        arguments[name] = flags[index + 1]
        index += 2
      } else {
        arguments[name] = true
        index += 1
      }
    }
    return arguments
  }

  /// Returns the error of a response, `{"error": "..."}`, nil for any other answer.
  public static func error(of response: Data) -> String? {
    let object = try? JSONSerialization.jsonObject(with: response) as? [String: Any]
    return object?["error"] as? String
  }
}
