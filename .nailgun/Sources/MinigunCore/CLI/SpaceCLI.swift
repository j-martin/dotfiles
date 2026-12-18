import Foundation

/// The `space` commands shared by `minigun` and `nailgun space`, so arguments and flags are identical.
public enum SpaceCLI {
  /// The version `nailgun` compares with a box's `minigun`.
  public static let version = "0.1.0"

  /// Returns the usage text of `program`, e.g. `minigun` or `nailgun space`.
  /// The options of every command that take a value; any other `--option` is a flag, e.g. `rm --pick`.
  static let valuedOptions: Set<String> = [
    "repository", "type", "space", "title", "select", "note", "to", "review", "root", "from",
    "tab", "name", "terminal", "return-to", "origin", "details", "until", "agent", "pick-pr", "scope",
  ]

  /// The commands' short aliases (`nailgun s a` runs `space arrange`) and their `--help`.
  public static let commandHelp = CommandHelp(
    aliases: [
      "a": "arrange", "ad": "add", "ado": "adopt", "ag": "agent", "b": "branch", "br": "browse", "c": "create",
      "ch": "changes",
      "cl": "clone", "clo": "close", "cx": "context", "e": "ensure", "f": "intake", "from": "intake", "g": "git",
      "h": "holding", "hi": "history", "ho": "handoff", "i": "intake", "l": "list",
      "lb": "label", "ly": "layout", "m": "move", "mr": "merge", "o": "open", "p": "plan", "pk": "pick", "pn": "prune",
      "r": "run",
      "re": "review",
      "rn": "rename", "repo": "repository", "repos": "repositories", "ro": "repository", "rp": "repositories",
      "rs": "restore", "ru": "resume", "s": "show", "sc": "scratch",
      "sd": "send",
      "se": "sessions",
      "sn": "snooze", "st": "status", "sy": "sync", "ti": "title", "nt": "note",
      "t": "transition", "ta": "task", "tg": "target", "tk": "ticket", "v": "version", "w": "which",
      "wa": "wake", "wo": "woken", "wt": "worktree",
    ],
    passThrough: ["git", "history", "run", "open"])

