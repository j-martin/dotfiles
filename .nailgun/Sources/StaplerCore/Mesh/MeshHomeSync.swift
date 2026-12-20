import Foundation

/// `mesh sync`: the dotfiles synced on this machine (`git sync`, interactive), then pulled on every other machine
/// (`git sync --pull-only`), whose `post-pull` hooks rebuild nailgun, or `stapler` on Linux, when its sources changed.
public enum MeshHomeSync {
  /// The event each other machine answers by pulling.
  public static let event = "home.sync"
  /// How many of the last lines of the pull a machine replies with.
  static let replyLines = 4

  private static var home: String { Paths.expand("~") }

  /// Syncs the dotfiles here, in the terminal, returning its exit status.
  public static func syncHere() -> Int32 {
    return GitCLI.sync(
      GitSync(
        options: GitSync.Options(), console: .terminal, directory: home, environment: GitSync.homeEnvironment))
  }

  /// Pulls the dotfiles here without asking anything, and returns the reply: `ok` or `failed`, then the last lines
  /// of what it printed. Blocks: not on the main thread.
  public static func pull() -> [String] {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-sync-\(UUID().uuidString).log")
    let output = open(log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    let input = open("/dev/null", O_RDONLY)
    defer {
      close(input)
      try? FileManager.default.removeItem(at: log)
    }
    guard output >= 0, input >= 0 else {
      close(output)
      return ["failed", "Could not open \(log.path): \(String(cString: strerror(errno)))"]
    }
    var options = GitSync.Options()
    options.pullOnly = true
    let sync = GitSync(
      options: options, console: GitConsole(input: input, output: output, prompter: nil), directory: home,
      environment: GitSync.homeEnvironment)
    var status = "ok"
    var reason = ""
    do {
      try sync.run()
    } catch {
      status = "failed"
      reason = "\(error)"
    }
    close(output)
    let printed = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    return [status, lastLines(printed + "\n" + reason)]
  }

  /// Answers the event: pulls on a background queue, then replies.
  public static func handle(reply: @escaping ([String]) -> Void) {
    DispatchQueue.global(qos: .utility).async {
      reply(pull())
    }
  }

  static func lastLines(_ text: String) -> String {
    let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    return lines.suffix(replyLines).joined(separator: "\n")
  }
}
