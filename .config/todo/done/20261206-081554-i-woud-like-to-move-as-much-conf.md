---
type: system
---

i would like to move as much config into /Users/jm/.config. Suggest what I could move there. For example, could we move /Users/jm/.spacemacs.d?

## Done

Suggested, and done for the picked ones (`29ae7071` and the commit of this file):

- Moved: `.vimrc` and `.vim/` to `~/.config/vim/` (Vim 9.1 reads `vimrc` there; the untracked `~/.config/nvim` link now points at it), `.ideavimrc` to `~/.config/ideavim/ideavimrc`, `.gitconfig.base` and `.gitconfig.ref` to `~/.config/git/base` and `gitconfig.ref`, `.gitignore.global` to `~/.config/git/ignore`, git's default global ignore (Claude Code had appended its `.claude/settings.local.json` line there 55 times, since git never read it). `_home_gitconfig_include` (setup) points an existing `~/.gitconfig` at `~/.config/git/base`: run setup, or `_home_gitconfig_include`, on the other machines.
- Deleted as unused: `.Xresources` (no XQuartz), `.agignore` and the `agl`/`ags` aliases (no `ag`), `.sbt/` (no `sbt`; its untracked caches are left in `~/.sbt`), the old Karabiner `private.xml` and plist, and the Seil plist.
- Kept: the Sublime Text 3 settings (Sublime Text 4 still uses that folder).
- Not done (not picked): `.emacs.d` to `~/.config/emacs` and `.spacemacs`/`.spacemacs.d` to `~/.config/spacemacs/`, which needs `XDG_CONFIG_HOME` set for GUI Emacs.
- Staying in `~`: `.zshrc` (moving it needs a `~/.zshenv`), `.editorconfig` (found by walking up), the repo's `.gitignore`/`.gitattributes`/`AGENTS.md`/`README.org`, `bin/`, `Library/`, and the folders other tools own (`.claude`, `.copilot`, `.gnupg`, `.ssh`).