  public static func usage(program: String) -> String {
    return """
      Usage: \(program) <command> [options]

      Commands:
        create <name|ticket|url> [--repository <org/repository|path>]... [--type <type>]
               [--no-repositories] [--pick-child] [--from <folder>] [--from-checkout] [--show] [--no-show] [--no-agent]
               [--origin <url>]
                                                 Create ~/src/spaces/<YYYYMMDD>-<name> with its space.yaml and the
                                                 repositories as worktrees on new branches, cloning missing
                                                 ones; without repositories, picks them (favorites first, ⌃F
                                                 adds or removes one, saved privately); prints its
                                                 path (alias msc), then, in a Herdr terminal or with --show (the
                                                 Spaces menu's Create Space…) unless --no-show, shows its Herdr
                                                 space, opened with a shell in its only repository (else its root); a ticket's URL is its key, its title fetched; a PR
                                                 URL names it after the PR's ticket and title, the PR checked out,
                                                 filled as a review space is (type: work); --review <url> makes a
                                                 review space instead (type: ephemeral); in a checkout on a branch
                                                 other than its default one, asks to create it from that repository and
                                                 branch (--from <folder> without asking, --from-checkout picks a
                                                 clone): the branch moves to the space's worktree and the checkout
                                                 is detached, its uncommitted changes moved along; --origin sets
                                                 the space.yaml origin (where the work came from, e.g. the Slack
                                                 thread space intake read), also added as a context, and its AGENTS.md
                                                 then tells the agent to update it and ask its participants to
                                                 review once the PR is ready; once shown, starts an agent ($AGENT,
                                                 else claude) at its root in a new tab, focused, unless --no-agent
        ensure <name> [--root <folder>]          Create the undated space <name> (e.g. dotfiles, standing for
                                                 --root) unless it exists, printing its path
        plan [--json]                            The moves that put every Herdr terminal in its space (its jm.space
                                                 label, else its folder; catchall when none holds it), for jm-space
        arrange [--dry-run] [--close-unmanaged] [--ask-missing|--open-missing] [--keep-strays] [--return-to <terminal>]
                                                 Lay Herdr out after the spaces: every terminal to its space (as
                                                 plan says, its jm.space label, else its folder) with adopt, from
                                                 unmanaged Herdr spaces (no space's, or a second one of a space)
                                                 too; for each stray terminal (labeled with a space, its live
                                                 folder in another space or in none, or labeled with an archived
                                                 space), its last lines shown, asks: restore its archived space,
                                                 or send an idle shell back to its start folder; adopt its pane
                                                 into the space holding its folder or another space picked, move
                                                 it to catchall (label cleared), archive its labeled space or the
                                                 one holding its folder (space rm), close its pane, skip it, or
                                                 skip every remaining one (Esc, no
                                                 terminal to ask and --keep-strays keep them all); the emptied
                                                 Herdr spaces closed; the dated spaces without a Herdr space
                                                 (no pane, no agent) are left, told once; --ask-missing asks for
                                                 each: open one (also resuming its last sessions when it has some,
                                                 as resume --last), remove the space (rm), skip it, open or skip
                                                 every remaining one; --open-missing opens them all without
                                                 asking, as for undated ones; each Herdr space named after
                                                 its space; the unmanaged ones left get a ⚠️, or close with their
                                                 terminals with --close-unmanaged; last, the Herdr spaces are
                                                 ordered by the spaces' latest activity, dated spaces first, then
                                                 the undated ones (dotfiles, catchall), then the others; then the
                                                 terminal it was run from ($HC_TERMINAL_ID, else --return-to) is
                                                 focused again, also after a failure or Esc
        review <pr url>                          Create the review space of a GitHub PR (a worktree on its head,
                                                 its tickets, links, related PRs, the other PRs of its tickets
                                                 checked out, and NOTES.md; in Herdr, the other PRs are picked
                                                 first, then a background hc terminal fills it), or return the one
                                                 it has, printing its path; sync keeps it on the PR's head
        add [--space <space>] [--repository …]... [--type <type>] [--folders]
                                                 Add repositories to the current space, picked as create does, printing its
                                                 path, or with --folders those of the repositories added
                                                 (alias msa; gw uses --folders); when an existing branch keeps git
                                                 from creating a worktree's branch (e.g. feat/x/y for feat/x), asks:
                                                 a free name, that branch, another name or skipping the repository
        context add <url|folder> [--note <why>] [--space <space>]
                                                 Add a context to the space: a folder linked in contexts/, or a URL
                                                 listed in its AGENTS.md (alias msx)
        pr add <url> [--draft] [--space <space>] Append a pull request to the space's prs (what the gh pr create
                                                 wrapper uses)
        pr checkout <url> [--space <space>] [--new]
                                                 Check a GitHub PR out as a worktree of the space, on its head
                                                 branch, and add it to its prs; outside a space, the picker offers a
                                                 new space first, which --new makes without asking: a work space
                                                 named after the PR's ticket and title, filled as a review space is
        task add <ticket>... [--space <space>] [--pick-child]
                                                 Add tickets to the space's tasks; --pick-child (also for create)
                                                 asks for the epic itself or one of its open issues
        agent [--space <space>]                  Regenerate the space's AGENTS.md, then print its root and the
                                                 folders agents need (--add-dir), one per line (what msg uses)
        branch <commit title> [--type <type>]   Print the branch of a commit in the space repository of the current folder,
                                                 from the branch template and the space's ticket (what gnc uses);
                                                 prints nothing outside a space with a ticket
        worktree <branch>                        Add a worktree of the current space worktree's repository on the new
                                                 branch, from origin/HEAD, printing its folder (what gnc uses)
        repositories [--refresh] [--json]        List the GitHub repositories of the picker (cached, refreshed daily in
                                                 the background), fetching them again with --refresh (alias repos, rp)
        clone <repository|org/repository|url>... Clone into ~/src/<forge>/<org>/<repository> unless there, printing the
                                                 folders (what gco uses)
        list [--archived] [--json] [--machines]  List the spaces, most recent first, then (--machines) those of the
                                                 machines hc reaches, as <machine>:<folder> (alias msl); marked done,
                                                 PRs closed (a ticket open), stale (untouched for
                                                 spaces.staleDays, spaces.ephemeralDays for an ephemeral review or
                                                 scratch space) or empty (no repositories, tasks, PRs, contexts nor files,
                                                 NOTES.md blank), as the space pickers are
        layout [--json]                          Print every space with its Herdr space, tabs and panes, each pane's
                                                 terminal (program, status, folders, command, sub-agents) with its
                                                 labels (jm.space, jm.note.*, jm.session, ...), then the Herdr
                                                 spaces no space has (other machines' too) and the terminals in no
                                                 pane; --json adds each space's space.yaml and status (alias msly)
        which [path] [--json] [--no-home-root]   Print the space holding a path, the current folder by default; every
                                                 space linking it when several do; with --no-home-root, a `root: ~`
                                                 space (dotfiles) holds nothing
        sync [--space <space>] [--local]         Sync space.yaml: repositories and contexts/ links, then (unless --local) the
                                                 PRs of its branches and their states, and its tasks from their
                                                 trackers (alias msy), offering to rename a space named only after its
                                                 ticket, or after none, after the ticket's title (<ticket>-<title>),
                                                 and renames its Herdr space after
                                                 it, putting back in a new tab of it its running
                                                 terminals Herdr shows in no pane (not sub-agents);
                                                 prints its path; --all syncs every space, unattended (nailgun
                                                 does it every 30 minutes), renames their Herdr spaces, then prints
                                                 the ones to close: done (tasks done, PRs merged or closed), empty,
                                                 or ephemeral and stale, the ephemeral ones first; migrates type:
                                                 review to type: ephemeral, subtype: review (scratch spaces get
                                                 subtype: scratch)
        status [--no-sync] [--json] [--remove]   Sync every space (as sync --all, unless --no-sync), then print a
                                                 table of their tasks done, PRs merged, closed and open, status, and
                                                 what to do next: remove the closable ones, move the tickets of
                                                 merged PRs to Done, merge the PRs of done tasks (alias msst);
                                                 --remove then offers removing spaces as rm --pick does, these rows
                                                 as the picker's items
        prune [--archive]                        Remove what spaces deleted without rm left (their Herdr spaces,
                                                 finished hc terminals and registered worktrees), delete the
                                                 archives older than spaces.archiveDays, archive the intake folders
                                                 idle for spaces.ephemeralDays, and print the scratch
                                                 spaces idle for spaces.scratchIdleDays (scratch<tab><path>) and
                                                 the spaces whose PRs are all merged (merged<tab><path>);
                                                 --archive asks which to remove instead, offering Done for the
                                                 merged ones' tickets
        move [folder]... [--to <space|new name>] [--space <space>]
                                                 Move repositories of the space to another space or a new one, with their
                                                 tickets, PRs and Claude sessions, printing the target (alias msm)
        rename [name] [--space <space>] [--folder]
                                                 Rename the space's name and Herdr space, its folder kept so IDEs and
                                                 the rest pointing at it keep working; --folder renames its folder
                                                 too, keeping its date, its worktrees, terminals and Claude sessions
                                                 following; asks the name (inferred from its ticket's title,
                                                 <ticket>-<title>, offered) when not given; prints its path (alias msn)
        rename --all [--folder]                  Rename every dated space after the name sync offers, the others
                                                 keeping their name (their space.yaml name and Herdr space following);
                                                 --folder renames their folders too
        rm [space] [--space <space>] [--done] [--pick] [--force] [--keep-tickets]
                                                 Syncs it first (not with --force); with PRs still open, asks to
                                                 merge them (space merge), remove it anyway or abort. End the
                                                 space's terminals (not the one
                                                 running it), remove its
                                                 worktrees (branches kept), offer Done for its tickets (or leave
                                                 every remaining one; --keep-tickets never asks; --pick asks once
                                                 first whether to leave them all), archive it to .archive/,
                                                 printing where, then close its Herdr space with its tabs (alias
                                                 msr); --done picks one of the spaces to close (see sync --all);
                                                 --pick (the default outside a space, without a space named)
                                                 syncs every space (not with --force), then removes several,
                                                 picked among the dated spaces shown as space status does (the
                                                 done, empty and stale ephemeral ones preselected) once confirmed,
                                                 each with open PRs asking to merge them, remove it anyway or keep
                                                 it; --force asks nothing (Herdr's Delete space confirms first): busy
                                                 agents ended, dirty worktrees removed, tickets left alone
        merge [space]                            Sync the space (the current one by default), merge the open PRs
                                                 picked (the drafts unpicked) with gh and the repository's method (squash
                                                 when allowed): now when ready, else once their checks and reviews
                                                 pass (--auto); once every PR is merged, ask to remove the space
                                                 (offering Done for its tickets), else offer Done (alias msmr); the
                                                 sync adds a reminder when a space's last PR is merged elsewhere
                                                 while a ticket is open
        restore [space] [--no-show]              Move an archived space back with its worktrees, printing its
                                                 path, then open its Herdr space (unless --no-show), offering to
                                                 resume its last sessions
        transition [state] [--space <space>] [--start]
                                                 Transition the ticket (the branch's in a worktree, else picked),
                                                 asking for the fields its screen requires (alias mst); --start
                                                 moves it (outside a worktree, every ticket of the space) from To
                                                 Do to In Progress and assigns it to you, as create and add do
                                                 (what an agent runs when it starts on it), asking only before
                                                 taking a ticket someone else has
        browse [--space <space>]                 Open the ticket or one of the space's PRs (alias msb)
        pick [--multi] [--title <title>] [--select <line>]...
                                                 Pick lines of stdin with the terminal picker (fzf's matching, typos
                                                 tolerated), printing the picked ones; --select marks lines first
        run [--command] [--] [folder] [command...]
                                                 Run the command (a shell without) in the folder, the current one by
                                                 default, in a new tab of the Herdr space of its space, a shell pane
                                                 below it; without arguments, or with one word neither a path nor a
                                                 command (--command: it is one), picks a space filtered by it, or
                                                 starts one from a local repository (a worktree of it), then its root or a
                                                 repository, then claude, copilot, opencode or zsh ($AGENT when set);
                                                 when this terminal is in that space and This pane is picked, prints
                                                 the folder and the command for the shell to run (what hrun uses)
        target [folder]                          Print the space to run in the folder and the folder through it, tab
                                                 separated: $__SPACE_PATH, else the space holding it, else asks for
                                                 catchall or a space to add its repository to
        open [space] [folder] [--] [argv...]     Open a terminal running argv (a shell without) in a new tab of the
                                                 Herdr space of the space (its start folder by default; creates
                                                 catchall when named; $__AGENT_TAB_NAME names it), else a new
                                                 Herdr space, labeled jm.space, printing Herdr's reply
        show [space] [folder] [--focus]          Select the Herdr space of the space, else open one with a shell in
                                                 the folder, its start by default (a review space's PR worktree, the
                                                 only repository of a space with one),
                                                 printing the folder for the shell to cd to (what msc and msm use);
                                                 --focus focuses its terminal in the folder, else opens a tab there
                                                 (what gcof uses); a Herdr space opened anew offers to resume the
                                                 sessions open when the space was last used (resume --last)
        close [space]                            Close the Herdr space of the space, its folder possibly gone (what
                                                 msr uses)
        adopt <space> <terminal>... [--tab <id>] [--name <tab name>]
                                                 Move running terminals to the tab, else a new tab (named --name) of
                                                 the Herdr space of the space, else a new Herdr space named after it,
                                                 labeled jm.space, printing {space, tab, opened} (what jm-space uses);
                                                 when the move fails, puts the terminals back where they showed
        label [folder] [--terminal <address>]... [--clear]
                                                 Label this Herdr terminal (or each --terminal) with the one space
                                                 holding the folder (jm.space), the current one by default (what msg
                                                 uses); --clear removes the label (jm-space moving out of a space)
        title <title> [--terminal <address>]     Name this agent's Herdr tab (its pane when the tab holds several),
                                                 or --terminal's: how an agent names itself, e.g. after its ticket,
                                                 repository and task (alias ti)
        note [--scope pane|tab|space] <text...> [--terminal <address>]
                                                 Put the note of this Herdr terminal's tab (the default), pane or
                                                 space (or --terminal's), replacing the one it has (jm.note.<scope>,
                                                 shown in blue by jm-tabs, jm-spaces and jm-pane) (alias nt)
        note [--scope pane|tab|space] --delete [--terminal <address>]
                                                 Delete that note
        note --pick                              Pick among every note of the Herdr terminals the ones to delete
        holding [folder]                         Print the folder and name, tab separated, of the one space holding
                                                 the folder, a `root: ~` space not counting (what gw uses)
        ticket [folder]                          Print the ticket of the one space holding the folder (what gnewic uses)
        repository                               Print the folder of the repository of the space holding the current
                                                 folder: the one it is in, else its only one, else the one picked
                                                 (what hbp and hpc run in at a space root) (alias repo, ro)
        cd [space] [--all] [--[no-]switch] [--terminal <address>]
                                                 Print a folder of the current space (else this Herdr terminal's),
                                                 else of the space picked (or named; every space with --all,
                                                 alias -a), then of its root or repository picked, then of the folder or
                                                 file picked under it (a file opened with nailgun open), in one picker
                                                 whose tabs (←/→ or ⇥) are always Spaces, Repositories (of the space
                                                 picked, shown first in a space), Files (of the folder picked), Agents
                                                 and Panes: the Herdr agents and closed agent sessions, then the
                                                 other terminals, of every space, the space's, then the folder's, to
                                                 focus or resume (printing nothing), then GitHub, Jira and Links: the
                                                 PRs, tickets and other context URLs of every space, then the
                                                 space's, opened in the browser, the PRs' and tickets' details under
                                                 the list, a PR merged with ⌃E, a ticket moved with ⌃T, and Archived;
                                                 the highlighted space's or repository's details under the list (what
                                                 cs uses); --terminal
                                                 <address> starts in the space of that Herdr terminal (what
                                                 hyper+s uses when Herdr is in front); in the space it started in,
                                                 only its repositories are offered; --switch (the default in a Herdr
                                                 terminal) shows the folder in Herdr, its space opened, instead of
                                                 printing it, --no-switch prints it
        changes [space] [--space <space>] [--json] [--pick]
                                                 Print the files changed in each repository of the space (the current one
                                                 by default): since its branch left origin/HEAD, committed or not,
                                                 untracked ones included, ignored ones not, e.g. `M* api/a.swift`
                                                 (* uncommitted, ? untracked); --pick picks one and opens it with
                                                 nailgun open (what msch and mschp use)
        git <git arguments...>                   Run git in each repository of the space holding the current folder, each
                                                 output under a header, after a warning (what git does at a space
                                                 folder that is not itself a repository)
        history [git arguments...]               Run git (log --stat by default) on the spaces' history: a local
                                                 repository of every space's space.yaml and notes, archived ones too,
                                                 committed by sync and rm, its git folder <root>/.history.git
                                                 (alias hi)
        scratch [--] <prompt...>                 Create a scratch space, its title asked, prefilled with the prompt's
                                                 first words, and start an agent on the prompt in a tab of its Herdr
                                                 space with the shell's atmp (what the clipboard picker's ⌘S uses)
        intake [--details <text>] [--dry-run] [--] [slack url|url|text...]
                                                 Start work from a request (from before, aliases f and from): Claude
                                                 in a tab named intake of the Herdr space of the intake space, in its
                                                 own folder of it (<date-time>-<slug>): it reads the input (a Slack
                                                 thread through the Slack MCP, the user's latest message weighing
                                                 most) and the details, proposes the repositories and drafts a PLT ticket
                                                 (the jc skill), each confirmed by the user, then creates the space
                                                 (create --origin), writes the Handoff of its NOTES.md and hands off
                                                 (aliases msi, msf); without a request, it asks for it before
                                                 starting Claude; nailgun's UI asks for the details (optional);
                                                 --dry-run prints its brief
        handoff [space] [--space <space>] [--close-caller] [--dry-run]
                                                 Start Claude at the root of the space (the current one by default)
                                                 in a new tab of its Herdr space, on "Read the Handoff in NOTES.md
                                                 and do the work, following AGENTS.md", focus it and print the
                                                 space's path; --close-caller then ends this Herdr terminal (what the
                                                 intake agent runs last); --dry-run prints the space, the folder and
                                                 the program instead
        snooze [space] [--until <YYYY-MM-DD>]    Hide the space (the current one by default) until something happens:
                                                 its Herdr space closed, arrange leaving it closed and the pickers
                                                 marking it snoozed, until the sync wakes it on a review of its PRs
                                                 by someone else, one of its tickets moving to another status (one
                                                 moved to done marks it done instead) or the day (what msz uses)
        wake [space]                             Wake the space (the current one by default) by hand
        woken [--json] [--ack]                   Print the spaces the sync woke, not reported yet, with why;
                                                 --ack forgets them (what nailgun turns into reminders)
        resume [space] [--last] [--all]          Resume an agent session (Claude, Copilot, OpenCode) recorded in the
                                                 space (the current one by default): picked latest first, reopened in
                                                 its folder in a new tab of the space's Herdr space, labeled jm.session
                                                 and focused, one still running focused instead (moved first into a
                                                 new tab when Herdr shows it in no pane); --last reopens the
                                                 sessions open when agents last ran in it; --all picks among every
                                                 space's (what msu and msua use)
        sessions [space] [--all] [--json]        Print the agent sessions recorded in the space (every space's with
                                                 --all), latest first: tool, id, open or closed, folder and title
        send [--space <space>] [--agent <address>] [--] [text...]
                                                 Send the text (else stdin when piped, else asked) as a prompt, with
                                                 Enter, to an agent (Claude, Copilot, OpenCode) running in the space
                                                 (the current one by default), picked when several run, and print its
                                                 address (what msp uses with the clipboard)
        version                                  Print the version
        help                                     Show this help

      Aliases: \(commandHelp.listing). `<command> --help` (or `help <command>`) shows one command.

      --prompts json sends each prompt as a JSON line on stderr and reads its answer on stdin (what nailgun's UI uses).

      A space is a folder name, a folder name without its date, or a path. Branch types: \
      \(BranchTemplate.types.joined(separator: " ")).
      """
  }

