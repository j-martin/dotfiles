---
type: system
synchronous: true
---

change herdr space handling to be focussed on projects/tasks instead
this affects:

- herdr config
- shell aliases and functions
- nailgun
- the ~/AGENTS.md instructions

Until now, I would manage my spaces by repos, this doesn't scale for cross repo work.

From now on spaces will live in `~/src/spaces/<date>-<name>` the name can be a Jira ticket + kebab-cased title of the Jira ticket. It is also possible that we do not have a Jira ticket. Some spaces like `dotfiles` will not follow that convention.

In the root of the space there will be a `space.yaml` file which will look like:

```
---
name: override-name-of-the-space # optional
tasks: # optional
  - Jira ticket 1 #  Dynamically use the first entry in the space name
  - Jira ticket 2
  - Jira epic # If there is an epic, when creating a worktree or branches offer to pick work from 
contexts: # optional, additional directories to feed to agents.
  - ~/notes/projectx
```

In those spaces, we create worktrees from repos that live in `~/src/github.com/...` (or other forges). When creating a space, there should be a multiselect prompt to pick which repos to include in the space. By default, we'll want to create a git worktree, but I also want the option to swap from the worktree to a symlink to the original repo with a picker. If that happens, we delete the worktree, symlink, and restore the branch that was previously checked out in the worktree.

`jm-move` will move tabs and panes so they live in the correct spaces.

Aliases like `gnc` will check if the parent of the repo (so the space) has a jira ticket in its title. If it does, then it can automatically inject it in the branch name. If that's the case, prompt for the branch type (feat, fix, chore, etc.). 

I want it to be usable on linux. I am thinking this logic should be written either in nailgun, but have a smaller compilable binary to manage herdr on linux. We would share the same code base, but the smaller binary would only deal with the lower level herdr space management. Anything macOS specific would live in the main nailgun. Let's call it `minigun`. When on macOS, we can use nailgun directly. Any args or flags defined in minigun should be exactly the ones in nailgun. For example: `minigun space create` => `nailgun space create` 

From this point `m s c` => `minigun space create`.

`msc <name>`, creates an empty space with a templated `space.yaml` file. Then prompts me to pick which repos I want to include.

## Spec

Decisions from the clarification session (2026-12-05).

### Layout

- A space is `~/src/spaces/<YYYYMMDD>-<name>`, e.g. `20261205-PLT-1234-fix-login-redirect`.
- Exceptions (e.g. `dotfiles`) are undated, e.g. `~/src/spaces/dotfiles`, and may set `root:` in `space.yaml` when their real folder is elsewhere (e.g. `root: ~`).
- Matching a path to a space takes the deepest space holding it, so `root: ~` (`dotfiles`) only gets what no deeper space holds. Since that is most of the home folder, `jm-move` asks to confirm before moving a terminal into a `root: ~` space; declined ones go to `catchall`.
- Repo-level commands (`a`/`ha`, `gnc`, `ars`, the PR hook, `space branch`/`worktree`) and the "current space" of `msa`/`msg`/`msx`/... ignore a match that only comes from a `root: ~` space (`which --no-home-root`), so a home repo outside any space is not taken for a dotfiles one; `da` starts in the `dotfiles` space explicitly.
- The Herdr space name is `space.yaml`'s `name`, else the folder name without the date.
- A Herdr space belongs to a space by its `folder` (the space root, or `root:`), set when it is created. Renaming it in Herdr writes the new name back to `space.yaml` `name`. Two Herdr spaces on the same space folder are merged by `jm-move`.
- The catch-all space is the undated `~/src/spaces/catchall`: `jm-move`'s stray terminals go there.
- Scratch spaces are `<date>-scratch-<title>` (see Scratch spaces).
- `space.yaml` keys: `name`, `root`, `branch`, `groups`, `tasks`, `contexts`, `contexts_ignored`, `repos`, `prs`, all optional. The ticket in the folder name is the implicit first task.

### Worktree === branch

- A worktree holds one branch and one task. A repo can have several worktrees in the same space, one per branch/ticket.
- The folder of a worktree in a space is `<repo>-<ticket>` (or `<repo>-<branch-slug>` without a ticket), prefixed with the org only when two repos share a basename, e.g. `infra-PLT-1234`, `org-infra-PLT-1234`. When that name is taken (e.g. a second branch for the same ticket), the branch slug is added: `infra-PLT-1234-fix-redirect`.
- A symlinked repo created as such is `<repo>`; one swapped from a worktree keeps the worktree's folder name (see Swap). The same repo may be symlinked into several spaces.
- When several repos are added at once (`msc`, `msa`), first ask whether to use one type/ticket for all of them (same branch name) or ask for each repo.
- A new worktree gets its branch at creation: ask for the type (`feat fix chore refactor docs test ci perf`), then name it from the branch template, from `origin/HEAD` after `git fetch origin`.
- Branch template: default `{type}/{ticket}/{title}`, `{title}` being the short description, most likely the ticket's title kebab-cased and truncated (max length configurable). Without a ticket, `{type}/{title}`.
  - Set globally in `nailgun.yaml` (`spaces.branch`), overridden per repo or org (`spaces.branches: {<org or org/repo>: <template>}`), then per space (`space.yaml` `branch`). The most specific wins.
  - Every place reading a ticket from a branch (`_git_jira_issue_from_branch`, sync, `mst`) parses it with the template that applies, not a hard-coded pattern.
- With an epic in `tasks`, pick one of its child issues for the branch and add the picked child to `tasks`.

### Commands (`minigun space …` === `nailgun space …`)

| Alias | Command | Does |
|-------|---------|------|
| `msc <name\|ticket>` | `space create` | When a space for the ticket already exists (on any machine, or archived), asks: open it, restore it, or create a new one anyway. Otherwise makes the folder and a templated `space.yaml`, then the repo picker (see Repo groups and picker) to add them as worktrees (or symlinks, per group default). With a ticket, fetches its title from its tracker and kebab-cases it, editable before creating. On macOS it then creates the Herdr space at the space root with a shell and focuses it. |
| `msa` | `space add` | Adds repos (worktrees) to the current space. |
| `msm` | `space move` | Moves repos of the space to another space or a new one (see Move). |
| `mss` | `space swap` | Picks a repo of the space and swaps it between worktree and symlink. |
| `msg [claude\|copilot] [prompt]` | `space agent` | Starts an agent at the space root with the space's context (see Agents). |
| `mst [state]` | `space transition` | Transitions the ticket (see Task trackers, Jira). |
| `msb` | `space browse` | Opens the ticket, or one of the space's PRs, in the browser (see Jira). |
| `msy` | `space sync` | Syncs worktrees/branches, PRs and tickets back to `space.yaml` (see Sync). |
| `msx <url\|path>` | `space context add` | Adds a context (folder or URL) to the space (see Contexts). |
| `space review <url>` | `space review` | Creates a review space for a GitHub PR (see Review spaces). Also `msc --review <url>`. |
| `msl` | `space list` | Lists the spaces (`--archived` for the archive). |
| `space restore` | `space restore` | Moves an archived space back, recreating its worktrees from the kept branches and its symlinks from `repos`. |
| `mso` | `space open` | Opens/focuses the Herdr space of a space (macOS / `herdr-app` only). |
| `msr` | `space rm` | Lists the terminals still running in the space (agents with their state), refuses while one is working or blocked unless confirmed, then kills and removes them (`hc kill`, `hc rm`). Removes clean worktrees (asks about dirty ones) and symlinks, always keeping their local branches, closes the Herdr space, offers Done for its tickets, then archives the folder (`space.yaml`, `AGENTS.md`, `NOTES.md`) to `~/src/spaces/.archive/`. `which`, `plan` and the pickers skip `.archive`; the scheduled job prunes archives older than `spaces.archiveDays` (setting). |

