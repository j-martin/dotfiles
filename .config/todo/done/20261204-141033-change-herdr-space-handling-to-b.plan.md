# Project/task spaces (`minigun`) plan

Spec: [`20261204-141033-change-herdr-space-handling-to-b.md`](20261204-141033-change-herdr-space-handling-to-b.md) (`## Spec`).

## Spaces stage 1: Space model and `minigun`
**Goal**: A Foundation-only `MinigunCore` target with the space model, a `minigun` executable and `nailgun space …` sharing one command table, and the `ms*` shell functions.
**Success Criteria**: `msc <name>` creates `~/src/spaces/<YYYYMMDD>-<name>` with `space.yaml` and worktrees of picked repos on template-named branches; `msa`, `msl`, `space which <path>` and the local part of `msy` (`repos`, `contexts/` links) work; `minigun` builds and its tests pass in the Linux `swift` image.
**Tests**: folder naming and display names, slugs, `space.yaml` flexible decoding (bare keys/objects), in-place edits keeping comments, branch template render/parse, worktree folder naming and clashes, `which` (deepest, `root:`, symlink real paths, `.archive` skipped), local sync from temporary git repos.
**Status**: Complete (75 `MinigunCore` tests, also passing in `mise run minigun:linux`; interim numbered terminal prompts until stage 2's TUI picker; repos picked from the local clones until the GitHub repo list; the Herdr space of a new space comes with stage 4)

## Spaces stage 2: Prompts, pickers and agents
**Goal**: the shared matcher (fzf's `FuzzyMatchV2` and extended syntax ported, plus a typo pass ranked after fzf's matches) used by every nailgun picker, `Prompter` with our own raw-mode terminal picker (multiselect, preselect, no TUI library) and multiselect in nailgun's `Picker`; repo groups and the two-step repo picker over the GitHub repo cache (`GitHubClient` moved to `MinigunCore`, `_git_clone` ported); branch type/ticket prompts; `gnc` and the PR hook; generated `AGENTS.md`/`CLAUDE.md`, contexts (folders and URLs); `msg`, `msx`, scratch spaces, space-aware `a`/`da`/`ars`/`atmp`.
**Success Criteria**: creating a space from a group, unmarking repos, starting a coordinator agent at the root with the right context.
**Tests**: fzf's own algorithm and pattern tests ported, typo thresholds and ranking, picker key handling, group expansion, `AGENTS.md` rendering, `gnc` branch naming.
**Status**: In Progress (done, 168 `MinigunCore` tests, also on Linux: the matcher, the terminal picker, repo groups and the two-step repo picker over the cached GitHub repo list, `space clone` behind `_git_clone`, branch type and ticket per repo, `gnc` (`space branch`/`space worktree`), the PR hook (`space pr add`), the generated `AGENTS.md`/`CLAUDE.md` with the coordinator rules, `space context add` (`msx`), `msg`, scratch spaces (`atmp`), space-aware `a`/`ha`/`ars`; left: `da` with the `dotfiles` space and its labels (stage 4), native multiselect with stage 5's native `Prompter`, the manual checks of the success criteria)

## Spaces stage 3: Trackers, sync and special spaces
**Goal**: `Tracker` protocol with Jira (moved to `MinigunCore`), `mst` with required fields, `msb`, network sync (tasks, PRs through `GitHubAPI`, ticket links as contexts), automatic In Progress/Done, review spaces, `swap`/`move`/`rm`/`restore`, JetBrains project, locking.
**Success Criteria**: a review space populated in the background; a ticket transitioned with prompted fields; swap/move keep terminals and sessions working.
**Tests**: transitions and fields, PR/ticket extraction, swap/move with temporary repos, `.idea` generation.
**Status**: In Progress (done, 238 `MinigunCore` tests, also on Linux: the Jira client in `MinigunCore` and the `Tracker` protocol, `mst` with prompted required fields, `msb`, the network `msy` (PRs, tasks, ticket links as contexts with `contextSources`/`contexts_ignored`), In Progress on branching and Done on `msr`, `msr`/`msrestore`, `mss`, `msm` (worktrees, symlinks, Claude sessions, tickets and PRs), review spaces (`space review`, `msc --review`, kept on the PR head by sync, a Reviews group in `msl`), the JetBrains project; left for stage 4: the review population as a background `hc` terminal, moving Herdr tabs and restarting agents on `msm`/`mss`, the `review repo#N` Herdr name; for stage 5: review-request notifications and reminders, box spaces' remote IDE; the manual checks of the success criteria)

## Spaces stage 4: Herdr
**Goal**: `jm.space`/`jm.session` labels, `space plan --json`, jm-tidy as `jm-move`, `jm-changes`/`jm-files`/`jm-pane`/`jm-spaces`/`jm-menu` across repos, nailgun's `HerdrFinder` and the shell's per-repo functions ported, `catchall`.
**Success Criteria**: sorting today's per-repo spaces into spaces; panes at a space root show every repo.
**Tests**: plan cases ported from `move.test.js`, real-path mapping.
**Status**: In Progress (built, 257 `MinigunCore` and 649 `NailgunCore` tests, also on Linux:
- `space plan` and jm-tidy, which applies it and labels terminals `jm.space`; `catchall`.
- `jm-pane`, `jm-spaces`, `jm-menu`, `cmd-n`, `jm-changes` and `jm-files` at a space root.
- `HerdrSpaceFinder` (real paths through symlinks) for `focusSource`, the new-agent prompt, the PR checkout and jobs.
- The shell's `hrun`, `da`, `gw`, `gcof`, `ars`, `CDPATH`, commit tickets, `hto`, `herdr-reap`, and the `jm.session` labels.
- `msm` relabels its terminals; review spaces are named `review <repo>#<n>` and filled in a background `hc` terminal.
- The `~/AGENTS.md` Spaces section.

Left: the manual checks of the success criteria; restarting agents on `msm`/`mss` (reported instead); renaming a Herdr space writing `space.yaml` `name`.)

## Spaces stage 5: Nailgun UI and machines
**Goal**: native `Prompter` and the JSON prompt protocol, hyper + x, hyper + shift + x, the Spaces menu, clipboard actions, scheduled sync and pruning, machines (`hc exec --on`), removing `~/src/worktrees`.
**Success Criteria**: every space command runs from the UI with native prompts, locally and on a box.
**Tests**: prompt protocol round trips, machine routing.
**Status**: In Progress (built, 656 `NailgunCore` and 273 `MinigunCore` tests, also on Linux: `--prompts json` and `JSONPrompter`, multiselect in the native picker, hyper + x and the Spaces menu (`SpaceCommands`, run as `nailgun space … --prompts json`), hyper + shift + x (review requests), the clipboard actions (Jira ⌘N/⌘A, URL ⌘A, PR ⌘R/⇧⌘N/⌘G as `space pr checkout`), `space sync --all` every 30 minutes and `space prune` daily (`.archived-at`, `spaces.archiveDays`, `spaces.scratchIdleDays`, "Archive Idle Scratch Spaces…"), no code left on `~/src/worktrees`; blocked: machines, `hc exec` returns output only once the program exits so prompts cannot round trip, review-request notifications with "Create review space" and the reminders' `space:` line, the epic-or-issue pick on Jira clips (`--pick-child`), Herdr renames written to `space.yaml`, idle agents restarted on `msm`/`mss`; left: the manual checks)
