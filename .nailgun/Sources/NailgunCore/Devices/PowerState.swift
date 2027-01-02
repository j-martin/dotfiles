import Foundation

/// What powers the Mac, as the power source watcher tells it.
public struct PowerState: Equatable, Sendable {
  /// Whether it runs on the adapter.
  public var plugged: Bool
  /// The battery's charge in percent, nil without a battery.
  public var percent: Int?

  /// Returns the state.
  public init(plugged: Bool, percent: Int?) {
    self.plugged = plugged
    self.percent = percent
  }

  /// The alert telling that it changed from `previous`, nil when the source did not change, e.g. only the charge.
  public func alert(from previous: PowerState?) -> String? {
    guard let previous, previous.plugged != plugged else {
      return nil
    }
    let charge = percent.map { ", \($0)%" } ?? ""
    return plugged ? "🔌 Power - Plugged in\(charge)" : "🔋 Power - On battery\(charge)"
  }
}