### Repo groups and picker

- Pre-defined repo groups for kinds of tasks, e.g. `Infrastructure` with the five repos that kind of task always needs:

  ```yaml
  spaces:
    repoGroups:
      - title: Infrastructure
        repos:
          - org/infra
          - org/actions
          - repo: org/shared-lib
            kind: symlink # default kind for this repo in this group (else worktree)
        groups: [Platform base] # groups can include other groups
  ```

  - In `~/.private/nailgun.yaml` (work groups, since work repo names are private) and `nailgun.yaml` (public ones, e.g. dotfiles), merged by title. `minigun` on the box reads the same keys.
- Repo picker (`msc`, `msa`, review/`msm` when adding repos), two steps:
  1. Pick groups (`Infrastructure (5)`), or none to go straight to individual repos.
  2. One multiselect: the repos of the picked groups first, marked and deduplicated, showing their group, then the full list of repos (checked out first, then every GitHub repo you have access to), so you can unmark what the task doesn't need and mark others.
- The full list comes from nailgun's existing GitHub repo sync (see GitHub), extended with the user's own and collaborator repos, cached in `~/.local/share/nailgun/github-repos.json` (and its equivalent on the box) and refreshed by the scheduled job. The shell's `_github_repos` (first 200 only) goes away in favor of it.
- A picked repo that isn't cloned is cloned first, in parallel, into `~/src/<forge>/<org>/<repo>`: port `_git_clone` (what `gco` uses) to NailgunCore so `nailgun` and `minigun` share it, and have the shell function call it.
- After picking, offer to save the final selection as a new group (written to the private config).
- The picked group is recorded in `space.yaml` (`groups: [Infrastructure]`), so `msa` offers that group's remaining repos first.

### Move

- `msm` (`space move`): multiselect of the space's repos, then a target: an existing space (picker) or a new one (same flow as `msc`).
- Worktrees move with `git worktree move` (symlinks are recreated), keeping their folder names unless they clash in the target.
- Their Herdr tabs follow (through jm-tidy, as `jm-move`).
- Running agents: refuses while an agent in a moved worktree is working. Otherwise, after the move it re-keys the Claude Code session folder (sessions are stored per path) to the new path and restarts the worktree's agents with resume in the target space; shells are restarted in the new folder.
- The branches' tickets and PRs are added to the target's `tasks`/`prs`, and stay in the source's (those are never removed). `repos` is updated in both.

### Swap

- The folder keeps its name both ways (e.g. `infra-PLT-1234 -> ~/src/github.com/org/infra`), so terminals open in it keep working.
- Worktree → symlink: remove the worktree, check its branch out in the original repo, symlink the repo. When the worktree or the original repo has uncommitted changes, ask each time (stash, abort, force).
- Checking a branch out in the original repo changes it for every other space symlinking that repo: list those spaces and the repo's current branch, and ask what to do with each, e.g. swap it to a worktree first so it keeps its current branch, leave it, or abort.
- Symlink → worktree: move the branch into a new worktree and put the original repo back on its default branch.

### `jm-move`

