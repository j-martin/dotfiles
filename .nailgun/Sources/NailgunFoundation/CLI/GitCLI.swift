import Foundation

/// `git <command>`: git workflows, the same in `nailgun` and `nailgun-core`.
public enum GitCLI {
  /// Runs `arguments` (without `git`), printing to stdout and stderr; returns the exit status.
  public static func run(_ arguments: [String], program: String) -> Int32 {
    let arguments = commandTree.expand(arguments)
    switch commandTree.dispatch(arguments, program: program) {
    case .help(let text, let status):
      print(text)
      return status
    case .unknown(let text):
      FileHandle.standardError.write(Data((text + "\n").utf8))
      return 1
    case .run:
      break
    }
    let command = arguments.first
    switch command {
    case "sync":
      do {
        let options = try syncOptions(Array(arguments.dropFirst()))
        return sync(GitSync(options: options, console: .terminal))
      } catch {
        return banner("\(error)")
      }
    case "leaks":
      do {
        let options = try syncOptions(Array(arguments.dropFirst()))
        return try GitSync(options: options, console: .terminal).gitleaks() ? 0 : 1
      } catch {
        return banner("\(error)")
      }
    default:
      return 1
    }
  }

  /// Runs `daemon sync [git sync options]`: `git sync` of the dotfiles, then what the pull calls for (`HomeSync`).
  public static func homeSync(_ arguments: [String], program: String) -> Int32 {
    if arguments.contains("--help") || arguments.contains("-h") {
      print(
        """
        Usage: \(program) [git sync options]

        Sync the dotfiles (`git sync` of ~/.files.git with ~ as work tree, see `git help`), then install the tools
        of the global mise config (`mise install` in ~), rebuild nailgun in the background when the pull changed its
        sources (nailgun-core and its nailgun-core-mesh service on Linux), else reload its config, and check the Spacemacs lock
        when it changed. `h sync` runs it.
        """)
      return 0
    }
    do {
      return sync(HomeSync.sync(options: try syncOptions(arguments), console: .terminal))
    } catch {
      return banner("\(error)")
    }
  }

  /// Runs `sync`, showing why it stopped in a red banner, the last thing on screen below the long diffs; returns its exit
  /// status.
  public static func sync(_ sync: GitSync) -> Int32 {
    return syncReporting(sync).status
  }

  /// Runs `sync` like `sync(_:)`, and returns its exit status and whether it pushed.
  public static func syncReporting(_ sync: GitSync) -> (status: Int32, pushed: Bool) {
    do {
      return (0, try sync.run())
    } catch {
      return (banner(reason(error)), false)
    }
  }

  /// Returns why a sync stopped on `error`.
  public static func reason(_ error: Error) -> String {
    switch error {
    case let failure as GitFailure: return failure.description
    case let failure as Shell.Failure: return "\(failure.command) failed (\(failure.status)): \(failure.output)"
    default: return "The sync failed: \(error)"
    }
  }

  /// Returns the options of `git sync` in `arguments`, failing on one it does not know.
  static func syncOptions(_ arguments: [String]) throws -> GitSync.Options {
    var options = GitSync.Options()
    var rest = arguments[...]
    while let argument = rest.popFirst() {
      switch argument {
      case "--no-pull": options.pull = false
      case "--pull-only": options.pullOnly = true
      case "--base":
        guard let base = rest.popFirst() else {
          throw GitFailure("No commit after --base.")
        }
        options.base = base
      case "--leak-check":
        guard let reviewer = rest.popFirst() else {
          throw GitFailure("No reviewer after --leak-check: ollama, claude, copilot or opencode.")
        }
        options.leakCheck = reviewer
      case "--from-part":
        guard let part = rest.popFirst().flatMap(Int.init), part >= 1 else {
          throw GitFailure("Not a part number after --from-part.")
        }
        options.fromPart = part
      default:
        throw GitFailure(
          "Unknown argument: \(argument) (--no-pull, --pull-only, --base <commit>, --leak-check <reviewer>, "
            + "--from-part <n>).")
      }
    }
    return options
  }

  /// Shows `message` in the red banner of a failed sync, and returns its exit status.
  @discardableResult
  public static func banner(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\n\u{1b}[1;31m!!! git sync FAILED !!!\n\(message)\u{1b}[0m\n".utf8))
    return 1
  }

  /// Shows `message` in yellow, a warning that does not fail the sync, e.g. a machine without dotfiles skipped.
  public static func warning(_ message: String) {
    FileHandle.standardError.write(Data("\u{1b}[1;33m⚠️ \(message)\u{1b}[0m\n".utf8))
  }
}

extension GitCLI {
  /// The `git` commands, their aliases, summaries and `--help`, as `space`'s.
  public static let commandTree = CommandTree(
    nodes: [
      .init(
        name: "sync", aliases: ["sy"], summary: "Commit, pull, check the unpushed changes for secrets, then push",
        detail: """
          [options]

          Commit the paths of .git-sync-autocommit, pull, then check the unpushed changes for secrets and machine
          specific content (gitleaks, then the `$AGENT`'s LLM check) and push once confirmed, running the hooks of
          .git-sync-hooks/<pre-sync|post-pull>/; `git sync` runs it.

            --no-pull               Skip the pull and its hooks, e.g. to push a rewritten history: a branch that
                                    diverged from its upstream is force-pushed (--force-with-lease) once confirmed
            --pull-only             Stop after the pull and its hooks, asking nothing, e.g. for `mesh sync`
            --base <commit>         Compare from that commit instead of the upstream: the commits listed, the diffs
                                    and the checks
            --leak-check <reviewer> Only run the LLM leak check of ollama, claude, copilot or opencode
            --from-part <n>         Start the leak check at that part of the diff, e.g. after a failure
          """, passThrough: true),
      .init(
        name: "leaks", aliases: ["lk"], summary: "Check the changes not pushed yet for secrets with gitleaks",
        detail: """
          [--base <commit>]

          Check the changes not pushed yet, committed or not, and their commit messages, for secrets with gitleaks,
          as `sync` does first, asking nothing; fails on a finding, e.g. for a lint.
          """, passThrough: true),
    ],
    footer: "Run in the repository; a bare one with its work tree elsewhere through `git --git-dir --work-tree sync`.")
}
