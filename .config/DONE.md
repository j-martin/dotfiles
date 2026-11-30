- [x] ng, Create an alias to open an agent in a temp dir, create a Markdown file in it, open `mdlive` pointing to it and my `ng open` pointing to it.
  - `atmp` (`_agent_scratch`): a new temporary folder with a `notes.md`, shown live by `mdlive` and opened by `nailgun open`, the agent started in it, in a new Herdr tab when inside Herdr; arguments go to the agent.
- [x] sh, Add an alias to add new tasks to a TODO.md (an fzf picker of the tracked TODO.md files), and commit it. If it is the only commit since `git fetch` of origin, push that commit. If not, show a warning.
  - `htodo [task]` (`_home_todo_add`): asks the task when not given, appends `- [ ] <task>` to the picked file, commits only it as `<folder>, add TODO: <task>`, fetches, then pushes when it is the only commit ahead of the upstream, else warns with the count.
  - `htodo` first picks the change type with fzf, most common first (`herdr`, `shell`, `emacs`, `nailgun, snippets`, `nailgun, clipboard`, then more `nailgun, <subcomponent>` and `git`, `__HOME_TODO_TYPES`), adding the task at the end of its section of its TODO.md, the header created when missing; `other…` picks any TODO.md. Commits read `nailgun, add snippets TODO: ...`.
  - The types now live in the `types` frontmatter of each TODO.md (type: header of its section), read with `yq` by `__home_todo_types`, in file order.
  - `htodo` now picks the TODO.md first, then a type of its frontmatter (files without types get the task at their end), then asks the task; `other…` is gone. Fixed a task lost when its section ended with the empty `- [ ]` placeholder.
- [x] emacs, In Markdown mode, hitting return in a task (`- [ ] ...`) should create a new task (same prefix).
  - `jm/markdown-task-return` on RET in `markdown-mode-map` (`~/.spacemacs.d/configuration.org`): at the end of a task it starts an unchecked one with the same indent and bullet, on an empty task it removes the bullet, elsewhere it is markdown's usual return.
