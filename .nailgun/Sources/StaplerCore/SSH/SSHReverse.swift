import Foundation

/// A reverse tunnel to a host (`sshr`), so that from there `ssh back`, or `ssh -p <port> <user>@localhost`, opens a
/// shell back on this machine, e.g. A -> B, then B -> A. It connects with this machine's key for the host (see
/// `SSHHostKey`), authorizes the host's keys here, frees the port there, opens the tunnel in the background through an
/// ssh master, keeps both machines awake while it is open, then tests the way back with keys only. This machine needs
/// Remote Login allowing the user.
public struct SSHReverse {
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  public static let defaultPort = 2222
  /// Where the host keeps the way back for `back`: `<port> <user>`.
  public static let backPath = Paths.expand("~/.cache/sshr-back")

  public let host: String
  public let port: Int
  /// The ssh options given after the port, e.g. `-J jump`.
  public let options: [String]

  public init(host: String, port: Int = defaultPort, options: [String] = []) {
    self.host = host
    self.port = port
    self.options = options
  }

  /// Reads the arguments of `ssh reverse`: the host, then the port on the host as `--port <n>`, `--port=<n>` or a bare
  /// number right after the host, else the `reversePort` of the mesh host of that name or destination in `meshHosts`,
  /// the rest going to ssh. Fails without a host or with a port that is not one.
  public static func parse(_ arguments: [String], meshHosts: [MeshSettings.Host] = []) throws -> SSHReverse {
    guard let host = arguments.first, !host.hasPrefix("-") else {
      throw Failure(description: "Missing the host")
    }
    var options = Array(arguments.dropFirst())
    var port: String?
    if let index = options.firstIndex(where: { $0 == "--port" || $0.hasPrefix("--port=") }) {
      if options[index] == "--port" {
        guard index + 1 < options.count else {
          throw Failure(description: "Missing the port after --port")
        }
        port = options[index + 1]
        options.removeSubrange(index...(index + 1))
      } else {
        port = String(options[index].dropFirst("--port=".count))
        options.remove(at: index)
      }
    } else if let first = options.first, Int(first) != nil {
      port = options.removeFirst()
    }
    guard let port else {
      let mesh = meshHosts.first { $0.name == host || $0.destination == host }
      return SSHReverse(host: host, port: mesh?.reversePort ?? defaultPort, options: options)
    }
    guard let number = Int(port), (1...65535).contains(number) else {
      throw Failure(description: "Expected a port from 1 to 65535, got \(port)")
    }
    return SSHReverse(host: host, port: number, options: options)
  }

  /// Returns the tunnel of the mesh link to its host, in `status`, when it already opens its port there.
  public func carried(by status: MeshStatus, meshHosts: [MeshSettings.Host]) -> SSHTunnel? {
    let names = Set(meshHosts.filter { $0.name == host || $0.destination == host }.map(\.name) + [host])
    return status.tunnels?.first {
      $0.mesh == true && $0.failure == nil && $0.port == port && $0.host.map(names.contains) == true
    }
  }

  /// The ssh master's control socket.
  var socket: String {
    return Self.socket(host: host)
  }

  private static let socketPrefix = "sshr-"
  private static let socketSuffix = ".sock"

  private static func socket(host: String) -> String {
    return Paths.expand("~/.ssh/\(socketPrefix)\(host)\(socketSuffix)")
  }

  /// Returns the tunnels open from here (`sshr <host>`), each with the port it opened on its host, nil when its master
  /// does not say, and the tunnel back here another machine opened (`back`, port 0) when it listens. Blocking: runs ssh
  /// and ps for each.
  public static func openTunnels() -> [SSHTunnel] {
    let directory = Paths.expand("~/.ssh")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    var tunnels: [SSHTunnel] = []
    for name in names.sorted() where name.hasPrefix(socketPrefix) && name.hasSuffix(socketSuffix) {
      let host = String(name.dropFirst(socketPrefix.count).dropLast(socketSuffix.count))
      let check = "ssh -S \(Shell.quote(socket(host: host))) -O check \(Shell.quote(host)) 2>&1"
      guard let output = try? Shell.run("sh", ["-c", check]) else {
        continue
      }
      let pid = masterPID(String(decoding: output, as: UTF8.self))
      let command = pid.flatMap { try? Shell.run("ps", ["-o", "command=", "-p", $0]) }
      tunnels.append(
        SSHTunnel(host: host, port: command.flatMap { remotePort(String(decoding: $0, as: UTF8.self)) }))
    }
    if let saved = try? String(contentsOfFile: backPath, encoding: .utf8),
      let port = saved.split(whereSeparator: \.isWhitespace).first.flatMap({ Int($0) }),
      (try? Shell.run("nc", ["-z", "127.0.0.1", String(port)])) != nil
    {
      tunnels.append(SSHTunnel(host: nil, port: port))
    }
    return tunnels
  }

