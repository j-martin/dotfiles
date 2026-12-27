# Nailgun

**TL;DR**: my workflow is centred around [Herdr](https://herdr.dev) and [OpenCode](https://opencode.ai), except on my work machine, where a Claude Enterprise account gives me Claude Code.

- **Herdr** runs every agent in a terminal and tells me which one is working, done, or waiting for me.
  Each task gets its own Herdr space, with a worktree per repository, its tickets, PRs and Slack threads, and the agents' sessions, so I can drop a task and pick it up days later.
- **OpenCode or Claude Code** does the work; which one hardly matters, as the instructions, skills and context live in plain files (`AGENTS.md`, `NOTES.md`) that every harness reads.
- **Nailgun**, a macOS app of mine, glues it all together through the APIs of macOS (Accessibility, Apple Events, EventKit), Herdr, GitHub, Jira, Slack and Reminders.
  From any app, a hotkey sends an agent a prompt with the context of what I am looking at: the file and line in the editor, the URL of the page, the selected lines of a PR diff, a Slack message.
  The prompt goes now, or waits in a buffer until the agent is done with its current work, so it is never interrupted mid-task.
- Around that, nailgun replaced Hammerspoon, Alfred, my text expander and clipboard manager, syncs my GitHub reviews, Jira tickets and Slack to-dos into Reminders, and links my machines, phone and watch into a mesh.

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
- A hotkey lists the reviews requested from me, and opens or creates a review space for the one picked, the PR checked out in it.

# Herdr: one terminal space per space

[Herdr](https://herdr.dev) is the terminal multiplexer I run the agents in: it knows which terminal runs which agent and whether it is working, idle or blocked.
Nailgun drives it through its sockets:

- each space gets its own Herdr space, its tabs the agents and shells of the task; `space herdr arrange` puts every terminal back in the space it belongs to and asks about the strays;
- a hotkey focuses the next agent that needs me, else the next one done;
- an agent turning blocked shows a small toast in a corner while I work, and a screen-wide overlay once I have been away, neither taking the focus; a history of those notifications lists them, Enter focusing the agent;
- a hotkey focuses the Herdr pane of the repository or directory the focused window shows, e.g. the file open in the editor;
- ⌘-clicking a file name in a terminal opens it in its editor (`nailgun open`, which picks the editor by extension and opens the space's project first in GoLand or IntelliJ);
- notes on tabs and panes, shown in Herdr's own mods, tell me what each agent was told to do;
- pausing the media as an agent is focused (and resuming it after) keeps me from missing what it asks.

# Prompting agents from any app

The hotkeys work in every app, so context goes to an agent without copying and pasting by hand:

- **Hyper-Shift-I** picks an agent and sends it what I selected, in any app: lines of a PR's diff on GitHub, code in any editor, a Slack message, a paragraph of a doc, quoted with where it came from; or `@file#line` from the editor and `@directory/` from Finder.
  It then sends it now, pastes it into the agent's input, buffers it, or opens it in Emacs to edit first.
- **Hyper-Shift-S** sends the same to the agent prompted last, without asking which.

## Prompt buffering

Reviewing a PR or reading code, I find things for the agent one at a time, while it is still busy with the last request.
Sending each one right away interrupts it, or queues prompts it reads before it is really done, so they pile up as noise in its work.
Instead, each selection goes into the agent's buffer (`space agents prompts`): I keep selecting comments across the diff, the editor and Slack, then the buffer is sent as one message, either now or once the agent is idle, nailgun waiting until it is no longer working or blocked.
- The **clipboard history** sends any clip to an agent, or starts a new space or an intake from it.
- **Dictation** runs locally (Parakeet) into any text field or picker: push to talk with F3, or tap twice to keep dictating, the media paused meanwhile and the transcript shown live, biased toward my vocabulary, with spoken words replaced ("new line", punctuation, numbers).
  Each dictation can be marked right or corrected; `nailgun dictation fine-tune` trains the model on those and installs it, and `dictation import` merges the dictations of the other machines.
- **Hyper-S** goes to any space, repository, agent, PR or ticket.

# What it replaced

| Before | Now in nailgun |
| --- | --- |
| [Hammerspoon](https://www.hammerspoon.org/) and its Lua config (2016-2026) | the whole app |
| Alfred and Spotlight | the launcher (⌘Space) |
| a text expander | the snippet expander and its pickers |
| a clipboard manager | the clipboard history |
| a window manager and an app switcher | window positions and the window switcher |
| a dictation app | local dictation (Parakeet) |
| [DuoInput](https://duoinput.com/), the base of the keyboard and mouse sharing, which [Synergy](https://symless.com/synergy) inspired | `mesh input` |
| my Go tools `github-review-reminders`, `jira-reminders`, `hammerspoon-snippets-generator` and `office-automation` | `nailgun sync`, `nailgun snippets generate` and `nailgun apps scene` |
| `cron` and `launchd` jobs | the schedules and `nailgun utils jobs` |
| shell scripts for workspaces and worktrees | `nailgun space` |

# The desktop

## Hotkeys, launcher and windows

- A hyper key (⌘⌥⌃) with modes and a cheat sheet of every hotkey, all declared in `hotkeys.yaml` and reloaded live.
- The launcher replaces Alfred and Spotlight: apps, System Settings panes, every nailgun command of the menu bar with its hotkey, and a calculator, ranked by how often and how recently I pick them.
- Window positions (halves, thirds, centered, full screen, the other screen) and a window switcher.
- Actions on the selected text in any app: open it as a URL, show how long ago an epoch timestamp was, search the web, send it as an iMessage, or type the clipboard where pasting is blocked.
- Obsidian message drafts named after what the focused window shows, linked to its URL.
- A small window of Activity Monitor's CPU history on the laptop's screen.
- Browsers (Brave, Chrome, Safari):
  - copy the tab as a Markdown link, or open it in another browser;
  - a link router sending each URL to the right place, e.g. Google Meet links to the Meet app, and tabs that only work in Chrome moved there;
  - press a page's Sign in button from the keyboard, for forms ignoring Return;
  - Slack in a tab: reactions (👍, ❤️, 😊) and conversation search from the keyboard;
  - the GitHub pages visited added to the clipboard history, and the address of each Google Group visited recorded, for the snippets.
- Other apps: Finder (reveal the focused window's file), Emacs (its buffers from anywhere), JetBrains, Notification Center (open or close the latest), Siri.
- Watchers:
  - apps launching and quitting, the apps left unused quit after their own delay, some with a warning first;
  - USB devices: an alert for each one, the office call scene when the webcam is plugged in, a warning when the keyboard is missing on the ultra wide screen;
  - Wi-Fi networks, turning Tailscale on or off by network;
  - login, lock and sleep, recorded for `nailgun utils activity-hours`, the hours I worked each day;
  - the app holding Secure Input, which stops snippets from expanding.

## Snippets

- A snippet expander: type `;` and a trigger in any app; vim-style apps and password fields are left alone.
- Pickers of the snippets and of emoji, with prompts filling a snippet's fields, and a hotkey adding a new one.
- The library is YAML in `~/.config/nailgun/snippets/`, private ones apart.
- **Generated snippets**: `nailgun snippets generate` writes snippet groups from my accounts, refreshed on a schedule:
  - GitHub: the repositories, teams and coworkers of my organizations and users (their name, handle and email);
  - GCP, through `gcloud`: the organizations, billing accounts and projects, the regions and zones, and the Cloud DNS records.

## Clipboard

- A searchable history in SQLite, kept for a week, with images and the app each clip came from.
- Secrets (tokens, keys) are recognized and kept out of it.
- Clips of Jira issues and Confluence pages are shown with their title.
- Rich text (Google Docs) can be converted to Markdown, and a table (Google Sheets cells, Markdown) to CSV; the selection is copied by itself in some apps.
- `nailgun clipboard scan` flags the secrets gitleaks finds in the history, in a tab of their own.
- Each clip has the same actions wherever it is listed: paste, type it out, prompt an agent with it, start a space or an intake from it.

## Reminders, GitHub, Jira and Slack

Apple Reminders is the one inbox, synced on all my Apple devices:

- **GitHub**: a reminder per review requested from me and per comment mentioning me, completed by itself once I reviewed or replied, or the PR closed; my own open PRs get one as their reviews come in.
- **Jira**: a reminder per ticket assigned to me, renamed as it changes and completed once it is done; completing its reminders moves the ticket to Done.
- **Slack**: a hotkey adds the selected message to my to-dos and reacts with 👀; Slack's to-dos and Reminders are kept in sync.
- **Browsers**: a hotkey adds the current page as a reminder.
- Adding a reminder takes natural language dates ("tomorrow 9am"), and the dotfiles todos (`nailgun todo`) that agents work through live there too, images included.

## Audio, media and home

- The input device picked by priority as microphones come and go, a default volume per output device (headphones quieter than the DAC), and pickers for both.
- A warning when the output is muted while something plays.
- Hotkeys for the volume (up, down, preset levels, mute), the current song, and next or previous.
- One media pause for everything: Music, the Brave tabs and whatever plays through Now Playing (an embedded YouTube video included), then resuming the one paused last; it works across the mesh too.
- Liking the current song in Music, Spotify, YouTube Music or YouTube.
- Home Assistant scenes, display brightness, and a daily check of the TLS certificates of my home hosts.

## Meetings

- A hotkey focuses the next open meeting (Google Meet, DeskPad, Zoom, a Slack huddle, Teams), else opens Google Meet; another toggles Google Meet's mute from any app.
- DeskPad, a virtual display for sharing a smaller desktop, behaves like a real one: focus, clicks and the pointer follow its window.
- MeetingBar is restarted on wake, as its calendar refresh hangs when the network comes up late.

## Jobs and schedules

- The schedules run the syncs above, the snippet generation and the space syncs.
- Jobs of `nailgun.yaml` run a shell command or a nailgun action on a cron expression, a time of some days or an interval, in the background or in a new Herdr tab; `nailgun utils jobs` runs one by hand, from any machine of the mesh too.

# The mesh

The machines (Macs, a Linux NAS) link to each other over ssh and share events, without a server or a cloud service:

- `nailgun mesh pair` pairs two machines with a one-time code (or a QR code for the phone), no passwords or copied keys;
- reverse tunnels and a generated ssh config reach any machine as `<machine>.mesh`, even behind another one, for `ssh`, `rsync` and Herdr's remote machines;
- `mesh sync` syncs the dotfiles on every machine, builds nailgun once per platform and installs it on the others;
- the keyboard and mouse move between the Macs by pushing the pointer past a screen's edge, as Synergy did, built from DuoInput, and the clipboard can be pulled from the other Mac;
- media, volume, Home Assistant and jobs can run on any machine; `mesh status` prints everything known of each one.

# iOS, iPadOS and Apple Watch

The mobile app joins the mesh over ssh with a key made on the device:

- a shell on any machine of the mesh, through the tunnels when it is not directly reachable;
- a graph of the mesh, the events each machine handles, and buttons for their jobs, scenes and agents;
- listing the agents of the spaces and prompting them from the phone;
- a media tab pausing every machine and resuming the one paused last.

The Apple Watch app is early: one play/pause button for every machine, relayed through the phone.

# Git and the dotfiles

- `nailgun git sync` commits what is meant to be committed by itself, pulls, runs the repository's hooks, then shows the unpushed changes and checks them for secrets and machine-specific content before pushing: gitleaks, then a local LLM (Ollama) or an agent reading the diff.
- `nailgun daemon sync` syncs the dotfiles, then installs the tools and rebuilds nailgun when its code changed; `mesh sync` does it on every machine.
- `nailgun utils ssh` manages the keys of the hosts and the reverse tunnels (`sshr`); `utils machine env` tells a work machine from a personal one, so settings differ between them.

# How it is built

- Swift and SwiftPM, no Xcode project for the Mac app; settings are YAML in `~/.config/nailgun/`, reloaded live.
- `Sources/NailgunFoundation` (Foundation only) holds the spaces, the mesh and the CLI, so `nailgun-core` builds and runs on Linux; the Mac-only features are modules of their own targets.
- The app is signed with a local self-signed identity so its macOS permissions survive rebuilds, and kept running by a LaunchAgent.
- Every command is in one `gcloud`-style tree, with its help and a zsh alias made from it (`nmst` is `nailgun mesh status`), and has its menu bar entry.
- `mise run build`, `mise run test`, `mise run lint`; `mise run nailgun-core:linux` builds and tests the Linux CLI in Docker; `mise run mobile:build` builds the mobile app.

The conventions agents follow when changing it are in [`AGENTS.md`](AGENTS.md) and the dotfiles' [`AGENTS.md`](../.config/AGENTS.md).
