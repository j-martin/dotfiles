import Foundation

/// This machine's SSH key for a host, `~/.ssh/host-<host>`, which `ssh reverse` and the mesh connect with: made and
/// given to the host once by pairing (`MeshPair`), recorded in `<key>.copied`.
public struct SSHHostKey {
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// The host, an ssh destination, e.g. `mini` or `jm@mini.local`.
  public let host: String
  /// The ssh options used with it, e.g. `-p 2200`.
  public let options: [String]

  public init(host: String, options: [String] = []) {
    self.host = host
    self.options = options
  }

  /// The key's path, the characters of `host` other than letters, digits, `.`, `_` and `-` turned into `_`.
  public var path: String {
    let name = String(host.map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "_" })
    return Paths.expand("~/.ssh/host-\(name)")
  }

  /// Whether the key was made and copied to the host, so it can be used without asking anything.
  public var isReady: Bool {
    let files = FileManager.default
    return files.fileExists(atPath: path) && files.fileExists(atPath: path + ".copied")
  }

  /// The ssh options connecting with the key only, e.g. for the mesh.
  public var connectOptions: [String] {
    return ["-i", path, "-o", "IdentitiesOnly=yes"] + options
  }

  /// Makes sure the host takes the key, keys only: it was paired (`mesh pair`) and the host accepts it.
  public func ensure(prompter: Prompter) throws {
    guard isReady else {
      throw Failure(description: Self.pairHint(host))
    }
    do {
      try Shell.run(
        "ssh",
        connectOptions + [
          "-o", "BatchMode=yes", "-o", "PasswordAuthentication=no", "-o", "ConnectTimeout=10", host, "true",
        ])
    } catch let failure as Shell.Failure {
      guard failure.output.contains("Permission denied") else {
        throw Failure(description: "Could not reach \(host): \(failure.output)")
      }
      throw Failure(description: "\(host) rejects \(path): \(failure.output)\n\(Self.pairHint(host))")
    }
  }

  /// Returns how to pair with `host`, to make the key and have the host take it.
  public static func pairHint(_ host: String) -> String {
    return "Pair with \(host): run `mesh pair` there, then `mesh pair \(host) <code>` here"
  }

  /// Records that the host took the key.
  public func markCopied() throws {
    let stamp = ISO8601DateFormatter().string(from: Date())
    try (stamp + "\n").write(toFile: path + ".copied", atomically: true, encoding: .utf8)
  }

  /// Makes the key at `path` when missing, ed25519 with `comment` and a random passphrase kept in the login keychain
  /// on macOS (as `utils ssh rotate` and the dotfiles' bootstrap do), none elsewhere, asking nothing; then adds it to
  /// the agent.
  public static func create(at path: String, comment: String) throws {
    let directory = (path as NSString).deletingLastPathComponent
    if !FileManager.default.fileExists(atPath: path) {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory)
      let passphrase = SSHRotate.passphrase()
      do {
        try Shell.run("ssh-keygen", ["-q", "-t", "ed25519", "-N", passphrase, "-C", comment, "-f", path])
      } catch {
        throw Failure(description: "Could not create \(path): \(error)")
      }
      #if os(macOS)
        let askpass = try Askpass(passphrase: passphrase)
        defer { askpass.remove() }
        // The system ssh-add: Homebrew's lacks the keychain option.
        let added = try Shell.capture(
          "/usr/bin/ssh-add", ["--apple-use-keychain", path], environment: askpass.environment)
        guard added.status == 0 else {
          throw Failure(description: "ssh-add could not keep the passphrase of \(path) in the keychain")
        }
        try SSHRotate.ensureKeychainConfig(in: directory) { print($0) }
        return
      #endif
    }
    #if os(macOS)
      // The system ssh-add: Homebrew's lacks the keychain option.
      _ = try? Shell.runAttached(
        "/usr/bin/ssh-add", ["--apple-use-keychain", path], in: directory, output: FileHandle.nullDevice.fileDescriptor)
    #else
      _ = try? Shell.runAttached("ssh-add", [path], in: directory, output: FileHandle.nullDevice.fileDescriptor)
    #endif
  }

  /// Returns this machine's host name without its domain.
  static func shortHostName() -> String {
    return String(MachineEnv.hostName().split(separator: ".").first ?? "")
  }
}
