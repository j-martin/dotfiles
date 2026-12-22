import Foundation

/// The `known_hosts` of this user, to trust the host key the mesh tells for an ssh target, e.g. the node's own ssh
/// server reached through a reverse port, whose key ssh would otherwise refuse as changed.
public struct SSHKnownHosts: Sendable {
  public let path: String

  /// Returns the file at `path`.
  public init(path: String = Paths.expand("~/.ssh/known_hosts")) {
    self.path = path
  }

  /// Returns how `known_hosts` names the host of the ssh `target`, e.g. `[localhost]:2222` for `jm@localhost:2222`.
  public static func pattern(_ target: String) -> String {
    let host = target.split(separator: "@").last.map(String.init) ?? target
    let parts = host.split(separator: ":")
    guard parts.count == 2, let port = Int(parts[1]), port != 22 else {
      return String(parts.first ?? "")
    }
    return "[\(parts[0])]:\(port)"
  }

  /// Makes `key` (e.g. `ssh-ed25519 AAAA…`) the one trusted for the host of `target`, replacing the keys it had, and
  /// returns whether it changed anything.
  @discardableResult
  public func trust(target: String, key: String) throws -> Bool {
    let pattern = Self.pattern(target)
    let found =
      (try? Shell.capture("ssh-keygen", ["-F", pattern, "-f", path])).map {
        String(decoding: $0.output, as: UTF8.self)
      } ?? ""
    let body = key.split(whereSeparator: \.isWhitespace).dropFirst().first.map(String.init) ?? key
    if found.split(separator: "\n").contains(where: { !$0.hasPrefix("#") && $0.contains(body) }) {
      return false
    }
    if FileManager.default.fileExists(atPath: path) {
      _ = try? Shell.capture("ssh-keygen", ["-R", pattern, "-f", path])
      try? FileManager.default.removeItem(atPath: path + ".old")
    } else {
      try FileManager.default.createDirectory(
        atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: createdFile()))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\(pattern) \(key)\n".utf8))
    return true
  }

  private func createdFile() -> String {
    if !FileManager.default.fileExists(atPath: path) {
      FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    return path
  }
}
