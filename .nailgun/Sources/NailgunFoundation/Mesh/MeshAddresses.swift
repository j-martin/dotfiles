import Foundation
import MeshCore

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// The host names and addresses each machine may be reached at, for the links to try while one fails, e.g. its
/// Tailscale name away from home: each machine tells its own, those of the `addresses` setting first, then those
/// found here (`MeshPairQR.addresses`); a node asks the machines of its hosts and keeps what they told in the
/// `mesh-addresses` document of `NailgunStore`, tried after the host's own (`MeshNode`).
public enum MeshAddresses {
  public static let event = "mesh.addresses"

  public static let info = MeshEventInfo(
    event: event, summary: "Tells the host names and addresses this machine may be reached at",
    reply: "its host names and addresses, most lasting first", offered: false)

  /// The document of the addresses learned, by machine.
  static let document = "mesh-addresses"

  /// This machine's addresses: those of `settings` first, then those found here, each once.
  public static func own(_ settings: MeshSettings?) -> [String] {
    var seen = Set<String>()
    return ((settings?.addresses ?? []) + MeshPairQR.addresses()).filter { seen.insert($0).inserted }
  }

  /// Replies this machine's addresses, off the router's queue: finding them may run `tailscale`.
  public static func handle(_ session: MeshSession, settings: MeshSettings?) {
    DispatchQueue.global(qos: .utility).async {
      session.reply(own(settings))
    }
  }

  /// The addresses the machines told, by machine.
  public static func learned(storePath: String = NailgunStore.defaultPath) -> [String: [String]] {
    return (try? NailgunStore(path: storePath))?.read(document, as: [String: [String]].self) ?? [:]
  }

  /// The addresses kept by machine, the latest told first.
  static let maxKept = 16

  /// Keeps `addresses`, those `machine` told now, before those it told before, which stay tried after them (e.g. its
  /// address at home while away), `maxKept` at most; true when they changed.
  @discardableResult
  public static func learn(_ machine: String, _ addresses: [String], storePath: String = NailgunStore.defaultPath)
    -> Bool
  {
    var all = learned(storePath: storePath)
    let merged = merge(addresses, after: all[machine] ?? [])
    guard all[machine] != merged, let store = try? NailgunStore(path: storePath) else {
      return false
    }
    all[machine] = merged
    return (try? store.write(document, all)) != nil
  }

  /// Returns `told` then the addresses of `before` it lacks, each once, `maxKept` at most.
  public static func merge(_ told: [String], after before: [String]) -> [String] {
    var seen = Set<String>()
    return Array((told + before).filter { seen.insert($0).inserted }.prefix(maxKept))
  }

  /// The addresses to try for `host`, in turn: its own, then those its machine told (`learned`), each once.
  public static func addresses(of host: MeshSettings.Host, learned: [String: [String]]) -> [String] {
    var seen = Set<String>()
    return (host.addresses + (learned[host.name] ?? [])).filter { seen.insert($0).inserted }
  }

  /// Returns the addresses of `addresses` answering on `port` within `timeout` seconds, tried all at once, the
  /// quickest first.
  public static func answering(_ addresses: [String], port: Int, timeout: Int = 3) -> [String] {
    final class Answers: @unchecked Sendable {
      let lock = NSLock()
      var items: [(address: String, seconds: TimeInterval)] = []
    }
    let answers = Answers()
    DispatchQueue.concurrentPerform(iterations: addresses.count) { index in
      let start = Date()
      guard let socket = try? TCPSocket.connected(host: addresses[index], port: port, timeout: timeout) else {
        return
      }
      close(socket)
      let seconds = Date().timeIntervalSince(start)
      answers.lock.withLock { answers.items.append((addresses[index], seconds)) }
    }
    return answers.items.sorted { $0.seconds < $1.seconds }.map(\.address)
  }

  /// Returns the index in `addresses` to try after the one at `index` failed: the quickest of `answering` other than
  /// it, else the next one.
  public static func next(after index: Int, in addresses: [String], answering: [String]) -> Int {
    let failed = addresses[index % addresses.count]
    if let quickest = answering.first(where: { $0 != failed }), let found = addresses.firstIndex(of: quickest) {
      return found
    }
    return (index + 1) % addresses.count
  }
}
