---
type: nailgun
---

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
