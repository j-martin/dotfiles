import Foundation
import IOKit
import NailgunCore
import NailgunKit

/// Watches the USB devices through IOKit, and tracks the attached ones.
final class UsbWatcher {
  private var port: IONotificationPortRef?
  private var addedIterator: io_iterator_t = 0
  private var removedIterator: io_iterator_t = 0
  private var attached: [UInt64: (vendorID: Int, productID: Int)] = [:]
  private let handler: (UsbEvent) -> Void

  /// - Parameter handler: Called on the main queue for each device added or removed after `start`.
  init(handler: @escaping (UsbEvent) -> Void) {
    self.handler = handler
  }

  /// Whether a device with these IDs is attached.
  func isAttached(vendorID: Int, productID: Int) -> Bool {
    return attached.values.contains { $0.vendorID == vendorID && $0.productID == productID }
  }

  /// Starts watching, first noting the devices already attached without reporting them.
  func start() {
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
      return
    }
    self.port = port
    IONotificationPortSetDispatchQueue(port, .main)
    let context = Unmanaged.passUnretained(self).toOpaque()
    let added: IOServiceMatchingCallback = { context, iterator in
      guard let context else {
        return
      }
      Unmanaged<UsbWatcher>.fromOpaque(context).takeUnretainedValue().drain(iterator, kind: .added, report: true)
    }
    let removed: IOServiceMatchingCallback = { context, iterator in
      guard let context else {
        return
      }
      Unmanaged<UsbWatcher>.fromOpaque(context).takeUnretainedValue().drain(iterator, kind: .removed, report: true)
    }
    IOServiceAddMatchingNotification(
      port, kIOFirstMatchNotification, IOServiceMatching("IOUSBHostDevice"), added, context, &addedIterator)
    drain(addedIterator, kind: .added, report: false)
    IOServiceAddMatchingNotification(
      port, kIOTerminatedNotification, IOServiceMatching("IOUSBHostDevice"), removed, context, &removedIterator)
    drain(removedIterator, kind: .removed, report: false)
  }

  private func drain(_ iterator: io_iterator_t, kind: UsbEvent.Kind, report: Bool) {
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      var entryID: UInt64 = 0
      IORegistryEntryGetRegistryEntryID(service, &entryID)
      let vendorID = Self.int(service, "idVendor")
      let productID = Self.int(service, "idProduct")
      switch kind {
      case .added: attached[entryID] = (vendorID, productID)
      case .removed: attached[entryID] = nil
      }
      if report {
        handler(
          UsbEvent(
            kind: kind, vendorID: vendorID, productID: productID, productName: Self.string(service, "USB Product Name")
          ))
      }
    }
  }

  private static func int(_ service: io_service_t, _ key: String) -> Int {
    let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? NSNumber)?.intValue ?? 0
  }

  private static func string(_ service: io_service_t, _ key: String) -> String {
    let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? String) ?? ""
  }
}
