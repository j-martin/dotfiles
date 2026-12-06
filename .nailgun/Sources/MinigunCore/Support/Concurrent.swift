import Foundation

/// Runs blocking work, such as waiting for `gh` or `gcloud`, on dedicated threads, like goroutines. Threads are used
/// instead of Dispatch since the work blocks, and `Shell.run` itself needs a Dispatch thread to read stderr.
public enum Concurrent {
  /// A value shared between threads, guarded by a lock.
  public final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    /// Returns a box holding `value`.
    public init(_ value: Value) {
      self.value = value
    }

    /// Runs `body` with exclusive access to the value and returns its result.
    @discardableResult
    public func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
      lock.lock()
      defer { lock.unlock() }
      return try body(&value)
    }
  }

  /// A value only read from several threads, e.g. a helper whose methods each thread calls on its own data.
  public final class Shared<Value>: @unchecked Sendable {
    public let value: Value

    /// Returns a box holding `value`.
    public init(_ value: Value) {
      self.value = value
    }
  }

  /// Runs `count` copies of `body`, each on its own thread with its index, and waits for all of them.
  public static func perform(_ count: Int, _ body: @escaping @Sendable (Int) -> Void) {
    let group = DispatchGroup()
    for index in 0..<count {
      group.enter()
      Thread {
        body(index)
        group.leave()
      }.start()
    }
    group.wait()
  }

  /// Returns `transform` applied to every item, in order, with at most `workers` calls at once, or the error of the
  /// first item that failed.
  public static func map<T: Sendable, R: Sendable>(
    _ items: [T], workers: Int, _ transform: @escaping @Sendable (T) throws -> R
  ) throws -> [R] {
    let results = Locked([Result<R, Error>?](repeating: nil, count: items.count))
    let next = Locked(0)
    perform(min(max(workers, 1), items.count)) { _ in
      while true {
        let index = next.withLock { value in
          defer { value += 1 }
          return value
        }
        guard index < items.count else {
          return
        }
        let result = Result { try transform(items[index]) }
        results.withLock { $0[index] = result }
      }
    }
    return try results.withLock { $0 }.map { try $0!.get() }
  }

  /// Returns `transform` applied to every item, in order, each on its own thread, or the first error.
  public static func map<T: Sendable, R: Sendable>(
    _ items: [T], _ transform: @escaping @Sendable (T) throws -> R
  ) throws -> [R] {
    return try map(items, workers: items.count, transform)
  }
}
