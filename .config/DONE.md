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

- [x] `hsync` should reset the home status async check.
  - `hsync` is now `_home_sync`, replacing the generated alias: it runs `git sync` on the dotfiles, deletes the cached out of sync warning, and runs `_home_sync_check` again in the background, keeping the sync's exit status.
- [x] Move `_ssh_allow_password` and its rollback out of `.setup/setup.sh` and into `.config/shell`.
  - They are in the new `~/.config/shell/functions/ssh`, with `_ssh_keys_only` (the rollback, still run by `setup.sh`, which sources the file), `_ssh_status` and `sshr`'s functions; `_ssh_allow_password` no longer needs bash's `BASHPID`, so it runs in zsh.
