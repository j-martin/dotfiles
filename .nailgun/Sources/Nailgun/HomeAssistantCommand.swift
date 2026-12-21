import Foundation
import NailgunAudio
import NailgunKit

/// `nailgun apps scene <name...>`: turns on a Home Assistant scene, its name parts joined by `_`, e.g. `office_light on` is
/// `scene.office_light_on`.
enum HomeAssistantCommand {
  /// Runs `nailgun apps scene` with `arguments`, the scene name parts.
  static func run(_ arguments: [String]) {
    guard !arguments.isEmpty else {
      fail("Usage: nailgun apps scene <name...>, e.g. nailgun apps scene office_light on")
    }
    let id = arguments.joined(separator: "_")
    do {
      try HomeAssistant.turnOn(scene: id)
      print("{}")
    } catch {
      fail("Failed to turn on scene.\(id): \(error)")
    }
  }
}
