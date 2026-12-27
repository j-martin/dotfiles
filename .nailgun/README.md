# Nailgun

Nailgun is my personal macOS automation app, plus a small Linux CLI, a mesh between my machines, and an iOS, iPadOS and early Apple Watch app.
It is the layer _around_ the coding agents (Claude Code, OpenCode, Copilot CLI): it does not try to be one.

It is personal software: it lives in my dotfiles, reads my settings and assumes my tools.
Read it for the ideas, not as something to install.

# How it started

From 2016 to 2026 my desktop automation was [Hammerspoon](https://www.hammerspoon.org/), configured in Lua: hotkeys, a hyper key, window layouts, a snippet expander, app automations, Reminders syncs.
In November 2026, with agents writing most of the code, I ported all of it to Swift, one module at a time, each Lua module deleted once its Swift version ran, both apps side by side until the cutover; the Hammerspoon config was removed on 2026-11-28.
A month later nailgun is about 70,000 lines of Swift, almost all written by agents from my prompts and reviewed by me.

What made the port worth it was less Hammerspoon's limits than what came next: once the automation was a real, tested Swift codebase, agents could extend it as easily as any other project, and it grew into the agent workflow below.

# Harnesses: overlapping or complementary?

The question I was asked:

> Harness/Agent tooling seems to be moving faster than models at this point and since there is far less capital required to build there seems to be 10x of them out there.
> Have people tried and settled on any of the following and how do you see them stacking up as overlapping vs complementary in your workflow?

My answer, in short: I keep the harnesses interchangeable and build what they all lack around them.

- **The harnesses overlap almost entirely.**
  Claude Code, OpenCode and Copilot CLI all read a repository, edit files, run commands and call MCP servers.
  I switch between them by model, price and the feature of the month, so nothing of mine depends on one of them: the instructions live in `AGENTS.md` files (with `CLAUDE.md` a symlink), the skills and MCP servers are configured for each, and `$AGENT` picks the default.
- **What is complementary is everything outside the chat window**:
  where an agent runs, what it is working on, how I hand it context from whatever app I am in, how I notice it needs me, and how it is resumed tomorrow.
  No harness does that across harnesses, and each one does it differently, so that is the part I built: a workspace model (spaces), a terminal multiplexer made for agents ([Herdr](https://herdr.dev)), and hotkeys that work in every app.
- **Sub-agents run as terminals, not inside the harness.**
  An agent starts its sub-agents as Herdr terminals (`hc run`), so I can see, read and talk to each one, whichever harness runs it.
- **Agents maintain the tooling too.**
  My todos for nailgun go in a Reminders list; an agent works through them (`nailgun todo`), commits each one, and puts its questions for me back in Reminders.
  This README is one of them.

# Spaces: one directory per task

A space is a dated directory under `~/src/spaces`, e.g. `20261224-PLT-12-retry-webhooks`, holding:

- a git worktree per repository the task touches, each on its own branch, never the main checkouts;
- `space.yaml`: its tickets, PRs, repositories, context links (Slack threads, docs) and the agent sessions run in it;
- `NOTES.md`, mine and the agents', and a generated `AGENTS.md` telling any harness what the space is about: its tickets, PRs and where to look for context.

`nailgun space` (also `nailgun-core space` on Linux) manages them:

- `space create <ticket or PR URL>` makes the space, its worktrees and branches, moves the ticket to In Progress, opens its Herdr space and starts an agent there.
- `space create intake <Slack URL or text>` starts an agent on a request: it proposes the repositories, drafts the ticket, makes the space, then hands off to a fresh agent in it.
- `space cd` is one picker over every space, worktree, file, agent, PR, ticket and link, with details beside it.
- `space sync` (every 30 minutes) refreshes tickets and PRs, records the sessions of every harness, and marks spaces done, stale or empty; `space delete` archives a space and offers to close its tickets.
- `space snooze` hides a space until a review lands, a ticket moves or a date comes, then adds a reminder.
- `space agents resume` reopens any past session (Claude, OpenCode, Copilot) in its directory.

# Herdr: one terminal space per space

[Herdr](https://herdr.dev) is the terminal multiplexer I run the agents in: it knows which terminal runs which agent and whether it is working, idle or blocked.
Nailgun drives it through its sockets:

- each space gets its own Herdr space, its tabs the agents and shells of the task; `space herdr arrange` puts every terminal back in the space it belongs to and asks about the strays;
- a hotkey focuses the next agent that needs me, else the next one done;
- notes on tabs and panes, shown in Herdr's own mods, tell me what each agent was told to do;
- pausing the media as an agent is focused (and resuming it after) keeps me from missing what it asks.

# Prompting from any app

The hotkeys work in every app, so context goes to an agent without copying and pasting by hand:

- **Hyper-Shift-I** picks an agent and sends it the selection, quoted, or `@file#line` from the editor or `@directory/` from Finder, then sends it now, pastes it, buffers it until the agent is idle, or opens it in Emacs to edit first.
- **Hyper-Shift-S** sends the same to the agent prompted last, without asking which.
- The **clipboard history** sends any clip to an agent, or starts a new space or an intake from it.
- **Dictation** runs locally (Parakeet) into any text field or picker; corrections are kept to fine-tune the model.
- **Hyper-S** goes to any space, repository, agent, PR or ticket.

# The rest of the desktop

Everything Hammerspoon did, and more: the hyper key and its modes, window positions, a launcher, a snippet expander with a YAML library, a clipboard history, Reminders syncs of GitHub reviews and Jira tickets, audio device rules, a global media pause across Music, Brave tabs and any Now Playing app, Home Assistant scenes, and watchers for apps, USB, Wi-Fi and sleep.

# The mesh

The machines (Macs, a Linux NAS) link to each other over ssh and share events, without a server or a cloud service:

- `nailgun mesh pair` pairs two machines with a one-time code (or a QR code for the phone), no passwords or copied keys;
- reverse tunnels and a generated ssh config reach any machine as `<machine>.mesh`, even behind another one, for `ssh`, `rsync` and Herdr's remote machines;
- `mesh sync` syncs the dotfiles on every machine, builds nailgun once per platform and installs it on the others;
- the keyboard and mouse move between the Macs by pushing the pointer past a screen's edge, and the clipboard can be pulled from the other Mac;
- media, volume, Home Assistant and jobs can run on any machine; `mesh status` prints everything known of each one.

# iOS, iPadOS and Apple Watch

The mobile app joins the mesh over ssh with a key made on the device:

- a shell on any machine of the mesh, through the tunnels when it is not directly reachable;
- a graph of the mesh, the events each machine handles, and buttons for their jobs, scenes and agents;
- listing the agents of the spaces and prompting them from the phone;
- a media tab pausing every machine and resuming the one paused last.

The Apple Watch app is early: one play/pause button for every machine, relayed through the phone.

# How it is built

- Swift and SwiftPM, no Xcode project for the Mac app; settings are YAML in `~/.config/nailgun/`, reloaded live.
- `Sources/NailgunFoundation` (Foundation only) holds the spaces, the mesh and the CLI, so `nailgun-core` builds and runs on Linux; the Mac-only features are modules of their own targets.
- The app is signed with a local self-signed identity so its macOS permissions survive rebuilds, and kept running by a LaunchAgent.
- Every command is in one `gcloud`-style tree, with its help and a zsh alias made from it (`nmst` is `nailgun mesh status`), and has its menu bar entry.
- `mise run build`, `mise run test`, `mise run lint`; `mise run nailgun-core:linux` builds and tests the Linux CLI in Docker; `mise run mobile:build` builds the mobile app.

The conventions agents follow when changing it are in [`AGENTS.md`](AGENTS.md) and the dotfiles' [`AGENTS.md`](../.config/AGENTS.md).
