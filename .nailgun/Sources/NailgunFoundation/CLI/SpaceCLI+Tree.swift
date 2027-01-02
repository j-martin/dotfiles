import Foundation

extension SpaceCLI {
  /// The hierarchical `gcloud`-style command tree of `nailgun space` / `nailgun-core space`.
  public static let commandTree = CommandTree(
    nodes: [
      CommandTree.Node(
        name: "create", aliases: ["c"],
        summary: "Create a space (work, review, scratch, intake, undated)",
        detail: """
          <name|ticket|url> [--repository <org/repository|path>]... [--type <type>]
                 [--no-repositories] [--pick-child] [--from <directory>] [--from-checkout]
                 [--show] [--no-show] [--no-agent] [--origin <url>]

            Create ~/src/spaces/<YYYYMMDD>-<name> with its space.yaml and worktrees on new branches,
            cloning missing repositories. Without --repository, picks them (favorites first, ⌃F toggles).
            A ticket key/URL fetches its title; a PR URL checks it out in a new work space.
            In a checkout on a non-default branch, asks to move that branch into the new space
            (--from <directory> or --from-checkout); in another repository (not ~), offers its name and
            lists it first, marked, in the picker. A repository named like the space has its worktree
            named after its branch, and the branch type picker offers its origin/HEAD branch first.
            --origin sets space.yaml origin and adds it as a context.
            In a Herdr terminal or with --show (unless --no-show), opens its Herdr space and starts an
            agent at its root (unless --no-agent).
          """,
        children: [
          CommandTree.Node(
            name: "review", aliases: ["re"],
            summary: "Create a review space for a GitHub PR",
            detail: """
              <pr url>

                Create the ephemeral review space of a GitHub PR (a worktree on its head, its tickets,
                links, related PRs, other PRs of its tickets picked and checked out, and NOTES.md), or
                return the existing one, printing its path.
              """),
          CommandTree.Node(
            name: "scratch", aliases: ["sc"],
            summary: "Create a scratch space and start an agent on a prompt",
            detail: """
              [--] <prompt...>

                Create a scratch space (its title asked, prefilled with the prompt's first words) and
                start an agent on the prompt in a tab of its Herdr space.
              """),
          CommandTree.Node(
            name: "intake", aliases: ["i", "f", "from"],
            summary: "Start work from a Slack thread, URL, or request",
            detail: """
              [--details <text>] [--dry-run] [--] [slack url|url|text...]

                Start the agent ($AGENT, else OpenCode) in a tab of the intake Herdr space (in its own directory under
                ~/src/spaces/intake/<date-time>-<slug>) to read the request, propose repositories, draft
                a ticket, create the space, write NOTES.md's Handoff, and hand off. --dry-run prints the
                brief instead.
              """),
          CommandTree.Node(
            name: "undated", aliases: ["u"],
            summary: "Ensure an undated space exists (e.g. dotfiles, catchall)",
            detail: """
              <name> [--root <directory>]

                Create the undated space <name> (e.g. dotfiles standing for --root) unless it already
                exists, printing its path.
              """),
        ],
        runnable: true),
      CommandTree.Node(
        name: "list", aliases: ["ls", "l"],
        summary: "List spaces",
        detail: """
          [--archived] [--output|-o json|yaml] [--machines]

            List spaces, most recent first, marked done, PRs closed, stale, empty, or snoozed.
            --machines also lists spaces on connected Herdr machines as <machine>:<directory>.
          """),
      CommandTree.Node(
        name: "status", aliases: ["st"],
        summary: "Sync and show status of every space",
        detail: """
          [--no-sync] [--output|-o json|yaml] [--remove]

            Sync every space (unless --no-sync) and print a table of tasks done, PRs merged/closed/open,
            status, and next action. --remove then opens the multi-select delete picker with those rows.
          """),
      CommandTree.Node(
        name: "sync", aliases: ["sy"],
        summary: "Sync space.yaml, PRs, tasks, sessions, and Herdr names",
        detail: """
          [--space <space>] [--local] [--all]

            Sync repositories, contexts/, PRs, tasks, agent sessions, and Herdr space names (putting
            back paneless terminals). --local skips network calls. --all syncs every space unattended
            and prints the closable ones.
          """),
      CommandTree.Node(
        name: "rename", aliases: ["rn"],
        summary: "Rename a space and its Herdr space",
        detail: """
          [name] [--space <space>] [--directory] [--all]

            Rename the space's name and Herdr space, keeping its directory unless --directory is passed.
            --all renames every dated space after the name sync proposes.
          """),
      CommandTree.Node(
        name: "delete", aliases: ["rm", "d"],
        summary: "Archive and remove space(s)",
        detail: """
          [space] [--space <space>] [--all] [--done] [--force] [--keep-tickets]

            Sync first (unless --force), ask about open PRs, then about each open ticket (move it to
            Done, remove anyway, abort), end terminals, remove worktrees (keeping branches), archive to
            .archive/, and close its Herdr space. With several spaces, Done is offered per ticket instead.
            Outside a space (or with --all / -a inside one), opens a multi-select picker of dated spaces
            with closable ones preselected. --done picks among closable spaces. --force asks nothing.
          """),
      CommandTree.Node(
        name: "restore", aliases: ["rs"],
        summary: "Restore an archived space",
        detail: """
          [space] [--no-show]

            Move an archived space back with its worktrees, printing its path, and open its Herdr space
            (offering to resume its last sessions) unless --no-show.
          """),
      CommandTree.Node(
        name: "prune", aliases: ["pn"],
        summary: "Clean up old archives, idle intake/scratch, and merged spaces",
        detail: """
          [--archive]

            Clean up orphaned Herdr spaces/terminals/worktrees, delete archives older than
            spaces.archiveDays, archive idle intake directories, and report idle scratch and all-merged
            spaces (--archive offers to remove them).
          """),
      CommandTree.Node(
        name: "snooze", aliases: ["sn"],
        summary: "Hide a space until a review, ticket change, or date",
        detail: """
          [space...] [--until <YYYY-MM-DD>] [--all]

            Close the space's Herdr space and hide it until a PR review from someone else, a ticket
            status change, or the given date. Without a space named, snoozes the current one; outside
            one, or with --all, picks several among the spaces not snoozed (⇥ marks, ⌃R inverts).
          """),
      CommandTree.Node(
        name: "wake", aliases: ["wa"],
        summary: "Wake a snoozed space (or list pending wakes)",
        detail: """
          [space] [--pending] [--output|-o json|yaml] [--ack]

            Wake the space by hand. With --pending, print spaces woken by sync not yet acknowledged
            (--json for structured output, --ack to clear them).
          """),
      CommandTree.Node(
        name: "cd", aliases: [],
        summary: "Fuzzy-find a space, repository, file, agent, pane, PR, ticket, or link",
        detail: """
          [space] [--all] [--[no-]switch] [--terminal <address>]

            Tabbed picker across Spaces (the archived ones last, each with when it was archived),
            Worktrees, Files, Agents, Panes, GitHub, Jira, and Links. In a Herdr terminal (or with --switch),
            shows the target in Herdr (or cds in the current pane for the same space); --no-switch
            prints the directory. ⌃G on a repository goes there at once, skipping its Files picker. ⌃N makes something new in its tab: a space (named
            after the query) in Spaces; in Worktrees, a worktree of the highlighted repository on a new
            branch (based on its branch, or origin/HEAD) or another repository added; an agent in the space
            (or its directory) in Agents. ⌃D archives the space, removes the worktree (keeping its
            branch), or suspends the agent (its session kept to resume), each once confirmed. ⌃R, on
            any tab, opens the space's root (Worktrees lists only the worktrees). ⌃D on an archived
            space deletes it for good, once confirmed. Questions show in the picker, which comes back
            on the tab and row it left (the row above one removed).
          """),
      CommandTree.Node(
        name: "browse", aliases: ["br"],
        summary: "Open the space's ticket or a PR in the browser",
        detail: """
          [--space <space>]

            Open the ticket or one of the space's PRs in the browser.
          """),
      CommandTree.Node(
        name: "changes", aliases: ["ch"],
        summary: "List or open files changed in a space's repositories",
        detail: """
          [space] [--space <space>] [--output|-o json|yaml] [--open]

            Print files changed in each repository since its branch left origin/HEAD (committed,
            uncommitted, and untracked). --open (-o) picks one and opens it with nailgun open.
          """),
      CommandTree.Node(
        name: "history", aliases: ["hi"],
        summary: "Run git on the spaces' local history repository",
        detail: """
          [git arguments...]

            Run git (log --stat by default) on the local history repository of every space's space.yaml
            and Markdown notes.
          """,
        passThrough: true),
      CommandTree.Node(
        name: "which", aliases: ["w"],
        summary: "Print the space holding a path",
        detail: """
          [path] [--output|-o json|yaml] [--no-home-root] [--holding]

            Print the space holding a path (current directory by default). --no-home-root ignores root: ~
            spaces (dotfiles). --holding prints `<path>\\t<name>` for the single space holding the directory
            and exits non-zero when none or several do.
          """),
      CommandTree.Node(
        name: "pick", aliases: ["pk"],
        summary: "Pick lines from stdin with the terminal fuzzy picker",
        detail: """
          [--multi] [--title <title>] [--select <line>]...

            Pick lines from stdin using the shared fuzzy matcher, printing the picked lines.
          """),
      CommandTree.Node(
        name: "version", aliases: ["v"],
        summary: "Print the version",
        detail: """

            Print the space CLI version.
          """),

      // MARK: - Command Groups

      CommandTree.Node(
        name: "repositories", aliases: ["repos", "repo", "r"],
        summary: "Manage repositories, worktrees, and git in spaces",
        children: [
          CommandTree.Node(
            name: "add", aliases: ["a"],
            summary: "Add repositories to a space",
            detail: """
              [--space <space>] [--repository <org/repository|path>]... [--type <type>] [--directories]

                Add repositories to the current space as worktrees (picking them if --repository is
                omitted), printing the space path or (with --directories) the added worktree paths.
              """),
          CommandTree.Node(
            name: "list", aliases: ["ls", "l"],
            summary: "List GitHub repositories from the picker cache",
            detail: """
              [--refresh] [--output|-o json|yaml]

                List the GitHub repositories cached for the picker; --refresh fetches them again.
              """),
          CommandTree.Node(
            name: "move", aliases: ["m"],
            summary: "Move repositories to another space or a new one",
            detail: """
              [directory]... [--to <space|new name>] [--space <space>]

                Move repositories of the current space to another space or a new one, along with their
                tickets, PRs, and Claude sessions, printing the target path.
              """),
          CommandTree.Node(
            name: "clone", aliases: ["cl"],
            summary: "Clone repositories into ~/src/<forge>/<org>/<repository>",
            detail: """
              <repository|org/repository|url>...

                Clone each repository into the local checkouts tree unless already present, printing
                the directories.
              """),
          CommandTree.Node(
            name: "current", aliases: ["cur"],
            summary: "Print the current or picked repository directory of a space",
            detail: """

                Print the directory of the repository of the current space: the one you are in, else its
                only one, else the one picked.
              """),
          CommandTree.Node(
            name: "branch", aliases: ["b"],
            summary: "Print the branch name for a commit title",
            detail: """
              <commit title> [--type <type>]

                Print the branch name from the branch template and the current space's ticket.
              """),
          CommandTree.Node(
            name: "worktree", aliases: ["wt"],
            summary: "Add a worktree of the current repository on a new branch",
            detail: """
              <branch>

                Add a worktree of the current space worktree's repository on <branch> from origin/HEAD,
                printing its directory.
              """),
          CommandTree.Node(
            name: "git", aliases: ["g"],
            summary: "Run git in each repository of the current space",
            detail: """
              <git arguments...>

                Run git in each repository of the space holding the current directory, paging diff/log/show
                through one less (log interleaved newest first).
              """,
            passThrough: true),
        ]),
      CommandTree.Node(
        name: "prs", aliases: ["pr", "p"],
        summary: "Manage pull requests in spaces",
        children: [
          CommandTree.Node(
            name: "add", aliases: ["a"],
            summary: "Append a pull request to the space's prs",
            detail: """
              <url> [--draft] [--space <space>]

                Record a pull request URL in the space's space.yaml.
              """),
          CommandTree.Node(
            name: "checkout", aliases: ["co"],
            summary: "Check out a GitHub PR as a worktree",
            detail: """
              <url> [--space <space>] [--new]

                Check out a GitHub PR on its head branch in the space and record it in prs. Outside a
                space, offers creating a new work space first (--new without asking).
              """),
          CommandTree.Node(
            name: "merge", aliases: ["m"],
            summary: "Merge open pull requests of a space",
            detail: """
              [space] [--space <space>]

                Sync the space, merge the picked open PRs with gh (now when ready, else --auto), and
                offer removing the space or marking its tickets Done once all are merged.
              """),
        ]),
      CommandTree.Node(
        name: "tasks", aliases: ["task", "t"],
        summary: "Manage Jira/tracker tickets in spaces",
        children: [
          CommandTree.Node(
            name: "add", aliases: ["a"],
            summary: "Add tickets to the space's tasks",
            detail: """
              <ticket>... [--space <space>] [--pick-child]

                Record tickets in the space's space.yaml; --pick-child offers an epic or its open issues.
              """),
          CommandTree.Node(
            name: "transition", aliases: ["tr"],
            summary: "Transition a ticket's status",
            detail: """
              [state] [--space <space>] [--start]

                Transition the branch's or picked ticket, prompting for required fields. --start moves To
                Do tickets to In Progress and assigns them to you.
              """),
          CommandTree.Node(
            name: "current", aliases: ["cur"],
            summary: "Print the ticket of the space holding a directory",
            detail: """
              [directory]

                Print the ticket key of the single space holding the directory (current directory by default).
              """),
        ]),
      CommandTree.Node(
        name: "contexts", aliases: ["context", "cx"],
        summary: "Manage space contexts",
        children: [
          CommandTree.Node(
            name: "add", aliases: ["a"],
            summary: "Add a directory or URL context to a space",
            detail: """
              <url|directory> [--note <why>] [--space <space>]

                Link a directory in contexts/ or add a URL context to space.yaml and AGENTS.md.
              """)
        ]),
      CommandTree.Node(
        name: "agents", aliases: ["agent", "ag", "a"],
        summary: "Start, prompt, and manage AI agents and sessions",
        children: [
          CommandTree.Node(
            name: "start", aliases: ["st"],
            summary: "Regenerate AGENTS.md and print agent root and --add-dir directories",
            detail: """
              [--space <space>]

                Regenerate the space's AGENTS.md, then print its root and extra context directories one per
                line (used by msg).
              """),
          CommandTree.Node(
            name: "send", aliases: ["sd"],
            summary: "Send a prompt to a running agent in a space",
            detail: """
              [--space <space>] [--agent <address>] [--] [text...]

                Type text (or piped stdin, or prompted) with Enter into a running agent in the space.
              """),
          CommandTree.Node(
            name: "prompts", aliases: ["prompt", "pm", "p"],
            summary: "Buffer prompts for an agent, then send them as one message",
            detail: """
              [--space <space>] [--all]

                The prompts buffered for the agents of the space (the one holding the directory, else the one the Herdr
                terminal is labeled with, the dotfiles included, else picked), in its `prompts.yaml`, the buffer
                hyper+shift+i fills too: kept unsent, then sent to their agent as one message, now or once it is idle or done (never while
                working or blocked). Without a command, lists the unsent ones.
              """,
            children: [
              CommandTree.Node(
                name: "add", aliases: ["a"],
                summary: "Buffer a prompt for an agent of the space",
                detail: """
                  [--space <space>] [--agent <address>] [--when-idle] [--] [text...]

                    Buffer the text (or piped stdin, or prompted) for an agent of the space (--agent, else its only
                    one, else picked); with --when-idle, its buffer is sent once it is idle.
                  """),
              CommandTree.Node(
                name: "list", aliases: ["ls", "l"],
                summary: "List the unsent prompts of each agent of the space",
                detail: """
                  [--space <space>] [--output|-o json|yaml]

                    List each agent with unsent prompts, live with its status or gone, then its prompts.
                  """),
              CommandTree.Node(
                name: "submit", aliases: ["sb", "s", "send"],
                summary: "Send an agent its buffered prompts as one message, now or once idle",
                detail: """
                  [--space <space>] [--agent <address>] [--when-idle]

                    Send the unsent prompts of an agent (--agent, else the only one with some, else picked) as one
                    message, then mark them sent; with --when-idle, once it is idle or done instead, nailgun's daemon
                    checking every few seconds.
                  """),
              CommandTree.Node(
                name: "delete", aliases: ["rm", "d"],
                summary: "Discard an agent's unsent prompts",
                detail: """
                  [--space <space>] [--agent <address>]

                    Discard the unsent prompts of an agent (--agent, else the only one with some, else picked).
                  """),
              CommandTree.Node(
                name: "deliver", aliases: ["dl"],
                summary: "Send the buffers waiting for their agent to be idle, of every space",
                detail: """

                    Send each idle agent its buffer marked --when-idle, of every space, as nailgun's daemon does every
                    few seconds.
                  """),
            ], runnable: true),
          CommandTree.Node(
            name: "handoff", aliases: ["ho"],
            summary: "Hand off a space to an agent on NOTES.md's Handoff",
            detail: """
              [space] [--space <space>] [--close-caller] [--dry-run]

                Start the agent ($AGENT, else OpenCode) at the space's root in a new Herdr tab on NOTES.md's Handoff; --close-caller
                ends the calling Herdr terminal.
              """),
          CommandTree.Node(
            name: "title", aliases: ["ti"],
            summary: "Name this agent's Herdr tab or pane",
            detail: """
              <title> [--terminal <address>]

                Name this agent's Herdr tab (or pane when shared with another agent).
              """),
          CommandTree.Node(
            name: "sessions", aliases: ["se"],
            summary: "List agent sessions recorded in a space",
            detail: """
              [space] [--all] [--output|-o json|yaml]

                Print Claude, Copilot, and OpenCode sessions recorded in the space (all spaces with --all).
              """),
          CommandTree.Node(
            name: "subagents", aliases: ["sub"],
            summary: "List the sub-agents agent sessions run in-process",
            detail: """
              <tool:id>... [--idle] [--output|-o json|yaml]

                Print the running sub-agents of agent sessions (a terminal's jm.session label), theirs too, depth
                first: OpenCode's child sessions, which Herdr shows no terminal for. --idle lists the finished ones too.
              """),
          CommandTree.Node(
            name: "resume", aliases: ["ru"],
            summary: "Resume an agent session in a space",
            detail: """
              [space] [--last] [--all]

                Pick and reopen a recorded agent session in a new Herdr tab (or focus one still running).
                --last reopens sessions open when agents last ran; --all picks across every space.
              """),
        ]),
      CommandTree.Node(
        name: "herdr", aliases: ["h"],
        summary: "Manage Herdr spaces, tabs, and panes",
        children: [
          CommandTree.Node(
            name: "show", aliases: ["s"],
            summary: "Select or open a space's Herdr space",
            detail: """
              [space] [directory] [--focus]

                Select the space's Herdr space, or open one with a shell in the directory (offering to
                resume its last sessions), printing the directory. --focus focuses a terminal in the directory
                or opens a tab there.
              """),
          CommandTree.Node(
            name: "open", aliases: ["o"],
            summary: "Open a terminal in a new tab of a space's Herdr space",
            detail: """
              [space] [directory] [--] [argv...]

                Open a terminal running argv (a shell without) in a new tab of the space's Herdr space,
                labeled jm.space.
              """,
            passThrough: true),
          CommandTree.Node(
            name: "close", aliases: ["clo"],
            summary: "Close a space's Herdr space",
            detail: """
              [space]

                Close the Herdr space of the space (even if its directory is already gone).
              """),
          CommandTree.Node(
            name: "run", aliases: ["r"],
            summary: "Run a command or agent in a new tab of a space",
            detail: """
              [--command] [--] [directory] [command...]

                Run a command or agent in a new tab of the space's Herdr space (picking space, directory,
                and agent when called without arguments).
              """,
            passThrough: true),
          CommandTree.Node(
            name: "arrange", aliases: ["a"],
            summary: "Lay Herdr out after the spaces",
            detail: """
              [--dry-run] [--close-unmanaged] [--ask-missing|--open-missing] [--keep-strays]
              [--return-to <terminal>]

                Move every Herdr terminal to its space, ask about stray terminals, close emptied Herdr
                spaces, optionally open missing spaces, order spaces by activity, and return focus.
              """),
          CommandTree.Node(
            name: "plan", aliases: ["p"],
            summary: "Print the moves that put every Herdr terminal in its space",
            detail: """
              [--output|-o json|yaml]

                Print the terminal moves needed to put every Herdr terminal in its space.
              """),
          CommandTree.Node(
            name: "put-back", aliases: ["pb"],
            summary: "Show the running terminals of the spaces that are in no pane, each in a new tab of its space",
            detail: """

                Put back the running terminals labeled with a space (`jm.space`, its path or its directory's name, as
                another machine labels them) that Herdr shows in no pane, e.g. the iOS app's new shells, each in a new
                tab of its space's Herdr space, as the sync does. The mesh event `herdr.putBack` runs it.
              """),
          CommandTree.Node(
            name: "layout", aliases: ["ly"],
            summary: "Print every space with its Herdr tabs, panes, terminals, and labels",
            detail: """
              [--output|-o json|yaml]

                Print every space with its Herdr space, tabs, panes, terminals, and labels.
              """),
          CommandTree.Node(
            name: "pane", aliases: ["pa"],
            summary: "Tell everything known of a terminal, and where its space is ambiguous",
            detail: """
              [terminal] [--output|-o json|yaml]

                Tell everything known of a Herdr terminal, the caller's ($HC_TERMINAL_ID) without one: where Herdr
                shows it (space, tab, pane), the space its `jm.space` label names, its directories and program, the spaces
                holding its directory, its session, sub-agents and other labels, and what `space herdr arrange` would do
                with it. Each disagreement between the space Herdr shows it in, its label and its directory is marked ⚠️.
              """),
          CommandTree.Node(
            name: "adopt", aliases: ["ado"],
            summary: "Move running terminals into a space's Herdr space",
            detail: """
              <space> <terminal>... [--tab <id>] [--name <tab name>]

                Move running terminals into a tab of the space's Herdr space and label them jm.space.
              """),
          CommandTree.Node(
            name: "label", aliases: ["lb"],
            summary: "Set or clear a terminal's jm.space label",
            detail: """
              [directory] [--terminal <address>]... [--clear]

                Label this Herdr terminal (or each --terminal) with the space holding the directory, or
                remove the label with --clear.
              """),
          CommandTree.Node(
            name: "target", aliases: ["tg"],
            summary: "Print the space and directory to run in",
            detail: """
              [directory]

                Print the space and directory to run in, tab separated (used by hrun and agent wrappers).
              """),
        ]),
      CommandTree.Node(
        name: "notes", aliases: ["note", "nt"],
        summary: "Manage Herdr pane, tab, and space notes",
        children: [
          CommandTree.Node(
            name: "set", aliases: ["s"],
            summary: "Set the note of a pane, tab, or space",
            detail: """
              [--scope pane|tab|space] <text...> [--terminal <address>]

                Set the note on this terminal's tab (default), pane, or space (jm.note.<scope>).
              """),
          CommandTree.Node(
            name: "delete", aliases: ["rm", "d"],
            summary: "Delete a note (or pick among every note with --all)",
            detail: """
              [--scope pane|tab|space] [--terminal <address>] [--all]

                Delete the note on this terminal's tab (default), pane, or space. With --all (-a), pick
                among every note across Herdr terminals to delete.
              """),
        ]),
    ],
    footer: """
      Run `<command|group> --help` (or `help <path...>`) for details on a command or group.
      --prompts json sends each prompt as a JSON line on stderr and reads its answer on stdin.
      A space is a directory name, a directory name without its date, or a path. Branch types: \(BranchTemplate.types.joined(separator: " ")).
      """)
}
