// Writes snippet groups, one JSON file each, loaded from the output directory by `nailgun daemon`:
//   - coworkers-github-<organization>.yaml and coworkers-email-<organization>.yaml, the members of each organization
//     of the authenticated user, see GitHubCoworkers.swift.
//   - github-repositories-<organization>.yaml, the repositories of each organization of the authenticated user, see GitHubRepositories.swift.
//   - github-teams-<organization>.yaml, the teams of each organization of the authenticated user, see GitHubTeams.swift.
//   - gcp-organizations.yaml, gcp-billing-accounts.yaml and gcp-projects-<organization>.yaml, the GCP organizations
//     and billing accounts visible to gcloud, and the projects of each organization, see GCPProjects.swift.
//   - gcp-regions.yaml and gcp-zones.yaml, the GCP regions and zones of Canada and the US, see GCPZones.swift.
//   - gcp-dns-records.yaml, the Cloud DNS records of the projects with dns in their ID or name, see GCPDNS.swift.
//
// Each source is optional and generated concurrently, a failing one does not prevent writing the others.

import Foundation
import NailgunCore
import NailgunKit

/// `nailgun snippets generate`.
enum SnippetsGenerator {
  /// The options of `nailgun snippets generate`, shown by its `--help`.
  static let options = """
      -output-dir string
        \tDirectory of the JSON files to write (required)
    """

  /// Runs the generator with `arguments`, exiting with 2 on invalid arguments and 1 when a source fails.
  static func run(_ arguments: [String]) {
    let options: Options
    do {
      options = try Options(arguments)
    } catch {
      fail("\(error)\n\n" + NailgunCLI.usage(["snippets", "generate"]), code: 2)
    }
    let outputDir = options.value("output-dir")
    if outputDir.isEmpty {
      fail(NailgunCLI.usage(["snippets", "generate"]), code: 2)
    }
    let github = GitHubClient.hasToken
    let gcp = Shell.has("gcloud")
    if !github && !gcp {
      output("No snippet sources available; skipping")
      return
    }
    let context = GeneratorContext(
      directory: outputDir, runner: { try Shell.run($0, $1) },
      github: github ? (try? GitHubClient.api()).map(GitHubSource.live) : nil, output: { output($0) })
    var sources: [(String, (GeneratorContext) throws -> Void)] = []
    if github {
      sources += [
        ("github", GitHubCoworkers.generate), ("github-repositories", GitHubRepositories.generate),
        ("github-teams", GitHubTeams.generate),
      ]
    }
    if gcp {
      sources += [("gcp", GCPProjects.generate), ("gcp-zones", GCPZones.generate), ("gcp-dns", GCPDNS.generate)]
    }
    let failures = Concurrent.Locked<[Int]>([])
    let group = DispatchGroup()
    for (index, (source, generate)) in sources.enumerated() {
      group.enter()
      Thread {
        do {
          try generate(context)
        } catch {
          log("\(source): \(error)")
          failures.withLock { $0.append(index) }
        }
        group.leave()
      }.start()
    }
    group.wait()
    let failed = failures.withLock { $0 }
    if !failed.isEmpty {
      fail("failed: " + failed.map { sources[$0].0 }.joined(separator: ", "))
    }
  }

  /// Prints `line` to stdout unbuffered, like Go's `fmt.Println`, so it is ordered with the log lines on stderr.
  static func output(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
  }
}