  /// Runs the command in `arguments` with `prompter` and returns the exit code. Messages go to stderr; paths and
  /// listings to stdout.
  public static func run(_ arguments: [String], program: String, prompter: Prompter = TerminalPrompter()) -> Int32 {
    var arguments = arguments
    var prompter = prompter
    if let index = arguments.firstIndex(of: "--prompts"), index + 1 < arguments.count {
      if arguments[index + 1] == "json" {
        prompter = JSONPrompter()
      }
      arguments.removeSubrange(index...(index + 1))
    }
    arguments = commandHelp.expand(arguments)
    if let topic = commandHelp.helpTopic(arguments) {
      guard let entries = commandHelp.entries(of: topic, in: usage(program: program)) else {
        printError("No command \(topic)\n\n" + usage(program: program))
        return 2
      }
      print("Usage: \(program) " + entries.trimmingCharacters(in: .whitespaces))
      return 0
    }
    let settings = SpacesSettings.load { path, error in
      printError("Could not read \(path): \(error)")
    }
    let command = arguments.first
    do {
      if command == "git" {
        return try gitEach(Array(arguments.dropFirst()), settings: settings)
      }
      if command == "history" {
        return try history(Array(arguments.dropFirst()), settings: settings)
      }
      let parsed = try Arguments(
        Array(arguments.dropFirst()),
        valued: valuedOptions, short: ["a": "all"])
      if parsed.flag("symlink") {
        throw SpaceStore.Failure(description: "--symlink is no longer supported: spaces always use worktrees")
      }
      switch command {
      case "create":
        if let url = parsed.value("review") {
          return try review(url, settings: settings, prompter: prompter)
        }
        return try create(parsed, settings: settings, prompter: prompter)
      case "ensure":
        guard let name = parsed.positionals.first else {
          throw SpaceStore.Failure(description: "space ensure needs a name")
        }
        print(try SpaceStore(root: settings.root).ensureUndated(name, root: parsed.value("root")).path)
        return 0
      case "plan":
        return try plan(parsed, settings: settings)
      case "arrange":
        return try arrange(parsed, settings: settings, prompter: prompter)
      case "review":
        guard let url = parsed.positionals.first else {
          throw SpaceStore.Failure(description: "space review needs a PR URL")
        }
        return try review(
          url, settings: settings, prompter: prompter, populateOnly: parsed.flag("populate"),
          picked: parsed.flag("no-pick") ? [] : parsed.values("pick-pr").isEmpty ? nil : parsed.values("pick-pr"))
      case "add":
        return try add(parsed, settings: settings, prompter: prompter)
      case "list":
        return list(parsed, settings: settings)
      case "which":
        return which(parsed, settings: settings)
      case "sync" where parsed.flag("all"):
        return syncAll(settings: settings, prompter: prompter)
      case "status":
        return try status(parsed, settings: settings, prompter: prompter)
      case "prune":
        return try prune(parsed, settings: settings, prompter: prompter)
      case "sync":
        let space = try currentSpace(parsed, settings: settings, prompter: prompter)
        let store = SpaceStore(root: settings.root)
        var synced =
          parsed.flag("local")
          ? try SpaceSync(settings: settings).syncLocal(space, store: store)
          : try networkSync(settings: settings, prompter: prompter).sync(space, store: store)
        synced = recordSessions([synced], store: store).first ?? synced
        restorePaneless(in: [synced])
        if !parsed.flag("local"), let name = SpaceRename.proposal(for: synced),
          try prompter.confirm("Rename \(synced.displayName) after its ticket's title, as \(name)?", default: true)
        {
          let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
          synced = try SpaceRename(actions: actions, terminals: HerdrTerminals()).rename(synced, to: name) ?? synced
        }
        followHerdrNames(of: [synced])
        SpacesHistory(root: store.root, report: printError).commit("sync \(synced.displayName)")
        print(synced.path)
        return 0
      case "context":
        return try context(parsed, settings: settings, prompter: prompter)
      case "pr":
        return try pullRequest(parsed, settings: settings, prompter: prompter)
      case "task":
        return try task(parsed, settings: settings, prompter: prompter)
      case "move":
        return try move(parsed, settings: settings, prompter: prompter)
      case "rename":
        return try rename(parsed, settings: settings, prompter: prompter)
      case "rm":
        return try remove(parsed, settings: settings, prompter: prompter)
      case "restore":
        return try restore(parsed, settings: settings, prompter: prompter)
      case "transition":
        return try transition(parsed, settings: settings, prompter: prompter)
      case "browse":
        return try browse(parsed, settings: settings, prompter: prompter)
      case "agent":
        return try agent(parsed, settings: settings, prompter: prompter)
      case "branch":
        return try branch(parsed, settings: settings, prompter: prompter)
      case "worktree":
        return try worktree(parsed, settings: settings, prompter: prompter)
      case "repositories":
        return try repositories(parsed)
      case "clone":
        return try clone(parsed, settings: settings)
      case "pick":
        return try pick(
          parsed, prompter: prompter is TerminalPrompter ? TerminalPrompter(allowPipedInput: true) : prompter)
      case "run":
        return try runInSpace(parsed, settings: settings, prompter: prompter)
      case "target":
        return try printTarget(parsed, settings: settings, prompter: prompter)
      case "open":
        return try openInHerdr(parsed, settings: settings, prompter: prompter)
      case "scratch":
        return try scratch(parsed, settings: settings, prompter: prompter)
      case "intake":
        return try intake(parsed, settings: settings, program: program, prompter: prompter)
      case "handoff":
        return try handoff(parsed, settings: settings, prompter: prompter)
      case "snooze":
        return try snooze(parsed, settings: settings, prompter: prompter)
      case "wake":
        return try wake(parsed, settings: settings, prompter: prompter)
      case "woken":
        return try woken(parsed, settings: settings)
      case "resume":
        return try resume(parsed, settings: settings, prompter: prompter)
      case "sessions":
        return try sessions(parsed, settings: settings, prompter: prompter)
      case "layout":
        return try layout(parsed, settings: settings)
      case "changes":
        return try changes(parsed, settings: settings, prompter: prompter)
      case "send":
        return try send(parsed, settings: settings, prompter: prompter)
      case "merge":
        return try merge(parsed, settings: settings, prompter: prompter)
      case "adopt":
        return try adopt(parsed, settings: settings)
      case "show":
        return try show(parsed, settings: settings, prompter: prompter)
      case "close":
        return try close(parsed, settings: settings, prompter: prompter)
      case "label":
        return label(parsed, settings: settings)
      case "title":
        return try title(parsed)
      case "note":
        return try note(parsed, prompter: prompter)
      case "holding":
        return holding(parsed, settings: settings)
      case "repository":
        return try repository(settings: settings, prompter: prompter)
      case "cd":
        return try cd(parsed, settings: settings, prompter: prompter)
      case "ticket":
        return ticket(parsed, settings: settings)
      case "version", "--version":
        print(version)
        return 0
      case nil, "help", "--help":
        print(usage(program: program))
        return 0
      default:
        printError(usage(program: program))
        return 2
      }
    } catch let cancelled as PromptCancelled {
      printError("\(cancelled)")
      return 1
    } catch {
      printError("\(error)")
      return 1
    }
  }

