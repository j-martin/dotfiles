import Foundation

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

/// A `Loading <what>...` spinner on standard error while a slow command waits, erased once it is done, so standard
/// output keeps only the result; nothing is shown when standard error is not a terminal.
public final class Spinner: @unchecked Sendable {
  static let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

  private let line: StatusLine
  private let lock = NSLock()
  private var message: String
  private var frame = 0
  private var timer: DispatchSourceTimer?

  private init(line: StatusLine, message: String) {
    self.line = line
    self.message = message
  }

  /// Starts a spinner showing `Loading <what>...`, nil when standard error is not a terminal.
  public static func start(_ what: String) -> Spinner? {
    guard let line = StatusLine.ofStandardError() else {
      return nil
    }
    let spinner = Spinner(line: line, message: text(what))
    spinner.resume()
    return spinner
  }

  /// Returns what `body` returns, `Loading <what>...` spinning on standard error meanwhile.
  public static func loading<T>(_ what: String, _ body: () throws -> T) rethrows -> T {
    let spinner = start(what)
    defer { spinner?.stop() }
    return try body()
  }

  /// The line shown for `what`.
  static func text(_ what: String) -> String {
    return "Loading \(what)..."
  }

  /// Shows `Loading <what>...` instead, spinning again when stopped.
  public func update(_ what: String) {
    lock.lock()
    message = Self.text(what)
    lock.unlock()
    resume()
  }

  /// Stops spinning and erases the line, e.g. before printing a result; `update` starts it again.
  public func stop() {
    lock.lock()
    let running = timer
    timer = nil
    lock.unlock()
    running?.cancel()
    if running != nil {
      line.finish()
    }
  }

  private func resume() {
    lock.lock()
    defer { lock.unlock() }
    guard timer == nil else {
      return
    }
    let timer = DispatchSource.makeTimerSource(queue: .global())
    timer.schedule(deadline: .now(), repeating: .milliseconds(100))
    timer.setEventHandler { [weak self] in
      self?.tick()
    }
    self.timer = timer
    timer.resume()
  }

  private func tick() {
    lock.lock()
    guard timer != nil else {
      lock.unlock()
      return
    }
    let text = "\(Self.frames[frame % Self.frames.count]) \(message)"
    frame += 1
    line.show(text)
    lock.unlock()
  }
}
