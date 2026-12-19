import Foundation
import NailgunCore

let usage = """
  Usage: nailgun <command> [options]

  Commands:
    daemon [--standalone]                    Run the hotkeys, modules, snippets and clipboard history, reading
                                             commands on stdin until it closes, unless standalone
    send <command>                           Send a command to the daemon, e.g. `send pick`, `send reload` to reload
                                             its config
    reload                                   Rebuild, sign and install Nailgun.app from its sources, then restart it,
                                             the daemon running and showing a Rebuilding… alert until then;
                                             the sources are in ~/.nailgun or NAILGUN_SOURCE
    quit                                     Stop the daemon, unloading its LaunchAgent until `start` or the next login
    start                                    Start the daemon, loading its LaunchAgent
    action <name> [args...]                  Run a named action of the daemon, e.g. `action display.brightness 0.8`
    snippets dump                            Print the flattened snippets as JSON
    snippets check                           Print the invalid snippets, failing when there are any
    snippets fmt [--check] [files...]         Format snippet YAML files, those of the config directories by default
    reminders lists|fetch|apply [json]       Read and change Reminders, see `reminders help`
    todo list|add|ask|done|types             The dotfiles todos and questions, reminders of the Dotfiles list, see
                                             `todo help`
    browser|finder <command>                 Script apps with Apple Events, see `browser help`
    display|messages <command>               Set the brightness and send iMessages, see `display help`
    snippets generate --output-dir <dir>     Generate snippet groups from GitHub and GCP
    sync github-reviews|jira|all [options]   Sync PRs to review, mentions and my own PRs, or Jira issues, to Reminders;
                                             all syncs both, then every space (space sync --all)
    scene <name...>                          Turn on a Home Assistant scene, e.g. `scene office_light on`
    activity-hours [--days <n>]              Print the unlocked time of each recent day
    logs [--lines <n>] [--follow]            Print the last entries of the log as JSON lines, then follow it
    secure-input                             Print the app holding Secure Input, which stops snippets from expanding
    clipboard scan                           Flag the secrets gitleaks finds in the clipboard history (Secrets tab)
    clipboard to-markdown                    Replace the clipboard rich text, e.g. Google Docs or Sheets, with
                                             Markdown
    jobs [run <name>]                        List the jobs of nailgun.yaml, or run one now in the daemon
    open [--editor <name>] <path> [line] [column] | <path>... | -
                                             Open files in the editor of the `editor` setting of nailgun.yaml
    machine env [--write]                    Print this machine's env (work, personal, ...) from the machineEnv
                                             setting, --write caching it for the shell's MISE_ENV, see
                                             `machine help` (alias m)
    space <command> [options]                Project/task spaces in ~/src/spaces, the same commands as `minigun`,
                                             see `space help` (alias s)
    dictation fine-tune [options]            Fine-tune Parakeet TDT v3 on your corrected dictations and install it
                                             for the daemon's dictation, see `dictation --help` (alias dt)
    dictation list [--training] [--json]     List the dictations, the training data marked, and the space they take
                                             (alias ls)
    help                                     Show this help
  """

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

let commandHelp = CommandHelp(
  aliases: [
    "a": "action", "ah": "activity-hours", "br": "browser", "cb": "clipboard", "d": "daemon", "di": "display",
    "dt": "dictation",
    "f": "finder", "j": "jobs", "l": "logs", "m": "machine", "msg": "messages", "o": "open", "q": "quit",
    "rem": "reminders",
    "rl": "reload", "s": "space", "sc": "scene", "si": "secure-input", "sn": "send", "sp": "snippets", "st": "start",
    "sy": "sync", "td": "todo",
  ],
  passThrough: ["send", "action", "open"])

let arguments = commandHelp.expand(Array(CommandLine.arguments.dropFirst()))
if arguments.first != "space", arguments.first != "dictation", let topic = commandHelp.helpTopic(arguments) {
  guard let entries = commandHelp.entries(of: topic, in: usage) else {
    fail("No command \(topic)\n\n" + usage)
  }
  print("Usage: nailgun " + entries.trimmingCharacters(in: .whitespaces))
  exit(0)
}
let configPath = SnippetsConfig.defaultPath

switch arguments.first {
case "space":
  exit(SpaceCLI.run(Array(arguments.dropFirst()), program: "nailgun space"))
case "machine":
  exit(MachineCLI.run(Array(arguments.dropFirst()), program: "nailgun machine"))
case "daemon":
  Daemon.run(configPath: configPath, standalone: arguments.contains("--standalone"))
case "clipboard":
  switch arguments.dropFirst().first {
  case "scan": Daemon.postAction("clipboard.scan")
  case "to-markdown": Daemon.postAction("clipboard.toMarkdown")
  default: fail(usage)
  }
case "send", "action":
  guard arguments.count >= 2 else {
    fail(usage)
  }
  var command: [String: Any] = ["command": arguments[1]]
  if arguments[0] == "action" {
    command = [
      "command": "action", "name": arguments[1],
      "args": arguments.dropFirst(2).map { argument -> Any in Double(argument) ?? argument },
    ]
  }
  Daemon.post(command)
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
case "snippets":
  SnippetsCommand.run(Array(arguments.dropFirst()), configPath: configPath)
case "reminders":
  AppRelaunch.forReminders(arguments)
  RemindersCommand.run(Array(arguments.dropFirst()))
case "todo":
  TodoCommand.run(Array(arguments.dropFirst()))
case "browser", "finder":
  AppsCommand.run(arguments)
case "display", "messages":
  SystemCommand.run(arguments)
case "sync":
  AppRelaunch.forReminders(arguments)
  switch arguments.dropFirst().first {
  case "github-reviews": GitHubReviewsSync.run(Array(arguments.dropFirst(2)))
  case "jira": JiraSync.run(Array(arguments.dropFirst(2)))
  case "all": SyncAll.run(Array(arguments.dropFirst(2)))
  default: fail(usage)
  }
case "scene":
  HomeAssistantCommand.run(Array(arguments.dropFirst()))
case "jobs":
  JobsCommand.run(Array(arguments.dropFirst()))
case "activity-hours":
  ActivityHoursCommand.run(Array(arguments.dropFirst()))
case "logs":
  LogsCommand.run(Array(arguments.dropFirst()))
case "quit", "start":
  LaunchAgentCommand.run(arguments)
case "secure-input":
  SecureInputCommand.run(Array(arguments.dropFirst()))
case "open":
  OpenCommand.run(Array(arguments.dropFirst()))
case "dictation":
  DictationCommand.run(Array(arguments.dropFirst()))
case nil, "help", "--help":
  print(usage + "\n\nAliases: \(commandHelp.listing). `<command> --help` (or `help <command>`) shows one command.")
default:
  fail(usage)
}
