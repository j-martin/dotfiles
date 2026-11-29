import Foundation

/// Recognizes the "Sign in" and "Log in" buttons of web pages, for forms ignoring the return key.
public enum SignInButton {
  /// Returns whether an accessibility element with `role`, `title` and `description` is such a button.
  public static func matches(role: String?, title: String?, description: String?) -> Bool {
    guard role == "AXButton" else {
      return false
    }
    return [title, description].contains { label in
      guard let label else {
        return false
      }
      let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return normalized.wholeMatch(of: /(sign ?in|log ?in)/) != nil
    }
  }
}
