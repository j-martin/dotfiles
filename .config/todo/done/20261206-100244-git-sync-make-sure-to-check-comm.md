---
type: shell
---

git-sync, make sure to check commit messages for secrets, leaks, machine specific stuff, etc.

## Done

`git sync` (`~/bin/git-sync`) now feeds the messages of the unpushed commits to every leak check, as the added lines of a `COMMIT_MESSAGES` pseudo-file after the diff: gitleaks and both AI reviewers read them like the code. The AI prompt says so, and reports a new `machine` type: this machine's host name (`hostname -s`, given in the prompt), serial numbers, private IP and MAC addresses. Checked: the block lists the real unpushed messages, and gitleaks flags a GitHub token put in a message.
