## 2026-12-06 09:55 — `20261206-094757-update-the-bin-agents-md-and-the.md`

- Done (`65538abd`): the TODO instructions (`~/.config/AGENTS.md`, `~/.config/agents/todo-instructions.md`) say to keep appending here; `atodo` excludes `CONCLUSIONS.md` from git.
- To test: `atodo` in a repo, then `git status` should not show a `CONCLUSIONS.md`.
- Not done: nothing.

## 2026-12-06 10:00 — `20261206-093351-allow-all-kind-of-typos-for-tomo.md`

- Done: `NlpDate` understands "tomorrow", its shorthands and typos (within 2 edits, starting with "t", 5 letters or more). Nailgun rebuilt.
- To test: hyper reminders with "call bob tommorow 9am", "… 2moro", "… tmrw".
- Not done: typos of weekdays ("wendesday") and "tonight"/"today"; say if you want them.

## 2026-12-06 10:00 — skipped

- Synchronous: `20261206-082300-the-series-of-prompts-in-hyper-s.md`, `20261206-091236-i-want-to-override-cmd-tab-i-wan.md`, and the `da` feedback item in `done/20261129-122044-the-da-alias-may-not-open-the-se.md` (only on jmbp2416).

## 2026-12-06 10:10 — `20261206-094856-show-alert-when-escaping-deskpad.md`

- Done: "Left DeskPad" alert (1 s) on the screen the pointer lands on, `deskpad.alertOnExit` to turn it off; `htls`/`hte` skip `CONCLUSIONS.md`.
- To test: move the pointer out of the DeskPad display; the alert should appear on the laptop/main screen, never inside DeskPad.
- Not done: nothing.

## 2026-12-06 10:12 — skipped

- Synchronous: `20261206-095320-i-want-to-emulate-iterm2-s-follo.md` (focus follows the pointer between Herdr panes, a prototype to try together).

## 2026-12-06 — `20261206-082300-the-series-of-prompts-in-hyper-s.md` (in progress)

- Done: hyper+Shift+I rework (tree agent picker, prompt+delivery picker, new/existing space for new agents), committed.
- To test: new space and existing space paths, Append to buffer, the skip when no agent.
- Left: the tweaks you will note in the todo.

## 2026-12-06 16:55 — `20261206-082300-the-series-of-prompts-in-hyper-s.md` (hyper+Shift+I), and the Herdr socket switch

