# Main Guidelines

- The more specific instructions win over these general ones: a space's `AGENTS.md` and `NOTES.md` over this file, `~/.config/AGENTS.md` for the dotfiles, a repository's own `AGENTS.md`/`CLAUDE.md` for that repository.
- Comments: only where the code's behavior is unexpected, and when in doubt, none.
  The exception is a doc comment on each public method or function.
  When refactoring, never describe the previous behavior in a comment: commit messages do.
- Read as much relevant code and text as possible before changing anything, and verify with the existing code instead of assuming.
  Look at the project's file structure to see where new code lives, find similar features first, and reuse shared code, libraries, test helpers and patterns instead of duplicating them.
- Any technical text (files, paths, code, commands, ...) goes in backticks (`` ` ``), everywhere: commit messages, PRs, Jira, Markdown.
- Link the docs, URLs, issues and PRs you reference: in GitHub and Jira, a proper link, not just the repository + PR number.
- Always prompt to confirm before posting a comment as me.
  Its first line states that you are a bot and who you are.
- Name your agent with `space agents title "<title>"` (`n s ag ti`; it names its Herdr tab) when you start and whenever the task changes: `<space or $(basename $PWD)> - <Jira ticket when known> - <current task>`, and once a PR is open, `<Jira ticket when known> - <repository>/<pr-number> - <short description>`.
- Store your conclusions where the more specific instructions say (a space's `NOTES.md`, the todo runs' `~/.config/todo/CONCLUSIONS.md`), else in `~/.local/share/claude/conclusions/<date-time>-<short-summary>.md`:
  - the session's ID in the title;
  - `PWD`, the branch and the Jira ticket in the frontmatter, as they become known;
  - a timestamp for each addition, and Markdown links between pages.
- If you have questions, use the prompt interface to ask them.
  If that's not an option, keep the unanswered ones in `QUESTIONS-<session-id>.md`, each a `- [ ] <question>` item.
  Review it periodically: I check each one once I have answered it below.
- when showing a path or command. Always add an extra space before insersitng the period `.`, if it's the end of her sentence, so the trailing `.` doesn't get get accidentally copied.

# Development Guidelines

- Small, incremental changes that compile and pass tests.
  Commit working code incrementally.
- Boring, obvious code: one responsibility per function or class, no premature abstraction or clever trick, composition and explicit dependencies over inheritance and singletons.
- Names: always write the full term `repository`/`repositories` (`Repository`/`Repositories`), never its short forms (`repo`, `repos`), in code, settings, types, file names, JSON keys and text.
  Command line options take the full name with the short one as an alias (e.g. `--repository` and `--repo`), as do subcommands (e.g. `space repositories` and `space repo`).
  Names that are not ours stay as they are (e.g. `gh repo`, `gh --repo`, GitHub's `/repos/` API paths and `repo` JSON fields), and a renamed persisted key keeps reading its short form (e.g. `space.yaml`'s `repos`).
- The project's own build system, test framework, formatter and linter: run the formatters and linters before committing, and add no new tool without a strong reason.
- Errors: fail fast with a descriptive message and its context, handle them at the right level, never swallow them.
- Tests: include tests for new behavior; test behavior, not implementation; deterministic and clearly named.
  Never disable a test to get it passing: fix it.
- When stuck: at most 3 attempts at the same issue, then stop, write down what was tried and why it failed, and try a different angle (another approach, a simpler one, less abstraction) or ask.
- Never `--no-verify`, never commit code that does not compile or fails its tests, and no TODO without an issue number.
  Commit messages explain why.

## TypeScript

- For function definitions, respect whatever the current file is using.
  If it's a new file, use arrow functions instead of the function keyword.
- Never use one-line `if` statements (e.g. `if (true) return false;`).
  Always use curly braces.
- Prefer `import * as X from 'Y';` over `import X from 'Y';`.
- Use JSDoc-style comments for functions/methods.
  For multiline comments, also use JSDoc when it makes sense.

# Package management / task runners

- Respect and use whatever package manager (`npm`, `pnpm`, etc.) is there.
- For tooling, there is no package manager other than `mise`: use it.
  - Use `mise` if starting a new project or tool.
  - If a `Taskfile` (or another task runner) is present, use it; if not, use `mise` tasks.
  - For `mise` tasks, write a distinct script when the code is a bit complex.

# Git

- When I tell you to commit, do not prompt me for any confirmation while you create the commit.
  Do not push automatically.
- Before starting a new branch make sure to base it off `origin/HEAD` and `git fetch origin` first.
- Commit titles and body lines are at most 72 characters.


## GitHub

- My GitHub username is `@j-martin`.
- When opening a PR that is entirely vibe-coded/slop, say so in a GitHub Markdown warning block at the top.
- If I say "create stack PRs", or stack this PR on top of PR XYZ, that means link them with `gh stack add` in the appropriate order.
- After opening the PR, name your agent after it with `space agents title` (see Main Guidelines).
- When opening a PR, the description should always respect the GitHub template in `.github/pull_request_template.md`.
  Wrap all the non-human/non-template text you want to add in an HTML block as shown below:
- When pushing new commits to existing PR. , make sure the PR description is up to date.
  $SHORT_DESCRIPTION_WITH_ONLY_THE_RELEVANT_INFORMATION
  <details>

    <summary>Verbose description from $AGENT_NAME</summary>
    $AI_SLOP
  </details>

# Spaces

Work happens in spaces: one directory per project or task under `~/src/spaces`, holding the repositories it needs.
`nailgun space …` (macOS) and `nailgun-core space …` (Linux) are the same commands, `s` their alias (`n s …`), structured `gcloud`-style as top-level space verbs (`create`, `list`, `status`, `sync`, `rename`, `delete`/`rm`, `restore`, `prune`, `snooze`, `wake`, `cd`, `browse`, `changes`, `history`, `which`) and resource groups (`repositories`, `prs`, `tasks`, `contexts`, `agents`, `herdr`, `notes`), each with inline aliases in `space help` (`n s h a` for `space herdr arrange`) and its own `--help` (or `space help <path...>`); below, `space` is either.

- What a space is: `~/src/spaces/<YYYYMMDD>-<name>`, or undated for the exceptions (`catchall` for terminals no space holds, its tabs starting in `~`, where a catchall terminal stays rather than going to `dotfiles`, `intake` for the intake agents, `dotfiles` standing for `~`), and review spaces for a PR to review, named as a work space of the PR is (`<date>-<ticket>-<title>`, else `<date>-<repository>-<number>-<title>`) and told apart by their `type: ephemeral` and `subtype: review` (older ones are named `<date>-review-<repository>-<number>-<title>`) (the other PRs of its tickets, merged and
  closed included, checked out next to it as picked in a multi-select picker, none preselected, its first row (highlighted) checking out none of them, the latest updated first, each with its state and last activity; picked first in the foreground when it is made from a Herdr terminal, then filled unattended in a background Herdr terminal; those left out are listed, `space prs checkout <url>` checking each out).
  It holds:
  - Worktrees, one branch each: spaces never symlink repositories (the user's main checkouts); a `space.yaml` repository of `kind: symlink` fails to load, and `--symlink` is rejected.
  - `space.yaml`: `name`, `type` (`work`, the default, or `ephemeral` with a `subtype`, `review` or `scratch`, for review and scratch spaces; sync sets them on a space named so and rewrites the old `type: review`), `root`, `branch` (template), `tasks` (tickets), `repositories`, `prs`, `contexts`, `contextsIgnored`, `todos` (`list`, a Reminders list, e.g. `Homelab`, whose todos `nailgun todo` reads and changes in the space, worked through as the dotfiles' are, the generated `AGENTS.md` saying how, and `types`, those offered for them) (its keys camelCase, the former `contexts_ignored` and `todo_list` still read) and `origin` (where the work came from, e.g. a Slack thread: `space create --origin <url>` sets it and adds it as a context; the generated `AGENTS.md` then has an `Origin` section:
    `NOTES.md`'s `## Handoff` is the brief, and once the PR is ready the agent drafts an update for the thread (first line saying it is a bot) and requests the thread's participants, except the user, as reviewers (Slack profile email -> name -> GitHub login with the coworker snippets), each only once the user approves).
  - `NOTES.md`: the user's notes for the space, which you may read and edit.
    In a scratch space, or once it exists, it is the agent's output: kept up to date as the user talks with the agent (the generated `AGENTS.md` says so).
  - `AGENTS.md` (with `CLAUDE.md` a symlink to it): generated, never edit it by hand; edit `space.yaml` or `NOTES.md` instead.
    With tickets or PRs, it asks the agent to search Slack for the threads about them and add them as contexts.
- Current space first: a command acting on one space acts on the space holding the current directory when run in one (e.g. `space cd` going straight to its repositories), else, in a Herdr terminal, on the dated space of the terminal (its `jm.space` label, else the Herdr space showing it), and picks among every space only outside one; `--all` (`-a`, the short form every `space` command takes) picks among every space even in one.
  Every command taking a space (e.g. `space herdr open`, `show`, `close`, `space delete`, `snooze`) takes it as optional, resolved that way, a picker when no space is current, rather than failing for want of it; new commands follow that.
- Where you are: `space which .` (`--json` for the whole space; `space which --holding` and `space tasks current` for the one space holding a directory and its ticket; `space repositories current` (`n s r cur`) for the directory of the repository you are in, else its only one, else the one picked, where `hbp` and `hpc` run at a space root), the `jm.space` label of your Herdr terminal (`hc get "$HC_TERMINAL_ID" --json`), and the tasks, repositories, PRs and contexts listed in the space's `AGENTS.md`.
- Worktrees:
  - Their directories are kept short: `<repository>-<ticket>` (e.g. `infra-plt-1`), a word of the branch added at a time when taken, else `<repository>-<two words of the branch>`.
    A checked-out PR's is `<repository>-<number>` (e.g. `api-123`).
    A repository named like its space (e.g. `youtube-playlist` in `<date>-youtube-playlist`) gets its branch alone, `/` made `-` (e.g. `main`), and its branch type picker offers its `origin/HEAD` branch first, preselected, checked out instead of a new branch (the clone holding it asked to be detached).
  - Create them in the space (`space repositories add --repository <org/repository>`, `--repo` for short, or `gnc` from a space worktree), never anywhere else.
  - Without `--repository`, `space create` and `space repositories add` ask for the repositories in one multiselect: the favorite repositories first (★, the `spaces.favoriteRepositories` setting), then the clones, then every GitHub repository; ⌃F (⌘F in nailgun's picker) adds the highlighted repository to the favorites or removes it, saved in the private settings.
  - Never check out another branch in a space worktree: a new branch gets its own worktree.
  - `space sync` adds to `repositories` the repositories it finds in the space, at its root or one directory down (e.g. `group/api`): worktrees, of a regular or a bare repository, and clones (a `git clone` into the space, its own checkout), which `space delete` archives with the space and `space repositories move` moves as directories; `space sync` warns (⚠️) about a clone that is the only copy of some of its work (no remote, commits on no remote, uncommitted changes), the archives being deleted later.
- Names: `space create` takes a name, a ticket or its URL (named `<ticket>-<title>` from its tracker, the title cut to a few words, its fillers dropped), or a PR URL (named after the PR's ticket and title, the PR checked out).
  Run in a checkout on a branch other than its default one, it asks to start from that repository and branch (`--from <directory>` without asking, `--from-checkout` and the Spaces menu's Create a Space from a Checkout… pick a clone): the name offered from the branch, the branch moved to the space's worktree and the checkout detached, its uncommitted changes moved along when asked; run in another repository (not `~`, the dotfiles), it offers the repository's name as the space's, editable, and lists the repository first in the picker, marked.
  Run in a Herdr terminal, or with `--show` (the Spaces menu's Create Space… and Create a Space from a Checkout…), `space create` shows its Herdr space, opened with a shell in its only repository, else its root (`--no-show` does not), then starts an agent (`$AGENT`, else OpenCode) at its root in a new tab, focused, without asking (`--no-agent` does not); `space create scratch` focuses its agent once started; `msc` goes there too.
  `space rename` renames the space's `name` and Herdr space, its directory kept so the IDEs and the rest pointing at it keep working (`--directory`, and the Spaces menu's Rename the Space and Its Directory…, renames the directory too), offering the name inferred from its ticket's title (`<ticket>-<title>`), and `space sync` offers that name for a space named only after its ticket, or after none (made before its ticket was added).
- Branches: named by the branch template (default `{type}/{ticket}/{title}`; the space's `branch`, else the `spaces.branches` setting for the repository or its org), based on `origin/HEAD` after `git fetch origin`; when an existing branch keeps git from creating one (e.g. `feat/x/y` for `feat/x`), `space repositories add` (and `create`, `herdr run`) asks for a free name, that branch, another name or skipping the repository; when a worktree outside the space has the branch checked out, it asks first to take it over (that worktree detached, when clean), else a free `branch-2` or skipping the repository (the free name without a terminal to ask), `msa` then going to the new worktree, as `gcof` offers taking it over first too.
  `space repositories branch "<commit title>"` prints the name.
- Starting from a request: `space create intake [slack url | url | text]` (`msi`, `msf`, `n s c i`, `n s c f`; Spaces menu Start Work From a Request (Intake)…, and the clipboard picker's ⌘S) starts the preferred agent (`$AGENT`, else `opencode`; Claude in `auto` permission mode) in a tab named `intake` of the `intake` Herdr space (an undated space every intake agent reuses), each agent in its own directory `~/src/spaces/intake/<date-time>-<slug>`, on a brief: on a `work` machine (`MISE_ENV=work`), read the input and its details (`--details`; nailgun's UI asks for them, optional) (without one,
  `space create intake` asks for it before starting the agent) (the user's latest message in a thread weighing most), propose the repositories (searched on each clone's `origin/HEAD`, never its checkout) and wait, draft a ticket (the `jc` skill) and wait for OK, `space create <ticket> --repository … --origin <url> --no-show`,
  search Slack for the threads about its ticket and PRs and add them as contexts (`space contexts add <url> --note <why> --space <space>`), write the `## Handoff` of the space's `NOTES.md`, then `space agents handoff <space> --close-caller`: the preferred agent (`$AGENT`, else `opencode`) started at the space root in its Herdr space on the Handoff (Spaces menu Hand Off to an Agent), the `intake` terminal ended; on a `personal` machine (`MISE_ENV != work`), the brief skips Jira and Slack and proposes repositories plus a `<slug>` name instead.
  `--dry-run` prints the brief, or the handoff's program.
  - An agent has no interactive terminal (`isatty(STDIN_FILENO)` or `isatty(STDERR_FILENO)` is false): `TerminalPrompter` and `TerminalPicker` check both before opening `/dev/tty` (except `space pick`, which reads stdin and requires `stderr` to be a TTY) so non-interactive runs fail immediately (`No terminal to ask: …`, `No terminal for: …`) instead of hanging on an inherited `/dev/tty`.
    - Input already a ticket (a Jira URL or key): no new ticket to draft, use that one.
    - `space create <TICKET>-<short-title-slug> --type <type> --repository <org/repository>... --origin <url> --no-show`: when non-interactive, `space create` and `space repositories add` also fall back to safe defaults without prompting (the tracker's fetched title for a bare `<TICKET>`, `feat` when `--type` is omitted, the free branch name on takeover or ref conflicts), and fail immediately when required input (`<name>`, `--repository`/`--no-repositories`, `--space` outside a space) is missing.
    - `--origin` is recorded only once `create` succeeded: when it stopped after making the directory, finish with `space repositories add --space <space> --repository <org/repository> --type <type> </dev/null`, then add `origin: <url>` under `type` in `space.yaml` and `space contexts add <url> --note "origin thread" --space <space>`.
    - `space create` and `space repositories add` try to move the ticket to In Progress by themselves; a ticket whose transition needs more fields refuses it: it stays To Do, leave it to the user (`space tasks transition` only when asked).
    - `--prompts json` (each prompt a JSON line on stderr, its answer read on stdin) answers the prompts left, when no flag skips one.
- Tasks: Jira by default.
  Move a ticket with `space tasks transition` (it asks for the fields the transition needs), and only when asked to.
  A transition refused for fields of the ticket itself (e.g. a Jira validator's `Classification and Assignee are Required`, `space delete`'s Done included) has them set first, then is tried again: the assignee to you, the others picked among their values, the editable fields of each project cached in the `jira-fields` document of `~/.local/share/nailgun/nailgun.sqlite` (read again when one is missing); without a terminal to ask, it fails as before.
  The exception: when you start working on a ticket still To Do, move it to In Progress with `space tasks transition --start` (from its worktree, else every ticket of the space; the Spaces menu's Start Its Tickets), as `space create` and `space repositories add` do; a ticket whose transition needs more fields stays To Do: tell the user. Never in a review space.
  The `space` reports and questions (e.g. `space delete`'s Done) name a ticket by its URL, so it can be clicked, also in nailgun's picker.
- PRs: create them with the usual `gh pr create` flow, which appends them to `space.yaml` `prs`.
  `space sync` refreshes the tasks, PRs and contexts, and renames the space's Herdr space after it (`sync --all` and `herdr arrange` every space's).
  `space prs checkout <url>` checks a PR out in the current space; outside one, its picker (also Check Out a Pull Request… and the clipboard picker's ⌘S) offers a new `type: work` space first (`--new`), named after the PR's ticket and title and filled as a review space is (`space create <pr url>` does the same).
- Status: nailgun syncs every space every 30 minutes (`space sync --all`, also the Spaces menu's Sync Every Space).
  The sync (of one space too) puts back each running terminal labeled `jm.space` with one of its spaces that Herdr shows in no pane (e.g. left parked by a move that failed), sub-agents left alone: in a new tab of the space's Herdr space (a new Herdr space when it has none), without focusing it.
  The space pickers and `space list` mark a space `done` (every task done, every PR merged or closed), `PRs closed, ticket open`, `stale` (untouched for `spaces.staleDays`, 14 by default, or `spaces.ephemeralDays`, 3 by default, for an ephemeral space), `empty` (no repositories, tasks, PRs or contexts, no file of its own and a blank `NOTES.md`, after an hour; never an undated one, e.g. `catchall`), or `snoozed` (see Snooze); nailgun suggests closing the done, empty, and stale ephemeral ones once a day,
  the ephemeral ones first, and `space delete --done` (Remove a Done Space…) picks one of them; `space delete --all` (Remove Spaces…), also what `space delete` does outside a space without a space named, syncs every space (not with `--force`), then removes several at once, picked among the dated spaces shown as `space status` shows them, with those preselected, once confirmed, each with open PRs asking to merge them first (`space prs merge`), remove it anyway or keep it (`--force` asking nothing more).
  `space prune` (`n s pn`) runs once a day: it deletes the archives older than `spaces.archiveDays`, archives the intake directories idle for `spaces.ephemeralDays` (deleted with the archives), and tells about the idle scratch spaces and the spaces whose PRs are all merged; `--archive` (Remove Idle Scratch Spaces and Merged Ones…) offers to remove them, all preselected, an idle scratch space with open PRs asked about first as `space delete` does, each open ticket of a merged one offered Done.
  `space status` (`msst`, `n s st`) syncs every space (unless `--no-sync`; at a terminal, its progress on one line, erased before the table, its failures kept), then prints a table of each one's tasks done, PRs merged, closed and open, status and what to do next (remove it, move its tickets to Done, merge its PRs; `--json`); `--remove` (Status of Every Space, Removing the Done Ones…) then offers `delete --all`'s picker with these rows.
- Snooze: `space snooze [space...] [--until <YYYY-MM-DD>]` (`msz`, `n s sn`, Spaces menu Snooze Until a Review or a Ticket Change) hides a space (outside one, or with `--all`, several picked among those not snoozed; Spaces menu Snooze Several Spaces…) until something happens: its Herdr space closed, `herdr arrange` leaving it closed, the pickers marking it snoozed (`snoozed:` in `space.yaml`, with the status of its tickets).
  The sync wakes it on a review of its open PRs by someone else than the author, one of its tickets moving to another status (one moved to done marks the space done instead, still asleep), or the day, writing `woke:`; nailgun then adds a reminder per woken space to the Reminders list (`space wake --pending --json`, then `--ack`).
  `space wake` wakes one by hand.
  The sync also records a wake, and so a reminder, when a space's last open PR gets merged while one of its tickets is open (`its PRs are merged (api#7), PLT-1 is In Review: close it with nailgun-core space rm <directory>`, the reminder linking the PRs merged).
  Nailgun completes a woken space's reminders once the space is removed (its directory gone, noticed within a minute).
  Nailgun sends no macOS notifications: Reminders instead.
- Sessions: the sync (and `snooze`) records the agent sessions (Claude, Copilot, OpenCode) run in a space, in its directory or in a terminal labeled with it, in its `space.yaml` `sessions` (tool, id, title, directory, last update, `open` or `closed`), kept until the space is removed: read from Claude's project directories, Copilot's `session-state` and OpenCode's database, a terminal's `jm.session` label (`<tool>:<id>`, set by the shell when an agent starts, else by the sync from the agent's process: Claude's `~/.claude/sessions/<pid>.json`, else the session its command line resumes) telling which one it runs.
  While agents run in the space, the ones they run are marked `open`, the rest `closed`; with none running (the Herdr space closed, or reopened with a shell), the marks stay.
  `space agents resume [space]` (`msu`, `n s ag ru`, Spaces menu Resume a Session…) picks one, latest first, and reopens it (`claude --resume=<id>`, `copilot --resume=<id>`, `opencode --session <id>`, then zsh) in its directory, else the space root, in a new tab of the space's Herdr space, labeled and focused (one still running is focused instead, moved first into a new tab of the space's Herdr space when Herdr shows it in no pane); `--last` (Reopen Its Last Sessions) reopens the `open` ones without asking, on demand, and reopening a space's Herdr space (`space herdr show`, the menu's space pickers, `herdr arrange`'s Open it and resume its last sessions) offers to; `--all` (`msua`, Resume Any Session…) picks among every space's.
  `space agents sessions [--all] [--json]` (`n s ag se`) lists them.
- History: one local git repository of every space's own files (`space.yaml`, its Markdown notes and `notes/` directories, archived spaces and intake notes too; never the repositories' worktrees, `contexts/` or the generated `AGENTS.md`/`CLAUDE.md`), never pushed, committed by `space sync` (`--all` included) and `space delete`.
  It is a regular repository at `~/src/spaces` (`~/src/spaces/.git`), its ignores in its `info/exclude`, so git anywhere under `~/src/spaces` outside the worktrees sees it; the shell's `git` at a space root still runs in each of the space's repositories.
  `space history [git args]` (`n s hi`, `log --stat` by default) reads it.
- Contexts:
  - `contexts/` holds symlinks: search through them with `rg --follow`.
  - URLs: read them through the matching MCP (Slack, Granola, Atlassian, ...), and ask for it when it is unavailable.
- Sub-agents: at a space root, plan the work across the repositories, then start a sub-agent per repository to change (or per independent part) from that repository's directory, as the Herdr section says.
  Each carries the space's `jm.space` label.
  Do a small change in a single repository yourself, then reconcile the results across repositories (shared contracts, versions, PR order).
- CLI layout (`gcloud`-style, defined in `Sources/NailgunFoundation/CLI/SpaceCLI+Tree.swift` via `CommandTree`):
  - Top-level commands are only the space's own lifecycle and navigation (`create`, `list`, `status`, `sync`, `rename`, `delete`/`rm`, `restore`, `prune`, `snooze`, `wake`, `cd`, `browse`, `changes`, `history`, `which`, `pick`, `version`), with creation workflows under `create` (`review`, `scratch`, `intake`, `undated`).
  - Sub-resources live in plural groups (`repositories`, `prs`, `tasks`, `contexts`, `agents`, `herdr`, `notes`) with consistent verbs (`add`, `list`, `set`, `delete`, `current`, `move`, ...); never add new flat top-level commands for a sub-resource or Herdr action.
  - Usage shows aliases inline next to each command/group (e.g. `delete (rm, d)`) with one-line summaries at the root/group level and full docs on `--help`.
  - No `--pick` flags: commands taking a space default to the current space inside one and pick outside one, with `--all` (`-a`) picking across all spaces/items even inside one; use a descriptive flag (`changes --open`) when picking another kind of object.
- Commands: `space create` (`msc`; subcommands `review`, `scratch`, `intake`, `undated`), `repositories add` (`msa`), `list` (`msl`), `which` (`--holding`),
  `cd` (`cs`: goes to the current space, else (and with `--all`, `-a`) a space picked, then its root or a repository picked (⌃G, ⌘G in nailgun's picker, going there at once), then a directory or file, all in one picker whose tabs are always Spaces, Worktrees (of the space picked, each its repository and branch, never its root, which ⌃R (⌘R) opens from any tab: the space picked, else the space highlighted; the tab it opens on in a space) and Files (of the directory picked), then the ones below, ←/→ moving between them, the rows listed at once, latest activity first, each with its age after its title (a space by its last activity, a repository by its worktree's, a file by its modification, a directory by its latest file), the highlighted one's details under the list:
  for a space (and its root), an overview of its repositories (branch and tracking, PR, changes, last commit), each with its Herdr agents and shells under it, then the terminals in no repository, the other PRs and the notes; for a repository, its branch, PR, last commit, changes, terminals and notes; computed in the background, the last ones cached in the `space_cd` table of `~/.local/share/nailgun/nailgun.sqlite`
  shown meanwhile with their age and an updating mark; then the directory or file picked under it, git's (a file opened with `nailgun open`, the shell going to its directory), its first row the directory itself (the `cd`), the highlighted file's first lines (colored by `bat` in the terminal), or directory's entries (hidden ones too), under the list;
  each picker has Agents and Panes tabs (←/→ or ⇥, the query kept, each tab titled with its number of rows, e.g. `Jira (3)`): the Herdr agents (terminals reporting an agent status) and closed agent sessions, then the other terminals (shells, ...), of every space, the space's, then the directory's, focused (a parked one moved to a new tab) or resumed, which leaves the shell where it is;
  then GitHub, Jira and Links tabs: the PRs, tickets and other context URLs of every space, then the space's, opened in the browser, the PRs' (`gh pr view`) and tickets' (state, people, description) details under the list, fetched once highlighted and cached, a PR merged with ⌃E once confirmed (as `space prs merge` does: now when ready, else `--auto`, then its space synced), a ticket transitioned with ⌃T; ⌃N (⌘N; a tab's own key winning over ⌃N's move) makes something new in its tab, even an empty one: a space named after the query (as `space create`) in Spaces; in Worktrees, a worktree of the highlighted repository on a new branch, named as asked (the branch template's offered), based on the highlighted branch by default, else `origin/HEAD`, or another repository added instead (as `space repositories add`, also on an empty tab); the preferred agent in its Herdr space (in the directory picked) in Agents; ⌃Y (⌘Y), on every tab, copies the highlighted row's absolute path (a space, a worktree, a directory or file, an agent's directory) or URL (a PR, a ticket, a link), staying in the picker (`SpaceCd.copyKey`, `TerminalClipboard`: `pbcopy`, else `wl-copy`, `xclip`, `xsel`, else OSC 52); ⌃D (⌘D), each once confirmed, archives the space (Archive space, as `space delete`), removes the worktree (its branch kept, asked again when dirty), or suspends the agent (its terminal ended, its session kept, ⏎ resuming it); the Spaces tab lists the archived spaces too, after the others (ranked after every other match, 🗄, latest archived first, each with when it was archived), one picked restored once confirmed (`space restore`), then its Herdr space opened (gone into when not switching), ⌃D (⌘D) deleting one for good once confirmed; every question (each confirmation a Yes/No pick, `PickerConfirming`) shows in the same full-screen picker, which then comes back on the tab and row it left (the row above one removed), a merge or a transition included;
  in a Herdr terminal (and with `--switch`), it shows the directory in Herdr instead, its space opened, its terminal there focused, else a new tab (`--no-switch` prints it), except a directory of the terminal's own space, `cd`ed to in its pane; a pasted PR URL or Jira ticket also lists the matching repositories of every space, in the space picker and the repository picker alike (`space › repository` rows, hidden otherwise); Herdr is brought to the front once it acts there;
  hyper+s, and the Spaces menu's Go to a Space, a Repository, an Agent or a Link…, runs `space cd --switch --all` in nailgun's picker through the JSON prompts (with Herdr in front, `--terminal <its focused terminal>` instead: straight into that terminal's space), the same tabs (⌘ for ⌃, e.g. ⌘E, ⌘T), the details in the overlay beside it),
  `herdr layout` (`msly`, `n s h ly`: every space with its Herdr space, tabs and panes, each pane's terminal with its program, status, directories, command, sub-agents and labels (`jm.space`, `jm.note.*`, `jm.session`, ...), then the Herdr spaces no space has and the terminals in no pane; `--json` adds each space's `space.yaml` and status), `herdr pane [terminal]` (`n s h pa`: everything known of a terminal, the caller's by default: where Herdr shows it, its `jm.space` label, directories, program, session and labels, the spaces holding its directory and what `herdr arrange` would do with it, each disagreement marked ⚠️; `--json`), `changes` (`msch`, `n s ch`: the files changed in each repository of the space since its branch left `origin/HEAD`, committed or not, untracked included, ignored not; `--open` / `-o` (`mschp`) opens one with `nailgun open`; `--json`), `sync` (`msy`), `agents start` (`msg` starts an agent at the root), `contexts add` (`msx`), `tasks transition` (`mst`), `browse` (`msb`), `repositories move` (`msm`), `rename` (`msn`), `snooze` (`msz`), `wake` (`--pending` for woken spaces), `agents resume` (`msu`, `msua`) and `agents sessions` (see Sessions), `prs merge` (`msmr`, Merge Its Pull Requests…: merges the open PRs picked with gh and the repository's method, now when ready else `--auto`, then once all are merged asks to remove the
  space, offering Done for its tickets), `agents send` (`msp`: a prompt, its arguments else the clipboard, typed with Enter into an agent running in the space, picked when several; Spaces menu Prompt One of Its Agents…; the clipboard picker's ⌘S "Prompt an agent with it" opens hyper+shift+i's agent picker on the clip instead
  (the highlighted agent's metadata, one field a line, beside it), whose "Edit in Emacs, then send" edits the prompt in an Emacs frame first; hyper+shift+s skips its agent picker, sending the selection to the agent prompted last), `agents prompts` (`n s ag pm`, `n s a p`: the prompts buffered for the current space's agents (its terminal's too, the dotfiles included) in its `prompts.yaml`, the buffer hyper+shift+i fills too: `add` buffers one for an agent, `list` (the default) the unsent ones, `submit` sends an agent its buffer as one message, now or `--when-idle` (nailgun's daemon sending it within 10 seconds of the agent going idle or done, never while working or blocked; `deliver` does that check), `delete` discards them; an agent with unsent prompts shows `✉ N` in `jm-side`, from its terminal's `jm.prompts` label, which the daemon keeps every 10 seconds (`PromptBufferFile.countLabels`), and a right-click on it (`jm-menu`) offers to send them now or once idle; Spaces menu Agents › Buffer a Prompt… and Send Its Buffered Prompts Once the Agent Is Idle), `delete [space]` (`rm`, `msr`: the space named, its directory or `space.yaml` name, else the current one; synced first unless `--force`; with PRs
  still open, first asks to merge them (`space prs merge`), remove it anyway or abort; then asks about each open ticket, named with its title and status (`<ticket URL> “title” is In Progress`; not those the sync saw done, nor those its tracker shows done): move it to Done, remove the space anyway leaving it open, or abort; archives the space and closes its Herdr space with its tabs, never ending the terminal running it; several spaces removed at once (`--all`) offer Done per ticket after their removal instead, each ticket's question also offering to leave every remaining one, `--keep-tickets` (Remove the Space, Keeping Its Tickets…) never asking, `--all` (`-a`) picking multiple spaces even inside one; `--force`
  asks nothing, busy agents ended, dirty worktrees removed, tickets left alone, as the Herdr space menu's Delete space runs it once its own dialog confirmed), `restore` (then opens its Herdr space, offering to resume its last sessions, unless `--no-show`), `create review`, `herdr plan`, `herdr run` (`hrun`: a command or an agent in a new tab of the Herdr space of a space, picked without arguments, or of a new space started from a local repository; the shell's `a` and `hrun` in a directory in no space ask to start a new space with its repository, named after it by default, to add it to a space, or to run in `catchall`), `create scratch` (a scratch space running an agent on a prompt, the clipboard picker's ⌘S; the shell's `sa [prompt]` makes a throwaway one without asking anything, titled after the prompt's first words else the time (a scratch space of that title already there reused, as `space create` and `space create scratch` do), runs the agent in a tab of the scratch space's own Herdr space (in a Herdr terminal; elsewhere in the terminal itself), and archives the space (`space delete --force`), closing that Herdr space, once the agent exits), `create intake` (`msi`, `msf`, ⌘I on the clipboard's alert or picker, except the alert of a copy in Herdr, where ⌘I prompts an agent with it as hyper+shift+i does; a Jira
  ticket as input drafts no ticket) and `agents handoff` (see Starting from a request), `herdr show` (`--focus` focuses its terminal in a directory, else opens a tab there: `gcof` on a branch a space's worktree holds lands there), `herdr close`, `herdr arrange` (lays Herdr out after the spaces: every terminal to its space as `herdr plan` says, its label else its directory, from unmanaged Herdr spaces (no space's, or a second one of a space) too,
  each stray terminal (labeled with a space, its directory in another space's or in none's: a shell's live directory, another program's start directory, an agent's live directory following its tools; or labeled with an archived space) asked about through `Prompter`, the question naming its labeled space (archived or not), its start and live directories, and its last 15 lines shown under the choices (`hc read`; beside them in nailgun's picker): its archived space restored (`space restore`), or an idle shell sent back to its start directory (`cd`, its label kept); kept in its labeled space and never asked about again (its `jm.stray.kept` label); its pane adopted into the space holding its directory or another space picked (the holding one first), or moved to `catchall`, its label cleared; its labeled space or the one holding its directory archived (`space delete`, checked as it is: synced, open PRs asked about first); its pane closed (`hc kill`); or skipped, left as it is (Esc, no terminal to ask and `--keep-strays` keeping the rest), the emptied Herdr spaces closed, then the dated spaces without a Herdr space (no pane, no agent) left alone, told once with the flags that open them; with `--ask-missing` (Spaces menu Arrange Herdr, Asking About the Spaces Without Panes…) it
  asks for each through `Prompter` (the terminal picker, or nailgun's from the menu) to open one (resuming its last sessions too, when it has some), remove the space (`space delete`), skip it, or open or skip every remaining one (Esc skips the rest); `--open-missing` opens them all without asking, as it always does for the undated ones; the unmanaged ones left marked ⚠️ or closed with `--close-unmanaged`, then the Herdr spaces ordered latest activity first, the undated ones after, then the terminal it was run from focused again (`--return-to <terminal>` for another, what jm-space's ⌘⇧M entry passes); `--dry-run`, and the Spaces menu's Arrange Herdr After the Spaces), `herdr adopt`
  (the moves of jm-space, Herdr's space menu on ⌘⇧M, to a space: running terminals into its Herdr space, opened when missing, labeled `jm.space`, each put back where it showed when the move fails half way rather than left parked without a pane; ⌘⇧A (`jm-space-adopt`) picks a terminal of another Herdr space, or one with no pane, and adopts it into the shown one, as a new tab; that menu also moves the focused pane to a new tab of its space, first, gives each agent of the shown tab but the first a tab of its own, and removes the space with `msr`), `herdr label` (its Herdr space and terminal labels, `--terminal` and `--clear` for jm-space), `history` (`hi`, see History), `agents title` (`ti`: names the agent's Herdr tab, its pane when another agent shares it, see Main Guidelines),
  `notes` (`nt`: `space notes set [--scope pane|tab|space] <text>` puts the note of the agent's Herdr tab (the default), pane or space, replacing the one it has, its `jm.note.<scope>` label (and `jm.note.<scope>.at`, when it was put) shown in blue, its first 4 words on the row of its tab (`jm-tabs`), space, tab and pane (`jm-spaces`' tree of the shown space's tabs and their panes), agent (`jm-side`) and pane header (`jm-pane`), a note bubbling up with "+N" to the tab and space holding it, hovering shows them all in blocks with when each was updated;
  `space notes delete` deletes it; in Herdr, ⌘⇧N, ⌘⇧M, a left click on a note and the right-click menus (`jm-menu`) of a pane, a tab, a space, an agent and a note (Edit, Delete) open `jm-note`, which stacks the pane's (the default), tab's and space's notes, ⌘⇧N moving to the next, ⌘↩ saving the changed ones and an emptied note deleted, the space's other notes below; `space notes delete --all`, and in Herdr "Delete notes…" (`jm-notes`, from the note editor, a note's right-click menu and ⌘⇧M), lists every note, none picked, to delete several at once) and `repositories git` (the shell's `git` at a space directory that is not itself a repository runs it in each repository of the space, after a warning, or at a terminal with several, in the one picked or all of them, the repository holding a path argument offered first, its pager off; at a terminal, the outputs of a command git pages
  (`diff`, `log`, `show`, ...) go through one `less`, a `log` (its aliases too, e.g. `gll`) interleaving the repositories' commits newest first, each under its repository's name, only shown as `less` reads that far).
  See `space help`.
- All the space logic (the space holding a directory, its repositories, its Herdr space, ...) lives in `nailgun-core` (`NailgunFoundation`, exposed as `space` commands, with `--json` output for callers), never spread across the shell functions, Emacs, Herdr mods or nailgun modules.
  Those callers stay thin and only run `space` commands, with custom code only where a command cannot do it (e.g. the shell `cd`ing to the directory a command prints, Emacs visiting a file): when a caller needs something new, add or extend a `space` command first.
  - Shell wrappers: `~/.config/shell/functions/spaces`, `git`, `agents`, `herdr`.
    Emacs: the `** Spaces` section of `~/.spacemacs.d/configuration.org`.
- Keep this section in step with the implementation (`~/.nailgun/Sources/NailgunFoundation/Spaces`): a change to the process updates it in the same commit.
- Write the `CONCLUSIONS-<session-id>.md` in the root of the space.
- If I ask you to create a new PR outside a space (in a checkout that is not a space worktree), prompt me to do the work in a new space.
  Then create that space and continue your agent session in it: the session belongs there, not in another space or anywhere else.

# Shell (bash, zsh, etc.)

- Always use full length arguments for shell commands, e.g. `--help` instead of `-h`, `--version` instead of `-v`, etc.
- `shellcheck` must pass
- Like in Python, functions should start with `_` and private functions should start with `__`.
- Before implementing a new function, check whether matching ones exist, e.g. `_fzf_`.
- Prefer `[[ ... ]]` over `[ ... ]`
- If writing a script, always wrap the code in a function.
- Always quote strings.
- Do not use bash if shorthands `[[ ... ]] && ...`, always use `if [[ ... ]]; then` in its multiline form.
- Constants should be on top of the files or at least before functions.

# Markdown

- Use `#` for headings, not `=` or `-`.
- Emacs doesn't like long lines: keep them shorter than 500 characters.
  Put each sentence on its own line, and never break words, URLs, or anything like that.
- Always check the grammar and spelling.

# Herdr

- In the `jm-main` layout, leaving a zoomed pane or its tab unzooms it, including navigation between spaces.
  The `jm-tabs` mod watches the focused pane and tab; opening a popup alone does not unzoom.
- When running inside Herdr (`hc` is available), start background sub-agents as Herdr terminals instead of in-process sub-agents (e.g. Claude Code's `Agent` tool), so they show up under their parent in Herdr.
  - Start: `hc run --bg --json --name "$HC_TERMINAL_ID-<short-name>" --label jm.parent="$HC_TERMINAL_ID" claude "<task>"` (one per sub-agent).
    `$HC_TERMINAL_ID` is your own terminal's address.
    Names are unique among every live terminal, so the prefix keeps yours apart from other agents' (1-32 of `a-z 0-9 - _`).
  - Keep the `address` (e.g. `t2gz`) `hc run --json` prints, and use it, not the name, in every later `hc` call.
  - Your sub-agents are only `hc ls --label jm.parent="$HC_TERMINAL_ID"` (`--all` for the finished ones too); Herdr also records their `parent`.
    Never read, send to, kill or remove any other terminal, even one named alike: it belongs to another agent or to the user.
    An `<hc>` note about a terminal outside that list is not yours: ignore it.
  - Wait: `hc wait --children any` (next one with news) or `hc wait --children all`, already scoped to your own children.
    Never poll with `sleep`.
  - Read results: `hc read <address>`.
    Follow up: `hc send <address> "<text>"`.
  - Use `--rm` for one-shot workers and `--outlive-parent` only when it must survive the parent.
  - An interactive `claude` never exits by itself, so `--rm` does not close it: once a child's final report is read, close it with `hc kill <address>` then `hc rm <address>`, unless it asked a question or the user is talking to it.

# Gmail

- Never send email. Only open drafts
