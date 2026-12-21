import Foundation
import NailgunCore
import NailgunKit
import NailgunSpaces

/// `nailgun utils jobs`: lists the jobs of `nailgun.yaml` with their last and next runs, or runs one now in the daemon.
enum JobsCommand {
  static let usage = """
    Usage: nailgun utils jobs [run <name>]
      Without arguments, lists the jobs with their last and next runs
      run  Runs the job now, in the daemon
    """

  /// Runs the command with its `arguments`, those after `jobs`.
  static func run(_ arguments: [String]) {
    switch arguments.first {
    case nil:
      list()
    case "run" where arguments.count == 2:
      Daemon.postAction("jobs.run", arguments: [arguments[1]])
    default:
      fail(usage)
    }
  }

  private static func list() {
    let jobs = Settings().value("jobs", as: [Job].self) ?? []
    guard !jobs.isEmpty else {
      print("No jobs in \(Settings.publicPath)")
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
}
