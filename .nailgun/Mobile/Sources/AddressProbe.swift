import Foundation
import Network

/// Tries the addresses of a host on its ssh port all at once, to know which to link at next should its link fail.
enum AddressProbe {
  /// How long an address has to answer.
  static let timeoutSeconds = 3.0

  /// Returns the addresses of `addresses` answering on `port`, the quickest first.
  static func answering(_ addresses: [String], port: Int) async -> [String] {
    return await withTaskGroup(of: (String, TimeInterval)?.self) { group in
      for address in addresses {
        group.addTask { await probe(address, port: port).map { (address, $0) } }
      }
      var answered: [(String, TimeInterval)] = []
      for await result in group {
        if let result {
          answered.append(result)
        }
      }
      return answered.sorted { $0.1 < $1.1 }.map(\.0)
    }
  }

  /// Returns how long `address` took to accept a connection on `port`, nil when it did not within `timeoutSeconds`.
  private static func probe(_ address: String, port: Int) async -> TimeInterval? {
    guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
      return nil
    }
    let connection = NWConnection(host: NWEndpoint.Host(address), port: port, using: .tcp)
    let queue = DispatchQueue(label: "nailgun.probe")
    let start = Date()
    let finished = Finished()
    return await withCheckedContinuation { continuation in
      let finish: @Sendable (TimeInterval?) -> Void = { seconds in
        guard finished.mark() else {
          return
        }
        connection.cancel()
        continuation.resume(returning: seconds)
      }
      connection.stateUpdateHandler = { state in
        switch state {
        case .ready: finish(Date().timeIntervalSince(start))
        case .failed, .waiting, .cancelled: finish(nil)
        default: break
        }
      }
      connection.start(queue: queue)
      queue.asyncAfter(deadline: .now() + timeoutSeconds) { finish(nil) }
    }
  }

  /// Whether a probe finished, so it resumes once.
  private final class Finished: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    /// Marks it finished, and returns whether it was not yet.
    func mark() -> Bool {
      return lock.withLock {
        defer { done = true }
        return !done
      }
    }
  }
}
