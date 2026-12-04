import AppKit
import IOKit.pwr_mgt
import NailgunCore

/// Home automation: turns on Home Assistant scenes, e.g. the desk or the office light, with their side effects, one
/// at a time (`home.automation`) or picked from `homeAutomationScenes` in `nailgun.yaml` (`home.pick`).
final class HomeAutomationModule: Module {
  static let name = "home"

  private let context: ModuleContext

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("home.automation") { [weak self] arguments in
      guard arguments.count >= 2 else {
        return
      }
      self?.run(HomeAutomation.Scene(name: arguments[0].string, command: arguments[1].string))
    }
    context.automation.register("home.pick") { [weak self] _ in self?.pick() }
  }

  private var scenes: [HomeAutomation.Scene] {
    return context.settings.value("homeAutomationScenes", as: [HomeAutomation.Scene].self)
      ?? HomeAutomation.defaultScenes
  }

  /// Shows a picker of the scenes, turning on the chosen one.
  private func pick() {
    let scenes = scenes
    let rows = scenes.enumerated().map { index, scene in
      PickerRow(text: "🏠 " + scene.title, subText: "scene.\(scene.name)_\(scene.command)", id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Home automation",
        rows: { query in rows.filter { SnippetMatcher.matchesWords($0.text + " " + ($0.subText ?? ""), query: query) }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.run(scenes[row.id])
          }
        }))
  }

  /// Turns on the Home Assistant `scene`, e.g. `desk off`, doing its side effects: pausing music, the default volume
  /// for a call that ends, and sleeping the Mac when the desk goes off.
  private func run(_ scene: HomeAutomation.Scene) {
    for effect in HomeAutomation.before(scene: scene.name, command: scene.command) {
      perform(effect)
    }
    let after = HomeAutomation.after(scene: scene.name, command: scene.command)
    let log = context.log
    let title = scene.title
    let label = "\(scene.name) \(scene.command)"
    DispatchQueue.global().async {
      var delays = HomeAutomation.retryDelays[...]
      while true {
        do {
          try HomeAssistantScene.turnOn([scene.name, scene.command])
          log("Scene \(label) turned on", "info", Self.name)
          DispatchQueue.main.async { Alert.show("🏠 " + title) }
          break
        } catch {
          let code = (error as NSError).domain == NSURLErrorDomain ? (error as NSError).code : 0
          if HomeAutomation.isTransient(urlErrorCode: code), let delay = delays.popFirst() {
            log("Scene \(label) failed, retrying in \(Int(delay))s: \(error)", "info", Self.name)
            Thread.sleep(forTimeInterval: delay)
            continue
          }
          log("Scene \(label) failed: \(error)", "error", Self.name)
          DispatchQueue.main.async { Alert.show("🏠 \(title) failed, see logs", seconds: 4) }
          break
        }
      }
      DispatchQueue.main.async {
        for effect in after {
          self.perform(effect)
        }
      }
    }
  }

  private func perform(_ effect: HomeAutomation.Effect) {
    switch effect {
    case .pauseMusic:
      PlayerApp.music.send("pause")
    case .setDefaultVolume:
      context.automation.run(action: "audio.setVolume", arguments: [.string("default")])
    case .sleepMac:
      Self.sleepNow()
    }
  }

  /// Puts the Mac to sleep, like `pmset sleepnow`.
  private static func sleepNow() {
    let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
    guard connection != 0 else {
      Output.log("Could not connect to the power management to sleep", level: "error", logger: name)
      return
    }
    let result = IOPMSleepSystem(connection)
    IOServiceClose(connection)
    if result != kIOReturnSuccess {
      Output.log("Could not sleep: IOPMSleepSystem returned \(result)", level: "error", logger: name)
    }
  }
}
