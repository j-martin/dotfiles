import Foundation
import NailgunCore
import NailgunKit

/// Talks to Home Assistant with the `homeassistant` token of the `system` keyring service. Its calls block: make them
/// on a background queue.
package enum HomeAssistant {
  static let url = URL(string: "https://assistant.home.jmartin.ca/")!

  /// Turns on `scene.<id>`, e.g. `desk_off`.
  package static func turnOn(scene id: String) throws {
    try request("POST", "api/services/scene/turn_on", json: ["entity_id": "scene." + id])
  }

  /// Returns the scenes Home Assistant has, sorted by name.
  static func scenes() throws -> [HomeAutomation.Scene] {
    return try HomeAutomation.scenes(states: request("GET", "api/states"))
  }

  @discardableResult
  private static func request(_ method: String, _ path: String, json: Any? = nil) throws -> Data {
    let token = try Keyring.get(service: "system", account: "homeassistant")
    return try HTTP.request(
      method, url.appendingPathComponent(path), headers: ["Authorization": "Bearer \(token)"], json: json, timeout: 10)
  }
}
