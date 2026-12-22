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
          --standalone (what the dev.nailgun LaunchAgent runs). Its subcommands drive the running daemon.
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
            name: "mesh", aliases: ["me"],
            summary: "The machines sharing events over ssh, e.g. pausing or syncing the dotfiles",
            detail:
              "<command>\n\nThe machines sharing events over ssh, see `daemon mesh help`; also `nailgun-core daemon mesh`.",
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
                --lines   Number of entries to print, 50 by default
                --follow  Keep printing the new entries, checking every second
              """,
            passThrough: true),
        ], runnable: true),
      Node(
        name: "apps", aliases: ["ap"],
        summary: "Script apps: browsers, Finder, the display, media, Messages, Home Assistant",
        children: [
          Node(
            name: "browser", aliases: ["br"], summary: "Read and change the tabs of a browser",
            detail: "Safari is scripted as Safari, other browsers as Chromium; each prints JSON.",
            children: [
              leaf("tab", "Print the {title, url} of the active tab", "<app>"),
              leaf("activate-tab", "Activate the app and the first tab whose title has it", "<app> <title>"),
              leaf("close-tabs", "Close the tabs matched by {name: {titles, urlPrefixes}}", "<app> <matchers>"),
              leaf("move-tabs", "Close the http(s) tabs not on the hosts, printing their URLs", "<app> <hosts>"),
              leaf("run-js", "Run JavaScript in every tab, printing {count, error}", "<app> <javascript>"),
            ]),
          Node(
            name: "finder", aliases: ["f"], summary: "Read the Finder selection and directory",
            children: [
              leaf("selection", "Print the {title, url} of the first selected file"),
              leaf("folder", "Print the directory of the front window, or the desktop"),
            ]),
          Node(
            name: "display", aliases: ["di"], summary: "Read or set the brightness",
            children: [
              leaf("brightness", "Print, or set from 0 to 1, the brightness of the main display", "[value]")
            ]),
          Node(
            name: "media", aliases: ["me"], summary: "Read the media sessions of the Mac",
            children: [
              leaf(
                "list", "Print every app with a media session, playing or paused, with its title", "[--json]",
                aliases: ["ls"])
            ]),
          Node(
            name: "messages", aliases: ["msg"], summary: "Send iMessages",
            children: [leaf("send", "Send an iMessage", "<recipient> <text>")]),
          leaf(
            "scene", "Turn on a Home Assistant scene, e.g. `scene office_light on`", "<name...>", aliases: ["sc"]),
        ]),
      Node(
        name: "snippets", aliases: ["sp"], summary: "Inspect, format and generate the snippets",
        children: [
          leaf("dump", "Print the flattened snippets as JSON"),
          leaf("check", "Print the invalid snippets, failing when there are any"),
          leaf("fmt", "Format snippet YAML files, those of the config directories by default", "[--check] [files...]"),
          leaf("generate", "Generate snippet groups from GitHub and GCP", "--output-dir <dir>"),
        ]),
      Node(
        name: "reminders", aliases: ["rem"], summary: "Read and change Reminders as JSON",
        detail: "The JSON is read from stdin when given as `-`.",
        children: [
          leaf("lists", "Print the names of the lists, the one used by default first", "[{\"list\": name}]"),
          leaf("fetch", "Print the reminders whose notes start with prefix", "{\"list\": name, \"prefix\": text}"),
          leaf("apply", "Apply {list, create, complete, reopen, rename, update}", "<changes>"),
        ]),
      Node(
        name: "todo", aliases: ["td"], summary: "The dotfiles todos and questions, reminders of the Dotfiles list",
        children: [
          leaf(
            "list", "Print the open todos, or the questions, each `<id>\\t<title>`", "[--questions] [--json] [--all]",
            aliases: ["ls"]),
          leaf(
            "add", "Add a todo, titled `<type>: <text>`", "[--type <type>] [--notes <text>] [--synchronous] [text...]"),
          leaf(
            "ask", "Add a question for the user to the `Dotfiles - Questions` list", "[--notes <text>] <question>..."),
          leaf("done", "Complete a todo or question, the summary added to its notes", "<id> [--summary <text>]"),
          leaf(
            "images",
            "Export the images attached to a todo and print their paths, or add the shortcut reading and attaching them",
            "<id> | --install", aliases: ["img"]),
          leaf("types", "Print the types offered, most common first"),
        ]),
      Node(
        name: "sync", aliases: ["sy"], summary: "Sync PRs, mentions and Jira issues to Reminders",
        children: [
          leaf(
            "github-reviews", "Sync PRs to review, mentions and my own PRs to Reminders", "[options]", aliases: ["gh"]),
          leaf("jira", "Sync Jira issues to Reminders", "[options]", aliases: ["j"]),
          leaf("all", "Sync both, then every space (`space sync --all`)", "[--dry-run]", aliases: ["a"]),
        ]),
      Node(
        name: "clipboard", aliases: ["cb"], summary: "Scan and convert the clipboard",
        children: [
          leaf("scan", "Flag the secrets gitleaks finds in the clipboard history (Secrets tab)"),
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
          leaf("input", "Show the input device dictation records from", "[--json]", aliases: ["in"]),
          leaf(
            "list", "List the dictations, the training data marked, and their size", "[--training] [--json]",
            aliases: ["ls"]),
          leaf(
            "vocabulary", "List the words the model is biased toward and the spoken-word replacements", "[--json]",
            aliases: ["vocab", "v"]),
        ]),
      leaf(
        "open", "Open files in the editor of the `editor` setting",
        "[--editor <name>] <path> [line] [column] | <path>... | <reminder-id|url> | -", aliases: ["o"]),
      Node(
        name: "utils", aliases: ["u"], summary: "Jobs, activity hours, Secure Input, this machine's env and ssh",
        children: [
          Node(
            name: "jobs", aliases: ["j"], summary: "List the jobs of nailgun.yaml, or run one",
            detail: "\n\nList the jobs of nailgun.yaml with their last and next runs.",
            children: [leaf("run", "Run the job now, in the daemon", "<name>")], runnable: true),
          leaf(
            "activity-hours", "Print the unlocked time of each recent day", "[--days <n>] [--file <path,...>]",
            aliases: ["ah"]),
          leaf(
            "secure-input", "Print the app holding Secure Input, which stops snippets from expanding",
            aliases: ["si"]),
          leaf(
            "machine", "This machine's env (work, personal, ...), see `utils machine help`", "<command>",
            aliases: ["m"]),
          leaf(
            "ssh", "Keys for the hosts and reverse tunnels (sshr), see `utils ssh help`", "<command>"),
        ]),
      leaf("space", "Project/task spaces in ~/src/spaces, see `space help`", "<command> [options]", aliases: ["s"]),
      leaf("git", "Git workflows, e.g. `git sync`, see `git help`", "<command>", aliases: ["g"]),
    ],
    footer: "Run `nailgun <command|group> --help` (or `nailgun help <path...>`) for details.")

  /// Returns a command that parses its own options, `synopsis` and `summary` its usage.
  private static func leaf(_ name: String, _ summary: String, _ synopsis: String = "", aliases: [String] = []) -> Node {
    return Node(
      name: name, aliases: aliases, summary: summary, detail: "\(synopsis)\n\n\(summary).", passThrough: true)
  }
}
