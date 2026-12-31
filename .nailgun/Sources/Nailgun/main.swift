import Foundation
import NailgunCore
import NailgunKit
import NailgunReminders

/// Returns the usage of the command or group at `path`, the root's for `[]`.
func usage(_ path: [String] = []) -> String {
  return NailgunCLI.usage(path)
}

// `space`, `git`, `mesh`, `utils machine` and `utils ssh` show their own trees' help, `help <path...>` included;
// `daemon mesh` is `mesh`'s former place, kept for the links and units still running it.
let delegated = [
  ["space"], ["git"], ["mesh"], ["daemon", "mesh"], ["utils", "machine"], ["utils", "ssh"], ["utils", "secrets"],
]
let arguments = CommandTree.delegatingHelp(
  NailgunCLI.tree.expand(OutputFormat.extractOrExit(Array(CommandLine.arguments.dropFirst()))), to: delegated)
if !delegated.contains(where: { arguments.starts(with: $0) }), let path = NailgunCLI.tree.helpPath(arguments) {
  guard NailgunCLI.tree.node(at: path) != nil || path.isEmpty else {
    fail("No command \(path.joined(separator: " "))\n\n" + usage())
  }
  print(usage(path))
  exit(0)
}
if !delegated.contains(where: { arguments.starts(with: $0) }),
  let (group, word) = NailgunCLI.tree.unknownCommand(arguments)
{
  fail("No command \((group + [word]).joined(separator: " "))\n\n" + usage(group))
}
let configPath = SnippetsConfig.defaultPath

/// Runs the `mesh` subcommand in `arguments`, those after `mesh`.
func runMeshCommand(_ arguments: [String]) -> Never {
  exit(
    MeshCLI.run(
      arguments, program: "nailgun mesh", copy: { Pasteboard.write($0, record: false) },
      switched: { Daemon.postAction($0 ? "mesh.stop" : "mesh.start") },
      daemon: { Daemon.postAction($0, arguments: $1) }))
}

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
  case "mesh", "m", "me":
    runMeshCommand(Array(arguments.dropFirst()))
  case "rebuild":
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
/// `nailgun utils lock [--mesh|-m]`: locks the screen, with `--mesh` the other Macs of the mesh first.
func lockScreen(_ arguments: [String]) {
  guard arguments.allSatisfy({ ["--mesh", "-m"].contains($0) }) else {
    fail(usage(["utils", "lock"]))
  }
  if !arguments.isEmpty {
    do {
      try MeshCLI.send(ScreenLock.action, arguments: [])
    } catch {
      FileHandle.standardError.write(Data("Could not reach the mesh: \(error)\n".utf8))
    }
  }
  do {
    try ScreenLock.lock()
  } catch {
    fail("\(error)")
  }
}

func runUtilsCommand(_ arguments: [String]) {
  let rest = Array(arguments.dropFirst())
  switch arguments.first {
  case "jobs": JobsCommand.run(rest)
  case "activity-hours": ActivityHoursCommand.run(rest)
  case "secure-input": SecureInputCommand.run(rest)
  case "lock": lockScreen(rest)
  case "list-app-intents": AppIntentsCommand.run(rest)
  case "machine": exit(MachineCLI.run(rest, program: "nailgun utils machine"))
  case "ssh": exit(SSHCLI.run(rest, program: "nailgun utils ssh"))
  case "secrets": exit(SecretsCommand.run(rest))
  case "aliases": printAliases(rest)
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
case "mesh":
  runMeshCommand(Array(arguments.dropFirst()))
case "apps":
  runAppsCommand(Array(arguments.dropFirst()))
case "media":
  MediaCommand.run(Array(arguments.dropFirst()))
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

/// Prints the zsh aliases of every command (`CommandAliases`), or writes them to the file after `--write`.
func printAliases(_ arguments: [String]) {
  let tree = CommandAliases.grafted(
    NailgunCLI.tree,
    [
      ["space"]: SpaceCLI.commandTree, ["mesh"]: MeshCLI.commandTree, ["git"]: GitCLI.commandTree,
      ["utils", "ssh"]: SSHCLI.commandTree, ["utils", "machine"]: MachineCLI.commandTree,
      ["utils", "secrets"]: SecretsCommand.commandTree,
    ])
  let script = CommandAliases.zsh(CommandAliases.aliases(tree, prefix: "n", program: "nailgun"))
  for problem in FlagShorts.problems(tree, program: "nailgun") {
    FileHandle.standardError.write(Data("⚠️ \(problem)\n".utf8))
  }
  guard arguments.first == "--write" else {
    print(script, terminator: "")
    return
  }
  let path = arguments.count > 1 ? Paths.expand(arguments[1]) : Paths.expand("~/.local/share/nailgun/aliases.zsh")
  do {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try script.write(toFile: path, atomically: true, encoding: .utf8)
  } catch {
    fail("Could not write \(path): \(error)")
  }
}
