import Foundation

/// `utils ssh rotate`: replaces a key of `~/.ssh` with a new one protected by a random passphrase, kept in the login
/// keychain (`ssh-add --apple-use-keychain`, read by `UseKeychain yes`) so nothing asks for it, the mesh and Herdr
/// included. The new public key is added wherever the old one signs in (GitHub with `gh`, each host's
/// `authorized_keys` through the old key), tried, and only then the old one is removed there and here; a host that
/// fails leaves the old key in place. The old key is also replaced by the new one in the local `authorized_keys` and in
/// those of the other machines of the mesh (`<machine>.mesh`) that have it.
public struct SSHRotate {
  /// Where a key signs in: GitHub, or a host of the ssh config.
  public enum Target: Equatable, Sendable {
    case github
    case host(String)
  }

  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// The lines `~/.ssh/config` needs for the keychain to give the passphrases, the macOS options ignored by an ssh
  /// lacking them.
  public static let keychainBlock = """

    # Passphrases from the login keychain (`nailgun utils ssh rotate`).
    Host *
      IgnoreUnknown UseKeychain
      UseKeychain yes
      AddKeysToAgent yes
    """

  let directory: String
  let configs: [String]
  let log: (String) -> Void

  public init(
    directory: String = Paths.expand("~/.ssh"),
    configs: [String] = [Paths.expand("~/.ssh/config"), Paths.expand("~/.local/share/nailgun/mesh-ssh-config")],
    log: @escaping (String) -> Void = { print($0) }
  ) {
    self.directory = directory
    self.configs = configs
    self.log = log
  }

  /// The private keys of the directory: the files with a `.pub` beside them.
  public func keys() -> [String] {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    return files.filter { !$0.hasSuffix(".pub") && files.contains($0 + ".pub") }.sorted()
  }

  /// Returns where the key `name` signs in, from the `Host` blocks of `configs` naming it as their `IdentityFile`
  /// (`github.com` as GitHub), else `<host>.mesh` for a key `host-<host>` of `utils ssh key`.
  public static func targets(of name: String, configs: [String]) -> [Target] {
    var hosts: [String] = []
    for config in configs {
      var current: [String] = []
      for raw in config.components(separatedBy: "\n") {
        let words = raw.trimmingCharacters(in: .whitespaces).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let keyword = words.first?.lowercased(), words.count >= 2 else {
          continue
        }
        if keyword == "host" || keyword == "match" {
          current = keyword == "host" ? Array(words.dropFirst()).filter { !$0.contains("*") } : []
        } else if keyword == "identityfile", (words[1] as NSString).lastPathComponent == name {
          hosts += current.filter { !hosts.contains($0) }
        }
      }
    }
    if hosts.isEmpty, name.hasPrefix("host-") {
      hosts = [String(name.dropFirst("host-".count)) + ".mesh"]
    }
    return hosts.map { $0 == "github.com" ? .github : .host($0) }
  }

  /// Returns the `<machine>.mesh` hosts of `configs`, the machines of the mesh.
  public static func meshHosts(configs: [String]) -> [String] {
    var hosts: [String] = []
    for config in configs {
      for raw in config.components(separatedBy: "\n") {
        let words = raw.trimmingCharacters(in: .whitespaces).split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.first?.lowercased() == "host" else {
          continue
        }
        hosts += words.dropFirst().filter { $0.hasSuffix(".mesh") && !$0.contains("*") && !hosts.contains($0) }
      }
    }
    return hosts
  }

  /// Returns `authorizedKeys` with the lines of `oldKey` replaced by `newKey`, compared without their comments; nil
  /// when none has it.
  public static func replacing(_ oldKey: String, with newKey: String, in authorizedKeys: String) -> String? {
    let old = identity(oldKey)
    var lines = authorizedKeys.components(separatedBy: "\n")
    let kept = lines.filter { !$0.contains(old) }
    guard kept.count < lines.count else {
      return nil
    }
    lines = kept
    let line = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
    if lines.last == "" {
      lines.insert(line, at: lines.count - 1)
    } else {
      lines.append(line)
    }
    return lines.joined(separator: "\n")
  }

  /// Returns `config` with `keychainBlock` at its end, unless it already uses the keychain.
  public static func withKeychain(_ config: String) -> String {
    if config.range(of: "UseKeychain yes", options: .caseInsensitive) != nil {
      return config
    }
    return (config.hasSuffix("\n") || config.isEmpty ? config : config + "\n") + keychainBlock + "\n"
  }

  /// The type and base64 of a public key line, its comment left out, as GitHub and `authorized_keys` compare them.
  public static func identity(_ publicKey: String) -> String {
    return publicKey.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ")
  }

