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

  /// Seconds waited before each new try of a scene failing because the network is not up yet, e.g. after waking.
  public static let retryDelays: [TimeInterval] = [2, 4, 8, 12, 15]

  /// Whether a scene failing with the `NSURLErrorDomain` `code` may work once the network is up: offline, host not
  /// found or not reachable, connection lost or timed out.
  public static func isTransient(urlErrorCode code: Int) -> Bool {
    return [-1001, -1003, -1004, -1005, -1009].contains(code)
  }

  /// Returns the scene as shown in its alert: `office_call`, `on` -> `Office call on`.
  public static func title(scene: String, command: String) -> String {
    let words = scene.replacingOccurrences(of: "_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst() + " " + command
  }

  /// Effects done after the scene is requested.
  public static func after(scene: String, command: String) -> [Effect] {
    return scene == "desk" && command == "off" ? [.pauseMusic, .sleepMac] : []
  }
}
