import Foundation

/// Builds AppleScript source.
public enum AppleScriptSource {
  /// Returns `source` waiting at most `seconds` for each reply of its Apple Events, failing with a timeout error
  /// after, instead of the default two minutes; `source` itself when `seconds` is nil.
  public static func withTimeout(_ source: String, seconds: Int?) -> String {
    guard let seconds else {
      return source
    }
    return "with timeout of \(seconds) seconds\n\(source)\nend timeout"
  }
}
