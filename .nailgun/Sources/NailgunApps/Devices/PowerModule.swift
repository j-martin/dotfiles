import Foundation
import IOKit.ps
import NailgunCore
import NailgunKit

/// Shows an alert when the Mac's adapter is plugged in or unplugged; nothing on a Mac without a battery.
package final class PowerModule: Module {
  package static let name = "power"

  private var source: CFRunLoopSource?
  private var state: PowerState?

  package required init(context: ModuleContext) {}

  package func start() {
    state = Self.current()
    guard state?.percent != nil else {
      return
    }
    let callback: IOPowerSourceCallbackType = { info in
      guard let info else {
        return
      }
      Unmanaged<PowerModule>.fromOpaque(info).takeUnretainedValue().changed()
    }
    guard
      let source = IOPSNotificationCreateRunLoopSource(callback, Unmanaged.passUnretained(self).toOpaque())?
        .takeRetainedValue()
    else {
      return
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    self.source = source
  }

  private func changed() {
    let next = Self.current()
    if let text = next.alert(from: state) {
      Alert.show(text)
    }
    state = next
  }

  /// What powers the Mac now.
  private static func current() -> PowerState {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let type = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
    let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
    let battery = sources.lazy.compactMap { source in
      IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
    }.first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
    let capacity = battery?[kIOPSCurrentCapacityKey] as? Int
    let maximum = battery?[kIOPSMaxCapacityKey] as? Int
    let percent = capacity.flatMap { capacity in maximum.map { $0 > 0 ? capacity * 100 / $0 : capacity } }
    return PowerState(plugged: type == kIOPMACPowerKey, percent: percent)
  }
}
