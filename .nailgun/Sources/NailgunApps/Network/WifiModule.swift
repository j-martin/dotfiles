import CoreLocation
import CoreWLAN
import Foundation
import NailgunCore
import NailgunKit
import SystemConfiguration

/// Turns Tailscale on or off when joining a Wi-Fi network of the private setting `networks`.
/// Reading the SSID requires Location Services for nailgun.
package final class WifiModule: NSObject, Module, CWEventDelegate, CLLocationManagerDelegate {
  package static let name = "wifi"

  /// Seconds waited after a change, as the address is assigned after joining the network.
  private static let settleDelay: TimeInterval = 3
  private static let stateKey = "wifi.tailscaleState"

  private let context: ModuleContext
  private let locationManager = CLLocationManager()
  private var store: SCDynamicStore?
  private var pendingCheck: DispatchWorkItem?

  package required init(context: ModuleContext) {
    self.context = context
    super.init()
  }

  package func start() {
    locationManager.delegate = self
    if locationManager.authorizationStatus == .notDetermined {
      locationManager.requestAlwaysAuthorization()
    }
    let client = CWWiFiClient.shared()
    client.delegate = self
    try? client.startMonitoringEvent(with: .ssidDidChange)
    if let interface = client.interface()?.interfaceName {
      watchAddresses(of: interface)
    }
    context.settings.onChange { [weak self] in self?.scheduleCheck() }
    scheduleCheck()
  }

  package func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
    DispatchQueue.main.async { [weak self] in self?.scheduleCheck() }
  }

  package func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    scheduleCheck()
  }

  private func watchAddresses(of interface: String) {
    var storeContext = SCDynamicStoreContext(
      version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
    let callback: SCDynamicStoreCallBack = { _, _, info in
      guard let info else {
        return
      }
      let module = Unmanaged<WifiModule>.fromOpaque(info).takeUnretainedValue()
      module.scheduleCheck()
    }
    guard let store = SCDynamicStoreCreate(nil, "nailgun.wifi" as CFString, callback, &storeContext) else {
      return
    }
    SCDynamicStoreSetNotificationKeys(store, ["State:/Network/Interface/\(interface)/IPv4"] as CFArray, nil)
    SCDynamicStoreSetDispatchQueue(store, .main)
    self.store = store
  }

  /// Checks the network after `settleDelay`, restarting the wait on each change.
  private func scheduleCheck() {
    pendingCheck?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.check() }
    pendingCheck = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
  }

  private func ipv4Addresses(of interface: String) -> [String] {
    guard let store,
      let value = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(interface)/IPv4" as CFString),
      let addresses = (value as? [String: Any])?["Addresses"] as? [String]
    else {
      return []
    }
    return addresses
  }

  /// Applies the `tailscale` setting of the matching network, `tailscale up` otherwise, once per change.
  private func check() {
    let networks = context.settings.value("networks", as: [WifiNetwork].self) ?? []
    guard !networks.isEmpty else {
      return
    }
    guard locationManager.authorizationStatus == .authorizedAlways else {
      context.log(
        "Location Services are disabled for nailgun, the SSID is unknown", level: "warning", logger: Self.name)
      return
    }
    let interface = CWWiFiClient.shared().interface()
    let ssid = interface?.ssid()
    let addresses = interface?.interfaceName.map(ipv4Addresses(of:)) ?? []
    context.log("On \(ssid ?? "no network") with \(addresses)", level: "debug", logger: Self.name)
    apply(TailscalePolicy.decide(ssid: ssid, addresses: addresses, networks: networks))
  }

  private func apply(_ decision: TailscaleDecision) {
    guard UserDefaults.standard.string(forKey: Self.stateKey) != decision.state else {
      return
    }
    UserDefaults.standard.set(decision.state, forKey: Self.stateKey)
    context.log("\(decision.message), running tailscale \(decision.command)", logger: Self.name)
    Alert.show("Tailscale \(decision.command): \(decision.message)")
    let log = context.log
    DispatchQueue.global().async {
      do {
        try Shell.run("tailscale", [decision.command])
      } catch {
        log("tailscale \(decision.command) failed: \(error)", "error", Self.name)
      }
    }
  }
}
