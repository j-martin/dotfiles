---
type: shell
---

- [x] make gp not ask to reword pr by default, make two distinct alias: 1. reword all commits since origin/HEAD. 2. reword a specific commit or HEAD if not specified
  - `gp` (`__git_push`) no longer offers to reword. `gcae` still rewords every commit since `origin/HEAD`, and the new `gcaec [commit]` (`_agent_enhance_commit`) rewords one, `HEAD` by default: an older commit gets an `amend!` commit squashed into it by a non interactive `git rebase --autosquash`, the root commit included, uncommitted changes kept aside. Both share `__agent_proposed_message` and `__agent_review_message` (`gum`: update, edit in git's editor, or skip).
