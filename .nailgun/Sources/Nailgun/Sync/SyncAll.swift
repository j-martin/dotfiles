import Foundation
import NailgunFoundation
import NailgunKit

/// `nailgun sync all`: the GitHub reviews, then the Jira issues, to their Reminders lists, then every space, each
/// one run even when one before failed.
enum SyncAll {
  static let usage = """
    Usage: nailgun sync all [-dry-run]
      -dry-run
        \tprint the Reminders changes without applying them (also with the remindersDryRun setting); the spaces are
        \tstill synced
    """

  /// Runs every sync with `arguments`, exiting with 1 when one failed and 2 on an unknown option.
  static func run(_ arguments: [String]) {
    if arguments.contains(where: { ["-h", "-help", "--h", "--help"].contains($0) }) {
      FileHandle.standardError.write(Data((usage + "\n").utf8))
      exit(0)
    }
    if let unknown = arguments.first(where: { $0 != "-dry-run" }) {
      FileHandle.standardError.write(Data("flag provided but not defined: \(unknown)\n\(usage)\n".utf8))
      exit(2)
    }
    var failed: [String] = []
    let steps: [(String, () throws -> Void)] = [
      ("github-reviews", { try GitHubReviewsSync.sync(arguments) }),
      ("jira", { try JiraSync.sync(arguments) }),
      (
        "spaces",
        {
          let status = SpaceCLI.run(["sync", "--all"], program: "nailgun space")
          if status != 0 {
            throw GitHubReviewsSync.SyncFailure(message: "space sync --all exited with \(status)")
          }
        }
      ),
    ]
    for (name, step) in steps {
      log("sync \(name)")
      do {
        try step()
      } catch {
        log("sync \(name) failed: \(error)")
        failed.append(name)
      }
    }
    if !failed.isEmpty {
      log("failed: " + failed.joined(separator: ", "))
      exit(1)
    }
  }
}
