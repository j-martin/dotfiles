/// The versions of a shortcut nailgun runs, installed in Shortcuts as its name then its version, e.g.
/// `Nailgun Reminders 3f2a9c`.
public enum ShortcutVersion {
  /// Returns the name `name` at `version` is installed under.
  public static func installedName(_ name: String, version: String) -> String {
    return "\(name) \(version)"
  }

  /// Returns whether `other`, a shortcut of the Shortcuts app, is another version of `name` than `version`: its name
  /// alone, or followed by a version or the number Shortcuts gives a copy.
  public static func isOtherVersion(_ other: String, of name: String, version: String) -> Bool {
    guard other != installedName(name, version: version), other == name || other.hasPrefix(name + " ") else {
      return false
    }
    let suffix = other.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
    return suffix.allSatisfy { $0.isHexDigit || $0 == " " }
  }
}
