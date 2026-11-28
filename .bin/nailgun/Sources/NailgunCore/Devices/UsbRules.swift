import Foundation

/// A USB device connection or removal.
public struct UsbEvent: Equatable, Sendable {
  public enum Kind: String, Sendable {
    case added, removed
  }

  public var kind: Kind
  public var vendorID: Int
  public var productID: Int
  public var productName: String

  public init(kind: Kind, vendorID: Int, productID: Int, productName: String) {
    self.kind = kind
    self.vendorID = vendorID
    self.productID = productID
    self.productName = productName
  }
}

/// Matches the USB events, running each rule at most once per `debounce` seconds.
public struct UsbRuleMatcher<Identifier: Hashable & Sendable>: Sendable {
  public struct Rule: Sendable {
    public var id: Identifier
    public var kind: UsbEvent.Kind
    public var vendorID: Int
    public var productID: Int

    public init(id: Identifier, kind: UsbEvent.Kind, vendorID: Int, productID: Int) {
      self.id = id
      self.kind = kind
      self.vendorID = vendorID
      self.productID = productID
    }
  }

  public var rules: [Rule]
  public var debounce: TimeInterval
  private var lastRun: [Int: TimeInterval] = [:]

  public init(rules: [Rule], debounce: TimeInterval = 2) {
    self.rules = rules
    self.debounce = debounce
  }

  /// Returns the ids of the rules matching `event` that did not run in the last `debounce` seconds before `now`.
  public mutating func matches(_ event: UsbEvent, now: TimeInterval) -> [Identifier] {
    var matched: [Identifier] = []
    for (index, rule) in rules.enumerated() {
      guard rule.kind == event.kind, rule.vendorID == event.vendorID, rule.productID == event.productID else {
        continue
      }
      if let last = lastRun[index], last + debounce >= now {
        continue
      }
      lastRun[index] = now
      matched.append(rule.id)
    }
    return matched
  }
}

/// The scenes of `usb.officeAutomation`, and what they do besides the Home Assistant call.
public enum OfficeAutomation {
  /// Side effects around the Home Assistant scene.
  public enum Effect: Equatable, Sendable {
    case pauseMusic
    case setDefaultVolume
    case sleepMac
  }

  /// Effects done before the scene is turned on.
  public static func before(scene: String, command: String) -> [Effect] {
    guard scene == "office_call" else {
      return []
    }
    return [command == "on" ? .pauseMusic : .setDefaultVolume]
  }

  /// Effects done after the scene is requested.
  public static func after(scene: String, command: String) -> [Effect] {
    return scene == "desk" && command == "off" ? [.pauseMusic, .sleepMac] : []
  }
}
