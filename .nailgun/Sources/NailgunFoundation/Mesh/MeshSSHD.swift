import Foundation

/// The node's own ssh server, so the machines reach this one through the reverse ports of its links without the
/// system's (Remote Login): `/usr/sbin/sshd` run as this user, listening on `127.0.0.1` only, with a host key of its
/// own, the user's `~/.ssh/authorized_keys` and keys only; started again `retrySeconds` after it ends.
public final class MeshSSHD: @unchecked Sendable {
  /// The port it listens on unless the `mesh` setting's `sshPort` says otherwise.
  public static let defaultPort = 2022
  /// Where its host key, configuration and pid live.
  public static let defaultDirectory = Paths.expand("~/.local/share/nailgun/sshd")
  static let program = "/usr/sbin/sshd"

  public let port: Int
  private let directory: String
  private let retrySeconds: Int
  private let log: (String, String) -> Void
  private let queue = DispatchQueue(label: "mesh.sshd")
  private var process: Process?
  private var stopped = false

  /// - Parameter log: Logs a message at a level, e.g. `info`.
  public init(
    port: Int, directory: String = MeshSSHD.defaultDirectory, retrySeconds: Int = 10,
    log: @escaping (String, String) -> Void
  ) {
    self.port = port
    self.directory = directory
    self.retrySeconds = retrySeconds
    self.log = log
  }

  var hostKeyPath: String { (directory as NSString).appendingPathComponent("host_ed25519") }
  var configPath: String { (directory as NSString).appendingPathComponent("sshd_config") }
  var pidPath: String { (directory as NSString).appendingPathComponent("sshd.pid") }

  /// Its public host key, e.g. `ssh-ed25519 AAAA…`, nil before its first start.
  public var publicKey: String? {
    guard let line = try? String(contentsOfFile: hostKeyPath + ".pub", encoding: .utf8) else {
      return nil
    }
    let words = line.split(whereSeparator: \.isWhitespace).prefix(2)
    return words.count == 2 ? words.joined(separator: " ") : nil
  }

  /// Makes its host key and configuration when missing, ends the server a previous node left running, and starts it.
  public func start() {
    queue.async { [self] in
      stopped = false
      do {
        try prepare()
        stopLeftOver()
        try launch()
      } catch {
        log("Could not start the mesh ssh server on port \(port): \(error)", "error")
      }
    }
  }

  /// Ends the server.
  public func stop() {
    queue.sync {
      stopped = true
      process?.terminate()
      process = nil
      try? FileManager.default.removeItem(atPath: pidPath)
    }
  }

  /// Returns its configuration for `user`.
  func configuration(user: String) -> String {
    var lines = [
      "Port \(port)", "ListenAddress 127.0.0.1", "HostKey \(hostKeyPath)", "PidFile none",
      "AuthorizedKeysFile .ssh/authorized_keys", "PubkeyAuthentication yes", "PasswordAuthentication no",
      "KbdInteractiveAuthentication no", "UsePAM no", "PermitRootLogin no", "AllowUsers \(user)",
    ]
    let sftp = ["/usr/libexec/sftp-server", "/usr/lib/openssh/sftp-server", "/usr/libexec/openssh/sftp-server"]
    if let server = sftp.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
      lines.append("Subsystem sftp \(server)")
    }
    return lines.joined(separator: "\n") + "\n"
  }

  private func prepare() throws {
    try FileManager.default.createDirectory(
      atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    if !FileManager.default.fileExists(atPath: hostKeyPath) {
      try Shell.run("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", "nailgun mesh", "-f", hostKeyPath])
      log("Made the mesh ssh server's host key", "info")
    }
    try configuration(user: NSUserName()).write(toFile: configPath, atomically: true, encoding: .utf8)
    try Shell.run(Self.program, ["-t", "-f", configPath])
  }

  /// Ends the server whose pid a node gone left, when it still runs this configuration.
  private func stopLeftOver() {
    guard let text = try? String(contentsOfFile: pidPath, encoding: .utf8),
      let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let command = try? Shell.run("ps", ["-p", String(pid), "-o", "command="]),
      String(decoding: command, as: UTF8.self).contains(configPath)
    else {
      return
    }
    kill(pid, SIGTERM)
    Thread.sleep(forTimeInterval: 0.5)
  }

  /// Starts the server, on the queue, and again `retrySeconds` after it ends until stopped.
  private func launch() throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Self.program)
    process.arguments = ["-D", "-e", "-f", configPath]
    let errors = Pipe()
    process.standardError = errors
    process.standardOutput = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty else {
        handle.readabilityHandler = nil
        return
      }
      for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
        self?.log("sshd: \(line)", "debug")
      }
    }
    process.terminationHandler = { [weak self] ended in
      guard let self else {
        return
      }
      self.queue.async {
        guard !self.stopped, self.process === ended else {
          return
        }
        self.log(
          "The mesh ssh server ended (\(ended.terminationStatus)), starting it again in \(self.retrySeconds)s",
          "warning")
        self.queue.asyncAfter(deadline: .now() + .seconds(self.retrySeconds)) { [weak self] in
          guard let self, !self.stopped, self.process === ended else {
            return
          }
          do {
            try self.launch()
          } catch {
            self.log("Could not start the mesh ssh server again: \(error)", "error")
          }
        }
      }
    }
    try process.run()
    self.process = process
    try String(process.processIdentifier).write(toFile: pidPath, atomically: true, encoding: .utf8)
    log("Mesh ssh server listening on 127.0.0.1:\(port)", "info")
  }
}
