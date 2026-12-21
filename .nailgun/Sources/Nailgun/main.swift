import Foundation
import NailgunCore

/// Prints `message` to stderr and exits with `code`.
func fail(_ message: String, code: Int32 = 1) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(code)
}

/// Returns the value of `--<name>` in `arguments`, removing both, or nil when missing.
func takeOption(_ name: String, from arguments: inout [String]) -> String? {
  guard let index = arguments.firstIndex(of: "--" + name) else {
    return nil
  }
  guard index + 1 < arguments.count else {
    fail("--\(name) needs a value")
  }
  let value = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
  return value
}

/// Returns the usage of the command or group at `path`, the root's for `[]`.
func usage(_ path: [String] = []) -> String {
  return NailgunCLI.tree.renderUsage(for: path, program: "nailgun") ?? ""
}

let arguments = NailgunCLI.tree.expand(Array(CommandLine.arguments.dropFirst()))
// `space`, `git`, `daemon mesh`, `utils machine` and `utils ssh` show their own trees' help.
if arguments.first != "space", arguments.first != "git", Array(arguments.prefix(2)) != ["daemon", "mesh"],
  !["machine", "ssh"].contains(where: { Array(arguments.prefix(2)) == ["utils", $0] }),
  let path = NailgunCLI.tree.helpPath(arguments)
{
  guard NailgunCLI.tree.node(at: path) != nil || path.isEmpty else {
    fail("No command \(path.joined(separator: " "))\n\n" + usage())
  }
  print(usage(path))
  exit(0)
}
let configPath = SnippetsConfig.defaultPath

/// Runs the `daemon` subcommand in `arguments`, those after `daemon`.
func runDaemonCommand(_ arguments: [String]) {
  switch arguments.first {
  case nil, "--standalone":
    Daemon.run(configPath: configPath, standalone: arguments.contains("--standalone"))
  case "send", "action":
    guard arguments.count >= 2 else {
      fail(usage(["daemon", arguments[0]]))
    }
    var command: [String: Any] = ["command": arguments[1]]
    if arguments[0] == "action" {
      command = [
        "command": "action", "name": arguments[1],
        "args": arguments.dropFirst(2).map { argument -> Any in Double(argument) ?? argument },
      ]
    }
    Daemon.post(command)
  case "sync":
    exit(GitCLI.homeSync(Array(arguments.dropFirst()), program: "nailgun daemon sync"))
  case "mesh":
    exit(MeshCLI.run(Array(arguments.dropFirst()), program: "nailgun daemon mesh"))
  case "reload":
    let source =
      ProcessInfo.processInfo.environment["NAILGUN_SOURCE"]
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nailgun").path
    guard FileManager.default.fileExists(atPath: source + "/Package.swift") else {
      fail("No nailgun sources in \(source), set NAILGUN_SOURCE")
    }
    Daemon.postAction("rebuilding")
    do {
      let status = try Shell.runAttached("mise", ["run", "--force", "build"], in: source)
      if status != 0 {
        Daemon.postAction("rebuildFailed")
      }
      exit(status)
    } catch {
      Daemon.postAction("rebuildFailed")
      fail("\(error)")
    }
  case "quit", "start":
    LaunchAgentCommand.run(arguments)
  case "logs":
    LogsCommand.run(Array(arguments.dropFirst()))
  default:
    fail(usage(["daemon"]))
  }
}

/// Runs the `utils` subcommand in `arguments`, those after `utils`.
func runUtilsCommand(_ arguments: [String]) {
  let rest = Array(arguments.dropFirst())
  switch arguments.first {
  case "jobs": JobsCommand.run(rest)
  case "activity-hours": ActivityHoursCommand.run(rest)
  case "secure-input": SecureInputCommand.run(rest)
  case "machine": exit(MachineCLI.run(rest, program: "nailgun utils machine"))
  case "ssh": exit(SSHCLI.run(rest, program: "nailgun utils ssh"))
  default: fail(usage(["utils"]))
  }
}

/// Runs the `apps` subcommand in `arguments`, those after `apps`.
func runAppsCommand(_ arguments: [String]) {
  switch arguments.first {
  case "browser", "finder":
    AppsCommand.run(arguments)
  case "display", "messages":
    SystemCommand.run(arguments)
  case "media":
    MediaCommand.run(Array(arguments.dropFirst()))
  case "scene":
    HomeAssistantCommand.run(Array(arguments.dropFirst()))
  default:
    fail(usage(["apps"]))
  }
}

switch arguments.first {
case "git":
  exit(GitCLI.run(Array(arguments.dropFirst()), program: "nailgun git"))
case "space":
  exit(SpaceCLI.run(Array(arguments.dropFirst()), program: "nailgun space"))
case "utils":
  runUtilsCommand(Array(arguments.dropFirst()))
case "daemon":
  runDaemonCommand(Array(arguments.dropFirst()))
case "apps":
  runAppsCommand(Array(arguments.dropFirst()))
case "clipboard":
  switch arguments.dropFirst().first {
  case "scan": Daemon.postAction("clipboard.scan")
  case "to-csv": Daemon.postAction("clipboard.toCSV")
  case "to-markdown": Daemon.postAction("clipboard.toMarkdown")
  default: fail(usage(["clipboard"]))
  }
case "snippets":
  SnippetsCommand.run(Array(arguments.dropFirst()), configPath: configPath)
case "reminders":
  AppRelaunch.forReminders(arguments)
  RemindersCommand.run(Array(arguments.dropFirst()))
case "todo":
  TodoCommand.run(Array(arguments.dropFirst()))
case "sync":
  AppRelaunch.forReminders(arguments)
  switch arguments.dropFirst().first {
  case "github-reviews": GitHubReviewsSync.run(Array(arguments.dropFirst(2)))
  case "jira": JiraSync.run(Array(arguments.dropFirst(2)))
  case "all": SyncAll.run(Array(arguments.dropFirst(2)))
  default: fail(usage(["sync"]))
  }
case "open":
  OpenCommand.run(Array(arguments.dropFirst()))
case "dictation":
  DictationCommand.run(Array(arguments.dropFirst()))
case nil:
  print(usage())
default:
  fail(usage())
}