- Hybrid: `minigun space` owns the rules, `jm-tidy` carries out the moves (only a Herdr mod can park and keep terminals).
  - Membership: terminals started by space commands (`msc`, `msg`, `hrun`, nailgun, ...) get an `hc` label `jm.space=<space path>` (a key distinct from Herdr's own `herdr.space`/`herdr.tab` labels, which parking drops), which wins. Only unlabeled terminals fall back to their cwd, so a shell that `cd`s into another space's repo stays in its space.
  - When a labeled terminal's cwd is outside its space, `jm-pane` gives the pane a slightly off background (a dark, orange-ish black) to flag it.
  - `minigun space which <path>` prints the space holding a path, by logical path (not `realpath`, so symlinked repos still match). A repo symlinked into several spaces is ambiguous: it prints them all.
  - `minigun space plan --json` reads `herdr-app ls` (and the terminals' cwds) and prints the moves: terminal → space, stray terminals → the catch-all space, ambiguous ones flagged so jm-tidy asks or leaves them. On macOS jm-tidy runs it through `nailgun space plan` (same arguments).
  - jm-tidy's "Sort out spaces" replaces its `sortPlan` (repo-root rule, new spaces at repo roots) with that plan, and its single-pane move suggests `space which` first instead of `folderSpace`. Port `move.test.js` cases worth keeping to Swift tests.
- On demand only: jm-tidy (`cmd-shift-m`) plus a nailgun menu bar item.
- When several `catchall` terminals are in the same repo, the plan suggests turning them into a new space (`msc`, then moving them there).
- Today's Herdr spaces tied to a repo folder are sorted too: their terminals go to the space linking that repo (worktree or symlink), else to `catchall`, and the emptied spaces close.
- Replaces the merge of spaces sharing a name: nailgun's `mergeDuplicateSpaces` (run when Herdr comes to the front), jm-tidy's "Merge duplicate spaces" (`duplicateGroups`) and the `jm-merge-spaces` mod (`cmd-alt-m`).

### `gnc`

- In a space worktree (not a main repo with the real `.git` folder), `gnc` keeps one branch per worktree: it stashes the staged changes, creates a new worktree in the space from `origin/HEAD` for the new branch, applies them there, commits, and `cd`s into it. Unstaged changes stay behind.
- In a main repo (symlinked into a space, or outside any space), it creates the new branch in place, as today.
- The branch name: when the space has a ticket, prompt for the branch type, then name it from the branch template. With several tickets in `tasks`, a picker with the folder's ticket preselected (it selects itself when there's only one). Without a ticket, unchanged.

### Sync

`msy` (`space sync`) reads the space's folder, git, GitHub and the task trackers, and writes the result back to `space.yaml`:

```yaml
---
name: optional-override
tasks:
  - tracker: jira
    key: PLT-1234
    title: Fix the login redirect
    status: In Progress
    url: https://<site>.atlassian.net/browse/PLT-1234
  - PLT-1240 # a plain key typed by hand uses the default tracker; sync fills it in
contexts:
  - ~/notes/projectx
repos:
  - path: infra-PLT-1234
    repo: ~/src/github.com/org/infra
    kind: worktree # or symlink
    branch: feat/PLT-1234/fix-login-redirect
    ticket: PLT-1234
prs:
  - url: https://github.com/org/infra/pull/123
    state: merged
```

- Worktrees and branches: lists the space's folders into `repos` (kind, branch, ticket from the branch), adding new ones and dropping those gone.
- Tasks: adds the tickets found in branches and PRs that are missing from `tasks`, and refreshes each task's `title` and `status` from its tracker. The folder's ticket stays first. An epic's children are added only when picked (see Worktree === branch).
- PRs: appends the PRs of the space's branches, and refreshes every entry's `state` (through `GitHubAPI`, see GitHub).
- Contexts: syncs the `contexts/` symlinks.
- Regenerates `<space>/AGENTS.md`.
- Every writer of `space.yaml` (sync, the PR hook, `msm`, `mst`, ...) takes `<space>/.space.lock` (short timeout) and re-reads the file before writing.
- Edits `space.yaml` in place: it rewrites only the text of the keys it owns (`tasks`, `repos`, `prs`), so the other keys and the comments stay as written (Yams drops comments on a full rewrite). It never removes tasks or PRs.
- A nailgun scheduled job runs `space sync` for every non-archived space every 30 minutes, locally and on each machine (`hc exec --on`), so the sidebar and pickers show fresh ticket and PR states.
- Other space commands only do the cheap, local part (contexts, `repos`); the network part (GitHub, trackers) runs in `space sync`, and in `mst`/`msb` for what they touch.

### PRs

- `space.yaml` `prs` lists the space's PRs, appended as they are created:

  ```yaml
  prs:
    - url: https://github.com/org/repo/pull/123
      state: open # open, draft, merged or closed
  ```

- Appended by the function wrapping `gh pr create` (`shell/functions/github`, which already gets the PR URL) when the repo is in a space. `space sync` appends the PRs of the space's branches opened elsewhere (web, agents).
- Entries stay in the list once merged or closed: `space sync` refreshes each one's `state` (e.g. `merged`).
- `msb` lists the ticket and the space's PRs; the generated `AGENTS.md` lists the PRs with their state.
- No Jira linking here: the existing Jira/GitHub integration links PRs from the ticket key, which the branches carry as long as the branch template has `{ticket}`.

### GitHub

Nailgun already syncs GitHub metadata; the spaces reuse that code instead of new `gh`/API calls:

- `GitHubAPI` (NailgunCore): REST pagination (`pages`, `items`) and GraphQL (`graphql`) for every GitHub read (PR state and CI, PRs of a branch, linked/stacked PRs, review requests, repo lists).
- `GitHubClient` (token from `GH_TOKEN`/`GITHUB_TOKEN`, else `gh`'s keychain entry, else its `hosts.yml`) moves to MinigunCore so `minigun` uses it on the box, where `hosts.yml` or the env var apply.
- `GitHubSource` / `GitHubRepos` (the snippet generator's org repos, archived skipped, fetched concurrently): the source of the repo picker's full list, extended with `user/repos` (own and collaborator repos).
- `ClipboardEnricher` / `ClipPullRequest` (PR title, state, author for clips): shared with sync's PR refresh, the review space's population and `msb`'s PR rows.
- `GitHubReviews` / `GitHubReviewsSync` (review requests into Reminders): the review-request notifications, the hyper + shift + x picker and the reminders' space path line build on it.
- `PullRequestCheckout` (clone folder, `gco` argv): reused for review spaces and the PR clip's ⌘G.
- `gh` stays only where it does more than read: `gh pr create` (the PR hook) and `gh pr checkout`.

### Task trackers

- Tasks are generic: only Jira is implemented now, but GitHub issues, Linear, etc. must fit without changing the space model.
- A `Tracker` protocol in NailgunCore, one implementation per tracker (`JiraTracker` first), chosen by the task's `tracker`:
  - fetch a task (title, status, type, url), and an epic/parent's children;
  - list the available transitions and their required fields, and transition with field values;
  - parse task keys out of branch names, PR titles and folder names.
- A task's `tracker:` defaults to `jira`: a task without one, or a bare key (in `tasks`, a folder name, `msc <key>`), is a Jira task. `nailgun.yaml` `spaces.defaultTracker` can change that default, and is `jira` when not set. Sync writes the resolved `tracker` back.
- Space commands talk to `Tracker`, never to Jira directly: `msc <key>`, `mst`, `msb`, sync, the epic picker, the automatic In Progress/Done, the clipboard actions. A tracker without transitions or epics just doesn't offer them.
- Statuses stay the tracker's own words; anything comparing them (To Do → In Progress, Done) uses the tracker's status category (Jira's `statusCategory`), not the name.
- The branch template's `{ticket}` is the tracker's key (e.g. `PLT-1234`, `123` for a GitHub issue).
- Credentials are per tracker (Jira: keychain / `secret-tool` / env, below).

### Jira

Jira is the first `Tracker`.

- Ticket choice (transition and browse): in a worktree, the ticket in its branch; otherwise a picker over the space's `tasks`, with the folder's ticket preselected (it selects itself when there's only one).
- `mst` (`space transition [state]`): picks from every transition Jira offers the ticket right now (the argument filters them). Before transitioning, reads the transition screen's required fields (`expand=transitions.fields`) and prompts for each (through `Prompter`): a picker for fields with allowed values (resolution, components, users, ...), a text prompt or `$EDITOR` for text. Then it sends them with the transition. When Jira still refuses because of a field its API didn't report (e.g. a workflow validator), it asks for the field named in the error and retries once, else shows the error.
- `msb` (`space browse`): picks between the ticket and the space's PRs (the branch's first), then opens it (`open` on macOS, `xdg-open` on Linux).
- Automatic transitions:
  - `msc`/`msa` move the ticket to In Progress when they create a worktree branch for it and it is still To Do (same required-field prompts). They assign it to you when it is unassigned, and ask when someone else has it.
  - `msr` offers Done for each of the space's tickets when removing the space, saying which other spaces still hold it.
- Build on NailgunCore's Jira client (`Sync/Jira.swift`: transitions, `pickTransition`); add the transition fields and sending field values.
- Credentials: on macOS the `jira` keychain entry (as `nailgun sync jira`); on Linux `secret-tool lookup service jira` (libsecret), same entry layout, falling back to `JIRA_URL`/`JIRA_USER`/`JIRA_API_TOKEN` from the box's private profile when no keyring answers (headless box over SSH).

### Contexts

- A context is a folder or a URL (Slack channel or thread, Granola note, Confluence page, ...): a bare path or URL, or an object `{url, note}` (or `{path, note}`) saying why it matters. The kind is detected from the host.

  ```yaml
  contexts:
    - ~/notes/projectx
    - https://<team>.slack.com/archives/C123/p456
    - url: https://notes.granola.ai/d/abc
      note: Kickoff meeting, decisions on the API shape
  ```

- Folders are symlinked as `<space>/contexts/<basename>`, e.g. `contexts/projectx -> ~/notes/projectx`. Every space command (`create`, `add`, `agent`, `sync`, ...) syncs the links with `space.yaml`: it adds missing links and removes those no longer listed.
- URLs are listed in the generated `AGENTS.md` by kind, with their note, telling agents to read them through the matching MCP (Slack, Granola, Atlassian, ...) or ask for it when unavailable.
- Added by `msx` (`space context add <url|path>`, also in hyper + x), by ⌘A on a Slack, Granola, Confluence or other URL clip in the clipboard picker (as for Jira tickets), and by sync, from the links in the space's tickets:
  - Links from known sources are added, deduplicated, each with a note naming the ticket it came from. Removing one from `space.yaml` keeps sync from adding it back (remembered in `contexts_ignored`).
  - Known sources are a list of hosts/URL patterns (default: Slack, Confluence, Granola, Google Docs), managed in both `nailgun.yaml` (`spaces.contextSources`) and `~/.private/nailgun.yaml` (merged), e.g. internal tools' hosts in the private one.
  - Links from unknown sources are asked about (add, ignore once, or always ignore that host); the scheduled sync can't ask, so it keeps them pending for the next interactive `msy`.

### Agents

- `msg` (`space agent`) starts an agent in a space:
  - Space: the one containing the cwd, else a picker over `~/src/spaces`, most recent first.
  - Agent: the argument, else `$AGENT`, else a claude/copilot picker (like `hrun`).
  - Placement: asks each time between this pane (`cd` to the space root) and a new tab in the space's Herdr space with a `$SHELL` pane below. On Linux (no `herdr-app`), the new-tab choice is `hc run --bg`.
  - Context: it regenerates `<space>/AGENTS.md` just before starting (repos with their branches or symlink targets, tasks, PRs, the `contexts/` links, and a pointer to the space's `NOTES.md`, where your own notes for the space go: not copied in, so the agent always reads, and can edit, the live file), with `CLAUDE.md` a symlink to it (Claude Code reads only `CLAUDE.md`). It also passes `--add-dir` for each symlink target and context folder, since agents' permissions follow real paths. `AGENTS.md` tells agents that `contexts/` and symlinked repos are symlinks, so searches must follow them (e.g. `rg --follow`).
  - The generated `AGENTS.md` makes the agent at the space root a coordinator: it plans the work across the space's repos, then starts a sub-agent per repo it needs to change (more than one per repo when the work splits into independent parts), each started in that repo's folder so it reads the repo's own `AGENTS.md`/`CLAUDE.md`, with a brief naming the repo, the task and what it must not touch. Sub-agents are Herdr terminals as the Herdr section of `~/AGENTS.md` says (`hc run --bg --name <repo>-<part> …` from the repo folder, `hc wait --children`, `hc read`), carrying the space's `jm.space` label. The root agent does a small change in a single repo itself rather than spawning, and reviews and reconciles the sub-agents' results across repos (shared contracts, versions, PR order) before reporting.
  - `msg` is a shell function around `minigun space agent`: a binary can't `cd` its parent shell for the "this pane" choice.
- Agents launched in a space through `hrun`/nailgun also start at the space root by default; picking a single repo stays possible.

### Scratch spaces

- `atmp`/`sa` (`_agent_scratch`) create a scratch space `<date>-scratch-<title>` instead of a temporary folder (`$SCRATCHPAD_DIR`/`$TMPDIR/agent-scratch`), then start the agent there, labeled, keeping today's flow: `$AGENT` or the Local/Claude/Copilot picker, Claude pre-trust, `--edit` for the prompt.
- The title is asked, prefilled with a kebab-cased title from the prompt's first words (or the clipboard text for nailgun's ⌘N), editable; empty falls back to the time, e.g. `20261205-scratch-1432`.
- The note choice becomes "Show NOTES.md in mdlive": it creates the space's `NOTES.md` (`# Notes`), runs `mdlive` on it in the background and opens it with `nailgun open`, e.g. to draft a document with the agent. The agent works on the same file (the generated `AGENTS.md` points to it), and `mdlive` shows its edits live.
- Nailgun's clipboard ⌘N (`ScratchAgent`) creates a scratch space the same way (in a new Herdr space on it).
- The scheduled job offers to archive scratch spaces with no terminals for `spaces.scratchIdleDays` (setting); archived ones are pruned like the others.

### Space-aware agent aliases

- `a`/`ha` (`_agent`): in a space, start at the space root with its context and label (as `msg`); outside a space, as today.
- `da` (`_agent_home`): start in the `dotfiles` space, labeled, keeping its `--add-dir`s for the tracked home folders.
- `ars` (`_agent_claude_resume`): list the Claude sessions of the current space (its root and worktrees), not only the current repo's.

### JetBrains project

- `msc` creates a valid GoLand/IntelliJ project in the space (`<space>/.idea/`): one module whose content roots are the space's repos (worktrees and symlinks), `contexts/` excluded. It is regenerated when repos change (`msa`, `msm`, `mss`, sync).
- Each repo's toolchain is detected and configured (Go SDK, Node, JDK, Python, ...): from the repo's `mise.toml` / `.tool-versions` when present, pointing at mise's installed tool path, else from the repo's files (`go.mod`, `package.json`, `.java-version`, ...).
- Files nailgun doesn't own in `.idea/` (workspace, run configurations) are kept on regeneration.
- A tool version a repo's `mise.toml` names but mise hasn't installed is installed in the background (`mise install` in that repo), then the SDK points at it.
- No `go.work`: it would change `go build`/`go test` in every worktree under the space; each repo builds as on CI.
- Box spaces get their `.idea` too (with the box's mise paths); "Open in IDE" for a box space uses the IDE's built-in remote development (2026.3+, *File | Connect to Remote*; Gateway is being retired). The launch mechanism (Toolbox Agent CLI, a URL scheme, or a notification with the host and path to connect to) is picked at implementation, after checking what JetBrains still supports then.

### Review spaces

- `space review <url>` (or `msc --review <url>`, or ⌘R on a PR clip in the clipboard picker) creates a space for a GitHub PR: `<date>-review-<repo>-<number>-<title-slug>`, e.g. `20261205-review-infra-123-fix-login-redirect`; the Herdr space shows `review infra#123 …`.
- It holds a worktree of the repo on the PR's head branch (`gh pr checkout` there, cloning the repo when missing): no new branch, no automatic In Progress.
- When that branch is already checked out in another worktree (your own PR in your space, a teammate's branch you have locally), it asks: detach the review worktree at the PR's head, or abort.
- Sync fast-forwards the review worktree to the PR's new head when it is clean, else flags it; `NOTES.md` lists what changed since the last sync.
- Once the PR is merged or closed, sync notices and nailgun notifies, offering `msr` for the space.
- Review requests (nailgun's `Sync/GitHubReviews.swift`): a new request notifies with a "Create review space" action; nothing is created without you. hyper + shift + x opens a picker of the pending review requests (with their review space when there is one) to create or open its review space.
- When a review request has a review space, its reminder's notes include the space path (`<machine>:` prefixed for a box space), on a line after the first: the first line (`<marker> <url>`) stays the reminder's identity (`GitHubReviews.noteURL`). The review sync adds or updates that line when a space is created, restored, moved or archived (archived: the line is removed).
- `msl`, hyper + x and the Herdr sidebar (`jm-spaces`) show review spaces in a separate "Reviews" group, with each PR's state (open, approved, changes requested, merged) and CI.
- The space and its Herdr space open right away; the population runs in the background, without blocking, as a background `hc` terminal labeled with the space (visible in Herdr, its output readable with `hc read`), then notifies through Herdr when done. Same on the box. The same mechanism runs other background work (`mise install` for the JetBrains project). From the branch name (via the branch template), the commit messages and the PR title and body, it fills:
  - `tasks`: the ticket keys found;
  - `contexts`: Slack, Confluence, Granola and other links in the PR body and the tickets;
  - `prs`: the PR, plus linked or stacked PRs (`gh stack`, "depends on #…");
  - `NOTES.md`: a summary (title, author, base, CI state, review requests).

### Code layout

- Space logic in `MinigunCore` (Foundation and Yams only; `NailgunCore` needs CoreGraphics and re-exports it), with Swift Testing tests.
- A new `minigun` SwiftPM executable on top of `MinigunCore`, buildable on Linux (`Package.swift` declares only the `minigun` targets there). `nailgun space …` and `minigun space …` share one command table, so arguments and flags are identical.
- Linux: the main use is a Linux box reached from the Mac, added as an `hc` machine (`hc machine add`) of the Mac's `herdr-app`, so its spaces, tabs and agents show in the Mac's window. Plain `ssh` into the box with `hc` only is the fallback, and works with the same `minigun`. No Herdr TUI support (`herdr workspace …`): the user runs `herdr-app` + `hc`, which have no `pane move`, hence jm-tidy's park/keep.

### Machines

- Each machine has its own `~/src/spaces` and `catchall`. `space which` and `space plan` only match spaces on the terminal's machine (terminals can't move between machines).
- Space commands for a space on the box run `minigun space …` on the box with `hc exec --on <machine>`, their prompts answered by nailgun's picker (see Prompts and menu bar). This covers hyper + x, the menu bar and the clipboard actions on the Mac.
- `msl` and hyper + x on the Mac list every machine's spaces, grouped by machine; `msc` from the Mac asks which machine when more than one is known.
- The Herdr space of a box space is created with `space.new {machine, folder}`.
- `msb` for a space on the box opens the URL on the Mac (through nailgun); in a plain ssh shell it prints the URL, which Herdr makes cmd-clickable.
- `minigun` and its credentials must be set up on the box (see Install).

### Picker matching (ng)

- One fzf-like matcher in NailgunCore, shared by every nailgun picker (launcher, clipboard, snippets, ...) and the CLI picker, replacing `Launcher.match` and each picker's own filtering (not `SnippetMatcher`, which is the expander's trigger matching and rendering):
  - fzf's v2 scoring: subsequence with bonuses for consecutive characters, word starts, camelCase and path separators; returns the matched positions for highlighting.
  - It is a port of fzf's own code (`src/algo/algo.go`, `src/pattern.go`, MIT), checked with fzf's tests, so results match fzf.
  - Typos are tolerated: a plain term that fzf doesn't match may match a word (or the start of one) within 1 edit from 4 characters, 2 from 8 (Damerau-Levenshtein, settable). Typo matches always rank after fzf's matches, by fewest typos.
  - Extended syntax: space-separated terms AND, `|` OR, `'exact`, `^prefix`, `suffix$`, `!negate`.
  - Smart case: case-insensitive unless the query has an uppercase letter.
  - Each picker still combines the score with its own ranking (launcher frecency, clipboard recency).

### Prompts and menu bar

- CLI prompts (pickers, multiselect, preselect, select-one) use our own raw-mode terminal picker in `MinigunCore`, instead of `fzf`, fed by the shared matcher: no Swift TUI library has a pluggable matcher (surveyed 2026-12-05: SwiftTUI, TermKit, Noora, swift-tui, TauTUI, tui-fuzzy-finder, fltr). Its keys follow nailgun's picker: ↑/↓, ⌃N/⌃P, PgUp/PgDn, ⏎, esc; ⇥ marks in a multiselect (⇧⇥ unmarks), preselected items start marked and first.
- Prompts follow where the command was triggered: from a terminal, the CLI picker; from the UI (hyper + x, the menu bar, the clipboard picker, notifications), nailgun's native `Picker` (and its text/confirm dialogs).
  - Prompts go through one `Prompter` protocol in NailgunCore (pick, multiselect, text, confirm), with a terminal implementation and a nailgun UI one, so commands never know which.
  - For a space on the box, `minigun space … --prompts json` sends each prompt as a JSON line and reads the answer from stdin; nailgun runs it through `hc exec -i --on <machine>` and answers with its native picker. Locally, nailgun calls the shared code directly.
  - Add the rule to the Nailgun section of `~/.config/AGENTS.md` (also `~/.nailgun/AGENTS.md`, a symlink to it): a command's prompts use nailgun's picker when triggered from the UI and the terminal picker when run in a terminal, through `Prompter`; never `fzf` or a terminal prompt from the UI.
- Nailgun's menu bar gets a Spaces menu with every `space` command.
- A nailgun hotkey, hyper + x (`hotkeys.yaml`), opens a context-aware picker of space commands for the space of the focused window (Herdr pane, editor, Finder): add, move, swap, agent, transition, browse, sync, rm; plus create, list and open when the window is in no space.
- Clipboard picker:
  - URL clip (Slack, Granola, Confluence, ...): ⌘A adds it to a space's `contexts`.
  - Jira clip: ⌘N creates a space from the ticket (`space create <ticket>`, replacing the scratch space on Jira clips). ⌘A adds the ticket to an existing space's `tasks` (picker over spaces).
  - Epic clip: first pick the epic itself or one of its children, then the same actions.
  - PR clip: ⌘R creates a review space for it (see Review spaces); ⇧⌘N adds the PR to a space's `prs`; ⌘G checks it out as a worktree in a space (picker), replacing today's plain checkout in a new Herdr tab.

### Install

- `mise run minigun:install` builds `minigun` with the Swift toolchain (installed through mise) and links it in `~/bin`.
- The `ms*` aliases/functions call `minigun` on Linux and `nailgun` on macOS.
- The box gets the full dotfiles (bare repo, `~/.config/shell/setup/bootstrap`). The shell functions the spaces rely on (`ms*`, `gnc`, the PR hook, `hrun`, ...) must work on Linux: GNU tools, no `pbcopy`/`open`/`osascript`. This is an exception to `~/.config/AGENTS.md`'s "assume macOS", which should say so. `gh` must be authenticated on the box too.

### Porting existing space handling

Everything that picks a space by repo root today moves to `space which` / the space root. Every existing `hc`/`herdr-app` function and mod assumes one repo per space and a git repo at the terminal's folder; at a space root (not a repo) they must work across the space's repos.

- Real paths: editors show a symlinked repo's files under the real path (`~/src/github.com/org/infra/…`), outside the space root. `space which` and nailgun map a real path to `<space>/<link>/…` through the space's symlinks, so `@file` references stay relative (`@infra/x.go`) and the space's agents count as related (`HerdrFinder.relates`/`reference`, `sendFileReference`, `focusSource`, the new-agent prompt). When several spaces link the repo, the shown space wins, else ask.
- A repo in no space (`hrun`, nailgun's new agent, `gco`, the PR checkout): ask whether to add it to a space (existing, or `msc`) or run in `catchall`; no more per-repo Herdr spaces.

- Herdr mods:
  - `jm-menu`: replace the space menu's New/Open/Remove worktree (Herdr's built-in `worktree` dialog) with Add repo, Swap worktree/symlink, Start agent, Remove space, each running `nailgun space …`.
  - `jm-changes` / `jm-files`: for a pane at a space root, a section per repo of the space (worktrees and symlinks) with its branch and changes; files show the space root's tree with repos as folders. Inside a repo, as today.
  - `jm-pane` header: for a pane at a space root, a space summary (ticket, repo count, total uncommitted changes, e.g. `PLT-1234 · 3 repos · 5 changed`); inside a repo, its branch and changes as today.
  - `jm-spaces` (sidebar): drop grouping worktree spaces under their checkout and the repo/branch after the name; show the space's ticket/repos instead.
  - `keys.json`: `cmd-n` (`space.new`) → `space create`.
- Nailgun:
  - `HerdrFinder.findSpace` / `findRelated`: match a path to its space via the shared space logic. Users: `focusSource`, the new-agent prompt (`prepare`/`startAgent`, which makes a new space at the repo root when none matches → start at the space root; a repo in no space asks: add it to a space or run in `catchall`), the clipboard PR checkout (`Daemon.checkOut`), Jobs (`openInHerdr`).
  - `startScratchAgent` / `ScratchAgent` (clipboard ⌘N, `atmp --edit` in a new space at `~`) → a new scratch space (see Scratch spaces).
- Shell:
  - `_herdr_space_for_folder` / `_herdr_space_containing` (bounded by the repo root) → `minigun space which`.
  - `hrun` / `__herdr_pick_repo` (one repo, `worktrees/` filtered in) and `__agent_herdr_new_tab` → space-aware, agents at the space root (see `msg`). Without arguments, `hrun` picks a space (the current one first), then where in it: the root (default) or one of its repos; a last "Other repo…" entry lists `~/src` repos and leads to the add-to-space-or-`catchall` question.
  - Git worktree commands point at spaces: `gw` (`_git_new_worktree`, detached in `~/src/worktrees`) adds a worktree of this repo to the current space; `_git_checkout_branch_or_worktree` (`gcof`, PR `gco`) offers the space holding the branch, and its "remove worktree and check out here" removes the worktree from its space (updating `repos`) instead of closing a per-repo Herdr space; `gwf`/`gwrm` stay plain git.
  - `_agent_sessions` (Claude sessions of a repo, scans `~/src/worktrees/<repo>-*`) → scan the repo's worktrees in `~/src/spaces`.
  - `CDPATH` in `shell/base`: `~/src/worktrees` → `~/src/spaces`.
  - Commit messages (`_jira_current_issue_key_or_assigned`) use the space's ticket when there is one.
  - `__home_todo_agent` (`hto`'s dotfiles agent, found by its tab name `todo` in `hc ls`): find it by its `dotfiles` space label instead, and start it in the `dotfiles` space (through `da`).
  - `_herdr_reap_stale` / `__herdr_agent_resume` (resume agents after a macOS re-login): keep each terminal's `jm.space` label, and resume in a new terminal of the right space when the old one is gone.
  - `__herdr_agent_session` (Copilot/OpenCode sessions found as the newest of their folder): `msm`'s session re-keying covers Copilot and OpenCode too, not only Claude.
  - `__herdr_label_last_command` / `__herdr_label_exit_code` set `hc` labels on every command: they must leave the `jm.space` label alone.
  - `_herdr_machine_toggle` (`hdm`): spaces of a removed (hidden) machine are listed as hidden in `msl`/hyper + x, not as unreachable, and skipped by the scheduled sync.
  - `__AGENT_CLAUDE_ALLOWED_TOOLS` (`_agent_claude_permissions`): allow the read-only space commands (`minigun space which`, `list`, and `nailgun space …` likewise) next to `hc wait/read/ls/get`.

### `~/AGENTS.md`

`~/AGENTS.md` (also Claude Code's global `~/.claude/CLAUDE.md`, a symlink to it) gets a "Spaces" section describing the whole process for agents, replacing the `## Git Worktree` rule (`~/src/worktrees/<repo>-<branch-or-ticket>`):

- What a space is: `~/src/spaces/<YYYYMMDD>-<name>` (undated exceptions, `catchall`, scratch spaces `<date>-scratch-<title>`, review spaces `<date>-review-<repo>-<number>-…`), one per project/task, holding worktrees and symlinked repos; `space.yaml` and its keys; `NOTES.md` for the user's notes; the generated `AGENTS.md`/`CLAUDE.md` (never edit them by hand, edit `space.yaml`/`NOTES.md`).
- How to find where you are: `minigun space which .` (`nailgun` on macOS), the `jm.space` `hc` label, the tasks and contexts in the space's `AGENTS.md`.
- Worktrees: one branch per worktree, created in the space (`minigun space add`, or `gnc` from a space worktree), never in `~/src/worktrees`; folder naming; never check out another branch in a space worktree; symlinked repos are the user's main checkout, so don't switch their branch.
- Branches: the branch template (default `{type}/{ticket}/{title}`, configurable per repo/org/space), based on `origin/HEAD` after `git fetch origin`.
- Tasks and trackers: Jira by default; `minigun space transition` to move tickets (with required fields); never transition without being asked.
- PRs: create them through the usual flow so they're appended to `space.yaml` `prs`; `minigun space sync` refreshes tasks, PRs and contexts.
- Contexts: `contexts/` symlinks (search with `rg --follow`) and URLs to read through the matching MCP (Slack, Granola, Atlassian, ...), asking for it when unavailable.
- Sub-agents: at a space root, coordinate and start a sub-agent per repo (or per independent part) in that repo's folder, as the existing Herdr section says, carrying the space's `jm.space` label; do small single-repo changes directly.
- The command list (`minigun space …` and the `ms*` aliases), and that commands are identical in `nailgun` and `minigun`.
- Keep it in step with the implementation: every stage that changes the process updates this section in the same commit.

### Many agents per folder

Today one agent per repo folder is assumed; at a space root several agents share a folder.

- Sessions: when an agent's session id is known (Claude through its pid, Copilot/OpenCode through the session file that appears right after it starts), it is stored as an `hc` label (`jm.session=<tool>:<id>`) on the terminal. `__herdr_agent_session`, `herdr-reap`/resume, `msm`'s re-keying and `ars` use the label, and "newest session of the folder" only as a fallback.
- Names: agent tabs are named from their prompt/brief (sub-agents `<repo>-<part>`), shells from their repo when inside one; `jm-goto` and the nailgun agent pickers show the agent's summary (Herdr's agent description) before the folder.
- Claude trust: `msc` (and scratch/review spaces) pre-trust the space root and its `--add-dir` folders for Claude (`__agent_claude_trust_dirs`), so a new space doesn't ask.
- Labels must survive `hc server restart` and park/keep; if they don't, terminals are re-labeled from their cwd on the next `jm-move` plan (verify at implementation).

### Defaults and edge cases

- Tracker unreachable (offline, auth): `msc <key>` asks for the name instead of the title, and `mst`/sync report the failure without touching `space.yaml`'s task fields.
- Two `contexts` with the same basename: the second link gets its parent folder's name too (`contexts/projectx-notes`).
- Terminals started by agents in a space (`hc run --bg` sub-agents) carry their parent's `jm.space` label when `hc` passes labels on; otherwise they fall back to their cwd like any unlabeled terminal.
- `msc`'s check for an existing space covers this machine; from the Mac it also covers the machines' spaces (through `hc exec --on`). A box can't see the Mac's spaces.
- Version skew: nailgun on the Mac runs `minigun` on the box, so `minigun --version` is checked first; when it's older than the Mac's, nailgun warns and offers to run `mise run minigun:install` there.
- Unreachable machines are skipped (by the scheduled sync, `msl`, hyper + x), shown as unreachable rather than waiting for ssh to time out.
- `jm-pane`'s off background compares the terminal's `jm.space` label with its cwd in the mod itself (no `minigun` call per pane).
- `git fetch` runs in parallel across the repos picked by `msc`/`msa`.
- Tests: Swift Testing for the space model, template parsing, `which`/`plan` and `space.yaml` text edits, with temporary git repos for worktree/swap/move; Herdr, `hc`, GitHub and trackers behind protocols with fakes.

### Cleanup

- Remove the existing `~/src/worktrees/*` (no migration, no `adopt` command). Check each one for uncommitted or unpushed work first and confirm before deleting.

## Done

Built in stages (plan: `~/.nailgun/IMPLEMENTATION_PLAN.md`, "Project/task spaces (`minigun`) plan"), 2026-12-05 to 2026-12-06, about 70 commits from `fa29e306` (the `space.yaml` model) to `61876c1f` (parallelism pass), then `e0f5e18b` (`hrun` is `space run`). Every commit passed `mise run fmt`, `mise run lint`, `mise run test` and `mise run minigun:linux`. Final count: 657 `NailgunCore` and 318 `MinigunCore` tests.

### Done

- **Code layout:**
  - The space logic lives in `MinigunCore` (Foundation and Yams only). `NailgunCore` re-exports it.
  - `minigun` builds and tests on Linux (`mise run minigun:linux`, the `swift` Docker image). `mise run minigun:install` links it in `~/bin`.
  - `nailgun space …` and `minigun space …` share one command table (`SpaceCLI`). `s` aliases `space` (`n s …`).
- **Model:**
  - `~/src/spaces/<YYYYMMDD>-<name>`, plus the undated `catchall` and `dotfiles` (`root: ~`).
  - `space.yaml` edited in place, keeping comments and the keys it doesn't own. Writes take `.space.lock`.
  - `which` picks the deepest space, maps real paths through symlinks, and skips `.archive`. `--no-home-root` ignores a match that only comes from `dotfiles`.
- **Commands:**
  - `create` (`msc`), `add` (`msa`), `list` (`msl`, `--archived`, `--machines`), `which`, `sync` (`msy`, `--all`), `agent` (`msg`), `context add` (`msx`), `transition` (`mst`), `browse` (`msb`), `move` (`msm`), `swap` (`mss`), `rm` (`msr`), `restore`, `review`, `plan`, `prune`, `rename` (`msn`, `--all`), `pr add`, `pr checkout`, `task add`, `branch`, `worktree`, `clone`, `run` (`hrun`), `open`, `target`.
  - `create` takes a name, a ticket, a ticket URL or a PR URL. It offers to restore an archived space of the same ticket.
- **Repos and branches:**
  - Repo groups (public and private settings, merged by title, groups including groups) and the two-step picker over the cached GitHub repo list (`github-repos.json`, refreshed daily).
  - Missing repos are cloned in parallel (`space clone`, behind `_git_clone`). The final selection can be saved as a group, and `groups` is recorded.
  - Branch template: `spaces.branch`, then `spaces.branches` per org or repo, then `space.yaml` `branch`. Asks for the type, and for one ticket for all repos or one per repo. Branches start from `origin/HEAD` after `git fetch origin`, fetched in parallel.
  - An epic in `tasks` asks for one of its children.
- **`gnc`:**
  - In a space worktree: moves the staged changes into a new worktree on the new branch and `cd`s into it.
  - In a main checkout: creates the branch in place, as before.
- **Swap and move:**
  - `mss` both ways, keeping the folder name. Asks about dirty trees and about other spaces symlinking the repo.
  - `msm`: `git worktree move`, symlinks recreated. Moves tickets and PRs to the target. Re-keys Claude sessions and relabels terminals. Idle agents with a `jm.session` label are restarted with resume, and shells get a `cd`. Refuses while an agent works.
- **Sync:**
  - Local part: `repos`, the `contexts/` links and the generated `AGENTS.md`/`CLAUDE.md`.
  - Network part: tasks through the `Tracker` protocol (Jira), PRs through `GitHubAPI`, and ticket links as contexts (`spaces.contextSources`, `contexts_ignored`, unknown hosts asked about, `ignored-hosts`).
  - Offers `msn` for a space named only after its ticket.
  - Nailgun runs `sync --all` every 30 minutes, locally and on each connected `hc` machine, and `prune` daily.
- **Trackers:**
  - `Tracker` protocol, with `JiraTracker` in `MinigunCore` (keychain, `secret-tool`, or env credentials).
  - `mst` prompts for the required fields and retries once on a field error.
  - In Progress and assignment on branching. `msr` offers Done for the space's tickets.
  - Status comparisons use the status category.
- **Agents:**
  - `msg`, and `a`/`ha` inside a space, start at the root with the generated `AGENTS.md` (coordinator rules, repos, tasks, PRs, contexts, pointer to `NOTES.md`) and `--add-dir`s.
  - `da` uses the `dotfiles` space. `ars` lists the space's sessions.
  - `atmp`/`sa` and clipboard ⌘N create scratch spaces. `space prune` lists idle scratch spaces, and "Archive Idle Scratch Spaces…" archives them.
  - Claude pre-trust for new spaces. Read-only space commands added to Claude's allowed tools.
- **Review spaces:**
  - `space review`, `msc --review`, clipboard ⌘R and hyper + shift + x.
  - Named like `msn`'s suggestion, opened in the PR's worktree, filled in a background `hc` terminal (tasks, contexts, related PRs, `NOTES.md` summary).
  - Sync fast-forwards a clean review worktree and lists the new commits in `NOTES.md`.
  - A branch already checked out elsewhere, or clashing by case, is checked out detached.
  - Review requests notify with "Create review space". Their reminders get a `space:` line.
- **Herdr:**
  - `jm.space` and `jm.session` labels.
  - `space plan --json`, with jm-tidy carrying it out (strays to `catchall`, a confirm before `root: ~`, suggestions for `catchall` terminals sharing a repo).
  - `jm-pane` (space summary, off background when a labeled terminal's folder is outside its space), `jm-spaces`, `jm-menu`, `cmd-n`, `jm-changes` and `jm-files` across the repos at a space root.
  - `HerdrSpaceFinder` in nailgun. A rename made in Herdr is written to `space.yaml` `name` (`HerdrRenames`, checked every minute). `msn` renames the Herdr space.
  - `mergeDuplicateSpaces` is gone.
- **Nailgun UI:**
  - `Prompter` with the terminal picker and the native picker. `--prompts json` (`JSONPrompter`).
  - hyper + x, the Spaces menu, and the clipboard actions (Jira ⌘N/⌘A with `--pick-child`, URL ⌘A, PR ⌘R/⇧⌘N/⌘G).
  - Confirms use a native `Dialog`. Every operation run from the UI shows progress alerts (`9f959162`).
- **Matcher:** fzf's `FuzzyMatchV2` and extended syntax ported, plus a typo pass. Used by every nailgun picker and the terminal picker.
- **JetBrains:** every space gets an `.idea/` project, with toolchains from `mise` or the repo's files, and `mise install` in the background.
- **Shell and docs:**
  - `gw`, `gcof`, `_agent_sessions`, `CDPATH`, commit tickets, `hto`, resumed agents, and the label hooks follow spaces.
  - `~/AGENTS.md` has the Spaces section. `~/.config/AGENTS.md` has the Linux box exception and the `Prompter` rule.
- **Cleanup:**
  - `~/src/worktrees` no longer exists.
  - `space prune` removes what spaces deleted by hand leave behind: worktrees still registered in their clones, finished terminals, and Herdr spaces.
- **Parallelism (`61876c1f`):**
  - Sync, review, add, rm, move, swap and rename run their independent network, git and terminal work concurrently. `sync --all` went from 2.6 s to 1.9 s on 2 spaces.
  - The Jira tracker caches are now locked.

### Built differently from the spec

- **Worktree folders:** always `<repo>-<branch-slug>` (`3da826fb`, at your request), not `<repo>-<ticket>` with the slug added only on a clash. The spec's "Worktree === branch" section is out of date.
- **Review spaces:**
  - They check out every PR of their tickets, merged and closed included, leaving out the PR template's example tickets. The spec asked only for linked or stacked PRs.
  - The Herdr space takes the folder name `msn` suggests, not `review infra#123 …`.
- **`msr` and terminals:** `msr` ends every terminal, then reports the ones that failed. It used to stop at the first failure.
- **`msm`/`mss` agent restarts:** they don't carry over the original command's extra flags. Only `<tool> --resume=<id>` is run.
- **`space prune`:** removes the orphans of spaces deleted without `msr`. That wasn't in the spec.
- **`hrun`:** became `space run` (`e0f5e18b`), with `space target` and `space open` replacing the shell helpers.
- **Confirms from the UI:** they use a native button dialog, not the picker.

### Not done

- **Prompting commands on a machine.** `hc exec` returns output only once the program exits, so the JSON prompt protocol can't round trip to the box. Box spaces can be listed, opened in Herdr and synced. Commands that ask questions can't run there from the Mac.
  - **Your decision is pending:** a visible `hc run --on` terminal (recommended), or only commands that don't prompt.
- **`msc` and machines:** `msc` doesn't ask which machine, and its existing-space check doesn't cover the machines' spaces.
- **Version skew:** nailgun doesn't compare `minigun --version` on the box with the Mac's.
- **Hidden machines (`hdm`):** only connected machines are listed. A hidden machine's spaces aren't shown as hidden; they simply don't appear (skipped, not flagged).
- **Merged or closed reviewed PRs:** nothing notifies or offers `msr` for the space.
- **Box spaces and the IDE:** no "Open in IDE" through JetBrains remote development.
- **Labels and `hc server restart`:** not verified whether `jm.space`/`jm.session` labels survive it.
- **`jm-merge-spaces`:** its untracked folder `~/.config/herdr-app/mods/jm-merge-spaces` still holds a stray `gpui-kit.d.ts`. Nothing binds it any more.

### Discrepancies

- **My review on 2026-12-05 evening was wrong in places.** It listed as missing:
  - review-request notifications and the reminders' `space:` line (`41b1080b`);
  - `--pick-child` (`09e0acf1`);
  - Herdr renames written back to `space.yaml` (`11b702bf`);
  - agents restarted on `msm`/`mss` (`287524f1`).

  All four were committed before that review. I read them off the stage 5 status in `IMPLEMENTATION_PLAN.md`, which still lists them as blocked. That status is stale and needs updating.
- **`IMPLEMENTATION_PLAN.md` test counts and "left" lists** for stages 2–5 are from when each stage was written. The file should be removed once the manual checks are done, per the plan rules.
- **`hc ls --json` never returns labels**, so before `61876c1f` the orphan pruning could only match terminals by folder, never by their `jm.space` label.

### Not verified by hand

None of the plan's success criteria were checked by hand in this session:
- `msc PLT-…` from a group, through to the GoLand project.
- `gnc` in a space worktree.
- `mss` with dirty trees and a second space.
- `msm` with a live Claude session.
- `mst` with required fields.
- `msr`/`restore`.
- jm-tidy sorting.
- A review space end to end.
- The scheduled jobs (`ngl`).
- Notifications: they're disabled for Nailgun in macOS, so those flows stay silent until allowed.
- `minigun` on the Linux box with `secret-tool` or env credentials.

### Known rough edges

- **Ticket detection** has false positives (`PTL-7370`, `EF3A21-78`).
- **Branches** can repeat the ticket, e.g. `feat/PLT-2/plt-2`.
- **Two review spaces of the same repo** syncing at once can hit git's ref lock on the shared clone. It's reported, and the next sync fixes it.
