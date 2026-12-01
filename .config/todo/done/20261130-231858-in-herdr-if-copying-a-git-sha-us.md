---
type: nailgun, clipboard
---

- [x] in herdr, if copying a git sha, use the cwd/git to infer metadata about the repo and give the option to paste a link
  - A SHA (7 to 40 hex digits) copied while Herdr is frontmost is looked up with `git` in the folder of its focused pane (`ClipboardEnricher.resolveCommit`): full SHA, subject, author, date, and the GitHub repository of `origin` (`ClipCommit`, tested). The row shows the subject and `owner/repo@abc1234 · author`, the Metadata overlay the commit, and ⌘M pastes `[subject (owner/repo@abc1234)](https://github.com/owner/repo/commit/<sha>)`. Checked live with a dotfiles commit.