  /// Rotates the keys `names` (every key of the directory without any), each after `confirm` agrees on its targets.
  public func run(_ names: [String], confirm: (String) throws -> Bool) throws {
    let configText = configs.compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }
    for name in names.isEmpty ? keys() : names {
      let targets = Self.targets(of: name, configs: configText)
      let meshHosts = Self.meshHosts(configs: configText).filter { !targets.contains(.host($0)) }
      guard !targets.isEmpty else {
        log("\(name): no host uses it in the ssh config, skipped")
        continue
      }
      let shown = targets.map { if case .host(let host) = $0 { host } else { "GitHub" } }.joined(separator: ", ")
      guard try confirm("Replace \(name), used by \(shown), with a new key with a passphrase?") else {
        continue
      }
      do {
        try rotate(name, targets: targets, meshHosts: meshHosts)
      } catch {
        log("\(name): \(error); the old key is kept")
      }
    }
    try ensureKeychainConfig()
  }

  private func rotate(_ name: String, targets: [Target], meshHosts: [String]) throws {
    let path = (directory as NSString).appendingPathComponent(name)
    let fresh = path + ".new"
    if targets.contains(.github) {
      try requireGitHubScope()
    }
    let passphrase = Self.passphrase()
    let askpass = try Askpass(passphrase: passphrase)
    defer { askpass.remove() }
    for file in [fresh, fresh + ".pub"] {
      try? FileManager.default.removeItem(atPath: file)
    }
    let comment = "\(NSUserName())@\(ProcessInfo.processInfo.hostName.components(separatedBy: ".")[0]) \(Self.today())"
    try Shell.run("ssh-keygen", ["-q", "-t", "ed25519", "-N", passphrase, "-C", comment, "-f", fresh])
    let oldPublic = try String(contentsOfFile: path + ".pub", encoding: .utf8)
    let newPublic = try String(contentsOfFile: fresh + ".pub", encoding: .utf8)
    do {
      for target in targets {
        try install(newPublic, at: target, old: path, new: fresh, askpass: askpass)
      }
    } catch {
      for file in [fresh, fresh + ".pub"] {
        try? FileManager.default.removeItem(atPath: file)
      }
      throw error
    }
    for target in targets {
      do {
        try remove(oldPublic, at: target, new: fresh, askpass: askpass)
      } catch {
        log("\(name): the old key stays on \(target): \(error)")
      }
    }
    for host in meshHosts {
      replaceAuthorized(oldPublic, with: newPublic, at: host, name: name)
    }
    replaceLocalAuthorized(oldPublic, with: newPublic, name: name)
    try FileManager.default.removeItem(atPath: path)
    try FileManager.default.removeItem(atPath: path + ".pub")
    try FileManager.default.moveItem(atPath: fresh, toPath: path)
    try FileManager.default.moveItem(atPath: fresh + ".pub", toPath: path + ".pub")
    #if os(macOS)
      let added = try Shell.capture(
        "/usr/bin/ssh-add", ["--apple-use-keychain", path], environment: askpass.environment)
      guard added.status == 0 else {
        throw Failure(description: "ssh-add could not keep its passphrase in the keychain")
      }
    #endif
    log(Self.passphrase().isEmpty ? "\(name): replaced" : "\(name): replaced, its passphrase in the keychain")
  }

  /// Adds `publicKey` at `target` and checks the new key signs in there.
  private func install(_ publicKey: String, at target: Target, old: String, new: String, askpass: Askpass) throws {
    switch target {
    case .github:
      let file = new + ".pub"
      try Shell.run(
        "gh", ["ssh-key", "add", file, "--title", (publicKey.split(separator: " ").last).map(String.init) ?? "nailgun"])
    case .host(let host):
      try Shell.run(
        "ssh",
        [
          "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes", "-i", old, host,
          "umask 077; mkdir -p ~/.ssh; cat >> ~/.ssh/authorized_keys",
        ],
        input: Data(publicKey.utf8))
    }
    guard try signsIn(at: target, key: new, askpass: askpass) else {
      throw Failure(description: "the new key does not sign in at \(target)")
    }
    log("  \(target): new key added and tried")
  }

  /// Removes `publicKey` at `target`, signed in with the new key.
  private func remove(_ publicKey: String, at target: Target, new: String, askpass: Askpass) throws {
    let identity = Self.identity(publicKey)
    switch target {
    case .github:
      let keys = try JSONSerialization.jsonObject(with: try Shell.run("gh", ["api", "user/keys"])) as? [[String: Any]]
      for key in keys ?? [] where (key["key"] as? String).map(Self.identity) == identity {
        if let id = key["id"] as? Int {
          try Shell.run("gh", ["api", "-X", "DELETE", "user/keys/\(id)"])
        }
      }
    case .host(let host):
      let removed = try Shell.capture(
        "ssh",
        [
          "-o", "IdentitiesOnly=yes", "-i", new, host,
          "old=$(cat); grep -vF \"$old\" ~/.ssh/authorized_keys > ~/.ssh/authorized_keys.new;"
            + " mv ~/.ssh/authorized_keys.new ~/.ssh/authorized_keys; chmod 600 ~/.ssh/authorized_keys",
        ],
        input: Data(identity.utf8), environment: askpass.environment, timeout: 30)
      guard removed.status == 0 else {
        throw Failure(description: String(decoding: removed.errors, as: UTF8.self))
      }
    }
    log("  \(target): old key removed")
  }

  /// Replaces `oldKey` by `newKey` in the `authorized_keys` of the mesh machine `host`, when it has it, signed in as
  /// its ssh config says while the old key is still here.
  private func replaceAuthorized(_ oldKey: String, with newKey: String, at host: String, name: String) {
    let script =
      "IFS= read -r old; IFS= read -r new; f=~/.ssh/authorized_keys; [ -f \"$f\" ] && grep -qF \"$old\" \"$f\" || exit 0;"
      + " { grep -vF \"$old\" \"$f\"; printf '%s\\n' \"$new\"; } > \"$f.new\" && chmod 600 \"$f.new\""
      + " && mv \"$f.new\" \"$f\" && echo replaced"
    let input = Self.identity(oldKey) + "\n" + newKey.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    do {
      let result = try Shell.capture(
        "ssh", ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10", host, script], input: Data(input.utf8),
        timeout: 30)
      guard result.status == 0 else {
        log("\(name): the old key may stay on \(host): \(String(decoding: result.errors, as: UTF8.self))")
        return
      }
      if String(decoding: result.output, as: UTF8.self).contains("replaced") {
        log("  \(host): old key replaced in authorized_keys")
      }
    } catch {
      log("\(name): the old key may stay on \(host): \(error)")
    }
  }

  /// Replaces `oldKey` by `newKey` in the local `authorized_keys`, when it has it.
  private func replaceLocalAuthorized(_ oldKey: String, with newKey: String, name: String) {
    let path = (directory as NSString).appendingPathComponent("authorized_keys")
    guard let text = try? String(contentsOfFile: path, encoding: .utf8),
      let updated = Self.replacing(oldKey, with: newKey, in: text)
    else {
      return
    }
    do {
      try updated.write(toFile: path, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
      log("  this machine: old key replaced in authorized_keys")
    } catch {
      log("\(name): the old key stays in \(path): \(error)")
    }
  }

  private func signsIn(at target: Target, key: String, askpass: Askpass) throws -> Bool {
    switch target {
    case .github:
      let result = try Shell.capture(
        "ssh", ["-T", "-o", "IdentitiesOnly=yes", "-i", key, "git@github.com"], environment: askpass.environment,
        timeout: 20)
      return String(decoding: result.errors + result.output, as: UTF8.self).contains("successfully authenticated")
    case .host(let host):
      let result = try Shell.capture(
        "ssh", ["-o", "IdentitiesOnly=yes", "-i", key, host, "true"], environment: askpass.environment, timeout: 20)
      return result.status == 0
    }
  }

  /// Grants `gh` the scope to add and delete the user's ssh keys when it lacks it (`gh auth refresh`, in the browser),
  /// failing when it still lacks it.
  private func requireGitHubScope() throws {
    if try hasGitHubScope() {
      return
    }
    log("gh may not change your ssh keys yet: granting it the admin:public_key scope")
    let status = try Shell.runAttached(
      "gh", ["auth", "refresh", "-h", "github.com", "-s", "admin:public_key"], in: Paths.expand("~"))
    guard status == 0, try hasGitHubScope() else {
      throw Failure(description: "gh still may not change your ssh keys (admin:public_key)")
    }
  }

  private func hasGitHubScope() throws -> Bool {
    let status = try Shell.capture("gh", ["auth", "status"])
    return String(decoding: status.output + status.errors, as: UTF8.self).contains("admin:public_key")
  }

  private func ensureKeychainConfig() throws {
    try Self.ensureKeychainConfig(in: directory, log: log)
  }

  /// Adds `keychainBlock` to the ssh config of `directory` on macOS, unless it already uses the keychain.
  static func ensureKeychainConfig(in directory: String, log: (String) -> Void) throws {
    #if os(macOS)
      let path = (directory as NSString).appendingPathComponent("config")
      let config = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
      let updated = Self.withKeychain(config)
      if updated != config {
        try updated.write(toFile: path, atomically: true, encoding: .utf8)
        log("~/.ssh/config: the passphrases now come from the keychain")
      }
    #endif
  }

  /// A new key's passphrase: random on macOS, where the keychain keeps it, empty elsewhere, where nothing would.
  static func passphrase() -> String {
    #if os(macOS)
      var generator = SystemRandomNumberGenerator()
      let alphabet = Array("abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
      return String((0..<32).map { _ in alphabet[Int(generator.next() % UInt64(alphabet.count))] })
    #else
      return ""
    #endif
  }

  private static func today() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: Date())
  }
}

/// A script giving ssh and ssh-add the passphrase without a terminal (`SSH_ASKPASS`), the passphrase in its
/// environment only, removed once done.
struct Askpass {
  let path: String
  let environment: [String: String]

  init(passphrase: String) throws {
    path = NSTemporaryDirectory() + "nailgun-askpass-\(UUID().uuidString)"
    try "#!/bin/sh\nprintf '%s\\n' \"$NAILGUN_SSH_PASSPHRASE\"\n".write(toFile: path, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    environment = [
      "SSH_ASKPASS": path, "SSH_ASKPASS_REQUIRE": "force", "DISPLAY": ":0", "NAILGUN_SSH_PASSPHRASE": passphrase,
    ]
  }

  func remove() {
    try? FileManager.default.removeItem(atPath: path)
  }
}
