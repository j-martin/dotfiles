import Foundation

/// The host keys of the hosts, as `~/.ssh/known_hosts`: remembered the first time a host is reached, as
/// `StrictHostKeyChecking=accept-new` does, or given by pairing, then required to match. Safe from any thread.
final class KnownHosts: Sendable {
  /// What a host presented, against what is remembered.
  enum Check: Equatable {
    case new
    case matches
    case changed(known: String)
  }

  private static let defaultsKey = "knownHosts"
  /// The host keys a pairing gave, by endpoint: any of them is the one it presents.
  private static let pairedKey = "pairedHostKeys"
  private let lock = NSLock()

  /// Checks `key`, an OpenSSH public key line, for `endpoint` (`MeshHost.endpoint`), remembering it when new.
  func check(_ key: String, for endpoint: String) -> Check {
    return lock.withLock {
      var known = Self.all
      if let paired = Self.paired[endpoint] {
        guard paired.contains(key) else {
          return .changed(known: paired.joined(separator: ", "))
        }
        known[endpoint] = key
        UserDefaults.standard.set(known, forKey: Self.defaultsKey)
        return .matches
      }
      guard let remembered = known[endpoint] else {
        known[endpoint] = key
        UserDefaults.standard.set(known, forKey: Self.defaultsKey)
        return .new
      }
      return remembered == key ? .matches : .changed(known: remembered)
    }
  }

  /// Trusts only `keys`, OpenSSH public keys without comment, for `endpoint`, as a pairing gave them.
  func pair(_ keys: [String], for endpoint: String) {
    lock.withLock {
      var known = Self.all
      known[endpoint] = nil
      UserDefaults.standard.set(known, forKey: Self.defaultsKey)
      var paired = Self.paired
      paired[endpoint] = keys
      UserDefaults.standard.set(paired, forKey: Self.pairedKey)
    }
  }

  /// Requires the keys a pairing gave for `endpoint` at each of `others` too, those without keys of their own paired,
  /// e.g. the other addresses a host tells.
  func extendPairing(of endpoint: String, to others: [String]) {
    lock.withLock {
      var paired = Self.paired
      guard let keys = paired[endpoint] else {
        return
      }
      for other in others where paired[other] == nil {
        paired[other] = keys
      }
      UserDefaults.standard.set(paired, forKey: Self.pairedKey)
    }
  }

  /// Forgets the keys of `endpoint`, e.g. once its machine was reinstalled.
  func forget(_ endpoint: String) {
    lock.withLock {
      var known = Self.all
      known[endpoint] = nil
      UserDefaults.standard.set(known, forKey: Self.defaultsKey)
      var paired = Self.paired
      paired[endpoint] = nil
      UserDefaults.standard.set(paired, forKey: Self.pairedKey)
    }
  }

  /// The key remembered for `endpoint`.
  func key(for endpoint: String) -> String? {
    return lock.withLock { Self.all[endpoint] ?? Self.paired[endpoint]?.joined(separator: "\n") }
  }

  private static var paired: [String: [String]] {
    return UserDefaults.standard.dictionary(forKey: pairedKey) as? [String: [String]] ?? [:]
  }

  private static var all: [String: String] {
    return UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
  }
}
