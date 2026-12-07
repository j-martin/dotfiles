---
type: nailgun, space
---

if running git commands in a space, show the output for all repos in the space. Show a warning though

## Done

New `space git <args>` (`nailgun space git` / `minigun space git`, `SpaceGitEach`): runs git in each repo of the space holding the current folder, each output under a `==> <repo>` header, after a yellow warning on stderr naming the command and the repo count; it exits with a failing repo's status. The shell's `git` (`_git_or_home`, the non-agent wrapper) delegates to it when `_space_folder_outside_repo` finds a `space.yaml` between the current folder and the top of its git repo: at a space root, which `~/.git` otherwise made run against the dotfiles repo. Inside a repo of the space, plain git as before. `~/AGENTS.md` Spaces section updated.