Done:
- `527f69f6`: the agent tree filters keeping each match's space; the buffer rows (Append / Paste buffer / Send buffer) moved to the second picker, no third one; 📥 count on agents with a buffer; prompt overlay beside both pickers; loading alert; ~570 ms → ~12 ms.
- `f51fff08`: Nailgun and minigun reach Herdr through its sockets (Herdr core's JSON-RPC `HcSocket`, the app's `HerdrSocket`) instead of `hc`/`herdr-app`; `AGENTS.md` rule. Fixed the Herdr notifications, which had never logged (Herdr's status became a record).
- `5645d463`: the `jm-*` mods read `terminals()` instead of `hc get` (sub-agent).

To test by hand:
- hyper+Shift+I with buffered prompts: Paste buffer and Send buffer, the overlay, the 📥 mark.
- Reload the Herdr mods: `jm-goto`, `jm-pane` (exit code and last command), `jm-process-tree`, `jm-tidy`.
- `space show`/`close`/`rm`/`plan`, and a remote machine's spaces, now over the sockets.

Left open:
- The todo stays open for tweaks.
- Mods keep `hc()` for `read`, `keys`, `label`, `machine ls`, `jm-complete`'s live folder, and `jm-tidy/rebalance.js`'s `hc connect`: the kit has no socket.

## 2026-12-06 17:20 — the 5 async todos of the afternoon

Done:
- `20261206-165224-if-i-switch-to-an-app-in-the-des.md` (`62116839`): an app activated on the DeskPad display raises the DeskPad window (AX raise, no activation), `deskpad.raiseOnAppSwitch`. Checked live with GoLand then Emacs.
- `20261206-165046-compare-the-omz-robyrussel-theme.md` (`c94856df`): the line above Herdr's `$` lost the theme's bold; now `%B`.
- `20261206-100244-git-sync-make-sure-to-check-comm.md` (`33fa947f`): `git sync` feeds the unpushed commit messages to gitleaks and the AI checks (`COMMIT_MESSAGES` pseudo-file), and the AI prompt flags the host name and machine identifiers.
- `20261206-102452-shell-keybindings-should-highlig.md` (`c29a86ea`): `zkeys` colors the config's bindings green, other non-defaults yellow.
- `20261206-101444-hrun-should-prompt-to-start-a-sp.md` (`c619b68d`): `hrun` starts its space picker with "Start a space from a repo" (worktree, name defaulting to the repo). Also `725962ea`: "Cancelled:" no longer doubled.

To test by hand:
- `git sync` with something pushable: the AI check output on commit messages.
- `hrun` → Start a space from a repo, all the way (creates a space).
- The prompt boldness and `zkeys` colors in your terminal theme.

Left open: nothing for these five.

## 2026-12-06 17:25 — `20261206-082300-the-series-of-prompts-in-hyper-s.md` closed

Confirmed done by the user; moved to `done/`.

## 2026-12-06 17:50 — `20261206-091236-i-want-to-override-cmd-tab-i-wan.md` (in progress)

- Done: `5ff64cf8` adds `WindowSwitcherModule` (active event tap, macOS ⌘Tab turned off via `CGSSetSymbolicHotKeyEnabled`), `WindowSwitcherPanel` + `WindowThumbnails` (ScreenCaptureKit), pure `WindowSwitcherState`/`AppRecency` in `NailgunCore` with 16 tests, `windowSwitcher` settings in `nailgun.yaml`.
- To test by hand: ⌘Tab/⌘⇧Tab cycling, ↑↓ in the stack, ←→, typing while holding ⌘, Esc, Return; hidden and minimized windows coming back; Screen Recording prompt for thumbnails.
- Left open: windows on other desktops are not listed (Accessibility only sees the current one); MRU order starts at daemon launch; todo not moved to `done/` until confirmed.

## 2026-12-07 — `20261207-103753-write-a-github-function-that-che.md`

- Done: `_github_prs_missing_commit [<ref>] [gh pr list flags]` (`ghpms`) in `functions/github`; JSON array of the open PRs of the current repo missing the commit (`url`, `author`, `number`, `title`, `branch`, `behind_by`, `status`), exit 1 when any. Tested on `actions/setup-go` (17 diverged PRs found, old commit → `[]`, unknown ref → error).
- To test by hand: run `ghpms` (and `ghpms <sha> --author @me`) in a work repo.
- Left open: one compare API call per PR (sequential), fine for tens of PRs.
- 2026-12-07 follow-up: `--max-age-days` (default 14, 0 = no limit) on `updatedAt`, `updated_at` in the JSON, and `_github_prs_by_author` (`ghpmsa`) grouping the JSON by author (bold author + count, URL and dimmed title).

## 2026-12-07 11:21 — `done/20261207-101216-when-opening-magit-status-e-g-cm.md`

- Done: nothing to change, `magit-status`/`magit-status-setup-buffer` always run `magit-refresh-buffer` on an existing status buffer (`magit-setup-buffer-internal`). Commit `e3f562cb`.
- Test by hand: none.
- Open: switching to the status buffer with a buffer command (`H-e`, `SPC b b`) does not refresh it.

## 2026-12-07 11:21 — `done/20261207-103416-spc-f-spc-i-and-other-custom-key.md`

- Done: `** Spaces` in `configuration.org` (cached `nailgun space holding` / `which --json`); `SPC f i`/`SPC o i`/`SPC p i` through `nailgun space open` (creates the Herdr space when missing); `SPC p f`/`H-o`, `SPC /`/`SPC s p`, `SPC *`/`SPC s P` across the space's repos; `H-g`/`SPC g s` pick a repo at a space root. Commit `41212ee4`. Tested in `emacs --batch` (tangle + read, functions against real spaces, `space open` opened a tab in the `actions` Herdr space).
- Test by hand: restart Emacs (no server was running); in a 2-repo space try `SPC p f`, `SPC /`, `SPC f i`, and `H-g` at the space root (e.g. from its `NOTES.md`).
- Open: the installed nailgun's `space holding` still takes `20261206-scratch-test` (it symlinks `~`) as holding every dotfile, until the uncommitted `SpaceStore` fix (symlinks to `~` hold nothing) is built; `H-e` (project buffers) is not space aware.

## 2026-12-07 11:50 — `done/20261207-102240-jm-tidy-sort-by-space-doesn-t-se.md`

- Done (`036d64bd`): `space which --no-home-root` ignored only a `root: ~`, so the scratch space linking `jm -> ~`
  held every folder and `space plan` sent every pane there. A symlink to `~` now holds nothing either; a folder of the
  home repo (`~/.config`) no space holds goes to `dotfiles`. "Sort out spaces" in `jm-tidy` now asks per move: to
  its space, or, for a repo no space holds, a new space (`space create <repo> --symlink <repo>`) or catchall; leave
  it, move the rest, stop. Nailgun rebuilt and installed.
- Test by hand: ⌘⇧M → Sort out spaces on the current window (`t27n` and `t27k` should offer "New space"), try "New
  space" once.
- Open: "Leave it" doesn't remember the choice, so the next sort asks again. `SpaceReviewTests` fails on a
  `git push … refs/pull/7/head` in its fixtures, unrelated.

## 2026-12-07 11:50 — `done/20261207-102439-jm-tidy-when-confirming-to-close.md`

- Done (`42cceb78`): the review already switched to the shell (checked: the popup survives a space switch); now it
  also zooms the pane it asks about in a split tab, unzoomed after the answer, prompt on top. Same for single-pane
  sort moves. Menu hints capped so "Current pane" is readable.
- Test by hand: ⌘⇧M → Close idle shells in a split tab.

## 2026-12-07 11:50 — `done/20261207-102901-when-we-backported-my-custom-lay.md`

- Done (`edc067b4`): `jm-main`'s pane header is `jm-pane` again (lost in the 0.1.20 rebase `558b496a`): ⌥N, the
  folder/branch/exit pills, process tree, off-space warning, zoom frame, jm-goto Recent history. `jm-spaces` shows
  the shown space's repos as a tree with their pane count, a click focusing the first pane or opening a tab there.
- Test by hand: ⌥1/⌥2 between panes, click the pills, click a repo with `+ tab` in the sidebar tree.
- Open: the `workspace-status` bottom row and `workspace-chrome` brand/footer were not restored (the new layout has
  `sheet-side` instead). The tree shows only under the shown space.

## 2026-12-07 11:31 — `done/20261207-094528-allow-to-define-trigger-or-not-i.md`

- Done: the quick save (⌘S in the clipboard picker, `snippets.addFromSelection`) asks an optional trigger after the description; whitespace refused, a clash with existing triggers/aliases is shown as a warning (allowed, both then show in the menu). `SnippetTriggerCheck` + tests. Commit "nailgun, clipboard, the quick save asks an optional trigger…".
- Test by hand: ⌘S on a clip, type a description, then a trigger (empty, `sig`-like existing one, one with a space), check the saved YAML and that it expands.
- Left: the clash check uses the default prefix/suffix (`;`, space), not a group file's own `prefix` chosen afterwards.

## 2026-12-07 11:31 — `done/20261207-110939-https-meet-google-com-pmt-igrj-m.md`

- Done: logs show the tab moved at 11:20:24 right after the nailgun restart, with no Brave log from 10:55 and the media module reporting Brave busy: a hung Brave Apple Event blocked the shared `BrowserSupport.queue`. `moveTabs` now has its own queue, 10s Apple Event timeouts and 3 retries; `GoogleMeet.open` launches Chrome via Launch Services when not running (was a child of nailgun, killed by launchd on restart). Commit "nailgun, windows, Brave moves the Google Meet tabs on its own queue…".
- Test by hand: open a Meet link in Brave with Chrome quit, and with it running; check `ngl` for "Moving to Google Meet".
- Left: what hung Brave's scripting at 10:55 is unknown (another job on `BrowserSupport.queue`, e.g. DeskPad/active tab, can still hang that queue, now without blocking the Meet move).

## 2026-12-07 11:31 — `done/20261207-105944-the-sync-from-github-should-try.md`

- Done: `nailgun sync github-reviews` also creates a reminder per comment mentioning `@login` on PRs updated in the last 7 days (`-mention-days`, 0 skips), one GraphQL query, bots skipped, completed when I commented/reviewed after it or the PR closed, never recreated. `GitHubMentions` + tests. Dry run found 3 (7 days) / 7 (30 days) mentions, all already answered. Commit "nailgun, reminders, `nailgun sync github-reviews` creates a reminder per pull request comment mentioning me…".
- Test by hand: get mentioned on an open PR, wait for the 5 minute sync (`githubReviews` logger), then reply and check the reminder completes.
- Left: mentions in PR descriptions are not reminders (comments only); team mentions (`@org/team`) are ignored.

## 2026-12-07 — `20261207-100939-ng-space-the-idea-should-contain.md`

- Done (`b61c7f16`): the generated `.idea` was already per space, but a symlinked repo to a folder holding the spaces (e.g. `jm -> ~` in `20261206-scratch-test`) let the IDE index every space through it. `SpaceIDEProject` now excludes `<link>/src/spaces` (the spaces folder seen through the link) in `space.iml`.
- Test by hand: `msy` in `20261206-scratch-test`, reopen it in GoLand/IntelliJ, check the other spaces are excluded under `jm/src/spaces`.
- Open: `~/.idea` (the home project, not generated by nailgun) still includes `~/src/spaces`; the `catchall`/`dotfiles` spaces open `~`, so that project is the user's to trim.

## 2026-12-07 — `20261207-101102-if-running-git-commands-in-a-spa.md`

- Done (`0db92502`): `space git <args>` runs git in each repo of the space holding the current folder, `==> <repo>` headers, a yellow warning on stderr. The shell `git` (`_git_or_home`, non-agent shells only) delegates to it when a `space.yaml` sits between the current folder and the git top-level (at a space root `~/.git` made it hit the dotfiles repo before). `~/AGENTS.md` updated.
- Test by hand: in a new shell, `cd` to a space root, `git status`, `git log --oneline -1`; then in a worktree of it, `git status` (plain git).
- Open: no menu bar equivalent for `space git` (a shell helper like `holding`/`ticket`).

## 2026-12-07 — `20261207-102021-run-a-periodic-sync-of-all-space.md`

- Done (`43b6a226`): the 30-minute `sync --all` already existed. Added `done` on synced tasks, `SpaceStatus` (`done`, `prs-closed` shown as "PRs closed, ticket open", `stale` after `spaces.staleDays` = 14 without activity), marks in nailgun's and the terminal space pickers and `space list`/`--json`, a daily "N done spaces" alert, `space rm --done` (Remove a Done Space…) and Sync Every Space in the Spaces menu.
- Test by hand: Spaces menu → Sync Every Space, then Open Space… (marks in the subtext), `msl`, `hrun` picker; Remove a Done Space… on `20261206-scratch-test` (marked done).
- Open: stale is local activity only (an open PR waiting for review for 14 days counts as stale); the done alert shows at most once per nailgun run per day.
- Note: `SpaceReviewTests` fail locally because the global nesto `pre-push` hook (`core.hooksPath`) needs bash 5 while the tests find bash 3.2; they pass in `mise run minigun:linux`.

## 2026-12-07 12:00 — `done/20261207-112740-similar-to-gcof-i-want-a-history.md`

- Done (`b01518c9`): `_git_branch_history [N]` (`gbh`) from the reflog, latest at the bottom, detached/deleted skipped; `_git_copy_branch_history` (`gbhc`). Tested in a scratch repo.
- Test by hand: `gbh` in a work repo.

## 2026-12-07 12:00 — `done/20261207-112521-do-not-prompt-to-confirm-to-shut.md`

- Done: `confirm-kill-emacs` and `confirm-kill-processes` set to `nil` in `configuration.org`.
- Test by hand: restart Emacs, quit with no unsaved buffers: no prompt. Unsaved buffers still prompt to save.

## 2026-12-07 — `done/20261207-112256-the-checkout-pr-in-a-space-shoul.md`

- Done in `9fba9a86`: `space.yaml` `type` (`work` default / `review`), `Space.kind` follows it, `space sync` migrates the review spaces named so; `space pr checkout` offers "New space for <PR>" first outside a space (`--new`), a `type: work` space filled like a review space; `space create <pr url>` fills the same way; Spaces menu Check Out a Pull Request….
- Test by hand: clipboard ⌘S on a PR URL → "Check it out in a space or a new one" → "New space for …"; `space sync --all` then check an old review space got `type: review`; `space list` still shows the Reviews section.
- Left open: `~/AGENTS.md` Spaces lines written but not committed (another agent's hunk was still uncommitted there). `mise run minigun:linux` not run. Tests needed `core.hooksPath` disabled (the global nesto pre-push hook blocks the fixture's `git push`).

## 2026-12-07 12:05 — follow-up of `done/20261207-102901-when-we-backported-my-custom-lay.md`

- Done: right-click on a repo of the `jm-spaces` tree opens its PR (`space.yaml` `prs` matched by `org/repo`, open
  first; else `gh pr view` on its branch, via the mise shims), the PR number shown after the repo's name.
- Test by hand: right-click `catalog-…` under PLT-7720 (opens `nestoca/catalog#85751`).

## 2026-12-07 12:15 — follow-up: repo right-click is a menu

- Done: right-click on a repo of the space tree opens a `jm-menu` popup: "Open pull request #N" per PR (space.yaml,
  else the branch's PR looked up with `gh` while the menu shows), "Go to its pane", "New tab here", "Copy path",
  "Reveal in Finder".
- Test by hand: right-click the catalog repo under PLT-7720; and one with no PR in space.yaml (actions: "No pull
  request" once `gh` answers).

## 2026-12-07 12:40 — follow-up: repo menu from space.yaml, with PR titles and tickets

- Done (`602362ba`, lint fix `ae4e7358`): `space sync` records each PR's `title` and head `branch` in `space.yaml`
  (`space sync --all` ran: 6 PRs got titles). A repo's menu lists its own PRs (its GitHub repo and branch) as
  `#N  title` with their state, and its tickets (`ticket`, or the key in its branch, else the space's) as
  `KEY  title`; the space's menu lists its tickets. No more `gh` from the menu.
- Test by hand: right-click a repo of the review-infra space (each worktree shows only its PR) and a space row.
- Note: `space sync --all` warned 3 review worktrees are not on their rewritten PR heads (update by hand).

### 2026-12-07 14:15 follow-up: tab names from the space tree

- A tab opened in a repo from `jm-spaces` (a left-click on a repo with no pane, or New tab here in its right-click menu) is named `repo/branch/#PR`: the repo's folder name, then its branch and first PR from `space.yaml`. Anything missing is left out. Commit `2e32fa3b`.
- Test by hand: click a repo with no pane in a space; check the new tab's title.
- Left open: tabs that already exist and tabs opened any other way are not renamed. A named tab no longer follows its agent's live title.

### 2026-12-08 08:20 follow-up: ⌘Tab switcher

- What changed (commit `85b4b675`):
  - The highlighted app or window is now focused (activated) while picking. Those activations are left out of the ⌘Tab order (`SwitcherPause`, quiet for 1 s after closing); only the app the switcher ends on moves to the front.
  - Esc focuses back the window, or app, that was in front.
  - The selected window's screenshot is shown large (captured at 1600 px, up to a third of the screen wide) in an overlay on the left of the screen.
  - Each window in the column shows a line under its title: "switched to 5 min ago" (or "not switched to yet") and "minimized".
- How the dates are tracked: `FocusedWindowWatcher` keeps an Accessibility observer per app on its own thread and records each window that gets the focus (`WindowRecency`). Dates start when nailgun starts.
- Also fixed `SpaceNetworkSyncTests`, which my PR-title change (`602362ba`) had broken. Commit `6bc249f5`.
- Test by hand:
  - ⌘Tab through the apps: each gets the focus, and the next ⌘Tab's order keeps only the one released on.
  - Esc goes back to the original window.
  - The left screenshot and the "switched to" lines are there.
- Left open:
  - The install's restart killed the old daemon (code-signature kill when the binary was replaced) and the agent didn't come back on its own. I restarted it with `launchctl kickstart`. Watch `mise run build` for this.
  - `SpaceReviewTests` still fails on `git push refs/pull/7/head`; this was already failing before.

## 2026-12-08 09:51 — `done/20261208-083449-the-top-prompt-where-i-show-the.md`

- Done: `d7728389` `shell, the prompt in a space worktree shows …`. New `~/.config/shell/functions/prompt` (`_prompt_setup`, called in `base` before `_herdr_prompt`): in a space, `PLT-7741-failed-buil… › actions git:(fix/PLT-7741/failed-builds-in…)`; subfolders `actions/.github`, `actions/…/workflows`; space root shows the short space name. Repo name from `git rev-parse --git-common-dir`, cached per worktree via a `chpwd` hook. Startup unchanged within noise (~0.1 ms per `cd`, ~10 ms first entry of a worktree).
- Test by hand: open a new shell (Herdr and a plain terminal) in a space worktree, a subfolder, the space root and `~`; check the dirty `✗` mark still shows after the cut branch.
- Left: the branch cut (`%30>…>`) counts the ellipsis in the 30 characters; the space name keeps 20 characters plus `…`.

## 2026-12-08 09:51 — `done/20261208-083514-hto-add-an-alias-to-edit-the-lat.md`

- Done: `d70e4986` `shell, \`htel\` edits the latest todo` (`_home_todo_edit_latest`).
- Test by hand: `hto something` then `htel`.
- Left: nothing.

## 2026-12-08 09:55 · `done/20261208-083228-i-want-a-hotkey-to-make-whicheve.md`

- Done: `audio.favorite` favorites Music's current track in-process (`NSAppleScript` on the audio queue, `favorited` property, never launches Music) and alerts the song. Hyper `f`, menu bar Favorite Current Song. Commit `727599da`.
- Test by hand: play a song, Hyper `f` → alert `★ Favorited` + song/artist, star filled in Music; again → `★ Already a favorite`; with Music quit → `Music is not playing`.
- Left: Music only (not Spotify/Brave); `loved` (pre-macOS 14) not supported.

## 2026-12-08 09:55 · `done/20261208-090400-the-action-in-each-group-should.md`

- Done: one `ClipKeyAction` table (`NailgunCore/Clipboard`) drives the clip key actions and hints in the clipboard picker's tabs, the snippet picker's clip rows and the copies picker. ⌘⏎ copies works in `All`/`URLs` too, ⇧⌘D on any secret clip, ⇧⌘S in the snippet picker, fn⌫ in the copies picker. Commit `ba9564b7`.
- Test by hand: in `All`, highlight a PR copied twice → hint `⌘⏎ picks one of its 2 copies` and it works; same for a Jira issue; ⇧⌘S on a clip in the snippet picker (Hyper `s`) saves it; ⇧⌘D on a secret clip in `All`.
- Left: Picker's generic `onSave` hook is now unused (kept); the `N copies` suffix now also shows on rows in `All`.

## 2026-12-08 09:58 · `done/20261208-082122-a-hotkey-to-launch-the-current-f.md` (emacs)

- Done (`34f2f071`): `jm/markdown-mdlive`, bound to `, c l` (`SPC m c l`) in `markdown-mode` and `gfm-mode`; saves, then starts `mdlive <file>` detached.
- Test by hand: reload the config, open a `.md`, press `, c l`.
- Left: nothing.

## 2026-12-08 09:58 · `done/20261208-082950-ng-open-to-golang-or-intellij-sh.md` (nailgun, editors)

- Done (`40c1b08b`): `nailgun open` with `goland`/`intellij` (new `project` command of `EditorCommand`) opens the space's project first (`<launcher> <space>`), then the file through the space folder; space from `HerdrSpaceFinder.find` (Herdr-shown space when ambiguous, else the first). Relative paths from `$PWD` (`Paths.currentDirectory`). Emacs `jm/open-with-idea` (`SPC o o`, `C-M-H-I`) now runs `nailgun open --editor goland file line column`.
- Test by hand: from Emacs, `SPC o o` on a file of a repo symlinked in two spaces, with GoLand closed and open, the right space's window showing it; check the column lands right (now 1-based, was `current-column`).
- Left: when several spaces hold the file and none is shown in Herdr, the first is picked; `intellij` is a built-in but untested (IntelliJ not installed here); Emacs always uses `goland`.

## 2026-12-08 09:58 — `done/20261208-081522-increase-the-scroll-back-limit-s.md`

- Done (1bf88471): herdr-core `history_mb = 64` in `~/.config/herdr-core/config.toml` (~40k lines per terminal vs ~2.8k by default, measured in a throwaway core). Every terminal's output logged, escape sequences stripped, to `~/.local/share/herdr/logs/<space>/<terminal>.log` by `_herdr_log` (`functions/herdr`): a background watch-only `hc attach --observe` (not `script`, which would hide programs from Herdr), one per terminal (lock in `logs/.locks`), reattaching after a core restart, deleting logs older than 14 days. "Open output log" in a terminal's right-click menu (`jm-menu`), `herdr-log [terminal]` in a shell. Loggers were started for the terminals already open. Startup unchanged (0.16 s).
- Test by hand: run `hc server restart` (terminals keep running) for the new scrollback, then scroll far back; right-click a terminal > Open output log; `herdr-log`.
- Left open: Claude Code's redraws make its logs noisy; logs grow without a size cap while a terminal lives; the space folder is the Herdr space name of the `where` label at the logger's start.

## 2026-12-08 09:58 — `done/20261208-081911-command-shift-plus-number-should.md`

- Done (09f98a94): ⌘⇧1…⌘⇧9 → `jm-spaces.N`: the Nth repo of the shown space's tree (its first pane, else a new `repo/branch/#PR` tab), numbers shown on the repo rows. ⌘⇧N was unbound before.
- Test by hand: ⌘⇧1/⌘⇧2 in a space with repos; ⌘⇧3/4/5 are macOS screenshot shortcuts until turned off in System Settings.
- Left open: needs `jm-spaces` shown in the sidebar.

## 2026-12-08 10:11 — done/20261207-142230-n-s-rm-should-delete-the-space-i.md

- Done: `space rm` (also `rm --done`, `prune --archive`) closes the space's Herdr space with its tabs once archived (`SpaceTerminals.closeHerdrSpace`, `space.close` on `herdr-app.sock`); the menu bar's duplicate `closeInHerdr` was removed. Commit 2481a19a.
- Test by hand: `n s rm` from a terminal outside the space; its Herdr space should disappear. Without Herdr, nothing happens.
- Left: if Herdr already closed the space when its terminals ended, it reports "Could not close its Herdr space".

## 2026-12-08 10:11 — done/20261208-083651-empty-spaces-with-no-repos-shoul.md

- Done: new `empty` status (no repos/tasks/PRs/contexts, no own visible file, blank `NOTES.md`, untouched for 1 hour); closable like `done`. Never `catchall`/`dotfiles`. Commit bdbbd927.
- Test by hand: `n s list` marks `20261208-morning-login` empty (checked); `n s rm --done` offers it.
- Choices: 1-hour grace so a new scratch agent isn't offered; a space with notes, its own files or contexts is kept.

## 2026-12-08 10:11 — done/20261207-142736-add-a-new-space-type-as-ephemera.md

- Done: `type: ephemeral` + `subtype: review|scratch`; sync migrates `type: review` and scratch spaces; `spaces.ephemeralDays` (3) for staleness; stale ephemeral spaces are closable, listed first in the daily suggestion and `rm --done` (its picker shows marks). Commit d271a2ce.
- Test by hand: the next `sync --all` rewrites the review/scratch `space.yaml`s (checked on `20261207-scratch-summarize`).
- Left: `spaces.scratchIdleDays`/`prune` idle-scratch kept (overlaps `ephemeralDays`, could be merged). The old template comment line stays in existing `space.yaml`s.

## 2026-12-08 10:11 — done/20261207-142712-when-creating-a-space-with-scrat.md

- Done: the generated `AGENTS.md` of scratch spaces, or any with a `NOTES.md`, makes `NOTES.md` the agent's output, kept up to date as the user talks. Commit 6b0276db.
- Test by hand: `n s scratch` and check the agent keeps `NOTES.md` updated.

## 2026-12-08 10:11 — done/20261208-093951-make-sure-the-space-agents-md-te.md

- Done: the generated `AGENTS.md` tells agents to run `minigun space add --space <folder> --repo <org/repo> --folders` before working in a repo not in the space. Commit 6edcc425.
- Existing spaces regenerate on the next sync (app rebuilt and installed).

## 2026-12-08 10:11 — done/20261208-083357-hrun-should-handle-gracefully-br.md

- Done: `space add`/`create`/`hrun` detect ref namespace and case conflicts before `git worktree add` and ask: free name, existing branch (if not checked out), typed name, or skip; clearer failure messages. Commit 360a2af9.
- Test by hand: `hrun` named `morning-login` in `devtools` offers `feat/morning-login-2`.

## 2026-12-08 10:45 — follow-ups (parent session)
- `done/20261208-083228-i-want-a-hotkey-to-make-whicheve.md` (feedback: Spotify and Brave): `732af5c5`, Hyper f likes the song of the playing Brave tab (Spotify web player, YouTube Music, YouTube) when Music is not playing. Spotify's desktop app is not installed here and has no AppleScript like, so it is not covered. Test by hand: play a song in each site, Hyper f, check the like/heart.
- `20261206-091236-i-want-to-override-cmd-tab-i-wan.md` (feedback, still open): `95c79c05`, no more thumbnails nor large screenshot, the column lists window titles.
- Space `.idea` (user report, no todo file): `81fd4e3e`, the module is rooted at `$MODULE_DIR$` (JetBrains reads it as the project folder for an `.iml` in `.idea/`); `$MODULE_DIR$/..` made GoLand scan and add every space's repos. Test by hand: quit GoLand, `n s sync`, reopen the review-infra space, only its 4 repos show.

## 2026-12-08 13:15 — `20261208-103817-create-cleanup-script-that-i-can.md`

- Done: `fb00ea33` `system, sysclean ...`: `~/.config/shell/functions/system` (`_system_cleanup`, `_system_cleanup_history`, `_system_cleanup_jetbrains`) and the `sysclean` alias (`aliases/system`).
- History step drops the todo aliases of `aliases/home` (`hto`, `hot`, `htos`, `htls`, `hte`, `htel`, `hta`, `htap`); 103 entries on this machine today. Backup `~/.zsh_history.<date>.bak`, rewrite via temp file + `mv`.
- JetBrains step: nothing to delete on this machine (only `GoLand2026.3`); tested on scratchpad fixtures in zsh and bash.
- Test by hand: `sysclean` in a fresh shell, answer `y` to the history step, then `exec zsh` in the other open shells.
- Open: `htls`/`hta`/`htap` are removed too (all `_home_todo` aliases); narrow `__system_todo_aliases` if only `hto`/`htos` should go. Old backups are not pruned.

## 2026-12-08 13:11 — `done/20261208-100747-do-not-reprompt-for-more-context.md`

- Done in `2dde49e4`: `reminders.add` goes straight from the reminder prompt to the list picker. The "More context" prompt is gone, and `ReminderPrompt.notes` no longer takes `extra`.
- Test by hand: trigger `reminders.add` with a selection, confirm the list picker opens right after ⏎, and the notes hold the selection and the window.
- Left: nothing.

## 2026-12-08 13:11 — `done/20261208-094720-github-sync-add-my-own-prs-when.md`

- Done in `dda9f5b0`: `nailgun sync github-reviews` also syncs my own open PRs (`GitHubOwnPullRequests`). Approved and not a draft gives "🚀 Merge"; changes requested or comments from someone other than me or a bot gives "✏️ Address the review". The marker is `github-pr-reminders <url> <merge|address>`. A reminder is completed once its PR is merged, closed or moves to the other action. `-skip-own` turns it off. The app was rebuilt, and a dry run found 13 PRs and 3 reminders to create.
- Test by hand: check the next scheduled sync (every 5 min) creates the reminders. Merge a PR and check its reminder gets completed.
- Left / choices: bot reviews (e.g. CodeRabbit) don't count as reviews. Reminders are keyed per PR and action, so an "Address" reminder I completed is not recreated for a later review round on the same PR. Only the first 50 open PRs are read (no paging).

## 2026-12-08 13:20 — [done/20261208-095202-third-attempt-to-backport-my-lay.md](done/20261208-095202-third-attempt-to-backport-my-lay.md)

- Commit `1d7e9f83`: `jm-main` rebuilt from the 0.1.21 `main`, keeping only the changes the user picked (`jm-spaces`, space-tinted `jm-tabs` re-cloned from the 0.1.21 `sheet-tabs`, `jm-pane` header, `jm-tidy` auto-balance, `jm-open-file`). The `jm-pane` zoom frame (the "expanded mode") and the `herdr-layout` git clean filter are removed.
- Test by hand: tab tint plus the new hidden-tab counts (open many tabs); ⌥N, the pills and the process tree in the pane header; zooming a pane no longer changes the frame or `jm-main.json`; panes rebalance on open and close; cmd-click on a file path; Files/Changes panels (shipped ones, Files first).
- Left: the dropped `jm-files`/`jm-changes` features (send lines to the agent, repos at a space root) are gone from the layout but their mods remain. A stale `jm-pane.frame` key may stay in `shared.json`. The `filter.herdr-layout` git config was unset on this machine only.

## 2026-12-08 13:45 — `done/20261208-103817-create-cleanup-script-that-i-can.md` (feedback)

- Done: `sysclean` history step also drops `gco`, `gmc`, `gms`, `gmss`, `gmsm`, `gn`, `gns`, `gnc`, `gncp`, `gnh`, `gnewic` and their `h` aliases; 263 entries on this machine today. Count/summary fixed for plain-format (pre-`EXTENDED_HISTORY`) entries.
- Test by hand: `sysclean`, check the per-command summary before answering `y`.
- Open: extend `__SYSTEM_HISTORY_GIT_COMMANDS` in `functions/system` for other one-off commands.

## 2026-12-08 14:14 — `20261208-140018-jm-tidy-should-look-at-individua.md`

- Done (`c4a14fb3`): `space plan` (what "Sort out spaces" in `jm-tidy` walks, terminal by terminal) kept two kinds of panes in place: catchall-labelled terminals (the label always won, so they never left catchall even once a space held their folder) and shells anywhere under `~` (all counted as the dotfiles repo). A `catchall` label now gives way to the folder, and only `~` and the home repo's tracked top-level entries go to `dotfiles`. "New space" in the sort now re-plans the rest. Live plan: 2 moves before; now `t29v`, `t29x` → catchall, `t27k` → infra, `t28t`, `t2b8` → devtools.
- Test by hand: ⌘⇧M → "Sort out spaces": the panes above are offered; "New space" on a catchall pane, then check another pane of the same repo is offered to that new space.
- Left: a terminal labelled with a real space still stays there whatever its folder (by design). `SpaceReviewTests` still fail locally (known).

## 2026-12-08 14:15 — `20261208-132339-add-the-ability-to-start-a-new-s.md` + `20261208-135921-if-in-a-repo-and-a-branch-n-s-cr.md`

- Done in `acf5c04b`: `space create` in a checkout on a non-default branch asks to create the space from that repo and branch (name offered from the branch, checkout detached, worktree on that branch; uncommitted changes: move along via stash, link the repo instead, or cancel; a failed create restores the checkout). `--from <folder>`, `--from-checkout`, and the Spaces menu's Create a Space from a Checkout… (picks a clone, as the menu runs from `~`).
- Test by hand: `msc` in a clone on a feature branch (clean and dirty), and the menu entry.
- Left: `~/AGENTS.md` Spaces "Names" bullet edited, not committed (parent commits it).

## 2026-12-08 14:15 — `20261208-135318-tab-should-toggle-we-should-not.md`

- Done in `f5a982a8`: ⇥ toggles in nailgun's `Picker` and the terminal `PickerModel`; ⇧⇥ toggles going up; hints updated.
- Test by hand: `space add` repo picker from the UI and from a terminal.

## 2026-12-08 14:15 — `20261208-140230-gcof-should-also-have-the-option.md`

- Done in `fb52eff7`: `gcof` offers "Detach worktree … and checkout here" (refuses when dirty, confirms for a main checkout a space links).
- Test by hand: `gcof` on a branch held by another worktree, clean and dirty.

## 2026-12-08 14:21 — `done/20261208-125230-make-the-claude-notification-scr.md`

- Done (`5c9a9f65`): `HerdrWaitingOverlay` shows a top-right red toast while the user is active (input within `herdrWaitingAlertSeconds`, now 30), once per waiting agent, closed by a mouse move after a 1 s grace; once idle, the full screen as before, closed instantly by any input (global `NSEvent` monitor). Both close when no agent waits. Logic in `HerdrWaiting.display` with tests.
- Tested by hand by the user: works.
- Left open: nothing. Toast checks still poll every 5 s, so it can appear up to 5 s after an agent blocks.

## 2026-12-08 14:40 — `done/20261208-140722-command-plus-tab-should-allow-me.md`
- Done: `6cace6e4`, clicking an app in the ⌘Tab row or a window in its column goes to it (as releasing ⌘ there).
- Test by hand: hold ⌘, Tab, click another app's icon; then ↓ to show windows and click one.
- Left: no hover highlight.

## 2026-12-08 — `done/20261208-140933-when-finding-a-bunch-of-other-re.md`

- Done (`c051324d`): `SpaceReview` asks which of the other PRs of the tickets to check out (multi-select `Prompter` picker, all preselected, `<owner>/<repo>#<n> (<state>) <title>`). Unpicked ones are reported with `space pr checkout <url>`. The background `space review --populate` (Herdr) asks nothing and checks none out, only reports them.
- Test by hand: `space review <pr url>` outside Herdr (or `space create <pr url>`) on a PR whose ticket has other PRs: the picker shows, unmark one, only the marked ones get worktrees. Inside Herdr: `hc read review-<repo>-<n>` lists them.
- Open: `space create <ticket>` finds no repos from the ticket today, so nothing to confirm there. A cancelled pick checks out none rather than aborting.

## 2026-12-08 — `done/20261208-141350-when-switching-to-a-space-with-g.md`

- Done (`a9d323ef`): `gcof`'s "Show the space in Herdr" runs `space show <space> <worktree> --focus`. `--focus` focuses the space's Herdr terminal already in that worktree (shell first), else opens a new tab there; a closed Herdr space opens in the worktree. A main checkout the space links goes through the link.
- Test by hand: in Herdr, `gcof` a branch checked out in a space worktree, pick "Show the space … in '<worktree>'", with the Herdr space open (with and without a terminal in that worktree) and closed.
- Open: `~/AGENTS.md` Spaces section edited, not committed (parent commits it).

## 2026-12-08 — spaces4 follow-up (`~/AGENTS.md`)

- Committed the Spaces section edits left by `todo-spaces4` as `ae2d2e36`: the other PRs of the ticket are picked in a multi-select list, and `space show --focus` is documented. These go with `c051324d` and `a9d323ef`.
- Closed the `todo-spaces4`, `todo-reminders` and `todo-cleanup` agents.
- Still open: the ⌘Tab todo `20261206-091236` (waiting for the user's OK) and the synchronous Herdr focus-follows-pointer prototype `20261206-095320`.

## 2026-12-08 — `20261206-091236` (⌘Tab switcher)

- Closed at the user's request. A `## Done` summary was added and the file moved to `done/`. Commits: `7d26b4db`, `f65cf5ff`, `85b4b675`, `95c79c05`, `6cace6e4`.

## 2026-12-08 — jm-tidy through `n space` (asked directly, no todo file)

- `c3b7b620`: new `space adopt <space> <terminal>... [--tab <id>] [--name <tab name>]` (`MinigunCore/Herdr/SpaceAdopt.swift`). It parks the running terminals, then puts them in a tab, a new tab of the space's Herdr space, or a new Herdr space named after the space. It also labels them `jm.space`.
- `space label` takes `--terminal <address>`… and `--clear`.
- jm-tidy's "Sort out spaces" and its moves into the space holding a folder (on this machine) now go through `space adopt`. Moves elsewhere drop the label with `space label --clear`.
- The mod still uses Herdr's park/keep for moves to a tab or space that is not the folder's space.
- To test by hand: cmd-shift-m into the space holding the folder (new tab, existing tab, new Herdr space), and Sort out spaces.
- Left open: `herdrSpaceOf` in the mod still finds a space's Herdr space for the picker rows.

## 2026-12-08 — `space arrange` (asked directly)

- Commit: `space arrange [--dry-run]` (`MinigunCore/Herdr/SpaceArrange.swift`). It is also in the Spaces menu and hyper + x as "Arrange Herdr After the Spaces".
  - It runs `space plan`, moves each terminal with `space adopt` (whole tabs keep their name), and closes the Herdr spaces the moves emptied.
  - Then it opens a Herdr space, with a shell in the space's start folder, for each space without one.
- The dry run on 2026-12-08 found no moves, and 8 spaces without a Herdr space. It was not run for real.
- Placement follows `space plan`: a `jm.space` label wins over the folder. Only catchall's label gives way to the folder.

## 2026-12-08 — `space arrange` and unmanaged Herdr spaces (asked directly)

- `SpacePlan.unmanaged` lists the Herdr spaces that stand for no space, or are a second Herdr space for the same space. A duplicate's terminals now move to the first one, through the plan's `herdrSpace`, which `space adopt` now accepts.
- `space arrange` moves terminals out of unmanaged Herdr spaces and closes those it emptied. The ones with terminals left get a "⚠️ " name prefix, which is removed once the Herdr space is managed again. `--close-unmanaged` closes them along with their terminals.
- Today's dry run found no unmanaged Herdr spaces.

## 2026-12-08 — `--help` and aliases for every command (the new `~/.config/AGENTS.md` rules)

- `MinigunCore/CLI/CommandHelp.swift` adds short aliases and per-command `--help`/`-h`/`help <command>` to `nailgun` and `space`. `space help` and `nailgun help` list the aliases. Commands that pass arguments to another program (`git`, `run`, `open`, `send`, `action`) only answer a lone `--help`.
- Found while checking: before this, `n s arrange --help` ignored the flag and ran a real arrange. It moved t2bs to dotfiles, then timed out on the working agent t2bt. t2bt ended up in catchall / 2 with no `jm.space` label.
- Left open: t2bt's placement. The 10 s timeout on the `terminal.keep` of a busy agent (`SpaceAdopt.timeout`).

## 2026-12-08 15:35 — `20261208-151253-rg-less-when-being-run-outside-o.md`

- Done (`2374f8ee`): `_rg_less` (`uu`, `uc`) adds `--no-ignore-vcs` when git ignores the current folder itself (`__rg_ignore_flags`), so a folder under `~` held by no repo is searched instead of filtered by `~/.gitignore`'s `*`.
- To test: `uu foo` in a `~/Downloads` folder; `uu foo` in `~/.nailgun` still skips `.build`.
- Not done: nothing.

## 2026-12-08 15:35 — `20261208-144225-hyper-z-if-there-s-no-apps-for-m.md`

- Done (`cb1cb574`): hyper+z (`meetings.cycle`) with no meeting open focuses the Google Meet app, or opens it at `https://meet.google.com/`. Not rebuilt/installed by me (the sub-agents run `mise run build` at the end).
- To test: hyper+z with no meeting open, Meet closed then open on its home page.
- Not done: nothing.

## 2026-12-08 15:35 — skipped

- Synchronous: `20261206-095320-i-want-to-emulate-iterm2-s-follo.md`, the `da` feedback in `done/20261129-122044-the-da-alias-may-not-open-the-se.md`.

## 2026-12-08 — `20261208-151539-the-fuzzy-finder-is-not-that-fuz.md`

- Done in `9926f134`: `FuzzyQuery` drops fzf's smart case and always ignores case (fuzzy, exact, prefix, suffix, equal and typo terms). Almost every picker already used the shared matcher; the two hand-rolled filters left (`space transition`'s filter, the logs window search `LogFilter`) now use `FuzzyMatcher.matches`. Rule added to `~/.config/AGENTS.md` (Nailgun). Tests added for case-insensitivity per term kind, the typo pass, `LogFilter` and the transition filter.
- Choices: always case-insensitive rather than smart case, since the complaint was that case matters. Filter-only pickers (clipboard, snippets, ...) keep their own order (recency etc.), as decided in `349448eb`; only the launcher, tabs and terminal pickers rank by match.
- Test by hand: type an uppercase/mixed-case query in the snippet, clipboard, launcher, window switcher and spaces pickers (e.g. `Jira`, `GhPr`), and in the Show Logs… search.
- Left open: the Herdr mods (`~/.config/herdr-app/mods`: `picker`, `help`, `worktree`, `jm-goto`, `jm-tidy`, `jm-complete`) filter in JS with their own case-insensitive `includes`/word matching; they cannot call the Swift matcher and another agent is working there. `mise run test`: 16 `SpaceReviewTests` failures from the global `core.hooksPath` pre-push hook blocking the tests' `git push` to a local remote, unrelated to this change.

## 2026-12-08 — `done/20261208-144620-n-s-create-after-it-has-been-cre.md`

- Done in `6095a714`: `space create` (every path) shows its Herdr space when run in a Herdr terminal (`$HC_TERMINAL_ID`), with a shell in `Space.start`; `--no-show` opts out. `Space.start` is now the only repo's folder for a dated space with exactly one repo (review spaces keep their PR worktree), so `msc`, `space show` and `space arrange` start there.
- Choice: only when run in a Herdr terminal, since nailgun's UI and `HerdrModule` already open/select the Herdr space themselves after `space create` (no double tab).
- Test by hand: `n s create foo --repo org/x` in a Herdr terminal → the new Herdr space opens in the repo; `msc` in Herdr and the `cmd-n` mod still work; a multi-repo space opens at its root.
- Pre-existing: the `SpaceReviewTests` fail on this machine because the global git `pre-push` hook (nestoci) refuses the tests' local pushes; not related.

## 2026-12-08 — `done/20261208-150520-in-the-space-sidebar-add-the-opt.md`

- Done in `b63d69f8`: the option existed ("Remove space", `msr` in a new tab of the space) but `jm-menu` only offered the space commands when the Herdr space's folder was the space's root. It now takes the one space `space which` finds for the folder (or the exact one among several), and the item is "Delete space (space rm)".
- Test by hand: right-click a space in the sidebar whose Herdr space was opened in a repo (e.g. a review space) → "Delete space (space rm)" is there and archives the space, closing its Herdr space.

## 2026-12-08 — `done/20261208-152319-n-s-sync-should-rename-the-space.md`

- Done in `ec64166b`: `space sync` renames the space's Herdr space to its `displayName` when it differs (also after the rename sync may offer); `sync --all` and `arrange` do it for every space.
- Choice: done in `sync --all` too, so nailgun's 30-minute sync keeps every Herdr space named after its space; a Herdr space renamed by hand gets its space's name back at the next sync (rename the space with `msn` instead).
- Test by hand: rename a Herdr space by hand, run `msy` in the space → its name comes back; `n s a --dry-run` lists "Would rename …".

## 2026-12-08 — `done/20261208-152637-we-should-be-inferring-the-name.md`

- Done in `a7a217cd`: `SpaceRename.inferred(for:)` (`<ticket>-<title>` from the space's ticket and its title in `space.yaml`, which sync fetches). `space rename` prompts with it for every space that has one; `space sync` offers it for a space named only after its ticket (as before) or after no ticket (e.g. `fix-login` with `PLT-1` added later).
- Choice: sync does not offer it for a space named `<ticket>-<something>`, so a name chosen by hand is not asked about at every sync; `msn` with no name offers it there. Typing the bare ticket to `msn` still means "that exact name" (the existing behaviour and test), not the inferred one.
- Test by hand: a space made with a free name, then `space task add PLT-…`, then `msy` → offers `PLT-…-<title>`; `msn` in a `PLT-1-custom` space → prefilled with the ticket's title.

## 2026-12-08 — `done/20261208-152826-n-s-arrange-should-put-the-lates.md`

- Done in `47498280`: `space arrange` finally reorders this machine's Herdr spaces with `space.move` (1 = first): dated spaces by `SpaceStatus.lastActivity` (the same "last worked on" as `stale`), latest first, then undated (`dotfiles`, `catchall`), then unmanaged ones in their order.
- Choice: activity is the space's files/git activity, not Herdr's terminal activity (the layout has none); `dotfiles` has no worktree so it would sink, hence undated spaces go in their own group after the dated ones. A manual drag order in the sidebar is overridden at the next arrange.
- Test by hand: `n s a` → the space you last committed in is on top of the sidebar; `n s a --dry-run` says "Would order …" when not in order.

## 2026-12-08 15:50 — `done/20261208-154108-remove-the-symlinking-logic-for.md`

Done in `59a19bf3` (`nailgun, space/herdr, spaces always add repos as worktrees…`): `--symlink` is gone from `space create`/`add`, `RepoRequest`/`RepoPicker.Row`/`RepoGroup.Member` lost `kind`, `space create` from a dirty checkout no longer offers to link the repo, `space swap` only goes symlink → worktree, `space run`, nailgun's Herdr agent pickers and jm-tidy add a worktree (`--repo`, with `--type feat` from the app) instead of a link. `~/AGENTS.md` Spaces section updated.

Test by hand:
- `hrun` in a repo folder no space holds → "Add its repo to a space": a worktree is added and the command runs in the same subfolder of it.
- Herdr new agent → new space / pick a space / "Add <repo> to <space>": a `feat/...` worktree appears (no prompt).
- jm-tidy "Sort out spaces" → new space for a repo terminal: worktree made, terminal labelled.
- `mss` in an older space with a symlinked repo; the menus' renamed swap entries.

Left open / choices:
- `space move` and `space restore` still recreate an existing symlink (they only keep older spaces working).
- After jm-tidy makes a space, the other terminals in the main checkout no longer follow it, since the space holds a worktree, not the checkout.
- Unknown options like `--symlink` are not rejected by `Arguments` (an older behavior); they are just ignored.

## 2026-12-08 15:55 — skipped

- Synchronous: `20261208-154355-i-want-a-workflow-where-i-can-pa.md` (Slack message → ticket → space workflow), plus the two skipped earlier.

## 2026-12-08 20:05 — `20261206-095320-i-want-to-emulate-iterm2-s-follo.md` (open)

- Findings appended to the task: Herdr exposes no pane bounds (core API, `herdr-app ls`/`status`, `view.json`, Accessibility, mod kit), only `pane.focus`.
- Done: drafted Herdr feedback (focus-follows-mouse, or pane bounds / `pane.at {x, y}`). A stray draft with the text `--help` was also opened: discard it.
- Left: the prototype, once Herdr gives pane bounds.

## 2026-12-08 — remove symlinked-repo support from spaces (user request, no todo file)

Done in `878c5868` (`nailgun, space/herdr, remove symlinked repo support: spaces only hold worktrees`).

- Migration first. `space swap` could not handle either remaining repo: the `devtools` main checkout was on a detached HEAD (its branch lives in the `20261208-morning-login-chrome-teams-join` worktree), and `infra` was on its default `master`. So in `20261208-devtools` and `20261208-infra` I removed only the link (after `test -L`) and its `space.yaml` entry, then ran `space add --repo nestoca/<repo> --type chore`, then `git worktree move` back to the old folder name: worktrees `devtools` on `chore/devtools` and `infra` on `chore/infra`, both off `origin/master`. Main checkouts untouched. In `20261208-jm` only the `jm -> ~` link and its entry are gone (`repos: []`). No `kind: symlink` is left in `~/src/spaces` or `.archive`.
- Code: `SpaceRepoKind` gone (`SpaceRepo`/`SpaceLocation` have no `kind`; `kind: worktree` is still read but no longer written, so `space.yaml` files lose that line on their next sync). `kind: symlink` fails with a clear error (`SpaceStore.loadChecked` in sync/restore; `load` prints it on stderr). `--symlink` is rejected by every `space` command. `space swap`, `mss`, the hyper+x / jm-menu entries are removed. Symlink branches are gone from sync/move/rm/restore/AGENTS.md/IDE project/branch. `which`/`folders` only follow `contexts/` links. jm-spaces `repos.js` is simplified. `~/AGENTS.md` is updated.
- Tests: `mise run test` shows only the 16 known `SpaceReviewTests` failures. jm-spaces node tests pass (10). fmt/lint pass in `~/.nailgun` and `~`. App is built.
- Test by hand: the jm-spaces tree pane counts for the devtools/infra spaces; the jm-menu space menu (no swap entry); hyper+x space commands.
- Left open: older `minigun` builds on other machines expect `kind` in `space.yaml`, so rebuild them (`mise run minigun:install`) before they read a space synced by this build.

## 2026-12-08 — `done/20261208-155454-n-s-a-if-a-space-is-not-loaded-i.md`

Done in `e2eb965b` (`nailgun, space/herdr, \`space arrange\` asks what to do with a space without a Herdr space`).

- For each dated space without a Herdr space, `space arrange` asks through `Prompter` to Open it, Remove the space (`SpaceRemoval.remove`, with `trackedActions` so Done is still offered for its tickets), Skip it, or Open/Skip it and every remaining one. Esc skips the rest. Undated spaces (`catchall`, `dotfiles`) still open without asking: removing those from that picker would be a footgun. `--dry-run` prints `Would ask what to do with …`. `--open-missing` keeps the old behaviour. The Spaces menu entry already runs `arrange --prompts json`, so it uses nailgun's picker. No other caller runs `arrange`.
- Tests: `SpaceArrangeDecideTests` (5) pass. Full suite shows only the 16 known `SpaceReviewTests` failures. fmt/lint pass. App is built. `--dry-run` was run live (every space already has its Herdr space, so nothing to ask).
- Test by hand: close a dated space's Herdr space, then run `n s a` in a terminal and the menu entry. Try Remove (archives it), Skip, the "every remaining one" choices and Esc.
- Left open: the answers are all collected first, then acted on, so removal prompts (busy terminals, Done) come after the last pick.

## 2026-12-08 20:25 — `20261206-095320-i-want-to-emulate-iterm2-s-follo.md` (prototype, open)

- Done: focus-follows-mouse prototype (see the commit `herdr+nailgun, focus follows the mouse…`), enabled in `nailgun.yaml` with `cellHeight: 17.25`. Verified the guessed rects on two stacked panes with `nailgun action herdr.showPaneGeometry`.
- To test: move the pointer between panes; side-by-side splits, 3+ panes, zoom changes, the sidebar hidden.
- Left: a 2×2 grid of equal panes is ambiguous (row of columns vs column of rows); the font-measured cell height is off for Herdr (hence the setting); the daemon once stayed down after `mise run build` (launchd `-9`, `nailgun start` failed with bootstrap error 5, `launchctl kickstart -k gui/$UID/dev.nailgun` brought it back).

## 2026-12-08 20:30 — `20261206-095320-i-want-to-emulate-iterm2-s-follo.md` (dropped)

- Done (`93504102`): reverted the focus-follows-mouse prototype (`203c9adf`) and deleted the task, as asked. Nailgun rebuilt and running.
- Left: the Herdr feedback draft asking for focus-follows-mouse / pane bounds is still in Herdr, to send or discard.

## 2026-12-08 21:46 — `done/20261208-154355-i-want-a-workflow-where-i-can-pa.md`

Done (commit `e4100340`):
- `space intake <slack url|url|text>` (`in`, `msi`, Spaces menu Intake…): Claude in a tab `intake` of the `catchall` Herdr space, in `~/src/spaces`, on the brief of `SpaceIntake.brief` (repos and ticket each confirmed, `space create --origin`, `NOTES.md` Handoff, `space handoff --close-caller`). `--dry-run` prints the brief.
- `space handoff [space] [--close-caller] [--dry-run]` (`ho`, Spaces menu Hand Off to an Agent).
- `space.yaml` `origin` (`space create --origin`, also a context) and the `## Origin` section of the generated `AGENTS.md`.

To test by hand:
- `msi <slack url>` in Herdr (this creates a real ticket once you approve it); check the tab, the brief, the waits, and that `space handoff --close-caller` opens the new agent and closes the intake tab.
- The Spaces menu's Intake… and Hand Off to an Agent.

Left open:
- `SpaceReviewTests` fail locally because the global nestoci pre-push hook rejects the tests' local pushes; this was already the case and is unrelated to this change.
- `mise run minigun:linux` not run (Docker): `fflush(stdout)` and the rest are Foundation only.
- Whether Herdr closes the intake tab once its terminal is killed was not verified; `handoff` also tries `terminal.rm`.

## 2026-12-08 21:54 — `done/20261208-154355-i-want-a-workflow-where-i-can-pa.md` (rename)

Renamed `space intake` to `space from` (alias `f`, shell `msf`, Spaces menu Start Work From…, tab `from`, `SpaceFromRequest`) at the user's request (commit `a3090d80`). To test: open a new shell and run `msf --dry-run <url>`.
