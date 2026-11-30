import AppKit
import IOKit.pwr_mgt
import NailgunCore

/// USB automation: an alert for each device connected, the office
/// automation of the Sony ZV-1 webcam, and the missing Kinesis keyboard alert on an ultra wide screen.
final class UsbModule: Module {
  static let name = "usb"

  private enum Rule: Hashable {
    case callOn, callOff, kinesisConnected, kinesisRemoved
  }

  private static let sonyVendorID = 1356
  private static let zv1ProductID = 3556
  private static let kinesisVendorID = 1523
  private static let kinesisProductID = 129

  /// Seconds after a USB or screen change before checking the Kinesis keyboard, as devices and screens may not be
  /// settled when the events fire.
  private static let kinesisRefreshDelay: TimeInterval = 2

  private let context: ModuleContext
  private var matcher = UsbRuleMatcher<Rule>(rules: [
    .init(id: .callOn, kind: .added, vendorID: sonyVendorID, productID: zv1ProductID),
    .init(id: .callOff, kind: .removed, vendorID: sonyVendorID, productID: zv1ProductID),
    .init(id: .kinesisConnected, kind: .added, vendorID: kinesisVendorID, productID: kinesisProductID),
    .init(id: .kinesisRemoved, kind: .removed, vendorID: kinesisVendorID, productID: kinesisProductID),
  ])
  private var watcher: UsbWatcher?
  private var kinesisAlert: Alert?
  private var kinesisRefresh: DispatchWorkItem?

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("usb.officeAutomation") { [weak self] arguments in
      guard arguments.count >= 2 else {
        return
      }
      self?.officeAutomation(scene: arguments[0].string, command: arguments[1].string)
    }
    watcher = UsbWatcher { [weak self] event in self?.handle(event) }
    watcher?.start()
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.refreshKinesisLater()
    }
    refreshKinesis()
  }

  private func handle(_ event: UsbEvent) {
    context.log("\(event)", level: "debug", logger: Self.name)
    if event.kind == .added && !event.productName.isEmpty {
      Alert.show("USB connected: \(event.productName)")
    }
    for rule in matcher.matches(event, now: ProcessInfo.processInfo.systemUptime) {
      switch rule {
      case .callOn: officeAutomation(scene: "office_call", command: "on")
      case .callOff: officeAutomation(scene: "office_call", command: "off")
      case .kinesisConnected: kinesisConnected()
      case .kinesisRemoved: refreshKinesisLater()
      }
    }
  }

  // MARK: Office automation

  /// Turns on the Home Assistant `scene`, e.g. `desk off`, doing its side effects: pausing music, the default volume
  /// for a call that ends, and sleeping the Mac when the desk goes off.
  private func officeAutomation(scene: String, command: String) {
    for effect in OfficeAutomation.before(scene: scene, command: command) {
      perform(effect)
    }
    let after = OfficeAutomation.after(scene: scene, command: command)
    let log = context.log
    let title = OfficeAutomation.title(scene: scene, command: command)
    DispatchQueue.global().async {
      var delays = OfficeAutomation.retryDelays[...]
      while true {
        do {
          try HomeAssistantScene.turnOn([scene, command])
          log("Scene \(scene) \(command) turned on", "info", Self.name)
          DispatchQueue.main.async { Alert.show("🏠 " + title) }
          break
        } catch {
          let code = (error as NSError).domain == NSURLErrorDomain ? (error as NSError).code : 0
          if OfficeAutomation.isTransient(urlErrorCode: code), let delay = delays.popFirst() {
            log("Scene \(scene) \(command) failed, retrying in \(Int(delay))s: \(error)", "info", Self.name)
            Thread.sleep(forTimeInterval: delay)
            continue
          }
          log("Scene \(scene) \(command) failed: \(error)", "error", Self.name)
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

  private func perform(_ effect: OfficeAutomation.Effect) {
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

  // MARK: Kinesis

  private var hasUltraWideScreen: Bool {
    return NSScreen.screens.contains { WindowGeometry.isUltraWide($0.frame) }
  }

  /// Shows a persistent alert while an ultra wide screen is connected but the Kinesis keyboard is not.
  private func refreshKinesis() {
    let isConnected = watcher?.isAttached(vendorID: Self.kinesisVendorID, productID: Self.kinesisProductID) ?? false
    if hasUltraWideScreen && !isConnected {
      if kinesisAlert == nil {
        kinesisAlert = Alert.show("⌨️ Kinesis is not connected", seconds: 10 * 365 * 24 * 3600)
      }
    } else {
      closeKinesisAlert()
    }
  }

  private func closeKinesisAlert() {
    kinesisAlert?.close()
    kinesisAlert = nil
  }

  /// Hides the alert right away, since the added event already confirms the keyboard is back.
  private func kinesisConnected() {
    kinesisRefresh?.cancel()
    kinesisRefresh = nil
    closeKinesisAlert()
  }

  private func refreshKinesisLater() {
    kinesisRefresh?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.refreshKinesis() }
    kinesisRefresh = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.kinesisRefreshDelay, execute: work)
  }
}

/// Turns on a Home Assistant scene, like `nailgun scene`, without exiting the process on failure.
enum HomeAssistantScene {
  /// Turns on the scene named by `parts` joined by `_`, blocking: call on a background queue.
  static func turnOn(_ parts: [String]) throws {
    let token = try Keyring.get(service: "system", account: "homeassistant")
    try HTTP.request(
      "POST", HomeAssistantCommand.url.appendingPathComponent("api/services/scene/turn_on"),
      headers: ["Authorization": "Bearer \(token)"], json: ["entity_id": "scene." + parts.joined(separator: "_")],
      timeout: 10)
  }
}
