# DONE

## Tasks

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

- [x] When a new item gets into the clipboard, show an alert with its first line (make it clear if it is multiline).
  - Each new copy shows `Copied: <first line>`, cut at 80 characters, with `(+N more lines)` for a multiline text; images and files show their description, secrets `Copied a secret, not recorded`. nailgun's own copies, e.g. ⌘C in a picker, keep their own alert (`Pasteboard.ownChangeCount`), and transient ones, e.g. the clipboard restored after a snippet, are not recorded so not shown.
