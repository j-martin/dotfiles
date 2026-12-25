import AppKit
import IOKit.pwr_mgt
import NailgunCore
import NailgunKit

/// Home automation: turns on Home Assistant scenes, e.g. the desk or the office light, with their side effects, one
/// at a time (`home.automation`) or picked from the scenes Home Assistant has (`home.pick`). Running one also checks,
/// at most once a day, the TLS certificates of the `homeCertificateHosts`, warning of one expiring within
/// `homeCertificateWarnDays`.
package final class HomeAutomationModule: Module {
  package static let name = "home"

  private let context: ModuleContext
  private let queue = DispatchQueue(label: "nailgun.home")
  /// The scenes Home Assistant answered last, shown when it cannot be reached and naming the scenes' alerts.
  private var known: [HomeAutomation.Scene] = []
  /// When the certificates were checked last.
  private var certificatesChecked: Date?

  package required init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("home.automation") { [weak self] arguments in
      guard !arguments.isEmpty else {
        return
      }
      self?.run(id: arguments.map(\.string).joined(separator: "_"))
    }
    context.automation.register("home.pick") { [weak self] _ in self?.pick() }
    let list = MeshEventInfo(
      event: "home.list", summary: "Lists the Home Assistant scenes, which home.automation runs.",
      reply: "Each scene's id, then its name")
    context.mesh.handle(list) { [weak self] _, _, reply in self?.listScenes(reply) }
  }

  /// Replies the scenes of Home Assistant, `<id> · <name>`, else those fetched last.
  private func listScenes(_ reply: @escaping ([String]) -> Void) {
    queue.async { [weak self] in
      let scenes = try? HomeAssistant.scenes()
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        if let scenes {
          self.known = scenes
        }
        reply(self.known.map { "\($0.id) · \($0.name)" })
      }
    }
  }

  /// Fetches the scenes of Home Assistant, then shows a picker of them, turning on the chosen one. Shows the scenes
  /// fetched last when it cannot be reached.
  private func pick() {
    queue.async { [weak self] in
      let result = Result { try HomeAssistant.scenes() }
      DispatchQueue.main.async {
        guard let self else {
          return
        }
        switch result {
        case .success(let scenes):
          self.known = scenes
          self.show(scenes, message: nil)
        case .failure(let error):
          self.context.log("Could not list the Home Assistant scenes: \(error)", level: "error", logger: Self.name)
          if self.known.isEmpty {
            Alert.show("🏠 Could not list the Home Assistant scenes, see logs", seconds: 4)
          } else {
            self.show(self.known, message: "Home Assistant did not answer, showing the scenes it had")
          }
        }
      }
    }
  }

  private func show(_ scenes: [HomeAutomation.Scene], message: String?) {
    let rows = scenes.enumerated().map { index, scene in
      PickerRow(text: "🏠 " + scene.name, subText: "scene." + scene.id, id: index)
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Home automation",
        rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) }
        },
        onChoose: { [weak self] row, _ in
          if let row {
            self?.run(id: scenes[row.id].id)
          }
        },
        message: message))
  }

  /// Turns on the Home Assistant scene `id`, e.g. `desk_off`, doing its side effects: pausing music, the default
  /// volume for a call that ends, and sleeping the Mac when the desk goes off.
  private func run(id: String) {
    checkCertificates()
    for effect in HomeAutomation.before(id: id) {
      perform(effect)
    }
    let after = HomeAutomation.after(id: id)
    let log = context.log
    let title = known.first { $0.id == id }?.name ?? HomeAutomation.title(id: id)
    DispatchQueue.global().async {
      var delays = HomeAutomation.retryDelays[...]
      while true {
        do {
          try HomeAssistant.turnOn(scene: id)
          log("Scene \(id) turned on", "info", Self.name)
          DispatchQueue.main.async { Alert.show("🏠 " + title) }
          break
        } catch {
          let code = (error as NSError).domain == NSURLErrorDomain ? (error as NSError).code : 0
          if HomeAutomation.isTransient(urlErrorCode: code), let delay = delays.popFirst() {
            log("Scene \(id) failed, retrying in \(Int(delay))s: \(error)", "info", Self.name)
            Thread.sleep(forTimeInterval: delay)
            continue
          }
          log("Scene \(id) failed: \(error)", "error", Self.name)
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

  /// Checks the certificates of the `homeCertificateHosts` in the background when a day passed since the last check,
  /// alerting of each one expired or expiring within `homeCertificateWarnDays` (21 by default).
  private func checkCertificates() {
    let now = Date()
    let hosts = context.settings.value("homeCertificateHosts", as: [String].self) ?? []
    guard !hosts.isEmpty, CertificateExpiry.isDue(last: certificatesChecked, now: now) else {
      return
    }
    certificatesChecked = now
    let warnDays = context.settings.value("homeCertificateWarnDays", as: Int.self) ?? 21
    let log = context.log
    queue.async {
      for host in hosts {
        guard let endpoint = CertificateExpiry.Endpoint(host) else {
          log("homeCertificateHosts has \(host), not a host or host:port", "error", Self.name)
          continue
        }
        do {
          let expires = try CertificateCheck.expiry(of: endpoint)
          guard
            let warning = CertificateExpiry.warning(endpoint: endpoint, expires: expires, now: now, warnDays: warnDays)
          else {
            log("The certificate of \(endpoint.name) expires on \(expires)", "info", Self.name)
            continue
          }
          log(warning, "warning", Self.name)
          DispatchQueue.main.async { Alert.show("🔒 " + warning, seconds: 8) }
        } catch {
          log("Could not check the certificate of \(endpoint.name): \(error)", "error", Self.name)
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
