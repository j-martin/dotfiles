import Foundation

/// The host keys of the hosts, as `~/.ssh/known_hosts`: remembered the first time a host is reached, as
/// `StrictHostKeyChecking=accept-new` does, then required to match. Safe from any thread.
final class KnownHosts: Sendable {
  /// What a host presented, against what is remembered.
  enum Check: Equatable {
    case new
    case matches
    case changed(known: String)
  }

  private static let defaultsKey = "knownHosts"
  private let lock = NSLock()

  /// Checks `key`, an OpenSSH public key line, for `endpoint` (`MeshHost.endpoint`), remembering it when new.
  func check(_ key: String, for endpoint: String) -> Check {
    return lock.withLock {
      var known = Self.all
      guard let remembered = known[endpoint] else {
        known[endpoint] = key
        UserDefaults.standard.set(known, forKey: Self.defaultsKey)
        return .new
      }
      return remembered == key ? .matches : .changed(known: remembered)
    }
  }

  /// Forgets the key of `endpoint`, e.g. once its machine was reinstalled.
  func forget(_ endpoint: String) {
    lock.withLock {
      var known = Self.all
      known[endpoint] = nil
      UserDefaults.standard.set(known, forKey: Self.defaultsKey)
    }
  }

  /// The key remembered for `endpoint`.
  func key(for endpoint: String) -> String? {
    return lock.withLock { Self.all[endpoint] }
  }

  private static var all: [String: String] {
    return UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
  }
}
