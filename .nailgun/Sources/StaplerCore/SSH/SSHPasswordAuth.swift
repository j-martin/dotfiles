import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// Allows ssh password logins on this Mac for a while, e.g. for a new device to install its key, then goes back to
/// keys only: `daemon mesh allow-password`, as `_ssh_allow_password` (`~/.config/shell/functions/ssh`) does.
public enum SSHPasswordAuth {
  /// The override sshd reads first (see `~/.config/ssh/sshd_config`), in /var/run, which macOS wipes at boot, so
  /// password logins never survive a reboot.
  public static let overridePath = "/var/run/sshd-allow-password-temporarily.conf"
  /// Where the keys-only configuration of `~/.config/ssh/sshd_config` is installed.
  public static let keysOnlyPath = "/etc/ssh/sshd_config.d/000-keys-only.conf"
  /// The minutes password logins stay allowed by default.
  public static let defaultMinutes = 10
  /// The override allowing password logins.
  public static let override = """
    PasswordAuthentication yes
    KbdInteractiveAuthentication yes
    AuthenticationMethods any

    """

  /// Returns the minutes of `arguments`, its only one, `defaultMinutes` without; nil when it is not a positive number.
  public static func minutes(_ arguments: [String]) -> Int? {
    guard let first = arguments.first else {
      return defaultMinutes
    }
    guard arguments.count == 1, let minutes = Int(first), minutes > 0 else {
      return nil
    }
    return minutes
  }

  /// Returns the sudo commands going back to keys only: the override removed, the keys-only configuration of `home`
  /// installed, then sshd's configuration checked.
  public static func keysOnlyCommands(home: String) -> [[String]] {
    return [
      ["rm", "-f", overridePath],
      ["install", "-m", "0644", home + "/.config/ssh/sshd_config", keysOnlyPath],
      ["sshd", "-t"],
    ]
  }

  /// Allows password logins for `minutes`, or until Enter, ⌃C or the terminal closes, asking for sudo in the
  /// terminal, then goes back to keys only, whatever happened. Prints to stderr.
  public static func allow(minutes: Int, home: String = NSHomeDirectory()) throws {
    guard try sudo(["--validate"]) == 0 else {
      throw Failure(description: "sudo refused")
    }
    let keepalive = KeepAlive()
    defer { keepalive.stop() }
    try keysOnly(home: home)
    defer { try? keysOnly(home: home) }
    try Shell.run("sudo", ["--non-interactive", "tee", overridePath], input: Data(override.utf8))
    try Shell.run("sudo", ["--non-interactive", "sshd", "-t"])
    FileHandle.standardError.write(
      Data("Password logins allowed for \(minutes) min. Press Enter or ⌃C to go back to keys only.\n".utf8))
    waitForEnterOrSignal(seconds: minutes * 60)
  }

  struct Failure: Error, CustomStringConvertible {
    var description: String
  }

  private static func keysOnly(home: String) throws {
    for command in keysOnlyCommands(home: home) {
      try Shell.run("sudo", ["--non-interactive"] + command)
    }
    FileHandle.standardError.write(Data("Password logins off: ssh keys only.\n".utf8))
  }

  /// Runs sudo with `arguments` in the terminal, so it can ask for the password.
  private static func sudo(_ arguments: [String]) throws -> Int32 {
    return try Shell.runAttached("sudo", arguments, in: FileManager.default.currentDirectoryPath)
  }

  /// Waits `seconds`, or until a line is read on stdin or ⌃C, the terminal closing or a kill.
  private static func waitForEnterOrSignal(seconds: Int) {
    let done = DispatchSemaphore(value: 0)
    var sources: [DispatchSourceSignal] = []
    for number in [SIGINT, SIGTERM, SIGHUP] {
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { done.signal() }
      source.resume()
      sources.append(source)
    }
    Thread.detachNewThread {
      _ = readLine()
      done.signal()
    }
    _ = done.wait(timeout: .now() + .seconds(seconds))
    for source in sources {
      source.cancel()
    }
  }

  /// Refreshes the sudo timestamp every minute, so going back to keys only does not ask again.
  private final class KeepAlive: @unchecked Sendable {
    private let timer = DispatchSource.makeTimerSource(queue: .global())

    init() {
      timer.schedule(deadline: .now() + 60, repeating: 60)
      timer.setEventHandler { _ = try? Shell.capture("sudo", ["--non-interactive", "--validate"]) }
      timer.resume()
    }

    func stop() {
      timer.cancel()
    }
  }
}