- [x] I want to move `~/.bin` into `~/bin`, but I am not sure where the `~/.bin/nailgun` source code should live. Make suggestions before doing that.
  - Picked `~/.nailgun` (`~/bin/nailgun` is the symlink to the app's binary): the source moved there, and `git-sync`, `kctl` and the `AGENTS.md` symlink to `~/bin`, where `.gitignore` tracks only them among the downloaded binaries. PATH, `mise.toml`, the docs and nailgun's default source path follow; the dead `ep` alias is gone.

# Shell

- [x] hto, allow a way to type `hto <blah> <blah>` (all args are words in a sentence) and prompt the section afterward.
  - It already took the words as the task, then asked the file and section, but zsh stopped at a `?` or `*` (`no matches found`): `hto` and `hot` now run with `noglob` in zsh. Quotes and apostrophes still need escaping, e.g. `don\'t`.
- [x] add alias `ho` for hostname
  - `ho` runs `hostname` (`aliases/shell`).
- [x] atmp, claude is not working use open code
  - Local now runs OpenCode on Ollama (`ollama launch opencode`, `qwen3-coder:30b` unless `LOCAL_AGENT_MODEL` is set) instead of Claude Code.
- [x] sshr, if port 2222 is taken, kill the process lokcing it on the remote.
  - `__ssh_reverse_free_port` lists then kills what listens on the port on the host (`lsof`), and stops if it is still taken.
- [x] atmp, use ollama claude-code
  - The options are Local (`ollama launch claude --model $LOCAL_MODEL`), Claude and Copilot.
- [x] `hto`: truncate the commit message title, it does not need everything.
  - The title keeps git's 72 characters, the task cut with `…`; the whole task stays in the TODO.md.
- [x] `hto`: the gum prompt seems to have a character limit.
  - It did: `gum input` stops at 400 characters by default; `__home_prompt` now passes `--char-limit 0`.
- [x] Is there a way to live reload my shell config in my terminals when those files change?
  - Yes: each zsh writes a marker when it loads `~/.config/shell`, and a `precmd` hook (`__shell_reload_if_changed`, `functions/shell`) re-sources `base` before the next prompt when a file of `base`, `functions/` or `aliases/` is newer, saying which. The check is pure zsh, without a subprocess; removed functions and aliases stay until a new shell.
- [x] `hto`: alias it to `hot` as well. Allow adding new types (an option at the end), also added to the frontmatter.
  - `hot` is an alias too. The type picker ends with `new type…`, which asks the type and its section header (`# <Type>` prefilled), adds them to the file's `types` frontmatter with `yq`, then adds the task under that header. The prompts share `__home_prompt` (`gum input`, else `read`).
- [x] I keep typing `hms 'agent, more rules' .config/AGENTS.md`: create aliases for such things, based on my last 100 commits made without an agent.
  - Those commits mostly were `agent, …` on `.config/AGENTS.md`, TODO additions (now `hto`), `emacs, …` and `mise, …`. Added `hcag [message]` (`agent, more rules` by default, on `.config/AGENTS.md`), `hcem <message>` (`emacs, …` on `.spacemacs.d/configuration.org`) and `hcmi <message>` (`mise, …` on `.config/mise/conf.d/bootstrap.toml`), each committing only its file through `__home_commit_file`, without pushing.
- [x] Move `~/.setup` to `~/.config/shell`, keeping the two entrypoints but referencing shared functions. Reuse existing shared functions or adapt them. The bootstrap and setup should only have high-level logic.
  - The entrypoints are `~/.config/shell/setup/bootstrap` (its pre-checkout steps stay inline, nothing can be sourced yet) and `~/.config/shell/setup/setup`, which only lists the steps and runs one with `setup <function>`. The logic moved by topic: `functions/macos` (settings, apps, default apps), `_herdr_layout` to `functions/herdr`, `_agent_claude_permissions` to `functions/agents`, `jetbrains.sh` to `_jetbrains_link_external_tools` in `functions/jetbrains`, `sync.sh` and the gnupg and VS Code steps to `functions/home`. `sshd_config` is now `~/.config/ssh/sshd_config`. `~/.setup/bootstrap.sh` remains as a stub forwarding the old curl URL; README and AGENTS.md follow.
- [x] `hto` doesn't allow moving the cursor in the prompt. If `gum` solves that problem, let's use it.
  - The task prompt is now `gum input` (installed by mise), with the type as placeholder, cursor movement and editing; plain `read` stays the fallback without it.
- [x] `sshr` should open the session in the background, without a live shell. Check whether the session is already running before connecting, and prompt to restart it if there is one.
  - The tunnel is now a background control master (`ssh -f -N -M`, socket `~/.ssh/sshr-<host>.sock`); a running one is found with `-O check` and kept unless restarting it is confirmed. The way back is tested once through the socket, which also saves the port and user in the host's `~/.cache/sshr-back`, read by `sshr` there to go back.
- [x] `hto` should ignore the push hooks.
  - Its push runs with `--no-verify`; the TODO commit itself still runs the commit hooks.
- [x] `hto`: merge the nailgun TODOs into this file.
  - The nailgun tasks and types moved to a `# Nailgun` section of `.config/TODO.md` (`## Clipboard`, `## Snippets`… as types `nailgun, clipboard`…); `.nailgun/TODO.md` keeps the empty placeholder. The two `test` tasks from trying `hto` were dropped.
- [x] `gp`, `ghpr`, etc.: prompt to reformat or reword the commits before pushing. Allow pushing to master, but prompt for confirmation.
  - `__git_push`, moved to `functions/git` and behind `gp`, `gpp`, `gpfl` and so `ghpr`/`ghbp`, asks `Push to master?` instead of refusing, then, when commits are not on `origin/HEAD`, offers to reword them with `_agent_enhance_commit_messages` (`gcae`) before pushing.
- [x] Check if I have an alias to pick a file with fzf and give me its absolute path.
  - There was none: `_fzf`, `_fzf_pick`, `_fzf_with_preview` and `_with_fzf` give the relative path. Added `fza [query]` (`_fzf_absolute_path`): picks a file with the preview picker and prints its absolute path.
- [x] Go through all aliases: for every `git` alias starting with `g`, create the equivalent `h` one dynamically when the shell starts, and remove the old `h…` aliases the dynamic ones overwrite, e.g. `gms` => `hms`.
  - `_home_aliases_from_git`, run by `aliases/home`, defines `h<name>` for each `g<name>` alias (oh-my-zsh's included) as `__home_run g<name>`, which runs that alias's command with the arguments in a subshell where `GIT_DIR` and `GIT_WORK_TREE` target the dotfiles, so every git call inside, functions included, does. Names taken by a command or function, e.g. herdr's `hc`, are skipped. Removed the hand-written `hd`, `hdf`, `hll` and `hms`.

# Herdr

- [x] add a cleanup keyboard shortcut (probably off jm-move and rename that module) to go thorugh all zsh sessions and prompt to close them one by one after showing them up.
  - `jm-move-tab` is now `jm-tidy`; ⌘⇧M offers Close idle shells (zsh or bash at their prompt), showing each and asking Close it / Keep it / Stop.
- [x] / shell, instead of showing the branch in the prompt, show it in the tab title bar. If possible clicking on the item, should copy the branch name to my clipboard
  - The `jm-pane` header shows the branch as a pill; a click copies it. The prompt drops it inside Herdr only (`_herdr_prompt`).
- [x] Can the agent view make it clear which machine it is on? Same thing about the pane idea.
  - The shipped `agents` list already names the machine, small and dimmed, on the rows of agents on another machine; kept as is rather than forked into a `jm-agents` mod. The pane badge (`jm-pane`) covers panes.
- [x] On this machine the zoom styling works, but not on my other machines.
  - The zoom frame is `jm-pane`'s, which only runs in the `jm-main` layout, and the shown layout is per machine in the untracked `shared.json`. `setup.sh`'s new `_herdr_layout` switches an open Herdr to `jm-main`, or sets it in `shared.json` for its next start: run `~/.setup/setup.sh _herdr_layout` on each machine.
- [x] Either with Herdr or a shell function, allow opening a reverse SSH connection, so I can SSH from A to B, then B can open an SSH shell on A.
  - Herdr has no reverse connection (`hc machine add` only goes A -> B). `sshr <host> [port] [ssh options...]` (`_ssh_reverse`): opens a shell on B with `-R <port>:localhost:22` (2222 by default) and prints the `ssh -p <port> <user>@localhost` to run on B. A needs Remote Login on (it warns when nothing listens on port 22) and B's key in A's `authorized_keys`, or `-A` to forward A's agent.
  - Fixed: B got `connect_to localhost port 22: failed` because Remote Login was off on A; `sshr` now stops and opens the Sharing settings when nothing listens on port 22, and forwards to `127.0.0.1`.
  - Fixed: the password was rejected because Remote Login only allows the `com.apple.access_ssh` group (here `nestoManage`); `sshr` now stops and says so when the user is not in it.
  - Fixed: the key was rejected since A (keys only, `PasswordAuthentication no`) had no `authorized_keys`. `sshr` now adds the host's `~/.ssh/id_*.pub` to A's `authorized_keys` (600, like `ssh-copy-id` from the host), then, before the shell on the host, tests `ssh` back with keys only, unlocking a passphrase from the host's keychain, and prints whether it works.
  - `sshr` without a host, on the host it opened (`SSHR_BACK_PORT`/`SSHR_BACK_USER` exported there), or in any ssh session where port 2222 listens, opens the shell back on the Mac it came from.
- [x] I am looking for a way to track the history of the notifications (needs you). Does Herdr do that by default? Can we write those to a file?
  - Herdr keeps none: its notifications are transient toasts. nailgun's `HerdrNotificationsModule` follows `hc events --json` and appends each agent turning `blocked` (needs you) or `done` to `~/.local/share/nailgun/herdr-notifications.jsonl` (date, status, terminal, title, folder; trimmed to 1,000 lines at start once over 2,000). The `herdr.notifications` action lists them latest first, Enter focusing the agent.

# Emacs

- [x] Add a keybinding and function to close all the file buffers whose file no longer exists, prompting before closing each one.
  - `SPC b K` runs `jm/kill-buffers-of-deleted-files` (`~/.spacemacs.d/configuration.org`): for each buffer of a local file that is gone, it asks `Kill <buffer> (<file> is gone)?`, a modified one also asking Emacs's own confirmation, then reports how many it killed.

# Git

- [x] `h sync`: `jm-main.json` is too noisy. Can we ignore the noisy subset of the file and commit the legit changes? Review its git log to find the noisy parts (jq, difft?); if it is just noise, stash it around the pull and push. Do you have a better idea?
  - Its log showed one kind of noise: jm-pane's zoom look (the pane frame's border and focus at width 2 in an 80 alpha color), saved by `layout.set`, since Herdr keeps look changes out of the file only for shipped layouts. Rather than stashing in `h sync`, a git clean filter (`~/.gitattributes`, `jm-main.clean.jq`) turns that look back into the normal one whenever git reads the file, so zoom toggles vanish from `h status`, the sync warning and `h sync`, and real edits still commit. `setup`'s new `_home_git_filters` defines the filter in `~/.files.git/config`: run `~/.config/shell/setup/setup _home_git_filters` on each machine.
- [x] `hsync` should reset the home status async check.
  - `hsync` is now `_home_sync`, replacing the generated alias: it runs `git sync` on the dotfiles, deletes the cached out of sync warning, and runs `_home_sync_check` again in the background, keeping the sync's exit status.
- [x] Move `_ssh_allow_password` and its rollback out of `.setup/setup.sh` and into `.config/shell`.
  - They are in the new `~/.config/shell/functions/ssh`, with `_ssh_keys_only` (the rollback, still run by `setup.sh`, which sources the file), `_ssh_status` and `sshr`'s functions; `_ssh_allow_password` no longer needs bash's `BASHPID`, so it runs in zsh.

# DONE Archive


- [x] For simple app hotkeys (open the app and that's it), the app switcher code should run async (non-blocking). If it is more involved than that (e.g. switch apps and do X), that should be done in the same thread. If the app or task takes more than one second, show an alert (Waiting for XYZ) and remove the alert as soon as the app has been shown.
  - `AppSwitcher` makes its Accessibility, Spotlight and window calls on a background queue, then activates or launches the app and calls back on the main thread, where follow-up work such as Herdr's focus continues. "Waiting for <app>…" shows after a second, until the app is frontmost or the switch fails.
- [x] Add an icon to the compiled app. The lightning in the menu bar is fine.
  - `scripts/nailgun-icon.swift` draws the menu bar's bolt on a dark rounded square as `AppIcon.icns`, at build time when the script changed, bundled by `nailgun-app`.
- [x] Go through the existing code and check for places where we call external binaries. Consider implementing them directly. Give me a choice of which to port.
  - Kept: `security` (the Security framework would prompt for the go-keyring items), `tailscale`, `gcloud`, `media-control`, Chrome for Meet, `git ls-files`, `mise`, and nailgun running itself.
  - [x] `pmset sleepnow` → IOKit: `IOPMSleepSystem`.
  - [x] `mdfind` → Spotlight in-process: the synchronous `MDQuery` API, since `AppSwitcher.path(of:)` returns at once.
  - [x] `open -a` → `NSWorkspace.openApplication`, the app found like `AppSwitcher`.
  - [x] `git branch`/`git rev-parse` → read `.git` (`GitRepository`, worktrees included).
  - [x] `herdr-app`/`hc` → Herdr's socket.
    - `herdr-app ls`, `status` and `do` go through `herdr-app.sock` (`HerdrSocket`, `HerdrRequest`), one JSON line each way, about 0.2 ms instead of 7 ms. `hc` stays a CLI: its protocol is binary framed.
  - [x] `gh` → GitHub's HTTP API (`GitHubAPI`, `GitHubSource`, `GitHubClient`), with `gh`'s token read from `GH_TOKEN`, the keychain or `hosts.yml`: the reviews sync searches `search/issues`, the generator reads the organizations, repositories, teams, members and SAML identities, the same snippets as before.
  - [x] `obsidian create` → the `obsidian://new` URL (`ObsidianDraft.newNoteURL`). `obsidian eval`, reading the active note, stays a CLI call: the URL scheme cannot answer.
  - [x] `emacsclient` → the Emacs server socket (`EmacsServer`, `UnixSocket`, shared with Herdr's), about 3 ms; the `emacs` editor command of `nailgun.yaml` stays `emacsclient`, being user config.
  - [x] Read `RIC_IGNORED_REPOSITORIES` from the private config instead of the login shell.
    - The `githubIgnoredRepositories` setting, a list in `~/.private/nailgun.yaml`; the variable is still read when it is unset, e.g. from a shell.
- [x] All Hammerspoon config has been ported to Nailgun. It now entirely replaces Hammerspoon, and all the Hammerspoon config has been removed.
- [x] Fully replace `~/.bin/activity-hours/main.go`.
- [x] Once Hammerspoon is gone, `~/.private/hammerspoon.lua` can be deleted.
- [x] All `hs.**` references in config or Swift code are removed or replaced.
- [x] If copied content is not persisted on disk because it is from 1Password (or another app), still show it in the list, but as REDACTED.
- [x] Where possible, replace all JXA and `osascript` calls with native macOS API calls.
  - No `osascript` or JXA is left. The in-process Apple Events that remain have no public native API: browser tabs and their JavaScript, the Finder selection and front window, Music, and sending iMessages.
- [x] Go through all ported code and make sure it is as efficient as possible.
  - Measured on 2026-11-28 with the real config: idle, the daemon uses 0.4% of one core (0.12 CPU seconds per 30 s) and 76 MB. The timers either poll slowly or only run briefly after a hotkey, e.g. Slack's 50 ms modifier check stops within 3 s.
  - [x] The snippet expander logic in particular. Should we use a trie?
    - No: matching a keystroke against all 1,592 snippets takes about 8 µs in the release build, about 0.01% of a core at typing speed. If the library grows a lot, index the triggers by their last character before reaching for a trie.
- [x] Add a `nailgun reload` command which recompiles and restarts the daemon.
  - [x] Add that to the menu bar.
    - "Rebuild and Restart" in the menu bar menu, also the `rebuild` action for a hotkey.
- [x] Replace the `Editor` macOS app that was previously created to override the default app for files.
  - Nailgun.app is now the default app for text and extensionless files and opens them with `~/.bin/editor --finder`; `~/.setup/setup.sh` no longer builds `Editor.app`.

- [x] Cmd+click in Herdr doesn't seem to work to open files in my editors.
  - Likely fixed, to confirm: `~/.bin/editor` brought Emacs forward with `osascript`, which needs an Automation permission Herdr lacks, so files opened behind other windows; it now uses `open -a Emacs`. Paths `link.js` cannot resolve went to the missing `Editor.app`'s fallbacks (TextEdit, Xcode, Obsidian), now Nailgun.app.
- [x] Remove support for iTerm2 and Spotify.
  - Removed from nailgun (its module, `nailgun iterm`, Spotify playback and the hyper+9 hotkey) and from `~/.bin/editor`. The iTerm2 app setup outside nailgun stays: its bootstrap cask, `.zshrc` shell integration, `~/.config/iterm2` and the `setup.sh` scroll default.
- [x] Check for other apps that I don't have installed anymore.
  - Removed the IntelliJ IDEA CE hotkey (hyper+shift+O). Kept on purpose, though not installed: Fusion 360 and Bambu Studio (auto-quit), 1Password 7 (clipboard exception) and Android Studio (JetBrains detection).
- [x] Editor: allow picking which editor to use in the config.
- [x] Fully replace `~/.bin/editor` with nailgun.
  - Gone: Nailgun.app runs or opens Finder's files itself, the Emacs module calls `emacsclient`, Herdr's `jm-open-file` and the shell aliases call `nailgun open`, which also takes several paths and `-` for stdin.
  - The `editor` setting of `nailgun.yaml` (default editor, editors by extension, their commands) drives `nailgun open <path> [line] [column]`, which `~/.bin/editor` now uses, so Finder, Herdr's cmd-click and Nailgun follow it.
- Menu Bar
    - [x] The Open menu is not showing all config files or directories. It should be clear when an item is a directory.
      - It now lists the config folder, `hotkeys.yaml`, `nailgun.yaml`, `snippets.yaml` and `~/.private/nailgun.yaml`, then the snippet files and folders, then the data, logs and sources folders. Folders end with `/` and have a folder icon.
- [x] Look at my Alfred config and list the features I use that could be implemented in Nailgun. I will most likely not want to implement much of it. I mostly just use it as an app switcher and to do math (calculator) and it copies the results to my clipboard. All the workflows there are not used.
  - Reviewed on 2026-11-28 (`~/Documents/Alfred.alfredpreferences`, this Mac's settings). Worth porting, both on the existing `Picker`:
    - App switcher (Alfred's cmd+space): a picker of the apps in `/Applications`, `/System/Applications` and `~/Applications`, including the browser web apps, ranked by fuzzy match and how often each is picked, Enter launching or focusing it with `AppSwitcher`. Small.
    - Calculator: when the picker's query is arithmetic (`+ - * / % ^`, parentheses, decimals), its first row shows the result and Enter copies it. `NSExpression` evaluates it natively. Small; could live in the app switcher picker like Alfred.
  - Not worth porting: the 5 workflows (Reminders for Alfred 3, Datetime Format Converter, Dash, Convert, 1Password), unused; web and file search; Alfred snippets, already in nailgun except 13 small ones, one being junk text (Nesto: `Support - Closing Ticket`, `Coscreen Meeting`, `pd`, `igdev`; Personal: `addr`; `Jira New Ticket`; `Python Header - uv`; `Craiglist - Tile`; Shell: `Docker Host Container`, `Ubuntu Setup - Network Tools`, `hbash` variants), which can be copied over if still wanted.
  - Differs: Alfred's clipboard history also keeps files and images; nailgun's keeps text only.

### Auto-stop
- [x] Stop Karabiner-EventViewer after 10 minutes unused.
- [x] Manage those in the config YAML.
  - `autoQuitApps` in `nailgun.yaml` now lists them (Weather, Fusion 360, Bambu Studio, Karabiner-EventViewer), with the default TTL and ask-again delay.

## On Start

- [x] Immediately show a launching message and a loaded message.
  - "Nailgun - Starting…" shows before the loading, then "Loaded N snippets and M hotkeys".
- [x] Check the correct privacy and security permissions.
  - A missing Accessibility or Input Monitoring is named in the loaded message, logged, and its Privacy & Security pane opened.

### Alfred / Spotlight
- [x] For the changes below, consult https://www.alfredapp.com/help/ to make sure we have feature parity. Prompt which one matters to me.
  - Wanted, from the [calculator](https://www.alfredapp.com/help/features/calculator/), [clipboard](https://www.alfredapp.com/help/features/clipboard/) and [default results](https://www.alfredapp.com/help/features/default-results/) pages: calculator functions, `=` replacing the query with the result, pasted figures with currency symbols and thousands separators; clipboard delete, clear recent history, save as snippet, merge with ⌘CC; launcher System Settings panes, app actions (⌘Enter reveal, ⌥Enter quit), acronyms. Alfred is quit and removed once the launcher works. Staged in `IMPLEMENTATION_PLAN.md`, stages 11 to 14.
- [x] Clipboard history: delete an item, clear the last 5 or 15 minutes or everything, save a clip as a snippet, merge copies with ⌘CC.
  - fn⌫ deletes and ⌘S saves the highlighted clip in the clipboard picker; typing `clear` in the launcher, or the `clipboard.clear` action with minutes, clears; ⌘C twice within half a second merges the next copy into the previous one. All checked live once Input Monitoring was granted.
- [x] Bind to cmd+space.
  - Alfred is removed from the login items and the bootstrap packages; its app and its synced preferences in `~/Documents` stay.
- [x] Like Alfred's, the clipboard history also keeps copied files and images.
  - Images are saved as PNGs in `~/.local/share/nailgun/clipboard-images/` (up to 20 MB, deleted with their entry), files as their paths; both show a thumbnail or icon and paste back as they were.
- [x] App switcher, replacing Alfred's on cmd+space: a picker listing the apps in the Applications folders, browser web apps included, ranked by match and by how often each is picked; Enter opens or focuses the app. Use and store frecency for ordering.
- [x] Calculator: when the picker's query is arithmetic, the first row shows the result and Enter copies it to the clipboard, evaluated natively by macOS. It can live in the app switcher picker, like Alfred.
  - Both are the `launcher` action: apps, browser web apps and System Settings panes ranked by match then frecency (`~/.local/share/nailgun/launcher.json`), ⌘Enter reveals in Finder, ⌥Enter quits; the calculator has functions, pasted figures and `=` to continue from the result. It is parsed by nailgun rather than `NSExpression`, whose syntax errors would crash the daemon.

- [x] The app icons are shown.
  - In the launcher, System Settings' icon for its panes. Panes without a display name get a readable one, e.g. Software Update.
- [x] cmd+<number> allows picking items quickly. That should work for the snippets and the clipboard viewer.
  - ⌘1 to ⌘9 pick the first nine rows of every picker, shown on their right.

- [x] When cmd+space is pressed twice, open Spotlight instead.
  - The second press closes the launcher and opens `spotlight://apps`, the only URL of the new Spotlight (the Siri AI app) showing its search bar, on its Applications view.
- [x] Clipboard: show a bigger thumbnail of pictures on the right if it's an image.
  - The picker gains a preview pane, shown for image clips.
  - [x] Do not show it in the picker; show it in an overlay on the right of the picker.
    - The highlighted image shows at its size, up to 480 points, in an overlay right of the picker; the overlay moves with the picker.
  - [x] The overlay should scale the image so it doesn't go past the right edge of the screen. Its vertical position should be adjusted so that the center of the image is in line with the center of the picker.
    - Retried: the image view's constraints resized the overlay to the image's full size, whatever frame it was given; its views are now sized by frame.
  - [x] Do the same for multiline text.
    - A multiline text clip shows in the overlay, wrapped to the room right of the picker and cut at 480 points high.

### Snippets
- [x] When showing the clipboard results, prefix them like snippet groups: `Clipboard - `.
  - In the snippet picker's All tab, clips read `Clipboard - <text>` like the snippets' `<group> - <name>`; the Clipboard tab and the clipboard picker show them plain.
- [x] Snippet YAML format: run the formatter async on load.
  - Every load formats the snippet files like `nailgun snippets fmt` on a background queue (`SnippetFormatter.formatFiles`), logging each file rewritten; a rewritten file reloads the snippets once, then is left alone.
- [x] The snippet picker should show the groups on top; the default is `All`. We can switch groups with the left and right arrow keys.
  - `snippets.pick` shows a tab per group above the rows, `All` first; ←/→ switch them, wrapping around, and a click picks one. Any picker can have tabs (`PickerRequest.tabs`).
  - [x] I want a hotkey to fuzzy-find the group once I am in the hyper+5 picker.
    - ⇥ lists the groups, searched like the launcher (`ghc` finds GitHub - Coworkers); ⏎, ⇥ or ⌘1–⌘9 switch to the group, keeping the typed query, and esc goes back. It works in every picker with tabs, e.g. the clipboard's.
- [x] Do the same for the clipboard item types (e.g. text, image).
  - The clipboard picker has the tabs All, Text, Images and Files; redacted clips are under Text.
- [x] Quick save should allow creating a new group.
  - "Save the snippet to" always shows, and a typed name matching no group adds a "Create the group …" row, a new kebab-case list file next to `newSnippetsFile`, e.g. `work-notes.yaml` for Work Notes.
- [x] Remove the hyper mode quick save.
  - hyper+space, shift+S is gone; ⌘S in the clipboard picker still saves a clip, and the `snippets.addFromSelection` action is kept for a future binding.
- [x] Remove TSV support.
  - The TSV parser and `nailgun snippets convert`'s `.tsv` input are gone; it still converts JSON.

- [x] Remove `snippets convert`.
  - `nailgun snippets convert` is gone; snippet files are written as YAML, and `snippets fmt` formats them.

  - [x] Quick-save should list groups/files in `~/.private/snippets/`.
    - It only listed list files; group files with a `name` and a `snippets` list, e.g. `nesto.yaml` and `personal.yaml`, are now listed too, the snippet added to their list and the file formatted as `snippets fmt` does, comments kept.
    - [x] We do not need the `new.yaml` default if it doesn't exist.
      - `newSnippetsFile` is listed first only when it exists; it still names the directory listed and where new groups are created.

- [x] The snippet expander should search the clipboard history.
  - The snippet picker has a Clipboard tab after All, and its clips follow the snippets in All; Enter pastes and ⌘C copies a clip, with its preview. `;c1` to `;c9` (`snippets/clips.yaml`) paste the latest text clips through the new `{clipboard:N}` placeholder.
- [x] Merge the main config and the snippet config.
  - `snippets.yaml` is gone: its settings are under `snippets` in `nailgun.yaml`, with `clipboard` and `logFiles` at the top level; `--config` is gone too.

### Herdr

- [x] hyper+i feels sluggish. Try to make it faster. Are we doing silly things? Does caching make sense? Can we add an alert message once it is triggered, like `Querying agents…`?
  - Each `herdr-app`/`hc` call takes 5–8 ms, but it ran up to 11 of them one after another, about 75 ms with 7 agents: the layout twice, the status, the sub-agents, then each agent's creation time while Herdr is frontmost. Now the layout, status and sub-agents are read once and in parallel, creation times are cached (they never change), about 20 ms in all. The pane is focused before Herdr is activated, so the old pane no longer flashes first, and "Querying agents…" shows for a second.
- [x] Remove the query alert; you made it fast enough.


### Open

- [x] Allow specifying which editor to use.
  - `nailgun open --editor <name> ...` opens with that editor of the `editor` setting, whatever the file's extension.
- [x] Update GoLand's Emacs external tool to use `nailgun open --editor emacs`.
  - In GoLand 2026.3's `tools/External Tools.xml`: `~/bin/nailgun open --editor emacs "$FilePath$" $LineNumber$ $ColumnNumber$`; it called the removed `~/.bin/editor`.
- [x] Configure opening at the line for GoLand.
  - The built-in `goland` editor passed `{path}:{line}`; it now passes `--line {line} --column {column} {path}`, the JetBrains launcher's options, dropped when unknown.

### ~/.bin

- [x] Consider porting the shell scripts in there to either the shell functions or into nailgun itself.
  - Deleted, unused or replaced: `open-in-iterm` (iTerm support is gone; its IntelliJ tool too), `notify`, `org-capture` (the `emacs.capture` action), `cron-descriptor`, `github-bulk-approve.sh`, `flatten-json` and `unwrap` (the `_unfill` function). Ported to nailgun: `find-secure-input-app`. Moved to shell functions, their old names kept as aliases: `agent-sanitize` (`_agent_sanitize`), `git-enhance-commit-message` (`_agent_enhance_commit_message`, sourced in bash by `git rebase --exec`), `github-events` and `github-issues` (`_github_events_list`, `_github_issues_list`, `ghw` now a loop). Kept: `git-sync` (git runs `git-<name>` executables) and `kctl` (installed with curl).

### Clipboard

- [x] The clipboard picker should also search the snippets, the clipboard taking priority.
  - In its All tab, once a query is typed, the matching snippets follow the matching clips, labeled `<group> - <name>`; Enter pastes and ⌘C copies them, fn⌫ and ⌘S only act on clips.
- [x] When a new item gets into the clipboard, show an alert with its first line (make it clear if it is multiline).
  - Each new copy shows `Copied: <first line>`, cut at 80 characters, with `(+N more lines)` for a multiline text; images and files show their description, secrets `Copied a secret, not recorded`. nailgun's own copies, e.g. ⌘C in a picker, keep their own alert (`Pasteboard.ownChangeCount`), and transient ones, e.g. the clipboard restored after a snippet, are not recorded so not shown.
- [x] herdr, `jm-move` is broken when a remote machine is unreachable. It should just ignore those.
  - Sorting spaces (`jm-move-tab`) now leaves out the spaces and panes of the machines `hc machine ls` reports unreachable (`unreachableMachines`), instead of waiting for their `git` to time out, and a repo root that cannot be read falls back to the folder.
- [x] herdr: is there a way to add a badge with the machine name on each pane?
  - Yes: `jm-pane`'s header shows a badge after `⌥N`, the remote machine's name in the accent color, or this Mac's short host name, dimmed, once other machines are added (`hc machine add`).

# Nailgun

- [x] add shutdown or quit commant to quit nailgun
  - `nailgun quit` unloads the `dev.nailgun` LaunchAgent (`launchctl bootout`; its `KeepAlive` would restart a daemon that only exited), so it stays stopped until `nailgun start` or the next login. Also Quit Nailgun (⌘Q) in the menu bar menu and the `quit` action.
- [x] if not already present add a crontab like system. Some tasks may need to run interactively when I am present. If they were scheduled at 7AM and I unlock my computer at 8AM, it should prompt me to run it. There should also be a confirmation to run any job IF the I am working on something (the computer is not locked).
  - Added a `jobs` setting to `nailgun.yaml` (cron `schedule`, `at`/`days` or `every`; `command`, `interactive` Herdr tab or `action`; `confirm: when-busy|always|never`), `nailgun jobs [run <name>]` and Run Job… in the menu bar. Missed runs are asked about after unlocking.
- [x] Run `nailgun reload` when `h sync` changes nailgun's files or config.
  - `hsync` (`_home_sync`) compares `HEAD` before and after the sync: pulled `~/.nailgun` changes start `nailgun reload` in the background (logged to `~/Library/Logs/nailgun/reload.log`), pulled `~/.config/nailgun` changes only send `nailgun send reload`, the daemon also reloading its config by itself.
- [x] Alerts should appear just under the notch, at the top, not in the middle of the screen.
  - `Alert` now stacks the alerts downward from the top of the main screen, centered, under the menu bar or, when it hides, the notch (`safeAreaInsets`), placed by `AlertLayout`.

## Clipboard

- [x] Add a function or command to scan the clipboard history for suspicious things (secrets…) and remove them: prompt for each item, one at a time, when it is less than 48 hours old; the others can be deleted in bulk.
  - `gitleaks`, now installed by mise (`tools.toml`) and also run by `git sync` on the pushed diff, scans the text clips: the `clipboard.scan` action, `nailgun clipboard scan` and the menu bar's Scan Clipboard for Secrets… Each suspicious clip of the last 48 hours gets a Delete / Keep picker showing the rules it matched and a masked preview; then one picker deletes all the older ones. Today's history (207 text clips) has none.
- [x] For files and images, have hotkeys to copy the data or the full path of the saved file, and another to open the item in Preview.
  - In the clipboard picker and the snippet picker's clips: ⌘C copies the data as before, ⇧⌘C copies the path (the saved PNG in `~/.local/share/nailgun/clipboard-images`, or the files' paths), ⌘O opens an image in Preview, files with their default app. Text clips are unaffected. Built on a new `PickerKeyAction`, a picker shortcut acting on the highlighted row.
