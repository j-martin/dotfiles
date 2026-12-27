import Foundation
import NailgunCore
import NailgunKit
import NailgunSpaces

/// `nailgun utils jobs`: lists the jobs of `nailgun.yaml` with their last and next runs, or runs one now in the daemon.
enum JobsCommand {
  /// Runs the command with its `arguments`, those after `jobs`.
  static func run(_ arguments: [String]) {
    switch arguments.first {
    case nil:
      list()
    case "--mesh" where arguments.count == 1, "-m" where arguments.count == 1:
      list()
      listElsewhere()
    case "run" where arguments.count == 2:
      Daemon.postAction("jobs.run", arguments: [arguments[1]])
    default:
      fail(NailgunCLI.usage(["utils", "jobs"]))
    }
  }

  private static func list() {
    let jobs = Settings().value("jobs", as: [Job].self) ?? []
    guard !jobs.isEmpty else {
      FileHandle.standardError.write(Data("No jobs in \(Settings.publicPath)\n".utf8))
      return
    }
    let lastRuns = JobsModule.loadState()
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    let now = Date()
    for job in jobs {
      let last = lastRuns[job.name]
      let next = job.schedule.next(after: last ?? now, calendar: .current)
      print(
        "\(job.name)\tlast: \(last.map(formatter.string) ?? "never")\tnext: \(next.map(formatter.string) ?? "never")"
      )
    }
  }

  /// Prints the jobs of the other machines of the mesh, each `<machine>: <job>`, as they list them (`jobs.list`).
  private static func listElsewhere() {
    do {
      let replies = try Spinner.loading("the jobs of the mesh") {
        try MeshCLI.request("jobs.list", socketPath: MeshSettings.socketPath, timeout: 5)
      }
      for reply in replies.sorted(by: { $0.from < $1.from }) {
        for job in reply.arguments ?? [] {
          print("\(reply.from): \(job)")
        }
      }
    } catch {
      FileHandle.standardError.write(Data("Could not ask the mesh: \(error)\n".utf8))
    }
  }
}
