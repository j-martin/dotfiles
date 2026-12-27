# Dotfiles `AGENTS.md`

It lives in this directory since it is the working directory of `dot-agent`.


# ALWAYS

- Add 🤖 at the end of your responses as the last word.
  Do not create new lines.
- Never write any secrets or sensitive information in files that may be committed.
- Avoid references to machine-specific local directory and file paths as much as possible.
- Use `mise` tasks (`mise.toml`, `mise run <task>`) for project tasks, never `Taskfile.yml`/`task` or Makefiles.
  The tasks of `~/mise.toml` are prefixed `dot:` (e.g. `dot:lint`): mise lists them in every directory under `~`, next to a project's own.
  Convert existing `Taskfile.yml` files to `mise.toml` when touching them.
- Iterate on the `AGENTS.md` file to add new rules and instructions, and update the snippets library accordingly based on the instructions you are given during regular prompting.
- Only add a customization to `~/.config/shell/setup/setup` (high-level steps only, the logic in shared `~/.config/shell/functions`) if it cannot be committed as a text file or symlink in the home dir, or if it lives outside the home dir.
  Whenever a setup step imports a machine-local app config stored in the dotfiles (such as an app's settings exported as JSON), also add its matching export to `_home_setup_dump` in `~/.config/shell/functions/home` so all setup configs can be dumped in one command.
- Never run `brew install`.
  Add Homebrew formulae (`"brew:<name>"`) and casks (`"brew-cask:<name>"`) to `[bootstrap.packages]` in `~/.config/mise/conf.d/bootstrap.toml` (or the `.personal`/`.work` variant), then install them with `mise bootstrap packages apply`.
  `~/bin/brew` shims Homebrew so a `brew install` (from a script or a habit) goes through mise too; the `mb*` aliases (`mbu`, `mbo`, `mbm`, `mbc`, `mbd`) manage the packages.
- When refactoring or renaming code, always use `home grep` to check for previous usages.
- Always run `mise run dot:lint` (and fix) and `mise run dot:fmt` after you are done.
  Never `mise fmt`: it is a mise built-in that only formats `mise.toml`.
- If I ask you to add something, first check whether something like it already exists.
  Ask me if it does.

# TODO/DONE Instructions

The features and tasks I want Claude, Copilot or OpenCode to do are reminders of the `Dotfiles` list in Reminders (synced across my Macs), read and changed with `nailgun todo` (`nailgun todo help`).
I add them with nailgun's Reminders hotkey (hyper+shift+r, the Dotfiles list then asks the type), hyper+shift+t (straight to the Dotfiles list, then its type), its menu bar's Add a Dotfiles Todo…, or `hto` (`htos` a synchronous one).

- A todo is titled `<type>: <task>`, its type one of `~/.config/nailgun/todo-types.yaml` (e.g. `nailgun, snippets`), sometimes with more in its notes.
  A new type, typed in `nailgun todo add` or the Reminders hotkey, is added to that file and committed alone in the dotfiles (`todo, add the <type> type`).
  `nailgun todo list` prints the open todos, each `<id>\t<title>` (`--json` for the type, text and notes apart), `--questions` my open questions instead.
- A todo's attached images (e.g. a screenshot of what to change) are not in its notes: `nailgun todo list --json` exports them and lists their files in `images` (`nailgun todo images <id>` for one), read them.
  Reminders' framework neither exposes nor attaches images: the `Nailgun Reminders` shortcut exports them and makes a reminder from an image clip (⌘R); its source is `~/.config/nailgun/shortcuts/nailgun-reminders.plist`, added with `nailgun todo images --install` (run by the nailgun setup).
- A todo whose notes start with `synchronous: true` involves me (testing on the machine, decisions, hardware, ...): only do it when I am around to answer, and skip it in unattended or background runs.
  Without it, the todo is async: an agent can do it alone, still asking when something is unclear.
- If I say `todo`, run `git pull` before, then `nailgun todo list`, and `nailgun todo list --answered` for the questions I answered: act on each answer (its notes' `Task:` names the todo), then complete the question with `nailgun todo done <id> --summary "<what was done>"`.
- `nailgun todo`, `nailgun reminders` and `nailgun sync` run again as the Nailgun app (`open`) when started from a terminal without Reminders access: macOS checks the terminal's permission (e.g. Herdr's), not Nailgun's.
- Go through all of them.
- If there is a question, answer it, give options, and ask to continue.
- If something is unclear, or you have suggestions, ask me your questions.
  - Do not just plow through tasks.
    Ask clarifying questions as needed.
- When a todo is done, complete it with a summary of what was done and its commits: `nailgun todo done <id> --summary "<summary>"` (added to its notes as `Done: …`).
- Commit with the todo's type as prefix, e.g. `nailgun, …` for `nailgun, snippets`.
- Create a commit per todo.
- Spell and grammar check this file.
- Use sub-agents when it makes sense.
- After completing a todo, commit, pull, and read for more todos to complete.
- What I still need to answer or do for the todos you completed (e.g. a decision, a test by hand on the machine) goes in the `Dotfiles - Questions` list: `nailgun todo ask --notes "Task: <the todo's title>" "<question or action>"`, one per question or action, listed by `nailgun todo list --questions` as `Q: …` (the list made when missing, and the old `Q: …` reminders of the `Dotfiles` list moved there).
  - Each question's notes end with an `Answer:` line: I answer after it, in Reminders, and the next todo run picks it up (`--answered`, the `answer` of `--json`).
  - If I say prompt me with remaining questions, list them, and as I answer them, mark them as complete
  - `htq` (`_home_todo_questions`) lists them.
- Keep appending your conclusions to `~/.config/todo/CONCLUSIONS.md`, never committed (`~/.gitignore` ignores it): per todo, a heading with the timestamp and the todo's title, then what was done (with its commits), what I need to test by hand, and what was not done or is left open.
  Never rewrite earlier entries.
  It is the short log of the todo runs; the detailed conclusions still go where `~/AGENTS.md` says.

# Git

- The dotfiles (`~`, including `~/.config`, `~/bin`, `~/.nailgun`, ...) are NOT a regular git repository.
  They live in the bare repository `~/.files.git` with `~` as the work tree.
  `~/.config/shell/setup/bootstrap` creates a `~/.git` gitfile pointing to it (so IDEs like IntelliJ find it), but it may be missing, in which case plain `git` fails with `fatal: not a git repository`.
  - Always run git commands for them as `git --work-tree="$HOME" --git-dir="$HOME/.files.git" <args>` (e.g. `status`, `diff`, `add`, `commit`, `log`).
  - The `home` alias/function (`~/.config/shell/aliases/home`) does the same but is not loaded in non-interactive agent shells, so do not rely on it.
  - Only use plain `git` inside directories that are their own repository (e.g. vendored submodules, `~/src/...`).
    When unsure, check with `git rev-parse --is-inside-work-tree` first.
- `git sync` is `nailgun-core git sync` (`nailgun git sync`, `GitSync` in `NailgunFoundation/Git`), `~/bin/git-sync` only running it; new git workflows go in that `git` group too.
  `git leaks` (`nailgun-core git leaks`) runs its gitleaks check alone, asking nothing, on the changes not pushed yet (committed or not) and their messages: the dotfiles' `mise run dot:lint` runs it.
  It runs the hooks of `.git-sync-hooks/<stage>/` at the top of the work tree, if a repository has some: `pre-sync` ones first, `post-pull` ones after the pull (`GIT_SYNC_BEFORE`/`GIT_SYNC_AFTER`).
- The dotfiles sync with `nailgun daemon sync` (`nailgun-core daemon sync`, `h sync`, `hsync`; `HomeSync` in `NailgunFoundation/Git`): `git sync` of the dotfiles, then `mise install` in `~` (the global tools and bootstrap packages, before a rebuild may need them), then what the pull calls for, nailgun rebuilt in the background when `.nailgun` changed (`nailgun-core` and its `nailgun-core-mesh` service on Linux), else its config reloaded, and `spacemacs-lock check` when the Spacemacs lock changed.
  Put what must follow a pull of the dotfiles in `HomeSync`, not in hooks or a shell wrapper.
  It takes the options of `git sync`:
  `--no-pull` (`h sync --no-pull`) skips the pull and the `post-pull` hooks, e.g. to push a rewritten history: a branch that diverged from its upstream is force-pushed with `--force-with-lease` once confirmed.
  `--pull-only` stops after the pull and the `post-pull` hooks, asking nothing, and needs no terminal.
  `--base <commit>` starts the comparison (the commits listed, the diffs and the checks) at that commit instead of the upstream, e.g. the rewritten commit matching the old upstream.
  `--leak-check <reviewer>` (`ollama`, `claude`, `copilot` or `opencode`) runs only that LLM leak check, no other step, `--from-part <n>` resuming it at a part of the diff, e.g. `h sync --leak-check claude --base <commit> --from-part 55`.
- `nailgun mesh sync [git sync options]` (`nailgun-core mesh sync`) runs `daemon sync` here, then on each other machine of the mesh in turn, in its node, only the machines that handle `home.sync` when asked their events (never the iOS app; a machine on an older nailgun once its own `daemon sync` ran), each machine's rebuild (a pull of nailgun changes) left pending until the whole run is done, as it restarts the node the syncs talk through: then `home.rebuild` on each, its log shown here until its daemon restarts and the run waits for it to be back in the mesh, then here (a plain `daemon sync` starts one left pending; no sync clears the screen or its scrollback): its output shows here and its questions (the leak checks, bypasses, push) are asked here, every line prefixed with the machine it comes from (`[machine] …`, this one's included), so it may push its own commits once approved.
  When a machine pushed after another one synced in that round, every machine syncs again, so they all converge, 3 rounds at most (`MeshHomeSync`); a machine that pulled `.nailgun` changes then installs a build made once per platform by the machine running the sync, started in the background once its own sync is done for each machine on another nailgun, so it is ready, or nearly, once the syncs are (`MeshBinaries`, `MeshBuilds`, `scripts/nailgun-package`: the Mac app and `nailgun-core`, or Linux's `nailgun-core` built in Docker on Ubuntu 22.04, glibc 2.35 or newer needed there, e.g. a Synology NAS), sent over the mesh in chunks (`home.pending`, `home.upload`, `home.install`), a Mac signing the app again with its own `nailgun` identity (`scripts/nailgun-app install`) so its permissions hold, `nailgun-core` going to `~/.local/share/nailgun/bin`; a machine on another commit, of a platform not built here, on an older nailgun, or whose install fails rebuilds itself (`nailgun-core` and its `nailgun-core-mesh` service on Linux), as before.
  `mesh bootstrap <destination> [ssh options...]` puts a new machine in the mesh over ssh alone, without its dotfiles: it installs `nailgun-core` there, built here for its OS and architecture, pairs with it (its `mesh pair` listener started there, its code read), then adds the host to `mesh.hosts` of the private settings, the rest of the file kept as written (`MeshCLI.addHost`), as `mesh pair <destination> <code>` does.
  A machine without a service for its node (no nailgun app, no systemd, e.g. a Synology NAS) starts it when another machine links to it: `mesh serve`, finding no node, runs `mesh run` detached (`setsid`, its log `~/.local/state/nailgun/mesh-run.log`), unless `mesh stop` stopped it, so it comes back after a reboot.
  Each machine tells the others its host names and addresses (`mesh.addresses`, `MeshAddresses`): those of the private `mesh.addresses` setting first, then those found (host name, `.local`, Tailscale name, private IPv4s); a node asks the machines of its hosts as they join, keeps what they told in the `mesh-addresses` document, and tries those addresses after a host's own while its link fails.
  `mesh sync` never waits on a machine it cannot find: one not reached, or silent for 15 seconds when asked its events (`eventsSeconds`), is skipped with a warning (⚠️), not a failure.
  `mesh sync` warns about a machine without `~/.files.git` (⚠️, `skipped`, not a failure) and goes on, and still sends it this machine's build when it runs another commit, the commit of the build installed kept in `~/.local/share/nailgun/bin/nailgun-core.commit` (what it reports without the dotfiles), its node, without a service, stopped for the next link to start it on the new build.
  `--others` skips the first sync here; the Mesh menu's Pull the Dotfiles on the Other Machines runs `--others --pull-only`, asking nothing.
- Prefix commits with the part of the system or config: `<component>, <change-description>`.
  - Examples of prefixes: `nailgun`, `emacs`, `sh`, `agent`, `bin`, `setup`.
- When creating or modifying untracked files and editing `~/.gitignore`, consider adding a rule for the whole directory if there is no private data in that directory.
- Always check for secrets, private or machine-specific content before adding or committing a file change.
  `git sync`'s leak check (`GitLeakCheck.prompt` in `~/.nailgun/Sources/NailgunFoundation/Git/GitLeakCheck.swift`) reports, in the added lines and the commit messages, what never goes in:
  - secrets: API keys, tokens, passwords, private keys, credentials, auth headers, connection strings with credentials;
  - paths: absolute paths starting with `/Users/` or `/home/`;
  - machine identifiers: the host name of a machine, even one that is also a common word used as an example, or other identifiers of a private machine (serial numbers, private IP addresses, MAC addresses).
  Use placeholders, `~/...` and generic names instead (`box`, `mac`, `pi`, `remote`), in tests, examples, docs and commit messages alike.

# Never

- Read `~/.config/private`: if you need information from it or to write to it, tell me to do it.
  - You may still tell me the commands to run to update it, e.g. `yq ...`.
- The exception is `~/.config/private/snippets/`, the private snippet YAML files, which agents may read and edit (exposed by the `da` alias).

# Platform (OS)

- Assume all machines are running macOS.
- Except a Linux box running `nailgun-core` (see Nailgun): the shell functions it uses (`functions/spaces`, `git`, `herdr`, `agents`) must also work on Linux, guarded with `uname` where they differ.

# Shell

- Starts in `~/.zshrc`, then `~/.config/shell/base` which is the entry point into my own custom config, which loads all the functions in `~/.config/shell/functions/` and then the aliases in `~/.config/shell/aliases/` (one file per tool/theme, e.g. `git`, `mise`).
- Never add functions in `~/.config/shell/aliases/` unless they are very simple, non-cryptic one-liners.
  Otherwise put them in `~/.config/shell/functions/`.
- I do not want my custom config in `~/.zshrc`.
- There is `~/.config/private/profile` for config I do not want to be public.
- Before implementing a new function, check whether matching ones exist, e.g. `_fzf_`.
- When I say `fuzzy`, `pick` or `picker`, use the `_fzf` functions.
- Script file names should start with the component/system they are related to and then what they do.
- Use `kebab-case` in filenames.
- If I ask for an alias and it is not a simple one-liner, then it should be a function.
- Avoid `.sh`.
- Always use `#!/usr/bin/env bash`.
- Shell files (zsh included) must be valid bash: in `~`, `mise run dot:fmt` (`shfmt`) must be run and `mise run dot:lint` (`shellcheck`) must pass.
  Vendor code as git submodules: they are excluded from `fmt` and `lint`.
- Avoid inlining data in shell scripts unless it needs to be compact (a single file) or having other files would be impractical.
- Do not inline Python in shell functions: put executable scripts in `~/.config/shell/utils/` (on `PATH`, never sourced at shell startup) with a proper shebang (`#!/usr/bin/env -S python3 -I -B`) instead of boilerplate shell wrappers.
  Those Python scripts must be self-contained and use only the standard library (no third-party dependencies), and `~/.gitignore` ignores Python bytecode (`__pycache__/`, `*.pyc`, `*.pyo`).
- When making a change that may affect the startup, benchmark it before and after the change.

# Nailgun

- `ng` -> `nailgun`
- `nailgun` (`~/.nailgun`, Swift, SwiftPM) is the automation app that replaced Hammerspoon: hotkeys and hyper mode, window positions, app automations (Herdr, Slack, browsers, editors, ...), watchers (apps, audio, USB, Wi-Fi), schedules (Reminders syncs, snippet generator), the snippet expander and the clipboard history.
  Never reintroduce Hammerspoon or Lua automation.
- It runs as `~/Applications/Nailgun.app` (bundle id `ca.jmartin.nailgun`, formerly `dev.nailgun`; `daemon --standalone`), kept alive by the `ca.jmartin.nailgun` LaunchAgent (`scripts/nailgun-agent`), which starts it as an app through `open -W` so App Intents reach it (`nailgun daemon quit` unloads it and stops the app, until `nailgun daemon start` or the next login).
  It is signed with the Apple Development identity and the macOS development provisioning profile kept by `scripts/nailgun-mac-profile` (App Store Connect's API, `scripts/nailgun_asc.py`, with the credentials of `nailgun-mobile-credentials-run`; the App ID and this Mac registered when missing, the profile cached in `~/.local/share/nailgun/signing/` and made again within 30 days of its expiry, 1Password asked only then), so its permissions survive rebuilds; without a profile it falls back to the self-signed `nailgun` identity, its intents then refused.
  `~/bin/nailgun` links to its binary for the CLI subcommands.
  Never use the Xcode UI.
- Its App Intents (`Sources/Nailgun/Intents/MeshIntents.swift`: Lock All Machines, Pause Media Everywhere, Resume Media, Run a Mesh Action, and an `AppShortcutsProvider` with Siri phrases naming Nailgun) run in the daemon; SwiftPM does not write their metadata, so the `Nailgun` target is compiled with `-emit-const-values` (the protocols of `App/AppIntentsProtocols.json`) and linked with `-dependency_info`, and `scripts/nailgun-app` runs `xcrun appintentsmetadataprocessor` on them, as Xcode does, into `Contents/Resources/Metadata.appintents` before signing.
- In `~/.nailgun`: `mise run build` (build, sign and install the app, link `~/bin/nailgun-core` built along, and restart its LaunchAgent), `mise run test`, `mise run fmt`, `mise run lint`.
  Every agent (Claude, Copilot, OpenCode alike) runs `mise run build` itself once its change to `~/.nailgun` passes its tests and lint, so the running nailgun is the one just changed: never leave the rebuild to the user.
  On a new machine: `mise run dot:nailgun:install` from `~` (asks the login password to trust the signing identity), then grant the permissions it opens.
- Everything runs on the daemon's main thread: never block it.
  Subprocesses, HTTP, Apple Events and Accessibility tree walks go on background queues with results dispatched back to main.
  Prefer native APIs (EventKit, CoreAudio, IOKit, Accessibility) over Apple Events, and Apple Events (in-process `NSAppleScript`) over `osascript`/JXA.
- A feature is a `Module` in its feature's target (`Sources/Nailgun<Feature>/<Area>/`: `NailgunApps`, `NailgunAudio`, `NailgunDictation`, `NailgunHerdr`, `NailgunReminders`, `NailgunSpaces`), listed in `Modules.all` (`Sources/Nailgun/ModuleList.swift`), registering named actions; pure logic goes in `Sources/NailgunCore/<Area>/` with Swift Testing tests.
  What the modules share (`Module`, `Automation`, `Picker`, ...) is `NailgunKit`, and the `Nailgun` executable keeps the daemon and the CLI.
  A release build compiles a changed target whole, so a change in a module compiles its feature alone: declarations another target uses are `package`, a new feature target goes in `Package.swift` with `nailgunTarget`.
  Reuse the shared pieces: `Automation`, `Alert`, `Picker`, `Window`/`Accessibility`, `AppSwitcher`, `Selection`, `AppContexts`, `AppEvents`, `Settings`, `Shell`, `AppleScript`.
- Project/task spaces (`~/src/spaces`) live in `Sources/NailgunFoundation/` (Foundation and Yams only, no macOS frameworks), so `nailgun-core` builds on Linux: `nailgun space …` and `nailgun-core space …` run the same `SpaceCLI` command tree (`Sources/NailgunFoundation/CLI/SpaceCLI+Tree.swift`, built on `CommandTree`).
  `mise run nailgun-core:linux` builds and tests it in the `swift` Docker image; `mise run nailgun-core:install` links it in `~/bin`.
  Code both binaries need (`Shell`, `Paths`, `YAMLSettings`, `GitRepository`) goes there too.
  `nailgun-core` (`ngc`; its executable target `NailgunCoreCLI`) was `stapler`, renamed so as not to shadow Apple's `/usr/bin/stapler`: never name a binary after a system command.
  It is laid out as `nailgun` is (`Sources/NailgunCoreCLI/main.swift`): `space`, `git`, `daemon sync`, `mesh`, `utils machine` and `utils ssh`, with the same aliases; a command added to both goes at the same place in each.
- Nailgun for iOS and iPadOS (`Mobile/`, bundle `ca.jmartin.nailgun.mobile`) joins the mesh over SSH (swift-nio-ssh) with a key made on the device, paired with a host by the code it shows (its Pair With a Code…, as `mesh pair <destination> <code>` does), sends events and requests, and answers the events it gets (its Mesh tab draws the mesh as a node graph, the device in the middle and the other machines around it, each link a line, `MeshDiagram` in `MeshCore`; its Media tab pauses every machine's players, the device's own only while the app is open, and resumes on the one that paused last, Music losing to any other player: `MediaMesh` in `MeshCore`, the playback actions and events being `media.*`, the volume and devices `audio.*`; its Apple Watch app (`Mobile/Watch`, embedded in the iOS app) has a pause button, pausing every machine, a play button, resuming on the one that paused last, and a Lock button locking every Mac (`screen.lock`, as `utils lock --mesh` and Mesh › Lock Every Mac do), which the iPhone app carries out over WatchConnectivity (`WatchRelay`, linking the mesh for a moment when in the background), as the watch cannot open the SSH links; focusing an agent in Herdr pauses every machine, the focus leaving the agents resumes it, `AgentFocusPause`, turned off or on by Media › Pause the Media When an Agent Is Focused, kept in the `agent-focus-pause` document); the mesh's protocol and routing are shared with the Macs and Linux in `Sources/MeshCore` (Foundation only).
  Its Shells tab opens a terminal (SwiftTerm) on any machine of the mesh (`SSHShell`, `MeshShells`): over SSH to a host it links to, else through the tunnels, as `ssh -J` does, each machine on the way reached by an SSH session nested in a `direct-tcpip` channel to its tunnel's `127.0.0.1:<port>` on the machine before, its host key the one the mesh tells (`MeshStatus.routes`), the device's key accepted first by each over the mesh (`mesh.authorize`, `MeshAuthorize`: added to `authorized_keys` from `127.0.0.1` and `::1` only, commented `nailgun-mesh-device`).
  A mesh event a machine handles is registered with its `MeshEventInfo` (summary, arguments, reply), which every node gives when asked (`mesh.events`), for the app to offer it (`offered: false` for a `mesh` command's own event, e.g. `home.sync`, which it does not offer).
  The actions the other machines may run (media, volume, Home Assistant, brightness, Google Meet's mute, the screen lock, jobs) are listed once in `MeshAction.all` (`NailgunCore/Mesh`), each the event of the same name, which the daemon runs; an action needing the screen (a picker, a window) is never one.
  The audio devices are `audio.devices`, `audio.setOutputDevice` and `audio.setInputDevice`, the spaces `space.list`, `space.status`, `space.sync`, and the agents `space.agents` and `space.agents.send` (`SpacesModule`), each replying what it printed.
  An argument taking a value of the machine (a job, a scene, a device, an agent) names the event listing them (`listedBy`, `listedWith` its arguments: `jobs.list`, `home.list`, `audio.devices`, `space.agents`), each line `<value> · <description>`, `✓ ` marking the current one, the value alone sent (`MeshEventInfo.Argument.value(ofListed:)`); the app asks for them as the event or machine is picked, and shows a picker; its Send tab also lists, once the events load, a section per machine, of a menu per event whose only needed argument is listed (e.g. `jobs.run`) with that machine's values, the one tapped sent at once (`MeshClient.listedEvents`, `listings`).
  Xcode writes the app's packages into `~/.nailgun/Package.resolved` (the nailgun package is one of them): `scripts/nailgun-mobile` puts the file back after every `xcodebuild`, interrupted too, as `scripts/nailgun-package` does after a Linux build; never commit those pins.
  Its Xcode project is generated by XcodeGen from `Mobile/project.yml`, never edited in Xcode: `mise run mobile:build` (simulator, signed ad hoc: the Keychain refuses an unsigned app), `mobile:iphone` (`mobile:run`) and `mobile:ipad` (an iPhone 15 Pro Max or the newest iPad Pro simulator, the iOS runtime downloaded and a `Nailgun iPhone` or `Nailgun iPad` simulator made and booted when needed; one app for both, no iPadOS target of its own), `mobile:device` (signed with the team of `NAILGUN_TEAM_ID`), `mobile:testflight` (archived for distribution by that team, its build number the UTC date and time, and uploaded to App Store Connect for TestFlight's internal testers, authenticated by the API key of `NAILGUN_ASC_KEY_PATH`, `NAILGUN_ASC_KEY_ID` and `NAILGUN_ASC_ISSUER_ID`; `ITSAppUsesNonExemptEncryption` is false, SSH's encryption being exempt).
  Those credentials live in the 1Password item `Nailgun App Store Connect` (the key's `.p8` attached as `key-p8`, and optionally the Apple Distribution certificate as `certificate-p12` with its password, imported into a temporary keychain on the search list while signing, so it signs on any Mac), saved by `mise run mobile:credentials` (`scripts/nailgun-mobile-credentials-save`) and read at signing time by `scripts/nailgun-mobile-credentials-run`, which runs both tasks with them (and `mobile:check`, `scripts/nailgun-mobile-check`, which asks Apple's API whether the key, the App ID and the app record are right, as `mobile:testflight` does first), the key in a private temporary file, a variable already set winning (`NAILGUN_OP_ACCOUNT` picks the 1Password account).
  Its App Intents (`Mobile/Sources/NailgunIntents.swift`: Lock All Machines, Pause Media Everywhere, Resume Media, Run a Mesh Action on every machine or one, with Siri phrases naming Nailgun) link the mesh for a moment when the app is in the background (`MeshClient.whileLinked`, as the watch does), the client given to them through `AppDependencyManager`.
  Its icon is drawn by `scripts/nailgun-icon.swift --ios` (opaque, 1024 pixels) into the generated asset catalog.
- Preserving the `gcloud`-style `space` CLI structure:
  - Keep top-level `space <verb>` strictly for the space's own lifecycle and navigation (`create`, `list`, `status`, `sync`, `rename`, `delete`/`rm`, `restore`, `prune`, `snooze`, `wake`, `cd`, `browse`, `changes`, `history`, `which`, `pick`, `version`).
  - Put creation workflows under `space create <kind>` (`review`, `scratch`, `intake`, `undated`).
  - Put every sub-resource and Herdr operation under its plural command group (`repositories`, `prs`, `tasks`, `contexts`, `agents`, `herdr`, `notes`) with standard verbs (`add`, `list`, `set`, `delete`, `current`, `move`, ...); never add new flat top-level commands for a sub-resource.
  - Register every command, group, alias, one-line `summary` and full `detail` in `SpaceCLI.commandTree`: usage always shows aliases inline next to each command/group (e.g. `delete (rm, d)`), keeps root and group listings to one-line summaries, and puts full docs in `<command|group> --help`.
  - Never add `--pick` flags: commands taking a space act on the current space inside one and pick outside one, with `--all` (`-a`) opening the picker even inside a space (or across all items, as in `notes delete --all`); use a descriptive flag (e.g. `changes --open`) when picking another kind of object.
- The `nailgun` CLI itself follows the same `gcloud`-style tree, `NailgunCLI.tree` (`Sources/Nailgun/NailgunCLI.swift`): top-level commands only for what stands alone (`open`, `space`; `git`: git workflows, e.g. `git sync`, also `nailgun-core git`), the rest in groups (`utils` for small tools: `jobs`, `activity-hours`, `secure-input`, `machine`, `ssh` (`sshr`, also `nailgun-core utils ssh`); `daemon` for the daemon and driving it: `send`, `action`, `rebuild` (`reload` its former name, kept as an alias), `quit`, `start`, `logs`, `sync` (the dotfiles), and `mesh`, kept as an unlisted alias of the `mesh` group for the machines and links still running it (`~/bin/nailgun-core daemon mesh serve`, the systemd unit, the iOS app); `mesh` for the machines sharing events over ssh (also `nailgun-core mesh`, its Mesh menu after Daemon, shown once the `mesh` setting has hosts; the reverse port of a link (`reversePort`) leads to the node's own ssh server (`MeshSSHD`: `/usr/sbin/sshd` run as the user on `127.0.0.1`, port `sshPort`, 2022 by default, 22 for the system's Remote Login), whose host key the machines get over the mesh (`mesh.access`) and trust in their `known_hosts` before adding it to Herdr; A mesh host's `destination` may be a list of its host names or addresses, tried in turn while the link fails (the app's hosts have Other Addresses too), its key named after the first; the daemon shows an alert when a machine joins the mesh or leaves it (out of reach for 20 seconds, so a blip tells nothing; `MeshPresence`); `mesh stop` stops this machine's node (its links, tunnels and ssh server) and `mesh start` starts it again, kept across restarts in the `mesh-node` document (`MeshNodeSwitch`), running by default, even without a `mesh` setting (with no hosts then), also in the Mesh menu and honored by `mesh run` on Linux; `mesh pair` pairs two machines, or a machine and the app, without passwords: alone it listens on port 2023 for 5 minutes and shows a one-time code, with a QR code of it (`qrencode`, `MeshPairQR`) that the iOS app's Settings › Scan a Pairing Code… reads (`MeshPairing.Invitation`, a `nailgun-mesh://pair?…` URL of the machine, its user, the code and the addresses the device may reach it at, tried in turn), adding the host and pairing at once (a host is deleted from its screen's Delete This Host, or Settings' Edit, `MeshClient.delete`: its link closed, its host keys forgotten), the full nailgun (CLI and menu) also copying the command joining it to the clipboard, never recorded in its history; `mesh pair <destination> <code>` on the other machine sends its key and gets the user's keys and the ssh host keys back, each side's message signed with the code (`MeshPairing` in `MeshCore`, `MeshPair` in `NailgunFoundation`), and the menu's Pair a Machine or the iOS App… listens; never `ssh-copy-id` or passwords; `mesh herdr`, the shell's `hdm`, adds Herdr machines or removes them, picked among those added, those it removed and the machines of the mesh whose reverse tunnel opens here, `hc machine add <user>@localhost:<port> --name <machine>`, ⌃D (⌘D in nailgun's picker) deleting one, no longer kept, the machines it removed kept in the `herdr-forgotten-machines` document; the node (the daemon's, or `mesh run`), as its links change and with each try to link, adds the machines of the mesh whose tunnel opens here, even one removed by hand, removes a Herdr machine of the mesh (one seen in it, recorded in the `herdr-mesh-machines` document) once out of it for 20 seconds and adds it back once in it again, and `mesh status` tells each one's Herdr state; `mesh status` (`nmst`) prints everything known of each machine as YAML (`MeshNodeReport`: up or down and why, links, ssh destinations, addresses it told, reach through its tunnel here, Herdr state, OS, architecture, nailgun commit, rebuild pending, events), `--json` as JSON, `--short` the few summary lines; `mesh status --watch`, in a Herdr terminal, sizes its pane to what it shows, up to 20 lines, through the `jm.lines` label the `jm-space` balance keeps, dropped once stopped; `mesh input [on|off]` shares the keyboard and mouse between the Macs of the mesh, as DuoInput does between a Mac and a PC (`MeshInputModule` in `NailgunApps/Mesh`, its pure logic `MeshInputGeometry`, `MeshInputEvent` and `MeshInputPressed` in `NailgunCore/Mesh`): Mesh › Place a Mac Beside This One… (`mesh input place [<machine> <side>]`) picks a Mac of the mesh sharing them and the edge of the displays it sits beyond, kept in the `mesh-input` document and sent to that Mac (the `place` input event) so it places this one across (the private `meshInput` setting's `neighbors` may name them too, the placements winning; the only machines a Mac takes them from), pushing the pointer against that edge lends it the keyboard and mouse, their events sent as the `input` mesh event straight down its link (a message for one machine goes only to it when linked to it) and posted there, until the pointer comes back through that edge, that Mac's own keyboard or mouse is used, ⌃⌥⇧⎋, or either side stops hearing from the other for 2 seconds, on by default, `off` kept in the `mesh-input` document (Mesh › Share the Keyboard and Mouse, Stop Sharing…); `mesh ssh [<machine> [command...]]` (`sh`, the shell's `nmsh`, Mesh › Open a Shell on Another Machine…, which opens it in a Herdr tab of `catchall`) opens a shell on a machine of the mesh, picked without one: through its tunnel open here when its node has one (its link's reverse port, `ssh jm@127.0.0.1 -p 2222` with the host key trusted for `[localhost]:2222`), else, for a host of the setting, through its destination with the key of the mesh, else as `<machine>.mesh`: the node writes `~/.local/share/nailgun/mesh-ssh-config` (`MeshSSHConfig`, included at the top of `~/.ssh/config`, the tunnels' host keys in `mesh-known-hosts` beside it) with every machine as `<machine>.mesh`, through its tunnel open here, else its destination, else its tunnel open on another machine, jumping through that one's alias (`ProxyJump`), so `ssh`, `scp` and Herdr (`hc machine add <machine>.mesh`, added by the node) reach a machine behind a reverse tunnel from any machine; `mesh list` (`ls`) prints the machines and their links; `mesh list-event-types` (`events`, `ev`) prints a table of the events the machines handle at once, each `global` or `per machine` (taking a value each machine lists), then in the same table, its columns the same, each machine's values as it answers (`TextTable`), this machine asked by name (a command's request naming this machine is answered here, `MeshRouter.answerHere`); `mesh rsync [options] <source>... <destination>` (`rs`) runs rsync with each `<machine>:<path>` of a machine of the mesh reached as `<machine>.mesh`; `mesh clipboard` (Hyper-Shift-G, Mesh › Paste the Other Mac's Clipboard) pastes the clipboard's text of the Mac they were last shared with, pulled only then (the `clipboard.get` request, `MeshClipboard`), asking first between a work and a personal Mac (`machineEnv`), so nothing leaks between them by itself); `apps` for scripting apps: `browser`, `finder`, `display`, `messages`, `scene`; `media` for the players, here or with `--mesh` everywhere: `list`, `pause`, `resume`; `snippets`, `reminders`, `todo`, `sync`, `clipboard`, `dictation`).
  Register every new command there, with its aliases, summary and synopsis, and never add a flat top-level command that belongs in a group.
  Every command and group, of `nailgun` and `nailgun-core` alike, is a node of a `CommandTree`, its help rendered from it, never a hand-written usage, so every `--help` looks the same: `NailgunCLI.tree`, `nailgun-core`'s root tree (`Sources/NailgunCoreCLI/main.swift`), `SpaceCLI.commandTree`, and the trees of the groups that parse their own commands (`MeshCLI.commandTree`, `GitCLI`, `SSHCLI`, `MachineCLI`), answered by `CommandTree.dispatch`; a new command group gets its own tree the same way.
  Aliases show inline, `--help` and `help <path...>` work everywhere, a word naming no command of a group fails with that group's usage, and a command parsing its own options keeps them in a `static let options` its tree node shows and prints the tree's usage (`NailgunCLI.usage`) on misuse.
  Every command and group has a zsh alias made from its path, `n` then each word's shortest alias, else its name (`nmsy` for `nailgun mesh sync`): `nailgun utils aliases` (`nual`) prints them from the trees, the groups that parse their own commands grafted in (`CommandAliases`), `mise run build` writes them to `~/.local/share/nailgun/aliases.zsh`, which `~/.config/shell/aliases/nailgun` sources, none shadowing a command, an alias or a function; a hand-written alias is only for what that cannot give.
  `nailgun daemon` alone (with `--standalone`) still runs the daemon, as its LaunchAgent does.
- Code talks to Herdr through its socket APIs, never by running `hc` or `herdr-app`: herdr-core's JSON-RPC socket (`HcSocket` and `HcRpc` in `NailgunFoundation`, the API `hc` itself speaks, `hc schema` lists its methods) and the app's `herdr-app.sock` (`HerdrSocket`, `HerdrRequest`).
  One `terminal.list` gives every terminal with what `hc get` shows.
  Herdr mods, which cannot open a socket, read the kit's live data (`terminals()`, `machines()`, `focused()`, `layout()`) and call its `hc()` only for what the kit lacks.
  Shell functions and agents (e.g. `hc run` sub-agents) keep using the `hc` CLI.
- Every Herdr command (mod action, menu row, key) that acts on spaces (e.g. `jm-space`'s moves and removal) has its equivalent `space` command in `nailgun-core`, usable from a terminal and from Linux: the mod runs that command, or does the same thing through the kit only for what must stay in Herdr (e.g. moving panes); add the `space` command first.
- A command's prompts go through `Prompter`: nailgun's one shared `Picker` (`Sources/NailgunKit/Daemon/Picker.swift`) when triggered from the UI, and `TerminalPrompter` when run in a terminal.
  Never `fzf` or a terminal prompt from the UI, and never build a separate custom picker or text-prompt window: reuse `Picker` everywhere so features like `⇧⏎`/`⌥⏎` multi-line input, tabs, previews, and shortcuts work uniformly across every picker.
  The one exception is dictation's text box (`DictationEditor`), which shows the transcript live, then edits it in place.
- All matching of a typed query (every picker, the terminal `Prompter` pickers, filters like `space tasks transition` or the logs window) goes through the one shared matcher, `FuzzyQuery`/`FuzzyMatcher` (`NailgunFoundation/Matching`, fzf's algorithm with typos tolerated, case and accents ignored): `FuzzyMatcher.rank` to order by match, `FuzzyMatcher.matches` to filter while keeping a picker's own order.
  Items searched again and again (a picker's, as its query is typed) go in a `FuzzyIndex`, converted once and matched on every core; the terminal picker ranks a tab of 5000 items or more in the background (`PickerModel.deferred`), so typing never waits.
  Never `contains`, `hasPrefix` or `lowercased()` comparisons of a query; improve the matcher instead.
- Every picker takes dictation: the dictation key dictates into its query (`PickerRequest.dictation`, `.available` by default); a picker opts in to listening as it opens (`.listening`, e.g. the reminder pickers) or out (`.off`).
- Every multiselect marks the same way, the terminal's `PickerModel` and nailgun's `Picker` alike: ⇥ marks or unmarks the highlighted row, ⇧⇥ (and ⌃A in the terminal) marks or unmarks all the shown rows, ⌃R (⌘R in nailgun's picker) inverts their marks.
- A picker searching much data (e.g. the clipboard history) searches with `PickerRequest.search`, its matching and the checks of each item (e.g. a clip's kind) on a background queue, so typing never waits; only what touches main-thread state (e.g. the icon cache) goes in its `finish`.
- A picker's key actions (e.g. the clipboard picker's ⌘S) always show their hint in the picker, and an action with several choices opens a follow-up picker rather than taking more keys.
- The key actions on clips come from one table, `ClipKeyAction` (`NailgunCore/Clipboard`), used by every picker and tab listing clips with its hints: a key does the same thing on the same kind of clip wherever it is listed.
  Add a clip action there, never to one view.
- Config is YAML in `~/.config/nailgun/`, reloaded live, no rebuild: `hotkeys.yaml` (hotkeys, app bindings, modes, actions with `args`), `nailgun.yaml` (module settings, the snippet expander's under `snippets`, the clipboard history's under `clipboard`) and `snippets/` (see `snippets/AGENTS.md`).
  Private settings go in `~/.config/private/nailgun.yaml`, generated data in `~/.local/share/nailgun/`.
  Generated data is SQLite, unless told otherwise: `NailgunStore` (`NailgunFoundation`, `~/.local/share/nailgun/nailgun.sqlite`, on Linux too) keeps each cache or state as a JSON document of its `documents` table and each log or cache of many entries in a table of its own (e.g. `herdr_notifications`, `space_cd`), through `SQLiteConnection`; never a new JSON or JSON lines file.
  A store moved there imports its former JSON file once, from the user's store only (`importsLegacy`), and renames it `.migrated`.
  Update the private file when adding a private setting to the public code.
- The kind of machine (`work` or `personal`) is the `machineEnv` setting of `nailgun.yaml` (host name globs, the private file's winning): `nailgun utils machine env` prints it, and `--write` (run by the daemon) caches it in `~/.local/share/machine/env`, which the shell exports as `MISE_ENV`; branch on it, never on a host name.
- Logs: `~/.local/share/nailgun/logs.sqlite`, with the rest of nailgun's data but in a database of its own, moved from `~/Library/Logs/nailgun` by whoever opens it first (SQLite, a `logs` table whose `entry` column holds each entry as JSON; `nailgun daemon logs [--follow]` prints it as JSON lines, `ngl` follows it), also shown by Show Logs… in its menu bar menu.
  It keeps a day of entries, the `activity` events 31 days for `nailgun utils activity-hours`, deleted hourly as it writes.
  `logs.jsonl.migrated` is the JSON Lines log from before.
  Drive the daemon from scripts with `nailgun daemon send <command>` and `nailgun daemon action <name> [args...]`.
- All command line commands should have their equivalent in the menu bar.
- Every UI listing commands follows the structure of the CLI, its groups named and ordered as `NailgunCLI.tree` and `SpaceCLI.commandTree` are: a new item goes in its command's group, and a CLI regrouping regroups the UI in the same commit.
  - The menu bar: a submenu per `nailgun` group (`Apps`, `Media`, `Snippets`, `Reminders`, `Todo`, `Sync`, `Clipboard`, `Dictation`, `Utils`), then `Spaces`, `Open` and `Daemon`.
    Each menu has one declarative layout in NailgunCore, the commands it lists named by action (or by id for the daemon's own items, e.g. a toggle): `NailgunMenu.layout` for the groups, `SpaceMenu.layout` for Spaces; the daemon logs an entry naming an action nobody registered.
  - Its `Spaces` submenu: laid out by `SpaceMenu.layout` (`NailgunCore/Spaces/SpaceMenu.swift`), the one definition the menu and hyper+x share: Space Commands… and Go to a Space… first, then `Create`, `Management` (status, sync, rename, delete, an `Archive and Snooze` submenu: restore, prune, snooze, wake, then the `Repositories`, `Tasks` and `Contexts` groups) and Browse, then a submenu per other `space` CLI group (`Pull Requests`, `Agents`, `Herdr`) in the CLI's order, each gathering the entries running the same command with other flags (e.g. `agents resume` and `--last`) in a submenu named after it (`SpaceCommands.byCommand`).
    A new `SpaceCommand` of a CLI group lands in its group by itself; one of the space's own goes in `SpaceMenu.layout` (a test checks every command is placed once).
    `space changes --open` has no menu entry, on purpose.
  - The hyper+x space command picker: the same layout, each command's place shown under it (`Management › Sync`).
  - The launcher (⌘Space) lists the menu bar's commands with the apps, each with its submenus and hotkey under it (`Nailgun › Spaces › Agents · Hyper-…`), from the same `NSMenuItem`s (`Daemon.commandItems`): a command added to the menu is searchable there too, never listed apart.
- Say directory (`directory`, `directories`, `Directory`), never folder, everywhere in nailgun: names, help, prompts, alerts, menus, doc comments, `--json` keys and flags (e.g. `--directory`), and in these `AGENTS.md` files.
  Terms that are not ours stay as they are: Herdr's `folder` (its layout and `space.new`/`tab.new` arguments), GCP's folders, Finder's (`apps finder folder`), SF Symbols' `folder`; a renamed flag or key keeps reading its former name (`--folder`, `--folders`, the `folder` of an older `space list --json`).
- Show a hotkey with ⌘⌥⌃ (the `hyper` of `hotkeys.yaml`) as `Hyper-<key>`, and with shift too as `Hyper-Shift-<key>`, never as `⌃⌥⌘<key>`, wherever nailgun shows it (the menu bar, the hotkey list, alerts): `KeyChord.label(hyper:)` (`HotkeyConfig.label`) renders it.
- All commands need a `--help` section.
- A slow command (one waiting on the mesh, the network or many subprocesses) shows a `Loading <what>...` spinner on standard error while it waits, erased before it prints, nothing shown when standard error is not a terminal: `Spinner` (`NailgunFoundation/Support`, `Spinner.loading("<what>") { … }`, or `start`, `update` and `stop` around results printed as they come), on top of `StatusLine`, never on standard output.
- A command printing structured data takes `--output json|yaml` (`j` and `y` for short; `-o` for short, taken only when a format follows it, `-o` alone staying another command's flag, e.g. `space changes --open`; `OutputFormat`, read where the command line comes in), `--json` kept as `--output json`; it prints through `OutputFormat.print(json:)`, never `print` of its JSON, and its synopsis shows `[--output|-o json|yaml]`.
- A command listing items (e.g. `media list`, `utils jobs`) lists this machine's alone by default; `--mesh` (`-m` for short, on every command taking it) lists those of every machine of the mesh too, each marked with its machine (`machine`, and `remote` in `--json`).
  The `mesh` commands are about the mesh itself and list every machine without it.
- We want aliases for all commands, e.g. `n s h a` => `nailgun space herdr arrange`.
  Every `list` command takes `ls` too, with its other aliases (e.g. `space list (ls, l)`).
- Non-interactive terminals: never open `/dev/tty` unconditionally for prompts or pickers.
  Check `isatty(STDIN_FILENO) == 1 && isatty(STDERR_FILENO) == 1` first (`STDERR_FILENO` alone when stdin carries piped input, as in `space pick`), because a subprocess (an agent's shell tool, `</dev/null`, CI) can inherit a controlling `/dev/tty` and hang.
  Commands that agents invoke (e.g. `space create`, `space repositories add`, `space contexts add`) must never prompt when non-interactive: use safe defaults where unambiguous, and fail immediately with a clear error when required input is missing.

# Herdr mods

- The `jm-space` balance (`rebalance.js`, `balance.js`) gives each pane of a column the same height, except a pane whose terminal's `jm.lines` label holds lines (`12`), which keeps them, or a percentage (`70%`), which takes that share of its column.
  An agent's pane without the label takes 70%.
  Set lines… (`jm-pane-lines`, ⌘⌥L) sets the label; an empty field drops it.
- Their tests: `node --test .config/herdr-app/mods/*/*.test.js` from `~` (`mise run dot:check`).

# Meetings

- `meetings` (`~/.config/meetings`, Go) syncs the Granola meeting notes into the Obsidian `Work` vault and redacts their personal disclosures with the local Ollama model of the `meetings-redact` task (`~/.config/ollama/models.yaml`).
- `meetings sync` runs the Granola Sync plugin through the Obsidian CLI (`obsidian eval`), waiting for it, then `meetings redact`.
  The plugin keeps the Granola API key and only shows its errors as Obsidian notices.
- The shell wrappers `_meetings_sync` (`meetings-sync`) and `_meetings_redact` (`meetings-redact`) rebuild `~/bin/meetings` when its sources changed.
  In `~/.config/meetings`: `mise run build`, `mise run test`, `mise run fmt`, `mise run lint`; on a new machine, `mise run dot:meetings:install` from `~`.

# Emacs Config

- Prioritize custom config in `~/.spacemacs.d/configuration.org` and if not possible `~/.spacemacs.d/.spacemacs`.
- Never modify files in `~/.emacs.d/` or `~/.spacemacs.d/configuration.el`.
- There is `~/.config/private/configuration.org` for config I do not want to be public.
- Do not modify the config in `~/.emacs.d` beyond removing `.elc` files.
- `~/.spacemacs.d/spacemacs.lock` records the Spacemacs commit of `~/.emacs.d` and its packages: `spacemacs-lock write` (`mise run dot:emacs:lock`) records this machine, `spacemacs-lock check` (`mise run dot:emacs:check`) tells what differs, and the dotfiles' `git sync` runs the check when it pulls a new lock.
