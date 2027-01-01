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
    return try trust(pattern: Self.pattern(target), keys: [key])
  }

  /// Makes `keys` the ones trusted for the hosts `pattern` names (e.g. `box.local` or `[localhost]:2222`), replacing
  /// the keys it had, and returns whether it changed anything.
  @discardableResult
  public func trust(pattern: String, keys: [String]) throws -> Bool {
    let found =
      (try? Shell.capture("ssh-keygen", ["-F", pattern, "-f", path])).map {
        String(decoding: $0.output, as: UTF8.self)
      } ?? ""
    let lines = found.split(separator: "\n").filter { !$0.hasPrefix("#") }
    let bodies = keys.map { $0.split(whereSeparator: \.isWhitespace).dropFirst().first.map(String.init) ?? $0 }
    if lines.count == keys.count, bodies.allSatisfy({ body in lines.contains { $0.contains(body) } }) {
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
    try handle.write(contentsOf: Data(keys.map { "\(pattern) \($0)\n" }.joined().utf8))
    return true
  }

  /// Returns the keys trusted for the hosts `pattern` names, each its type and base64 (`ssh-ed25519 AAAA…`).
  public func keys(pattern: String) -> [String] {
    let found =
      (try? Shell.capture("ssh-keygen", ["-F", pattern, "-f", path])).map {
        String(decoding: $0.output, as: UTF8.self)
      } ?? ""
    return found.split(separator: "\n").filter { !$0.hasPrefix("#") }.compactMap { line in
      let words = line.split(whereSeparator: \.isWhitespace)
      return words.count >= 3 ? "\(words[1]) \(words[2])" : nil
    }
  }

  private func createdFile() -> String {
    if !FileManager.default.fileExists(atPath: path) {
      FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    return path
  }
}
