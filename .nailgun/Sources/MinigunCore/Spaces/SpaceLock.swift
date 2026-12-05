import Foundation

/// `<space>/.space.lock`, taken by every writer of `space.yaml`.
public enum SpaceLock {
  /// The lock file's name.
  public static let file = ".space.lock"

  /// Runs `body` holding the lock of the space in `path`, waiting up to `timeout` seconds for it. A lock older than
  /// `stale` seconds is taken over, its writer having died.
  public static func with<T>(
    space path: String, timeout: TimeInterval = 5, stale: TimeInterval = 60, _ body: () throws -> T
  ) throws -> T {
    let lock = path + "/" + file
    let deadline = Date().addingTimeInterval(timeout)
    while true {
      let descriptor = open(lock, O_CREAT | O_EXCL | O_WRONLY, 0o644)
      if descriptor >= 0 {
        close(descriptor)
        break
      }
      if let modified = (try? FileManager.default.attributesOfItem(atPath: lock))?[.modificationDate] as? Date,
        Date().timeIntervalSince(modified) > stale
      {
        try? FileManager.default.removeItem(atPath: lock)
        continue
      }
      guard Date() < deadline else {
        throw SpaceStore.Failure(description: "\(lock) is held by another command, try again")
      }
      usleep(50_000)
    }
    defer {
      try? FileManager.default.removeItem(atPath: lock)
    }
    return try body()
  }
}
