# `nailgun` implementation plan

One Swift binary with subcommands that replaces Hammerspoon entirely. Until the cutover (stage 10) it is started by
Hammerspoon with `hs.task` and inherits its Accessibility, Automation and Reminders permissions; afterwards it is
`~/Applications/Nailgun.app`, signed with a local self-signed certificate so its permissions survive rebuilds, and
started at login by a LaunchAgent. Behaviour is Swift; settings are YAML files reloaded live, like the snippets.

Stages 1-5 moved the snippets, clipboard and scripts out of Hammerspoon. Stages 6-10 port the rest, one module at a
time, each Lua module deleted once its Swift version runs, so both apps keep working during the migration.

## Stage 1: Package and snippet core
**Goal**: SwiftPM package with `mise` tasks, and the snippet model, YAML loading, flattening, matching and rendering
ported from `snippets/matcher.lua`, `snippets/prompts.lua` and `snippets/vocabulary.lua`.
**Success Criteria**: `mise run test` passes; `nailgun snippets dump` prints the same flattened snippets
as the Lua loader for the converted library.
**Tests**: ported `snippets/tests/*_test.lua` cases.
**Status**: Complete

## Stage 2: Library conversion
**Goal**: `snippets/library/*.lua` converted to `*.yaml`, function snippets turned into templates, a TSV to YAML
converter for the private snippets.
**Success Criteria**: dump of the YAML library equals the dump of the Lua library.
**Tests**: loader tests on YAML groups, sequences, file snippets and generated JSON.
**Status**: Complete (the TSV converter was removed once the private snippets were converted)

## Stage 3: Expander daemon
**Goal**: `nailgun daemon`: listen-only key tap, expansion by posting events, file watching, commands on
stdin, events on stdout; `snippets/init.lua` becomes a thin client.
**Success Criteria**: triggers expand with Hammerspoon busy; hotkeys still work.
**Tests**: command parsing, buffer handling.
**Status**: In Progress (built and running under Hammerspoon, typing expansion to verify by hand)

## Stage 4: Picker and clipboard history
**Goal**: native picker panel for snippets, groups, prompts, adding snippets, and clipboard history.
**Success Criteria**: every snippet hotkey works through the daemon; clipboard history is pasted from the picker.
**Tests**: query filtering, history dedupe, ignored pasteboard types.
**Status**: In Progress (built, pickers and clipboard history to verify by hand)

## Stage 5: JXA ports
**Goal**: every `utils/jxa.lua` and `osascript` use moved to the helper (EventKit for Reminders, Apple Events for
browsers, Finder and iTerm2).
**Success Criteria**: `utils/jxa.lua` has no callers left.
**Tests**: Reminders sync planning, Chromium tab matching.
**Status**: Complete (Brave tab closing, JavaScript runs and iMessage sending to verify by hand)

## Stage 6: Go tools and Herdr/Home Assistant
**Goal**: `nailgun sync github-reviews`, `nailgun sync jira`, `nailgun snippets generate`, `nailgun scene` and
`nailgun herdr focus` replace `github-review-reminders`, `jira-reminders`, `hammerspoon-snippets-generator`,
`office-automation` and the synchronous Herdr focus poll.
**Success Criteria**: dry runs print the same plans as the Go tools; the Lua callers use nailgun; the Go tools are
deleted.
**Tests**: ported Go tests of the three tools.
**Status**: Complete

## Stage 7: Standalone app
**Goal**: `Nailgun.app` bundle (`LSUIElement`, usage descriptions) built and signed by `mise run build` with a
self-signed code signing certificate, a LaunchAgent keeping `nailgun daemon` running, a local socket replacing the
stdin commands (`nailgun send <command>`), and its own JSON Lines log read by the log viewer. `mise run nailgun:install` (in `~/mise.toml`, run by `~/.config/shell/setup/setup`) also installs the app and the LaunchAgent.
**Success Criteria**: permissions granted once survive rebuilds; the daemon runs without Hammerspoon; Hammerspoon
hotkeys reach it through `nailgun send`.
**Tests**: command socket round trip, log writer.
**Status**: Complete (`Nailgun.app` signed with the `nailgun` identity, `daemon --standalone` from the `dev.nailgun`
LaunchAgent, `nailgun send`/`action`, the URL handler, and the `signing`, `agent` and `setup` mise tasks)