  /// Returns the pid in what `ssh -O check` prints, e.g. `Master running (pid=123)`.
  static func masterPID(_ check: String) -> String? {
    return check.range(of: #"pid=(\d+)"#, options: .regularExpression).map { String(check[$0].dropFirst(4)) }
  }

  /// Returns the port of the first `-R <port>:…` forward in an ssh command line.
  static func remotePort(_ command: String) -> Int? {
    let words = command.split(whereSeparator: \.isWhitespace).map(String.init)
    guard let index = words.firstIndex(of: "-R"), index + 1 < words.count else {
      return nil
    }
    return words[index + 1].split(separator: ":").first.flatMap { Int($0) }
  }

  private var user: String {
    return ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.userName
  }

  /// Opens the tunnel, asking `prompter` before restarting one already open. Interactive: sudo, the key's passphrase
  /// and the host's password may be asked in the terminal.
  public func open(prompter: Prompter) throws {
    #if os(macOS)
      _ = try Shell.runAttached("sudo", ["systemsetup", "-setremotelogin", "on"], in: Paths.expand("~"))
    #endif
    if succeeds("ssh", ["-S", socket, "-O", "check", host]) {
      guard try prompter.confirm("An sshr tunnel to \(host) is already open. Restart it?", default: false) else {
        info("Kept the tunnel to \(host)")
        return
      }
      _ = succeeds("ssh", ["-S", socket, "-O", "exit", host])
    }
    try checkRemoteLogin()
    let key = SSHHostKey(host: host, options: options)
    try key.ensure(prompter: prompter)
    let connect = key.connectOptions
    try authorize(connect)
    try freePort(connect)
    let opened = try Shell.runAttached(
      "ssh",
      [
        "-f", "-N", "-M", "-S", socket, "-o", "ExitOnForwardFailure=yes", "-o", "ServerAliveInterval=30",
        "-R", "\(port):127.0.0.1:22",
      ] + connect + [host], in: Paths.expand("~"))
    guard opened == 0 else {
      throw Failure(description: "Could not open the tunnel to \(host), is port \(port) free there?")
    }
    caffeinate()
    let back = "ssh -p \(port) \(user)@localhost"
    // Runs on the host: saves the way back for its `ssh back`, then tries it. UseKeychain is Apple only, others
    // ignore it.
    let test =
      "mkdir -p ~/.cache && echo '\(port) \(user)' > ~/.cache/sshr-back;"
      + " ssh -p \(port) -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new"
      + " -o IgnoreUnknown=UseKeychain -o UseKeychain=yes \(user)@localhost true"
    if (try? Shell.runAttached("ssh", ["-S", socket, host, test], in: Paths.expand("~"))) == 0 {
      info("Tunnel open in the background. On \(host): sshr, or \(back)")
    } else {
      warn("Tunnel open, but ssh back from \(host) failed: is its key loaded (/usr/bin/ssh-add --apple-use-keychain)?")
    }
  }

  /// On the host a tunnel was opened to, opens a shell back on the machine it came from: the port and user saved in
  /// `backPath`, else the default port when it listens, as the same user. Returns ssh's exit status.
  public static func back() throws -> Int32 {
    var port = String(defaultPort)
    var user = ProcessInfo.processInfo.environment["USER"] ?? ProcessInfo.processInfo.userName
    if let saved = try? String(contentsOfFile: backPath, encoding: .utf8) {
      let fields = saved.split(whereSeparator: \.isWhitespace).map(String.init)
      if fields.count >= 2 {
        port = fields[0]
        user = fields[1]
      }
    }
    guard (try? Shell.run("nc", ["-z", "127.0.0.1", port])) != nil else {
      throw Failure(description: "No sshr tunnel on port \(port) here. Usage: ssh reverse <host> [--port <n>]")
    }
    FileHandle.standardError.write(Data("Back through the tunnel: ssh -p \(port) \(user)@localhost\n".utf8))
    return try Shell.runAttached(
      "ssh", ["-p", port, "-o", "IgnoreUnknown=UseKeychain", "-o", "UseKeychain=yes", "\(user)@localhost"],
      in: Paths.expand("~"))
  }

  /// Fails when nothing listens on port 22 here, opening the Sharing settings, or when Remote Login is limited to
  /// other users.
  private func checkRemoteLogin() throws {
    guard succeeds("nc", ["-z", "127.0.0.1", "22"]) else {
      #if os(macOS)
        _ = succeeds("open", ["x-apple.systempreferences:com.apple.Sharing-Settings.extension"])
      #endif
      throw Failure(
        description: "Remote Login is off: nothing listens on port 22 here. Turn it on in the Sharing settings.")
    }
    #if os(macOS)
      // Remote Login limited to some users keeps them in this group; the others' passwords are rejected as wrong.
      if succeeds("dscl", [".", "-read", "/Groups/com.apple.access_ssh"]),
        !succeeds("dseditgroup", ["-o", "checkmember", "-m", user, "com.apple.access_ssh"])
      {
        throw Failure(
          description: "Remote Login does not allow \(user): allow them in the Sharing settings (Remote Login).")
      }
    #endif
  }

  /// Adds the host's public keys, its `~/.ssh/id_*.pub`, to `~/.ssh/authorized_keys` here, as `ssh-copy-id` run from
  /// the host would.
  private func authorize(_ connect: [String]) throws {
    let keys: String
    do {
      keys = String(
        decoding: try Shell.run("ssh", connect + [host, "cat ~/.ssh/id_*.pub 2> /dev/null"]), as: UTF8.self)
    } catch {
      throw Failure(description: "Could not read the public keys of \(host): \(error)")
    }
    let lines = keys.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    guard !lines.isEmpty else {
      throw Failure(description: "\(host) has no ~/.ssh/id_*.pub: create one there with ssh-keygen -t ecdsa -b 521")
    }
    let added = try Self.authorize(lines, in: Paths.expand("~/.ssh/authorized_keys"))
    info("Authorized the keys of \(host) here (\(added) new)")
  }

  /// Appends to the `authorized_keys` file at `path` the `keys` it lacks, making it private, and returns how many.
  static func authorize(_ keys: [String], in path: String) throws -> Int {
    let files = FileManager.default
    let directory = (path as NSString).deletingLastPathComponent
    if !files.fileExists(atPath: directory) {
      try files.createDirectory(
        atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    var content = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    let present = Set(content.split(separator: "\n").map(String.init))
    let missing = keys.filter { !present.contains($0) }
    if !missing.isEmpty {
      if !content.isEmpty, !content.hasSuffix("\n") {
        content += "\n"
      }
      content += missing.joined(separator: "\n") + "\n"
    }
    try content.write(toFile: path, atomically: true, encoding: .utf8)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    return missing.count
  }

  /// Kills what listens on the port on the host, usually the sshd of an earlier tunnel that was not closed, saying
  /// what it was. Fails when the port is still taken after it.
  private func freePort(_ connect: [String]) throws {
    let listening = "lsof -nP -iTCP:\(port) -sTCP:LISTEN -t"
    let show = "\(listening) | sort -u | xargs ps -o pid=,command= -p"
    let holders = (try? Shell.run("ssh", connect + [host, show])).map { String(decoding: $0, as: UTF8.self) } ?? ""
    guard !holders.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return
    }
    warn("Port \(port) is taken on \(host), killing:\n\(holders)")
    guard succeeds("ssh", connect + [host, "\(listening) | xargs kill; sleep 1; ! \(listening) > /dev/null"]) else {
      throw Failure(description: "Port \(port) is still taken on \(host)")
    }
  }

  /// Keeps this machine, and the host when it has `caffeinate` (macOS), from idle sleep until the tunnel closes.
  private func caffeinate() {
    #if os(macOS)
      let check = checkOutput()
      if let pid = Self.masterPID(check) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        process.arguments = ["-i", "-w", pid]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil {
          info("This machine stays awake until the tunnel closes (caffeinate -w \(pid))")
        }
      } else {
        warn("Could not find the tunnel's process: this machine may sleep while it is open")
      }
    #endif
    // On the host, through the master, it waits on the sshd of the connection, which ends with the tunnel.
    if succeeds("ssh", ["-S", socket, host, "command -v caffeinate > /dev/null"]),
      succeeds("ssh", ["-S", socket, "-f", host, "exec caffeinate -i -w \"$PPID\""])
    {
      info("\(host) stays awake until the tunnel closes")
    } else {
      warn("\(host) has no caffeinate: it may sleep while the tunnel is open")
    }
  }

  /// Returns what `ssh -O check` prints, on stderr, e.g. `Master running (pid=123)`.
  private func checkOutput() -> String {
    let command = "ssh -S \(Shell.quote(socket)) -O check \(Shell.quote(host)) 2>&1"
    return (try? Shell.run("sh", ["-c", command])).map { String(decoding: $0, as: UTF8.self) } ?? ""
  }

  private func succeeds(_ program: String, _ arguments: [String]) -> Bool {
    return (try? Shell.run(program, arguments)) != nil
  }

  private func info(_ message: String) {
    FileHandle.standardError.write(Data("✓ \(message)\n".utf8))
  }

  private func warn(_ message: String) {
    FileHandle.standardError.write(Data("⚠️ \(message)\n".utf8))
  }
}

/// A reverse tunnel open here: to `host` (`sshr <host>`) on `port` there, or, without a host, the tunnel back here
/// another machine opened, on `port` here.
public struct SSHTunnel: Codable, Equatable, Sendable {
  public var host: String?
  public var port: Int?
  /// Whether the mesh link to the host carries it (its `reversePort`), rather than `sshr <host>`.
  public var mesh: Bool?
  /// Why it could not open, e.g. the port taken there.
  public var failure: String?

  public init(host: String?, port: Int?, mesh: Bool? = nil, failure: String? = nil) {
    self.host = host
    self.port = port
    self.mesh = mesh
    self.failure = failure
  }

  /// One line, e.g. `sshr to jmbp: open on port 2223 there`.
  public var line: String {
    let port = self.port.map { "port \($0)" } ?? "an unknown port"
    guard let host else {
      return "sshr back here: open on \(port), `sshr` goes back"
    }
    let link = mesh == true ? " (mesh link)" : ""
    if let failure {
      return "sshr to \(host): \(port) not open there\(link), \(failure)"
    }
    return "sshr to \(host): open on \(port) there\(link)"
  }
}
