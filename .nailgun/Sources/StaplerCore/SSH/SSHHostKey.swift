import Foundation

/// This machine's SSH key for a host, `~/.ssh/host-<host>`, which `ssh reverse` and the mesh connect with: made once,
/// copied to the host once (its password asked), the copy recorded in `<key>.copied`.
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

  /// Makes sure the host takes the key: makes it, copies it there once, then checks it is accepted, keys only; when
  /// it is rejected, e.g. the host's `authorized_keys` was reset, asks `prompter` to copy it again. Interactive: the
  /// key's passphrase and the host's password are asked in the terminal.
  public func ensure(prompter: Prompter) throws {
    try Self.create(at: path, comment: "\(ProcessInfo.processInfo.userName)@\(Self.shortHostName()) for \(host)")
    if !FileManager.default.fileExists(atPath: path + ".copied") {
      try copy()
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
      let copied = (try? String(contentsOfFile: path + ".copied", encoding: .utf8)) ?? "before"
      let message = "\(host) rejects \(path), copied \(copied.trimmingCharacters(in: .whitespacesAndNewlines))"
      FileHandle.standardError.write(Data("\(message): \(failure.output)\n".utf8))
      guard try prompter.confirm("Copy the key to \(host) again?", default: false) else {
        throw Failure(description: "\(host) rejects \(path)")
      }
      try copy()
    }
  }

  /// Copies the key to the host with `ssh-copy-id`, its password asked, and records when.
  private func copy() throws {
    FileHandle.standardError.write(Data("Copying \(path).pub to \(host): its password may be asked\n".utf8))
    let status = try Shell.runAttached(
      "ssh-copy-id", ["-f", "-i", path + ".pub"] + options + [host], in: FileManager.default.currentDirectoryPath)
    guard status == 0 else {
      throw Failure(description: "Could not copy \(path).pub to \(host)")
    }
    let stamp = ISO8601DateFormatter().string(from: Date())
    try (stamp + "\n").write(toFile: path + ".copied", atomically: true, encoding: .utf8)
  }

  /// Makes the key at `path` when missing, ECDSA 521 with `comment` (as the dotfiles' bootstrap makes
  /// `~/.ssh/github`), then adds it to the agent, on macOS with its passphrase in the keychain.
  public static func create(at path: String, comment: String) throws {
    let directory = (path as NSString).deletingLastPathComponent
    if !FileManager.default.fileExists(atPath: path) {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory)
      let status = try Shell.runAttached(
        "ssh-keygen", ["-t", "ecdsa", "-b", "521", "-C", comment, "-f", path],
        in: FileManager.default.currentDirectoryPath)
      guard status == 0 else {
        throw Failure(description: "Could not create \(path)")
      }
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
