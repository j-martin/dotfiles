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
**Status**: Complete (private `~/.private/snippets/*.tsv` and the Lua `snippets` of `~/.private/hammerspoon.lua` still to convert by hand)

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
stdin commands (`nailgun send <command>`), and its own JSON Lines log read by the log viewer. `mise run nailgun:install` (in `~/mise.toml`, run by `~/.setup/setup.sh`) also installs the app and the LaunchAgent.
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
**Status**: In Progress (delete, clear and the launcher's `clear` rows checked live; the ⌘CC merge waits on Input Monitoring for Nailgun.app)

## Stage 14: Clipboard images and files
**Goal**: the clipboard history keeps copied images and file links, shown with a preview or path, pasted back as
they were.
**Success Criteria**: copying an image or a file in Finder adds an entry that pastes the same content.
**Tests**: `ClipboardEntry` encoding of the new kinds.
**Status**: Not Started
