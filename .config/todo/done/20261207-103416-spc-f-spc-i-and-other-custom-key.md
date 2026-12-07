---
type: emacs
---

<spc>+f <spc>+i and other custom key bindings should be nailgun space aware.

## Done

New `** Spaces` section in `~/.spacemacs.d/configuration.org`: the space holding a folder comes from `nailgun space holding` and its repos from `nailgun space which <root> --json`, cached for 60 s (`jm/space-cache-clear` forgets them); each call takes ~15 ms and only runs when a command is used, never on a keystroke or hook.

- `SPC f i` / `SPC o i` / `SPC p i` (`jm/open-herdr`): in a space, `nailgun space open <space> <folder>` (asynchronous) opens a shell tab in the folder in the space's Herdr space, opening that Herdr space when missing; outside spaces, the previous Herdr folder matching.
- `SPC p f` / `H-o` (`jm/space-find-file`): helm over the `git ls-files` of every repo of the space (shown as `<repo>/<file>`).
- `SPC /` / `SPC s p` (`jm/space-search`), `SPC *` / `SPC s P` (`jm/space-search-region-or-symbol`): `spacemacs/helm-files-do-rg` from the space root with the repo folders as `rg` targets (so symlinked repos are followed, `contexts/` left out).
- Those scope to the space when it has several repos, or at the space root; in a single-repo space, inside the repo, they stay the projectile ones.
- `H-g` / `SPC g s` (`jm/magit-status-or-dotfiles`, `jm/magit-status`): at a space root (outside its repos), asks which repo of the space (directly when only one), instead of the dotfiles status.
- `jm/dotfiles-file-p` no longer counts `~/src/spaces/` as dotfiles.
