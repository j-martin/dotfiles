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
- [ ] herdr, is there a way to add a badge with the machine name on each pane?
- [ ] herdr, jm-move is broken if a remote machine is unreachable. It should just ignore those.
- [ ] Move the _ssh_allow_password and rollback out of .setup/setup and into .config/shell

# Herdr
- [ ] can the agent view make it clear which machine it is on? Same thing about the pane idea.
- [ ] on this machine, the zoom styling works, but not on my other machines.

# Git
- [ ] hsync should reset the home status async check

# Shell
- [ ] sshr should open the session in the background. I do not need to have a live shell running. Check if the sessions is already running before trying to connect. Prompt to restart it if there is one.
- [ ] hto should ignore push hooks
- [ ] hto merge the nailgun todos in this file.
- [ ] add alias `ho` for hostname

# Nailgun

## Clipboard
- [ ] clipboard should also search snippets. The clipboard should take priority.
