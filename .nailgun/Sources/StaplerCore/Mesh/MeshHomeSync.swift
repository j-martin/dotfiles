import Foundation

/// `mesh sync`: the dotfiles synced on this machine (`git sync`, interactive), then pulled on every other machine
/// (`git sync --pull-only`), whose `post-pull` hooks rebuild nailgun, or `stapler` on Linux, when its sources changed.
public enum MeshHomeSync {
  /// The event each other machine answers by pulling.
  public static let event = "home.sync"
  /// How many of the last lines of the pull a machine replies with.
  static let replyLines = 4

  private static var home: String { Paths.expand("~") }

  /// The git arguments of a sync of the dotfiles, a bare repository with the home directory as work tree.
  static func arguments(_ extra: [String]) -> [String] {
    return ["--git-dir=\(home)/.files.git", "--work-tree=\(home)", "sync"] + extra
  }

  /// Syncs the dotfiles here, in the terminal, returning git's exit status.
  public static func syncHere() throws -> Int32 {
    return try Shell.runAttached("git", arguments([]), in: home)
  }

  /// Pulls the dotfiles here without asking anything, and returns the reply: `ok` or `failed`, then the last lines
  /// of what it printed. Blocks: not on the main thread.
  public static func pull() -> [String] {
    do {
      let output = try Shell.run("env", ["GIT_MERGE_AUTOEDIT=no", "git"] + arguments(["--pull-only"]), in: home)
      return ["ok", lastLines(String(decoding: output, as: UTF8.self))]
    } catch let failure as Shell.Failure {
      return ["failed", lastLines(failure.output)]
    } catch {
      return ["failed", "\(error)"]
    }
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
