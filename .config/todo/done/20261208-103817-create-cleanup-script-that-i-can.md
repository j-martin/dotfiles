---
type: system
---

create a cleanup script that I can run periodically

- remove `hto*` calls from the zsh history
- remove old goland/intellij configs

## Done

- `sysclean` (`_system_cleanup`, `~/.config/shell/functions/system`) runs each step, each listing what it would do and asking first:
  - `_system_cleanup_history [file]`: drops the todo commands (the `aliases/home` aliases running a `_home_todo` function: `hto`, `hot`, `htos`, `htls`, `hte`, `htel`, `hta`, `htap`) from `$HISTFILE`, multi-line entries included, after showing the last ones. It keeps a dated `.bak` next to it and writes a temporary file then moves it over, so open shells never see it half written. Open shells keep them in memory until restarted (`exec zsh`).
  - `_system_cleanup_jetbrains [library dir]`: deletes the `<IDE><version>` folders of `Application Support`, `Caches` and `Logs` (`~/Library/.../JetBrains`) older than the newest version of each IDE, showing their sizes; non-versioned folders (`Daemon`, `Toolbox`, `consentOptions`, ...) are never touched. macOS only.
- [x] Also clean up the `gnc`, `gco`, `gms`, `hms`, ... usage from the history.
  - The history step also drops the git commands taking a one-off commit message or branch name (`__SYSTEM_HISTORY_GIT_COMMANDS`: `gco`, `gmc`, `gms`, `gmss`, `gmsm`, `gn`, `gns`, `gnc`, `gncp`, `gnh`, `gnewic`) and their dotfiles `h` aliases (`hms`, `hco`, `hnc`, ...), unless such a name means something else. Its count and per-command summary now include the old plain-format entries too.
