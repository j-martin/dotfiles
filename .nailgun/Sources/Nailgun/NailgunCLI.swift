import Foundation
import NailgunCore
import NailgunKit

/// The `gcloud`-style command tree of `nailgun`: a few top-level commands, the rest in groups (`daemon`, `apps`,
/// `snippets`, ...), each with its aliases shown inline, a one-line summary in its parent's listing and its full usage
/// on `--help`. `space` and `machine` keep their own trees (`SpaceCLI`, `MachineCLI`).
enum NailgunCLI {
  typealias Node = CommandTree.Node

  static let tree = CommandTree(
    nodes: [
      Node(
        name: "daemon", aliases: ["d"], summary: "Run the daemon, or drive the running one",
        detail: """
          [--standalone]

          Run the hotkeys, modules, snippets and clipboard history, reading commands on stdin until it closes, unless
          --standalone (what the ca.jmartin.nailgun LaunchAgent runs). Its subcommands drive the running daemon.
          """,
        children: [
          Node(
            name: "send", aliases: ["sn"], summary: "Send a command to the running daemon",
            detail: "<command>\n\nSend a command to the running daemon, e.g. `pick`, or `reload` to reload its config.",
            passThrough: true),
          Node(
            name: "action", aliases: ["a"], summary: "Run a named action of the running daemon",
            detail: "<name> [args...]\n\nRun a named action of the running daemon, e.g. `display.brightness 0.8`.",
            passThrough: true),
          Node(
            name: "sync", aliases: ["sy"], summary: "Sync the dotfiles, then rebuild or reload nailgun",
            detail: """
              [git sync options]

              Sync the dotfiles (`git sync` of ~/.files.git with ~ as work tree, see `git help`), then install the
              tools of the global mise config (`mise install` in ~), rebuild nailgun in the background when the pull
              changed its sources, else reload its config, and check the Spacemacs lock when it changed. `h sync` runs
              it; also `nailgun-core daemon sync`.
              """,
            passThrough: true),
          Node(
            name: "rebuild", aliases: ["rb", "reload", "rl"], summary: "Rebuild, install and restart Nailgun.app",
            detail: """

              Rebuild, sign and install Nailgun.app from its sources (~/.nailgun or NAILGUN_SOURCE), then restart it,
              the daemon showing a Rebuilding… alert until then.
              """),
          Node(
            name: "quit", aliases: ["q"], summary: "Stop the daemon until `daemon start` or the next login",
            detail: "\n\nStop the daemon, unloading its LaunchAgent until `nailgun daemon start` or the next login."),
          Node(
            name: "start", aliases: ["st"], summary: "Start the daemon, loading its LaunchAgent",
            detail: "\n\nStart the daemon, loading its LaunchAgent."),
          Node(
            name: "logs", aliases: ["l"], summary: "Print the last log entries as JSON lines, then follow them",
            detail: """
              [--lines <n>] [--follow]

              Print the last entries of the SQLite log as JSON lines.
              \(LogsCommand.options)
              """,
            passThrough: true),
        ], runnable: true),
      Node(
        name: "mesh", aliases: ["m", "me"],
        summary: "The machines sharing events over ssh, e.g. pausing or syncing the dotfiles",
        detail: "<command>\n\nThe machines sharing events over ssh, see `mesh help`; also `nailgun-core mesh`.",
        passThrough: true),
      Node(
        name: "apps", aliases: ["ap"],
        summary: "Script apps: browsers, Finder, the display, Messages, Home Assistant",
        children: [
          Node(
            name: "browser", aliases: ["br"], summary: "Read and change the tabs of a browser",
            detail: "Safari is scripted as Safari, other browsers as Chromium; each prints JSON.",
            children: [
              leaf("tab", "Print the {title, url} of the active tab", "<app>", aliases: ["t"]),
              leaf(
                "activate-tab", "Activate the app and the first tab whose title has it", "<app> <title>",
                aliases: ["at"]),
              leaf(
                "close-tabs", "Close the tabs matched by {name: {titles, urlPrefixes}}", "<app> <matchers>",
                aliases: ["ct"]),
              leaf(
                "move-tabs", "Close the http(s) tabs not on the hosts, printing their URLs", "<app> <hosts>",
                aliases: ["mt"]),
              leaf(
                "run-js", "Run JavaScript in every tab, printing {count, error}", "<app> <javascript>", aliases: ["js"]),
            ]),
          Node(
            name: "finder", aliases: ["f"], summary: "Read the Finder selection and directory",
            children: [
              leaf("selection", "Print the {title, url} of the first selected file", aliases: ["s"]),
              leaf("folder", "Print the directory of the front window, or the desktop", aliases: ["dir", "d"]),
            ]),
          Node(
            name: "display", aliases: ["di"], summary: "Read or set the brightness",
            children: [
              leaf(
                "brightness", "Print, or set from 0 to 1, the brightness of the main display", "[value]", aliases: ["b"]
              )
            ]),
          Node(
            name: "messages", aliases: ["msg"], summary: "Send iMessages",
            children: [leaf("send", "Send an iMessage", "<recipient> <text>", aliases: ["s"])]),
          leaf(
            "scene", "Turn on a Home Assistant scene, e.g. `scene office_light on`", "<name...>", aliases: ["sc"]),
        ]),
      Node(
        name: "media", aliases: ["md"], summary: "List, pause and resume the media players, here or in the mesh",
        children: [
          leaf(
            "list",
            "Print every app with a media session, playing or paused, and what a resume plays; --mesh on every"
              + " machine of the mesh", "[--output|-o json|yaml] [--mesh|-m]", aliases: ["ls"]),
          leaf(
            "pause", "Pause every player: Music, the Brave tabs, the Now Playing session; --mesh on every machine",
            "[--mesh|-m]", aliases: ["p"]),
          leaf(
            "resume", "Resume what the last pause paused; --mesh on the machine of the mesh that paused last",
            "[--mesh|-m]", aliases: ["r"]),
        ]),
      Node(
        name: "snippets", aliases: ["sp"], summary: "Inspect, format and generate the snippets",
        children: [
          leaf("dump", "Print the flattened snippets as JSON", aliases: ["d"]),
          leaf("check", "Print the invalid snippets, failing when there are any", aliases: ["c"]),
          leaf(
            "fmt", "Format snippet YAML files, those of the config directories by default", "[--check] [files...]",
            aliases: ["f"]),
          leaf(
            "generate", "Generate snippet groups from GitHub and GCP", "-output-dir <dir>",
            options: SnippetsGenerator.options, aliases: ["g"]),
        ]),
      Node(
        name: "reminders", aliases: ["rem"], summary: "Read and change Reminders as JSON",
        detail: "The JSON is read from stdin when given as `-`.",
        children: [
          leaf(
            "lists", "Print the names of the lists, the one used by default first", "[{\"list\": name}]", aliases: ["l"]
          ),
          leaf(
            "fetch", "Print the reminders whose notes start with prefix", "{\"list\": name, \"prefix\": text}",
            aliases: ["f"]),
          leaf("apply", "Apply {list, create, complete, reopen, rename, update}", "<changes>", aliases: ["a"]),
          leaf(
            "tags", "Tag the open reminders of every list with the #words of their title and notes", "",
            aliases: ["t"]),
        ]),
      Node(
        name: "todo", aliases: ["td"],
        summary: "The todos and questions of a Reminders list, Dotfiles or the space's `todos.list` by default",
        children: [
          leaf(
            "list", "Print the open todos, or the questions (those answered with --answered), each `<id>\\t<title>`",
            "[--list|-L <list>] [--questions|--answered] [--output|-o json|yaml] [--all]", aliases: ["ls", "l"]),
          leaf(
            "add", "Add a todo, titled `<type>: <text>`",
            "[--list|-L <list>] [--type <type>] [--notes <text>] [--synchronous] [text...]", aliases: ["a"]),
          leaf(
            "ask", "Add a question for the user to the `<list> - Questions` list, answered on its `Answer:` line",
            "[--list|-L <list>] [--notes <text>] <question>...", aliases: ["q"]),
          leaf(
            "done", "Complete a todo or question, the summary added to its notes",
            "[--list|-L <list>] <id> [--summary <text>]",
            aliases: ["d"]),
          leaf(
            "images",
            "Export the images attached to a todo and print their paths, or add or check the shortcuts nailgun runs",
            "<id> | --install | --check", aliases: ["img"]),
          leaf("types", "Print the types offered, most common first", aliases: ["t"]),
        ]),
      Node(
        name: "sync", aliases: ["sy"], summary: "Sync PRs, mentions and Jira issues to Reminders",
        children: [
          leaf(
            "github-reviews", "Sync PRs to review, mentions and my own PRs to Reminders", "[options]",
            options: GitHubReviewsSync.options, aliases: ["gh"]),
          leaf("jira", "Sync Jira issues to Reminders", "[options]", options: JiraSync.options, aliases: ["j"]),
          leaf(
            "all", "Sync both, then every space (`space sync --all`)", "[-dry-run]", options: SyncAll.options,
            aliases: ["a"]),
        ]),
      Node(
        name: "clipboard", aliases: ["cb"], summary: "Scan and convert the clipboard",
        children: [
          leaf("scan", "Flag the secrets gitleaks finds in the clipboard history (Secrets tab)", aliases: ["s"]),
          leaf(
            "to-csv", "Replace the clipboard table, e.g. Google Sheets cells or Markdown, with CSV", aliases: ["csv"]),
          leaf("to-markdown", "Replace the clipboard rich text, e.g. Google Docs, with Markdown", aliases: ["md"]),
        ]),
      Node(
        name: "dictation", aliases: ["dt"],
        summary: "Fine-tune the dictation model, list its training data, show its input",
        children: [
          leaf(
            "fine-tune", "Fine-tune Parakeet TDT v3 on your dictations and install it", "[options]",
            aliases: ["train"]),
          leaf(
            "import", "Merge other dictation databases, e.g. another machine's or the mesh's, into this one",
            "<database.sqlite>... | [--yes]",
            aliases: ["im"]),
          leaf("input", "Show the input device dictation records from", "[--output|-o json|yaml]", aliases: ["in"]),
          leaf(
            "list", "List the dictations, the training data marked, and their size",
            "[--training] [--output|-o json|yaml]",
            aliases: ["ls"]),
          leaf(
            "vocabulary", "List the words the model is biased toward and the spoken-word replacements",
            "[--output|-o json|yaml]",
            aliases: ["vocab", "v"]),
        ]),
      leaf(
        "open", "Open files in the editor of the `editor` setting",
        "[--editor <name>] <path> [line] [column] | <path>... | <reminder-id|url> | -\n"
          + "       nailgun open [--editor <name>] --find [query...]", options: OpenCommand.options, aliases: ["o"]),
      Node(
        name: "utils", aliases: ["u"],
        summary: "Jobs, activity hours, Secure Input, this machine's env, ssh and secrets",
        children: [
          Node(
            name: "jobs", aliases: ["j"], summary: "List the jobs of nailgun.yaml, or run one",
            detail:
              "[--mesh|-m] [run <name>]\n\nList the jobs of nailgun.yaml with their last and next runs, or run one now;"
              + " --mesh also lists the jobs of the other machines of the mesh, each `<machine>: <job>`.",
            children: [leaf("run", "Run the job now, in the daemon", "<name>", aliases: ["r"])], runnable: true),
          leaf(
            "activity-hours", "Print the unlocked time of each recent day", "[--days <n>] [--file <path,...>]",
            options: ActivityHoursCommand.options, aliases: ["ah"]),
          leaf(
            "secure-input", "Print the app holding Secure Input, which stops snippets from expanding",
            aliases: ["si"]),
          leaf(
            "lock", "Lock the screen; --mesh every Mac of the mesh, the others first", "[--mesh|-m]",
            aliases: ["lk"]),
          leaf(
            "list-app-intents", "List the App Intents Siri and Shortcuts run, with their Siri phrases",
            "[--output|-o json|yaml]", aliases: ["ai"]),
          leaf(
            "machine", "This machine's env (work, personal, ...), see `utils machine help`", "<command>",
            aliases: ["m"]),
          leaf(
            "ssh", "Keys for the hosts and reverse tunnels (sshr), see `utils ssh help`", "<command>",
            aliases: ["sh"]),
          leaf(
            "secrets", "Copy secrets between the keychain and 1Password, store a file as one, see `utils secrets help`",
            "<command>", aliases: ["sec"]),
          leaf(
            "aliases",
            "Print the zsh aliases of every command, e.g. nmsy for nailgun mesh sync, or write them (the shell sources"
              + " them)", "[--write [<file>]]", aliases: ["al"]),
        ]),
      leaf("space", "Project/task spaces in ~/src/spaces, see `space help`", "<command> [options]", aliases: ["s"]),
      leaf("git", "Git workflows, e.g. `git sync`, see `git help`", "<command>", aliases: ["g"]),
    ],
    footer: "Run `nailgun <command|group> --help` (or `nailgun help <path...>`) for details.\n"
      + "A command printing JSON takes `--output json|yaml` (`-o`, `j` and `y` for short), `--json` standing for `--output json`."
  )

  /// Returns the usage of the command or group at `path`, the root's for `[]`.
  static func usage(_ path: [String] = []) -> String {
    return tree.renderUsage(for: path, program: "nailgun") ?? ""
  }

  /// Returns a command that parses its own options, `synopsis`, `summary` and `options` its usage.
  private static func leaf(
    _ name: String, _ summary: String, _ synopsis: String = "", options: String = "", aliases: [String] = []
  ) -> Node {
    let detail = "\(synopsis)\n\n\(summary)." + (options.isEmpty ? "" : "\n\(options)")
    return Node(name: name, aliases: aliases, summary: summary, detail: detail, passThrough: true)
  }
}