  private static func plan(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let herdr = LiveHerdr()
    let plan = SpacePlan.make(
      layout: try herdr.layout(), facts: try herdr.facts(spaces: store.list().map(\.path)), store: store)
    let catchall = store.root + "/" + SpaceName.catchall
    if plan.moves.contains(where: { $0.to.path == catchall }) {
      try store.ensureCatchall()
    }
    if arguments.flag("json") {
      printJSON(plan)
      return 0
    }
    for move in plan.moves {
      print("\(move.terminals.joined(separator: " ")) (\(move.from.tabName)) -> \(move.to.name)")
    }
    for item in plan.ambiguous {
      print("\(item.terminal) (\(item.from.tabName)): several spaces, " + item.candidates.joined(separator: ", "))
    }
    for suggestion in plan.suggestions {
      print(
        "catchall terminals in \(Paths.abbreviate(suggestion.repository)): "
          + suggestion.terminals.joined(separator: " "))
    }
    return 0
  }

  /// Creates the review space of a PR. In a Herdr terminal the other PRs of its tickets are picked here, then it is
  /// filled in a background `hc` terminal labeled with the space, which notes in this one when done; `populateOnly`
  /// is that filling, unattended, checking out the PRs `picked` (`--pick-pr`, `--no-pick`).
  private static func review(
    _ url: String, settings: SpacesSettings, prompter: Prompter, populateOnly: Bool = false,
    picked: [String]? = nil
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "A review space needs a GitHub token")
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let review = SpaceReview(
      actions: actions, pullRequests: GitHubPullRequests(api: api),
      contexts: SpaceContextFinder(actions: actions, interactive: !populateOnly, trustHost: trustPrivateSource),
      interactive: !populateOnly, picked: picked)
    if populateOnly {
      print(try review.populate(url: url).path)
      return 0
    }
    if let existing = review.existing(url: url) {
      print(existing.path)
      return 0
    }
    let background = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] != nil && HcSocket.isAvailable
    guard let space = try review.create(url: url, populate: !background) else {
      return 1
    }
    if background, let reference = SpaceReview.reference(url) {
      let name = SpaceReview.terminalName(reference)
      let program = Bundle.main.executablePath ?? CommandLine.arguments[0]
      let others = try review.pickOtherPullRequests(url: url)
      do {
        try HcSocket.run(
          [program, "space", "review", url, "--populate"] + SpaceReview.pickArguments(others), cwd: space.path,
          name: name,
          labels: ["jm.space": space.path])
        printError("Filling \(space.folder) in the background: hc read \(name)")
      } catch {
        printError("Could not fill it in the background (\(error)), filling it here")
        var here = review
        here.picked = others
        _ = try here.populate(url: url)
      }
    }
    print(space.path)
    return 0
  }

  private static func create(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    var typed = arguments.positionals.joined(separator: " ")
    let checkout = try checkoutToCreateFrom(arguments, typed: typed, settings: settings, prompter: prompter)
    if typed.isEmpty, let checkout {
      typed = try prompter.text(
        "Space name or ticket", initial: SpaceFromCheckout.suggestedName(branch: checkout.branch))
    } else if typed.isEmpty {
      typed = try prompter.text("Space name, ticket or PR URL", initial: "")
    }
    typed = SpaceName.typed(typed)
    let actions = trackedActions(settings: settings, prompter: prompter)
    if let checkout {
      let agent = agentToStart(arguments)
      let space = try actions.create(typed: typed, from: checkout, type: arguments.value("type"))
      return try created(space, arguments, actions: actions, agent: agent)
    }
    if SpaceReview.reference(typed) != nil {
      return try createFromPullRequest(typed, arguments, actions: actions, settings: settings, prompter: prompter)
    }
    if arguments.flag("pick-child"), arguments.positionals.count == 1 {
      typed = try actions.pickEpicOrChild(typed)
    }
    let repositories = try requestedRepositories(arguments, settings: settings, prompter: prompter)
    let agent = agentToStart(arguments)
    let space = try actions.create(typed: typed, repositories: repositories, type: arguments.value("type"))
    return try created(space, arguments, actions: actions, agent: agent)
  }

  /// Returns whether `create` shows the space in Herdr: in a Herdr terminal or with `--show` (the Spaces menu's
  /// Create Space…), unless `--no-show`.
  private static func showsCreated(_ arguments: Arguments) -> Bool {
    let inHerdr = !(ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? "").isEmpty
    return (inHerdr || arguments.flag("show")) && !arguments.flag("no-show")
  }

  /// Returns the agent `created` starts once the space shows in Herdr (`$AGENT`, else Claude), without asking; nil
  /// with `--no-agent`, or when it does not show (see `showsCreated`).
  private static func agentToStart(_ arguments: Arguments) -> String? {
    guard showsCreated(arguments), !arguments.flag("no-agent") else {
      return nil
    }
    return SpaceRun.agent(preferred: ProcessInfo.processInfo.environment["AGENT"])
  }

  /// Prints the path of the space `create` made, its `--origin` recorded first (see `SpaceActions.record(origin:in:)`),
  /// then, when it shows (see `showsCreated`), shows its Herdr space,
  /// opened with a shell in its `start` folder (its only repository's, else its root), a failure only reported, and starts
  /// `agent` (see `agentToStart`) at its root in a new tab, focused.
  private static func created(_ space: Space, _ arguments: Arguments, actions: SpaceActions, agent: String?) throws
    -> Int32
  {
    if let origin = arguments.value("origin") {
      try actions.record(origin: origin, in: space)
    }
    print(space.path)
    guard showsCreated(arguments) else {
      return 0
    }
    do {
      try showInHerdr(space, folder: space.start, focus: false)
    } catch {
      printError("Could not show \(space.displayName) in Herdr: \(error)")
    }
    guard let tool = agent else {
      return 0
    }
    do {
      let herdr = LiveHerdr()
      let reply = try herdr.open(
        space, folder: space.root, argv: SpaceRun.agentProgram(tool: tool), tabName: nil, window: nil)
      if let terminal = SpaceRun.terminal(inReply: reply) {
        try herdr.focus(terminal: terminal)
      }
    } catch {
      printError("Could not start \(tool) in \(space.displayName): \(error)")
    }
    return 0
  }

  /// Returns the checkout `create` takes the repository and branch of: `--from`'s, the one picked among the clones on a
  /// branch with `--from-checkout`, else the current folder's when it is on a branch other than its default one and
  /// the answer to using it is yes; none with repositories given or a PR URL typed, or in the spaces folder.
  private static func checkoutToCreateFrom(
    _ arguments: Arguments, typed: String, settings: SpacesSettings, prompter: Prompter
  ) throws -> SpaceCheckout? {
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    if let from = arguments.value("from") {
      let folder = Paths.resolve(from, base: FileManager.default.currentDirectoryPath)
      guard let checkout = SpaceFromCheckout.checkout(at: folder, clones: clones) else {
        throw SpaceStore.Failure(description: "\(from) is not a checkout on a branch other than its default one")
      }
      return checkout
    }
    if arguments.flag("from-checkout") {
      let candidates = SpaceFromCheckout.candidates(clones)
      guard !candidates.isEmpty else {
        throw SpaceStore.Failure(description: "No clone in \(settings.checkouts) is on a branch other than its default")
      }
      let picked = try prompter.pickOne(
        "Checkout to create the space from", items: candidates.map { "\($0.repository.name) on \($0.branch)" })
      return candidates[picked]
    }
    let given = !arguments.values("repository").isEmpty || arguments.flag("no-repositories")
    let current = SpaceStore.normalize(FileManager.default.currentDirectoryPath)
    let root = SpaceStore.normalize(Paths.expand(settings.root))
    guard !given, SpaceReview.reference(SpaceName.typed(typed)) == nil, current != root,
      !current.hasPrefix(root + "/"), let checkout = SpaceFromCheckout.checkout(at: current, clones: clones)
    else {
      return nil
    }
    let question =
      "Create it from \(checkout.repository.name) on \(checkout.branch), moving the branch to its worktree?"
    return try prompter.confirm(question, default: true) ? checkout : nil
  }

  /// Creates the task space of the PR at `url` with it checked out, and the repositories of `--repository`
  /// only, printing its path.
  private static func createFromPullRequest(
    _ url: String, _ arguments: Arguments, actions: SpaceActions, settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "A space of a PR needs a GitHub token")
    }
    let repositories =
      arguments.values("repository").isEmpty
      ? [] : try requestedRepositories(arguments, settings: settings, prompter: prompter)
    let agent = agentToStart(arguments)
    let interactive = !(prompter is TerminalPrompter) || TerminalPrompter.isInteractive()
    let review = SpaceReview(
      actions: actions, pullRequests: GitHubPullRequests(api: api),
      contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
      interactive: interactive)
    guard
      let space = try review.createSpace(url: url, repositories: repositories, type: arguments.value("type"))
    else {
      return 1
    }
    return try created(space, arguments, actions: actions, agent: agent)
  }

  private static func add(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let present = Set(
      space.config.repositories.map { $0.repository.split(separator: "/").suffix(2).joined(separator: "/") })
    let repositories = try requestedRepositories(arguments, settings: settings, prompter: prompter, exclude: present)
    guard !repositories.isEmpty else {
      printError("No repository to add")
      return 1
    }
    let actions = trackedActions(settings: settings, prompter: prompter)
    let added = try actions.add(to: space, repositories: repositories, type: arguments.value("type"))
    guard arguments.flag("folders") else {
      print(added.path)
      return 0
    }
    let before = Set(space.config.repositories.map(\.path))
    for repository in added.config.repositories where !before.contains(repository.path) {
      print(added.path + "/" + repository.path)
    }
    return 0
  }

  /// Returns the repositories of `--repository` (even one `exclude` names, e.g. a second worktree of a repository), cloned when missing,
  /// else those picked, but those `exclude` names; none with `--no-repositories`.
  static func requestedRepositories(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, exclude: Set<String> = []
  ) throws -> [RepositoryRequest] {
    let clones = LocalRepositories.list(checkouts: settings.checkouts)
    var rows: [RepositoryPicker.Row] = []
    for reference in arguments.values("repository") {
      if let clone = LocalRepositories.resolve(reference, in: clones) {
        rows.append(RepositoryPicker.Row(repository: clone.name, source: "cloned", path: clone.path))
      } else if let target = GitClone.target(reference) {
        rows.append(RepositoryPicker.Row(repository: target.name, source: nil))
      } else {
        throw SpaceStore.Failure(description: "\(reference) names no repository")
      }
    }
    let explicit = !rows.isEmpty || arguments.flag("no-repositories")
    let picker = RepositoryPicker(
      settings: settings, prompter: prompter, report: printError,
      gitHubRepositories: explicit ? [] : gitHubRepositories(),
      saveFavorites: savePrivateFavorites)
    if explicit {
      return try picker.resolve(rows, clones: clones)
    }
    return try picker.pick(exclude: exclude)
  }

  /// Returns the cached GitHub repositories: fetched now when there is no cache yet, and refreshed in the background when it
  /// is older than a day.
  private static func gitHubRepositories() -> [String] {
    if let cache = GitHubRepositoryList.load() {
      if Date().timeIntervalSince(cache.updated) > 24 * 3600 {
        refreshInBackground()
      }
      return cache.repositories
    }
    guard GitHubClient.hasToken else {
      return []
    }
    printError("Fetching your GitHub repositories once, `space repositories --refresh` fetches them again…")
    do {
      return try GitHubRepositoryList.refresh(try GitHubClient.api()).repositories
    } catch {
      printError("Could not list your GitHub repositories, showing the clones only: \(error)")
      return []
    }
  }

  /// Starts `<this program> space repositories --refresh` without waiting for it.
  private static func refreshInBackground() {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    process.arguments = ["space", "repositories", "--refresh"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }

  /// Writes `favorites` to `spaces.favoriteRepositories` of the private settings.
  private static func savePrivateFavorites(_ favorites: [String]) throws {
    try SpacesSettingsFile.editPrivate { SpacesSettingsFile.setList("favoriteRepositories", to: favorites, in: $0) }
  }

  private static func trustPrivateSource(_ host: String) throws {
    try SpacesSettingsFile.editPrivate { SpacesSettingsFile.appendContextSource(host, to: $0) }
  }

  private static func repositories(_ arguments: Arguments) throws -> Int32 {
    let repositories =
      arguments.flag("refresh")
      ? try GitHubRepositoryList.refresh(try GitHubClient.api()).repositories : gitHubRepositories()
    if arguments.flag("json") {
      printJSON(repositories)
    } else {
      for repository in repositories {
        print(repository)
      }
    }
    return 0
  }

  private static func clone(_ arguments: Arguments, settings: SpacesSettings) throws -> Int32 {
    let targets = try arguments.positionals.map { reference -> GitClone.Target in
      guard let target = GitClone.target(reference) else {
        throw SpaceStore.Failure(description: "\(reference) names no repository; a bare name needs GITHUB_WORK_ORG")
      }
      return target
    }
    guard !targets.isEmpty else {
      throw SpaceStore.Failure(description: "clone needs a repository, e.g. `clone org/repository`")
    }
    let result = GitClone.clone(targets, checkouts: settings.checkouts)
    for target in targets {
      if let folder = result.folders[target.path] {
        print(folder)
      }
    }
    result.failures.forEach(printError)
    return result.failures.isEmpty ? 0 : 1
  }

  private static func context(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard arguments.positionals.first == "add", arguments.positionals.count == 2 else {
      throw SpaceStore.Failure(description: "usage: context add <url|folder> [--note <why>]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addContext(arguments.positionals[1], note: arguments.value("note"), to: space)
    return 0
  }

  private static func pullRequest(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Int32
  {
    if arguments.positionals.first == "checkout", arguments.positionals.count == 2 {
      return try checkOut(arguments.positionals[1], arguments, settings: settings, prompter: prompter)
    }
    guard arguments.positionals.first == "add", arguments.positionals.count == 2 else {
      throw SpaceStore.Failure(description: "usage: pr add <url> [--draft] | pr checkout <url>")
    }
    guard
      let space = try currentSpace(
        arguments, settings: settings, prompter: prompter, offering: nil, pullRequest: arguments.positionals[1])
    else {
      throw SpaceStore.Failure(description: "No space picked")
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    try actions.addPullRequest(
      arguments.positionals[1], state: arguments.flag("draft") ? "draft" : "open", to: space)
    return 0
  }

  /// Checks a PR out as a worktree of the current space, else the one picked, printing the space's path. The picker
  /// offers a new work space of the PR first (see `SpaceReview.createSpace`), which `--new` makes without asking.
  private static func checkOut(
    _ url: String, _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter
  ) throws -> Int32 {
    guard let api = try? GitHubClient.api() else {
      throw SpaceStore.Failure(description: "Checking a PR out needs a GitHub token")
    }
    let newSpace = "New space for " + SpaceReview.label(url)
    let picked =
      arguments.flag("new")
      ? nil
      : try currentSpace(arguments, settings: settings, prompter: prompter, offering: newSpace, pullRequest: url)
    guard let space = picked else {
      let actions = trackedActions(settings: settings, prompter: prompter)
      let interactive = !(prompter is TerminalPrompter) || TerminalPrompter.isInteractive()
      let review = SpaceReview(
        actions: actions, pullRequests: GitHubPullRequests(api: api),
        contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
        interactive: interactive)
      guard let created = try review.createSpace(url: url) else {
        return 1
      }
      print(created.path)
      return 0
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    guard
      try SpaceReview(actions: actions, pullRequests: GitHubPullRequests(api: api)).checkOut(url: url, into: space)
        != nil
    else {
      return 1
    }
    print(space.path)
    return 0
  }

  private static func task(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard arguments.positionals.first == "add", arguments.positionals.count >= 2 else {
      throw SpaceStore.Failure(description: "usage: task add <ticket>... [--space <space>]")
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let actions = trackedActions(settings: settings, prompter: prompter)
    var keys = Array(arguments.positionals.dropFirst())
    if arguments.flag("pick-child") {
      keys = try keys.map { try actions.pickEpicOrChild($0) }
    }
    try actions.record(tasks: keys, in: space)
    printError("Added \(keys.map(actions.link).joined(separator: ", ")) to \(space.folder)")
    print(space.path)
    return 0
  }

  /// Returns the actions of `create` and `add`, with the live trackers.
  static func trackedActions(settings: SpacesSettings, prompter: Prompter) -> SpaceActions {
    let tracking = SpaceTransitions(
      trackers: Trackers.live(defaultName: settings.defaultTracker), prompter: prompter, report: printError)
    return SpaceActions(settings: settings, prompter: prompter, report: printError, tracking: tracking)
  }

  private static func move(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let source = try currentSpace(arguments, settings: settings, prompter: prompter)
    let repositories = source.config.repositories
    guard !repositories.isEmpty else {
      throw SpaceStore.Failure(description: "\(source.folder) has no repository")
    }
    var paths = arguments.positionals
    if paths.isEmpty {
      let picked = try prompter.pick(
        "Repositories to move", items: repositories.map(\.path), multiple: true, preselected: [])
      paths = picked.map { repositories[$0].path }
    }
    guard !paths.isEmpty else {
      return 1
    }
    let store = SpaceStore(root: settings.root)
    let actions = trackedActions(settings: settings, prompter: prompter)
    let target: Space
    if let name = arguments.value("to") {
      target = try store.find(name) ?? actions.create(typed: name, repositories: [])
    } else {
      let others = store.list().filter { $0.path != source.path }
      let items = ["A new space…"] + others.map(\.folder)
      let picked = try prompter.pickOne("Move to", items: items, preselected: others.isEmpty ? 0 : 1)
      if picked == 0 {
        target = try actions.create(typed: try prompter.text("New space name or ticket", initial: ""), repositories: [])
      } else {
        target = others[picked - 1]
      }
    }
    guard let moved = try SpaceMove(actions: actions, terminals: HerdrTerminals()).move(paths, from: source, to: target)
    else {
      return 1
    }
    print(moved.path)
    return 0
  }

  /// Renames the current space, else the one picked, after the positionals, else the name asked (its ticket's title
  /// offered), its folder too with `--folder`, printing its path.
  private static func rename(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let folder = arguments.flag("folder")
    if arguments.flag("all") {
      return renameAll(settings: settings, prompter: prompter, folders: folder)
    }
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    var name = arguments.positionals.joined(separator: " ")
    if name.isEmpty {
      name = try prompter.text(
        "New name of \(folder ? space.folder : space.displayName)", initial: SpaceRename.suggestion(for: space))
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    guard
      let renamed = try SpaceRename(actions: actions, terminals: HerdrTerminals()).rename(
        space, to: name, folder: folder)
    else {
      return 1
    }
    print(renamed.path)
    return 0
  }

  /// Renames every dated space after the name `rename` offers, their folders too with `folders`.
  private static func renameAll(settings: SpacesSettings, prompter: Prompter, folders: Bool) -> Int32 {
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    return SpaceRename(actions: actions, terminals: HerdrTerminals()).renameAll(folders: folders) ? 0 : 1
  }

  /// Arranges Herdr, asking what to do with each space without a Herdr space unless `--open-missing` opens them all,
  /// and with each stray terminal unless `--keep-strays` keeps them all.
  private static func arrange(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let caller = arguments.value("return-to") ?? ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? ""
    defer {
      if !caller.isEmpty, !arguments.flag("dry-run") {
        do {
          try LiveHerdr().focus(terminal: caller)
        } catch {
          printError("Could not go back to \(caller): \(error)")
        }
      }
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    var arrange = SpaceArrange(
      store: SpaceStore(root: settings.root), report: { print($0) },
      prompter: arguments.flag("open-missing") ? nil : prompter,
      remove: { space in
        try removeChecked(space, removal: removal, settings: settings, prompter: prompter)
      },
      resume: { space in
        let (recorded, sessions) = try lastSessions(of: space, settings: settings)
        if !sessions.isEmpty {
          try reopen(sessions, in: recorded, herdr: LiveHerdr())
        }
      }, strayPrompter: arguments.flag("keep-strays") ? nil : prompter)
    arrange.askMissing = arguments.flag("ask-missing")
    arrange.restore = { path in
      let folder = (path as NSString).lastPathComponent
      guard let archived = SpaceStore(root: settings.root).list(archived: true).first(where: { $0.folder == folder })
      else {
        return nil
      }
      return try removal.restore(archived)
    }
    try arrange.arrange(dryRun: arguments.flag("dry-run"), closeUnmanaged: arguments.flag("close-unmanaged"))
    return 0
  }

  private static func remove(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let outside =
      arguments.positionals.isEmpty && arguments.value("space") == nil && !arguments.flag("done")
      && SpaceStore(root: settings.root).which(FileManager.default.currentDirectoryPath, homeRoot: false).isEmpty
    if arguments.flag("pick") || outside {
      return try removePickedWithStatus(
        arguments, settings: settings, prompter: prompter, sync: !arguments.flag("force"))
    }
    var space: Space
    if arguments.flag("done") {
      let done = SpaceStatus.closable(SpaceStore(root: settings.root).list(), settings: settings)
      guard !done.isEmpty else {
        throw SpaceStore.Failure(
          description: "No space to close: none is done, empty, or ephemeral and stale")
      }
      space =
        done[
          try prompter.pickOne(
            "Remove the space to close",
            items: done.map { SpaceStatus.label(of: $0, status: .of($0, settings: settings)) })]
    } else {
      space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    }
    if !arguments.flag("force") {
      switch try checkedBeforeRemoval(space, settings: settings, prompter: prompter) {
      case .remove(let synced): space = synced
      case .merged(let status): return status
      case .aborted: return 1
      }
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    let tickets = TicketQuestions(leaveAll: arguments.flag("keep-tickets"))
    guard let archived = try removal.remove(space, force: arguments.flag("force"), tickets: tickets) else {
      printError("Aborted: \(space.folder) is untouched past that point")
      return 1
    }
    print(archived)
    return 0
  }

  /// Runs `space history [git arguments...]`: git on the spaces' history (`SpacesHistory`), `log --stat` without
  /// arguments, attached to the terminal.
  private static func history(_ arguments: [String], settings: SpacesSettings) throws -> Int32 {
    let history = SpacesHistory(root: SpaceStore(root: settings.root).root, report: printError)
    try history.ensure()
    return try Shell.runAttached(
      "git", history.arguments(arguments.isEmpty ? ["log", "--stat"] : arguments), in: history.root)
  }

  /// What to do with a space about to be removed, see `checkedBeforeRemoval`.
  private enum RemovalCheck {
    /// Remove it, as synced.
    case remove(Space)
    /// Its open PRs were merged first (`space merge`, which offered to remove it), exiting with the status.
    case merged(Int32)
    case aborted
  }

  /// Checks `space` before any removal but a forced one: synced first, then, with PRs still open (closed and merged
  /// ones are fine), asks to merge them first (`space merge`), remove it anyway or abort; its tickets not done are
  /// offered Done by the removal itself (`SpaceRemoval.offerDone`).
  private static func checkedBeforeRemoval(_ given: Space, settings: SpacesSettings, prompter: Prompter) throws
    -> RemovalCheck
  {
    let space = syncedBeforeRemoval(given, settings: settings, prompter: prompter)
    guard let question = SpaceMerge.openQuestion(space) else {
      return .remove(space)
    }
    switch try prompter.pickOne(question, items: SpaceMerge.openChoices) {
    case 0: return .merged(try merge(space, settings: settings, prompter: prompter))
    case 1: return .remove(space)
    default:
      printError("Aborted: \(space.folder) is untouched")
      return .aborted
    }
  }

  /// Removes `space` once `checkedBeforeRemoval` allows it, returning its archive; nil when kept (aborted, or its PRs
  /// merged first, `space merge` having offered to remove it).
  static func removeChecked(_ space: Space, removal: SpaceRemoval, settings: SpacesSettings, prompter: Prompter)
    throws -> String?
  {
    guard case .remove(let synced) = try checkedBeforeRemoval(space, settings: settings, prompter: prompter) else {
      return nil
    }
    return try removal.remove(synced)
  }

  /// Returns `space` synced (its PRs and tickets as GitHub and the tracker have them now), so `rm` asks about the
  /// open PRs and tickets as they are; `space` as it was when the sync fails, reported.
  private static func syncedBeforeRemoval(_ space: Space, settings: SpacesSettings, prompter: Prompter) -> Space {
    do {
      return try networkSync(settings: settings, prompter: prompter, interactive: false).sync(
        space, store: SpaceStore(root: settings.root))
    } catch {
      printError("Could not sync \(space.displayName), going on with its last sync: \(error)")
      return space
    }
  }

  /// `space rm --pick`: removes the spaces picked among the dated ones, the closable ones preselected, once confirmed,
  /// each shown with `label` (its folder and mark by default); unless `--force`, a space with open PRs asks to merge
  /// them first, remove it anyway or keep it, see `SpaceMerge.askAboutOpen`.
  private static func removePicked(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, label: ((Space) -> String)? = nil
  ) throws -> Int32 {
    let offered = SpaceRemoval.offered(SpaceStore(root: settings.root).list(), settings: settings)
    guard !offered.spaces.isEmpty else {
      throw SpaceStore.Failure(description: "No space to remove")
    }
    var picked = try prompter.pick(
      "Spaces to remove (the done, empty and stale ephemeral ones picked)",
      items: offered.spaces.map { label?($0) ?? SpaceStatus.label(of: $0, status: .of($0, settings: settings)) },
      multiple: true,
      preselected: offered.preselected
    ).map { offered.spaces[$0] }
    guard !picked.isEmpty else {
      throw PromptCancelled("No space picked")
    }
    let list = picked.map { "  " + $0.folder }.joined(separator: "\n")
    guard try prompter.confirm("Remove these \(picked.count) space(s)?\n\(list)", default: false) else {
      printError("Aborted: no space removed")
      return 1
    }
    if !arguments.flag("force") {
      picked = try SpaceMerge.askAboutOpen(
        picked, prompter: prompter,
        merge: { _ = try merge($0, settings: settings, prompter: prompter) }, report: printError)
      guard !picked.isEmpty else {
        return 0
      }
    }
    let tickets = TicketQuestions(leaveAll: arguments.flag("keep-tickets"))
    if !tickets.leaveAll, !arguments.flag("force"), let question = TicketQuestions.upFrontQuestion(picked) {
      tickets.leaveAll = try prompter.pickOne(question, items: TicketQuestions.upFront) == 1
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    let removed = removal.remove(picked, force: arguments.flag("force"), tickets: tickets)
    for archived in removed.archived {
      print(archived)
    }
    guard removed.failed.isEmpty else {
      printError("Kept \(removed.failed.count) space(s): " + removed.failed.joined(separator: ", "))
      return 1
    }
    return 0
  }

  private static func restore(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let archived = SpaceStore(root: settings.root).list(archived: true)
    guard !archived.isEmpty else {
      throw SpaceStore.Failure(description: "No archived space")
    }
    let space: Space
    if let name = arguments.positionals.first {
      guard let found = archived.first(where: { $0.folder == name || SpaceName.undated($0.folder) == name }) else {
        throw SpaceStore.Failure(description: "No archived space \(name)")
      }
      space = found
    } else {
      space = archived[try prompter.pickOne("Restore", items: archived.map(\.folder))]
    }
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let restored = try SpaceRemoval(actions: actions, terminals: HerdrTerminals()).restore(space)
    print(restored.path)
    if !arguments.flag("no-show"), try showInHerdr(restored, folder: restored.start, focus: false) {
      offerResume(restored, settings: settings, prompter: prompter)
    }
    return 0
  }

  /// Returns the network sync of this machine: the trackers, and the PRs through GitHub when a token is found.
  /// Syncs every space unattended, the links of unknown sources left for the next interactive sync; one failing does
  /// not stop the others.
  private static func syncAll(settings: SpacesSettings, prompter: Prompter) -> Int32 {
    let store = SpaceStore(root: settings.root)
    let failures = syncEverySpace(store: store, settings: settings, prompter: prompter)
    for space in SpaceStatus.closable(store.list(), settings: settings) {
      print(space.path)
    }
    return failures.isEmpty ? 0 : 1
  }

  /// Runs `space status [--no-sync] [--json] [--remove]`, see the usage.
  private static func status(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let failures =
      arguments.flag("no-sync")
      ? [] : syncEverySpaceShowingProgress(store: store, settings: settings, prompter: prompter)
    let rows = statusRows(store: store, settings: settings)
    if arguments.flag("json") {
      printJSON(rows)
    } else if !(prompter is JSONPrompter) {
      for line in SpaceStatusReport.table(rows) {
        print(line)
      }
    }
    if arguments.flag("remove") {
      return try removePicked(arguments, settings: settings, prompter: prompter, label: statusLabels(rows))
    }
    return failures.isEmpty ? 0 : 1
  }

  /// Returns the `space status` row of each space of `store`.
  private static func statusRows(store: SpaceStore, settings: SpacesSettings) -> [SpaceStatusRow] {
    return store.list().map { space in
      let status = SpaceStatus.of(space, settings: settings)
      return SpaceStatusReport.row(space, status: status, closable: SpaceStatus.isClosable(space, status: status))
    }
  }

  /// Returns the label of a space in the removal picker: its `space status` row among `rows`, else its folder.
  private static func statusLabels(_ rows: [SpaceStatusRow]) -> (Space) -> String {
    let labels = Dictionary(rows.map { ($0.path, SpaceStatusReport.label($0)) }) { first, _ in first }
    return { labels[$0.path] ?? $0.folder }
  }

  /// `space rm --pick`, and `space rm` outside a space: syncs every space first when `sync`, its progress shown, then
  /// picks the spaces to remove, each labeled as `space status` shows it.
  private static func removePickedWithStatus(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, sync: Bool
  ) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    if sync {
      _ = syncEverySpaceShowingProgress(store: store, settings: settings, prompter: prompter)
    }
    return try removePicked(
      arguments, settings: settings, prompter: prompter,
      label: statusLabels(statusRows(store: store, settings: settings)))
  }

  /// Syncs every space of `store` (see `syncEverySpace`), at a terminal its progress on one line, erased once done, its
  /// failures kept; returns the failures.
  private static func syncEverySpaceShowingProgress(store: SpaceStore, settings: SpacesSettings, prompter: Prompter)
    -> [String]
  {
    let line = StatusLine.ofStandardError()
    statusLine.withLock { $0 = line }
    printError("Syncing every space…")
    let failures = syncEverySpace(store: store, settings: settings, prompter: prompter)
    statusLine.withLock { $0 = nil }
    line?.finish()
    if line != nil {
      failures.forEach(printError)
    }
    return failures
  }

  /// Syncs every space of `store` unattended, records their agent sessions and renames their Herdr spaces; returns
  /// why each that failed did, each reported.
  private static func syncEverySpace(store: SpaceStore, settings: SpacesSettings, prompter: Prompter) -> [String] {
    let sync = Concurrent.Shared(networkSync(settings: settings, prompter: prompter, interactive: false))
    let failed = Concurrent.Locked<[String]>([])
    _ = try? Concurrent.map(store.list(), workers: syncWorkers) { space in
      do {
        try sync.value.sync(space, store: store)
      } catch {
        let message = "Could not sync \(space.folder): \(error)"
        failed.withLock { $0.append(message) }
        printError(message)
      }
    }
    recordSessions(store.list(), store: store)
    restorePaneless(in: store.list())
    followHerdrNames(of: store.list())
    SpacesHistory(root: store.root, report: printError).commit("sync --all")
    return failed.withLock { $0 }
  }

  /// The status line the reports of a long run go to, one replacing the other, when set (`space status` syncing at a
  /// terminal); nil writes them as lines.
  static let statusLine = Concurrent.Locked<StatusLine?>(nil)

  /// Records the agent sessions of `spaces`, see `SpaceSessions.record`, a failure only reported; returns the spaces as
  /// written, as given on a failure.
  @discardableResult
  static func recordSessions(_ spaces: [Space], store: SpaceStore) -> [Space] {
    do {
      return try SpaceSessions.record(
        spaces, store: store, finder: AgentSessionFinder(), terminals: SpaceSessions.liveTerminals())
    } catch {
      printError("Could not record the agent sessions: \(error)")
      return spaces
    }
  }

  /// Puts back the running terminals of `spaces` that Herdr shows in no pane, see `PanelessTerminals.restore`, a
  /// failure only reported.
  private static func restorePaneless(in spaces: [Space]) {
    do {
      try PanelessTerminals.restore(in: spaces, report: printError)
    } catch {
      printError("Could not put back the terminals without a pane: \(error)")
    }
  }

  /// Renames the Herdr spaces of `spaces` after them, see `SpaceArrange.followNames`, a failure only reported.
  private static func followHerdrNames(of spaces: [Space]) {
    do {
      try SpaceArrange.followNames(of: spaces, report: printError)
    } catch {
      printError("Could not rename their Herdr spaces: \(error)")
    }
  }

  /// Spaces `sync --all` syncs at once, each sending up to `SpaceNetworkSync.workers` requests.
  static let syncWorkers = 4

  /// Removes the orphans of the spaces deleted without `space rm`, deletes the archives older than
  /// `spaces.archiveDays`, archives the intake folders idle for `spaces.ephemeralDays`, then prints the scratch spaces idle for `spaces.scratchIdleDays` (`scratch<tab><path>`) and
  /// the spaces whose PRs are all merged (`merged<tab><path>`), or with `--archive` asks which of them to remove, the
  /// merged ones offering Done for their tickets.
  private static func prune(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    SpaceOrphanRemoval(root: store.root, checkouts: settings.checkouts, report: printError).remove(spaces: store.list())
    let maintenance = SpaceMaintenance(store: store, terminals: HerdrTerminals())
    printError("Deleting the archives older than \(settings.archiveDays) days…")
    for space in try maintenance.prune(days: settings.archiveDays) {
      printError("Deleted the archived \(space.folder)")
    }
    printError("Archiving the intake folders idle for \(settings.ephemeralDays) days…")
    let intakes = try maintenance.archiveIntakes(days: settings.ephemeralDays)
    for path in intakes {
      printError("Archived the intake folder \(Paths.abbreviate(path))")
    }
    if !intakes.isEmpty {
      SpacesHistory(root: store.root, report: printError).commit("prune: archive \(intakes.count) intake folders")
    }
    printError("Looking for the scratch spaces idle for \(settings.scratchIdleDays) days…")
    let idle = try maintenance.idleScratch(days: settings.scratchIdleDays)
    let idlePaths = Set(idle.map(\.path))
    let merged = SpaceMaintenance.merged(store.list()).filter { !idlePaths.contains($0.path) }
    guard arguments.flag("archive") else {
      for space in idle {
        print("scratch\t" + space.path)
      }
      for space in merged {
        print("merged\t" + space.path)
      }
      return 0
    }
    guard !idle.isEmpty || !merged.isEmpty else {
      printError("No idle scratch space, nor any whose PRs are all merged")
      return 0
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    if !idle.isEmpty {
      let picked = try prompter.pick(
        "Scratch spaces idle for \(settings.scratchIdleDays) days to archive", items: idle.map(\.folder),
        multiple: true, preselected: Set(idle.indices))
      for index in picked {
        _ = try removeChecked(idle[index], removal: removal, settings: settings, prompter: prompter)
      }
    }
    guard !merged.isEmpty else {
      return 0
    }
    let picked = try prompter.pick(
      "Spaces whose PRs are all merged to remove (each open ticket offered Done)",
      items: merged.map { SpaceStatus.label(of: $0, status: .of($0, settings: settings)) }, multiple: true,
      preselected: Set(merged.indices)
    ).map { merged[$0] }
    let removed = removal.remove(picked, force: false, tickets: TicketQuestions())
    for archived in removed.archived {
      print(archived)
    }
    return removed.failed.isEmpty ? 0 : 1
  }

  static func networkSync(
    settings: SpacesSettings, prompter: Prompter, interactive: Bool = true
  ) -> SpaceNetworkSync {
    let actions = SpaceActions(settings: settings, prompter: prompter, report: printError)
    let pullRequests = (try? GitHubClient.api()).map { GitHubPullRequests(api: $0) }
    if pullRequests == nil {
      printError("No GitHub token: the PRs are left as they are")
    }
    return SpaceNetworkSync(
      settings: settings, trackers: Trackers.live(defaultName: settings.defaultTracker), pullRequests: pullRequests,
      contexts: SpaceContextFinder(actions: actions, interactive: interactive, trustHost: trustPrivateSource),
      reviews: pullRequests.map { SpaceReview(actions: actions, pullRequests: $0) }, report: printError)
  }

  /// Returns the ticket of a command and its tracker: in a space worktree, its branch's; else the one picked among
  /// the space's tickets, the folder's preselected, the only one picking itself.
  /// Returns the ticket of the branch of the space worktree holding the current folder, nil outside one or when its
  /// branch names none.
  private static func branchTicket(in space: Space, settings: SpacesSettings, prompter: Prompter) -> SpaceTask? {
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    guard let location = helper.locate(FileManager.default.currentDirectoryPath),
      let branch = SpaceGit.branch(at: location.folder),
      let key = settings.branchTemplate(space: space.config, repository: location.repository.name).ticket(in: branch)
    else {
      return nil
    }
    return space.config.tasks.first { $0.key == key } ?? SpaceTask(key: key)
  }

  private static func chosenTicket(in space: Space, settings: SpacesSettings, prompter: Prompter) throws -> SpaceTask {
    if let task = branchTicket(in: space, settings: settings, prompter: prompter) {
      return task
    }
    let tickets = space.tickets
    guard !tickets.isEmpty else {
      throw SpaceStore.Failure(description: "\(space.folder) has no ticket")
    }
    let key = tickets[try tickets.count == 1 ? 0 : prompter.pickOne("Ticket", items: tickets, preselected: 0)]
    return space.config.tasks.first { $0.key == key } ?? SpaceTask(key: key)
  }

  private static func transition(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    if arguments.flag("start") {
      let tickets = branchTicket(in: space, settings: settings, prompter: prompter).map { [$0.key] } ?? space.tickets
      guard !tickets.isEmpty else {
        throw SpaceStore.Failure(description: "\(space.folder) has no ticket")
      }
      trackedActions(settings: settings, prompter: prompter).startProgress(on: tickets, in: space)
      return 0
    }
    let task = try chosenTicket(in: space, settings: settings, prompter: prompter)
    let transitions = SpaceTransitions(
      trackers: Trackers.live(defaultName: settings.defaultTracker), prompter: prompter, report: printError)
    let done = try transitions.transition(
      task.key, tracker: task.tracker, filter: arguments.positionals.joined(separator: " "))
    return done == nil ? 1 : 0
  }

  private static func browse(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let trackers = Trackers.live(defaultName: settings.defaultTracker)
    var items: [(label: String, url: String)] = []
    for key in space.tickets {
      let task = space.config.tasks.first { $0.key == key }
      let url = try task?.url ?? trackers.tracker(task?.tracker).url(of: key)
      items.append(("\(key)" + (task?.title.map { ": \($0)" } ?? ""), url))
    }
    for pr in space.config.prs {
      items.append((pr.url + (pr.state.map { " (\($0))" } ?? ""), pr.url))
    }
    guard !items.isEmpty else {
      throw SpaceStore.Failure(description: "\(space.folder) has no ticket or PR")
    }
    let picked = try items.count == 1 ? 0 : prompter.pickOne("Open", items: items.map(\.label))
    try SpaceCd.openURL(items[picked].url)
    return 0
  }

  private static func agent(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let synced = try SpaceSync(settings: settings).syncLocal(space, store: SpaceStore(root: settings.root))
    print(synced.root)
    for folder in SpaceAgentsFile.extraFolders(synced) {
      print(folder)
    }
    return 0
  }

  private static func branch(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let title = arguments.positionals.joined(separator: " ")
    guard !title.isEmpty else {
      throw SpaceStore.Failure(description: "branch needs the commit title")
    }
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    if let name = try helper.name(
      title: title, at: FileManager.default.currentDirectoryPath, givenType: arguments.value("type"))
    {
      print(name)
    }
    return 0
  }

  private static func worktree(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    guard let branch = arguments.positionals.first else {
      throw SpaceStore.Failure(description: "worktree needs the branch")
    }
    let helper = SpaceBranch(actions: SpaceActions(settings: settings, prompter: prompter, report: printError))
    print(try helper.addWorktree(branch: branch, at: FileManager.default.currentDirectoryPath))
    return 0
  }

  /// Returns the space of `--space`, else the one holding the current folder (a `root: ~` space only through
  /// `--space`), else the one picked, newest first.
  static func currentSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws
    -> Space
  {
    guard let space = try currentSpace(arguments, settings: settings, prompter: prompter, offering: nil) else {
      throw SpaceStore.Failure(description: "No space picked")
    }
    return space
  }

  /// Returns the space of `--space`, else the one holding the current folder, else the one picked: the spaces already
  /// holding `pullRequest` (a PR URL) listed first and marked so, then `offering` (when set), nil when it is picked or
  /// when there is no space to pick, then the other spaces.
  private static func currentSpace(
    _ arguments: Arguments, settings: SpacesSettings, prompter: Prompter, offering: String?,
    pullRequest: String? = nil
  ) throws -> Space? {
    let store = SpaceStore(root: settings.root)
    if let name = arguments.value("space") {
      guard let space = store.find(name) else {
        throw SpaceStore.Failure(description: "No space \(name) in \(settings.root)")
      }
      return space
    }
    let matches = store.which(FileManager.default.currentDirectoryPath, homeRoot: false)
    if matches.count == 1 {
      return matches[0].space
    }
    if matches.isEmpty, !arguments.flag("all"), let space = terminalSpace(store) {
      return space
    }
    let spaces = matches.isEmpty ? store.list().sorted { $0.folder > $1.folder } : matches.map(\.space)
    guard !spaces.isEmpty else {
      if offering != nil {
        return nil
      }
      throw SpaceStore.Failure(description: "No space in \(settings.root): create one with `space create`")
    }
    let ordered = pullRequest.map { SpaceReview.holdingFirst(spaces, url: $0) } ?? spaces.map { ($0, false) }
    let holding = ordered.filter(\.holds).map(\.space)
    let others = ordered.filter { !$0.holds }.map(\.space)
    let label = { (space: Space) in SpaceStatus.label(of: space, status: .of(space, settings: settings)) }
    let already = pullRequest.map { "  ← already holds " + SpaceReview.label($0) } ?? ""
    let items = holding.map { label($0) + already } + (offering.map { [$0] } ?? []) + others.map(label)
    let picked = try prompter.pickOne("Space", items: items)
    if picked < holding.count {
      return holding[picked]
    }
    let offered = offering == nil ? 0 : 1
    return picked < holding.count + offered ? nil : others[picked - holding.count - offered]
  }

  private static func pick(_ arguments: Arguments, prompter: Prompter) throws -> Int32 {
    var lines: [String] = []
    while let line = readLine() {
      lines.append(line)
    }
    guard !lines.isEmpty else {
      return 1
    }
    let selected = Set(arguments.values("select"))
    let preselected = Set(lines.indices.filter { selected.contains(lines[$0]) })
    let picked = try prompter.pick(
      arguments.value("title") ?? "Pick", items: lines, multiple: arguments.flag("multi"), preselected: preselected)
    for index in picked {
      print(lines[index])
    }
    return 0
  }

  private static func list(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    let spaces = SpaceStore(root: settings.root).list(archived: arguments.flag("archived"))
    if arguments.flag("json") {
      printJSON(spaces.map { SpaceSummary($0, settings: settings) })
      return 0
    }
    let reviews = spaces.filter { $0.kind == .review }
    for space in spaces where space.kind != .review {
      let repositories = space.config.repositories.count
      let ticket = space.ticket.map { " · \($0)" } ?? ""
      let mark = SpaceStatus.of(space, settings: settings).mark.map { " · \($0)" } ?? ""
      print(
        "\(space.folder)\t\(space.displayName)\(ticket) · \(repositories) repository\(repositories == 1 ? "" : "s")\(mark)"
      )
    }
    if !reviews.isEmpty {
      print("\nReviews")
    }
    for space in reviews {
      let pr = space.config.prs.first
      let reference = pr.flatMap { SpaceReview.reference($0.url) }
      let label = reference.map { "\($0.repository)#\($0.number)" } ?? space.displayName
      print("\(space.folder)\t\(label) · \(pr?.state ?? "unknown")")
    }
    if arguments.flag("machines") {
      for (machine, spaces) in SpaceMachines().all() {
        print("\n\(machine)" + (spaces == nil ? " (unreachable)" : ""))
        for space in spaces ?? [] {
          let ticket = space.ticket.map { " · \($0)" } ?? ""
          print("\(machine):\(space.folder)\t\(space.name)\(ticket)")
        }
      }
    }
    return 0
  }

  private static func which(_ arguments: Arguments, settings: SpacesSettings) -> Int32 {
    let path = arguments.positionals.first ?? FileManager.default.currentDirectoryPath
    let absolute = Paths.resolve(path, base: FileManager.default.currentDirectoryPath)
    let matches = SpaceStore(root: settings.root).which(absolute, homeRoot: !arguments.flag("no-home-root"))
    if arguments.flag("json") {
      printJSON(matches.map { WhichMatch(space: SpaceSummary($0.space, settings: settings), path: $0.path) })
    } else {
      for match in matches {
        print(match.space.path)
      }
    }
    return matches.isEmpty ? 1 : 0
  }

  /// A space as `list --json` and `which --json` print it.
  struct SpaceSummary: Encodable {
    var path: String
    var folder: String
    var name: String
    var kind: SpaceKind
    var ticket: String?
    var root: String
    var start: String
    var config: SpaceConfig
    var status: SpaceStatus

    init(_ space: Space, settings: SpacesSettings) {
      path = space.path
      folder = space.folder
      name = space.displayName
      kind = space.kind
      ticket = space.ticket
      root = space.root
      start = space.start
      config = space.config
      status = SpaceStatus.of(space, settings: settings)
    }
  }

  struct WhichMatch: Encodable {
    var space: SpaceSummary
    var path: String
  }

  static func printJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if let data = try? encoder.encode(value) {
      print(String(decoding: data, as: UTF8.self))
    }
  }

  /// Prints `message` to stderr.
  static func printError(_ message: String) {
    if let line = statusLine.withLock({ $0 }) {
      line.show(message)
      return
    }
    FileHandle.standardError.write(Data((message + "\n").utf8))
  }
}
