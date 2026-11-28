import Foundation

/// `nailgun scene <name...>`: turns on a Home Assistant scene, its name parts joined by `_`, e.g. `office_light on` is
/// `scene.office_light_on`. The token is the `homeassistant` entry of the `system` keyring service.
enum HomeAssistantCommand {
  static let url = URL(string: "https://assistant.home.jmartin.ca/")!

  /// Runs `nailgun scene` with `arguments`, the scene name parts.
  static func run(_ arguments: [String]) {
    guard !arguments.isEmpty else {
      fail("Usage: nailgun scene <name...>, e.g. nailgun scene office_light on")
    }
    let entity = "scene." + arguments.joined(separator: "_")
    do {
      let token = try Keyring.get(service: "system", account: "homeassistant")
      try HTTP.request(
        "POST", url.appendingPathComponent("api/services/scene/turn_on"),
        headers: ["Authorization": "Bearer \(token)"], json: ["entity_id": entity], timeout: 10)
      print("{}")
    } catch {
      fail("Failed to turn on \(entity): \(error)")
    }
  }
}