## Stage 8: Foundations
**Goal**: what the Lua modules are built on: global hotkeys and the hyper mode with its cheat sheet (`keybindings.lua`,
`keybinder/`, `mode.lua`) read from YAML, alerts, the picker as a chooser, app/sleep/Wi-Fi/USB/audio/file watchers,
timers, and the private settings moved from `~/.private/hammerspoon.lua` to YAML.
**Success Criteria**: every hotkey of `keybindings.lua` is declared in YAML and runs a nailgun action or, until
ported, a Hammerspoon one.
**Tests**: hotkey YAML parsing, mode transitions, watcher rules.
**Status**: Complete (hotkeys, hyper mode, cheat sheet, alerts, launch-or-focus, window positions, the `hs:` bridge,
the module registry, settings, app events, app contexts, selection and nailgun's own log; watchers specific to a
module come with its port)

## Stage 9: Module ports
**Goal**: port, in batches, `windows/`, `apps/` (Herdr, Slack, Brave, JetBrains, Emacs, Reminders, auto quit, app
guard, ...), `audio/`, `usb.lua`, `wifi.lua`, `kinesis.lua`, `screen.lua`, `selection.lua`, `activity.lua`,
`slack_todos.lua` and the reminders sync schedule.
**Success Criteria**: each ported Lua module is deleted and its behaviour works from nailgun.
**Tests**: the Lua tests of each module ported to Swift Testing.
**Status**: Complete (every module merged, 335 tests; Hammerspoon only starts the daemon; the manual checks listed by the agents
remain)

## Stage 10: Cutover
**Goal**: Hammerspoon removed: login item, `~/.hammerspoon`, the cask in the bootstrap packages, and the AGENTS.md
rules updated for nailgun.
**Success Criteria**: a day of normal use with Hammerspoon quit.
**Tests**: none beyond the previous stages.
**Status**: In Progress (done: Hammerspoon quit, its login item removed and its cask dropped from the bootstrap packages, nailgun runs from its LaunchAgent signed
with the `nailgun` identity, `hs:` bridge and every Hammerspoon reference removed, `~/.config/AGENTS.md`, home mise
tasks, agent working dir, `.gitignore`, `activity-hours` and Herdr mods updated, `hammerspoon-doctor`/`-watcher`
deleted, `~/.hammerspoon`, the Hammerspoon app and its caches and preferences removed (its old logs kept for
`activity-hours`), `~/.private/hammerspoon.lua` deleted, Nailgun.app granted Accessibility and Input Monitoring (the daemon now
prompts and logs an error when Accessibility is missing); left: a day of normal use)

## Stage 11: Launcher core
**Goal**: the pure logic of the Alfred replacement in `NailgunCore/Launcher`: a calculator (arithmetic, functions,
pasted figures with currency symbols and thousands separators), frecency, and app ranking (exact, prefix, word start,
substring, acronym, then frecency).
**Success Criteria**: `swift test` covers each; a typo in a query never crashes (no `NSExpression`).
**Tests**: `LauncherTests.swift`.
**Status**: Complete

## Stage 12: Launcher picker and cmd+space
**Goal**: the `launcher` action: the apps of the Applications folders and browser web apps, System Settings panes, a
calculator row whose Enter copies and whose `=` replaces the query with the result, ⌘Enter revealing an app in Finder
and ⌥Enter quitting it, frecency saved in `~/.local/share/nailgun/launcher.json`. Bound to cmd+space, Alfred quit and
removed from the login items and bootstrap packages.
**Success Criteria**: cmd+space opens it, an app opens or comes forward, `2*3` copies 6.
**Tests**: the picker's pure parts in stage 11; live checks.
**Status**: Complete

## Stage 13: Clipboard history actions
**Goal**: in the clipboard picker, delete the highlighted clip, clear the last 5 or 15 minutes or everything, save a
clip as a snippet; ⌘CC appends a copy to the previous clip.
**Success Criteria**: each works live; the history file follows.
**Tests**: `ClipboardHistory` removal by age and merge.
**Status**: Complete

## Stage 14: Clipboard images and files
**Goal**: the clipboard history keeps copied images and file links, shown with a preview or path, pasted back as
they were.
**Success Criteria**: copying an image or a file in Finder adds an entry that pastes the same content.
**Tests**: `ClipboardEntry` encoding of the new kinds.
**Status**: Complete

# Project/task spaces (`minigun`) plan

Spec: `~/.config/todo/20261204-141033-change-herdr-space-handling-to-b.md` (`## Spec`).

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
