---
# Change types `hto` offers, most common first, and the header of their section here.
types:
  shell: '# Shell'
  herdr: '# Herdr'
  emacs: '# Emacs'
  git: '# Git'
  nailgun: '# Nailgun'
  'nailgun, snippets': '## Snippets'
  'nailgun, clipboard': '## Clipboard'
  'nailgun, launcher': '## Launcher'
  'nailgun, picker': '## Picker'
  'nailgun, herdr': '## Herdr integration'
  'nailgun, editors': '## Editors'
  'nailgun, windows': '## Windows'
  'nailgun, hotkeys': '## Hotkeys'
  'nailgun, menu bar': '## Menu Bar'
---

# Git
- [ ] h sync, .config/herdr-app/layouts/jm-main.json is just too noisy, can we ignore a subset of the file and commit legit file changes. Review the git log on that file to identify the noisy parts. I am thinking of using jq to check what changed (could difft help?) and ignore the noisy part. . If it is just noise, stash the file before the pull/push and unstash it. Do you have a better idea?
