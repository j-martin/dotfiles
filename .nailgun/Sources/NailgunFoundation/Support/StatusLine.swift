import Foundation

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

/// One transient line at the terminal of standard error: each message replaces the one before, cut to the terminal's
/// width so it never wraps, and `finish` erases it.
public final class StatusLine: @unchecked Sendable {
  private let lock = NSLock()
  private let width: Int

  /// Returns the status line of standard error, nil when it is not a terminal.
  public static func ofStandardError() -> StatusLine? {
    guard isatty(STDERR_FILENO) == 1 else {
      return nil
    }
    var size = winsize()
    let columns = ioctl(STDERR_FILENO, UInt(TIOCGWINSZ), &size) == 0 ? Int(size.ws_col) : 0
    return StatusLine(width: columns > 0 ? columns : 80)
  }

  /// Returns a status line `width` columns wide.
  public init(width: Int) {
    self.width = width
  }

  /// Replaces the line shown with `message`.
  public func show(_ message: String) {
    write("\r\u{1B}[2K" + Self.fitted(message, width: width))
  }

  /// Erases the line shown.
  public func finish() {
    write("\r\u{1B}[2K")
  }

  /// Returns the first non-blank line of `message`, cut with `…` to fit in `width` columns less one, so the cursor
  /// stays on the line.
  public static func fitted(_ message: String, width: Int) -> String {
    let line =
      message.split(separator: "\n").first { $0.contains { !$0.isWhitespace } }.map(String.init) ?? ""
    let room = max(width - 1, 1)
    return line.count <= room ? line : String(line.prefix(room - 1)) + "…"
  }

  private func write(_ text: String) {
    lock.lock()
    defer { lock.unlock() }
    FileHandle.standardError.write(Data(text.utf8))
  }
}
