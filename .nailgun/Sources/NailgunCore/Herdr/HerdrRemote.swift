import Foundation

/// The agents of another machine in Herdr, whose terminal addresses carry its name, e.g. `vps/t7`.
public enum HerdrRemote {
  /// The mark in front of a remote agent's row, and of its space's, when what is sent is a path of this Mac, which the
  /// other machine cannot read.
  public static let localPathMark = "⚠️ "

  /// Returns the machine of the terminal at `address`, nil for one of this Mac.
  public static func machine(of address: String) -> String? {
    guard let slash = address.lastIndex(of: "/") else {
      return nil
    }
    return String(address[..<slash])
  }

  /// Returns the name of the space of a remote agent, from its `jm.space` label (the space's directory on its machine)
  /// prefixed with the machine, e.g. "vps: 20261213-api"; nil for an agent of this Mac or without the label.
  public static func spaceName(address: String, label: String?) -> String? {
    guard let machine = machine(of: address), let label, !label.isEmpty else {
      return nil
    }
    return "\(machine): \((label as NSString).lastPathComponent)"
  }
}
