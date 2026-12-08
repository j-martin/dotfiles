---
type: nailgun, space/herdr
---

Remove the symlinking logic for git repos. Always use worktrees.

## Done

Spaces no longer create repo symlinks: every repo is added as a worktree.

- `space create`/`add`: `--symlink` is gone, `RepoRequest`, `RepoPicker.Row`, `RepoGroup.Member` and `RepoGroups.Expanded` lost their `kind`, and `WorktreeName.symlink` is removed. A repo group member's `kind: symlink` from older settings still parses but is ignored.
- `space create` from a dirty checkout: only "move the changes to the worktree" or "cancel"; "link the repo instead" is gone.
- `space swap` (`mss`) now only turns a symlinked repo of an older space into a worktree (worktree → symlink removed). Its menu entry is "Swap a Symlinked Repo to a Worktree…", jm-menu's "Swap symlink to worktree".
- `space run` (`hrun`) in a folder no space holds, "Add its repo to a space": adds a worktree and runs in the same subfolder of it.
- nailgun's Herdr agent pickers (new space, pick a space, a repo in no space) add `--repo <root> --type feat` instead of `--symlink`.
- jm-tidy's "new space" makes a space with a worktree of the terminal's repo (`--no-repos` outside a repo).
- Kept for existing spaces: sync reading symlinked repos, `space rm` only unlinking them (never deleting the checkout), `space move` and `space restore` recreating an existing link, the generated `AGENTS.md` lines about them, IDE project, `which`, and the `contexts/` symlinks.
- `~/AGENTS.md` Spaces section updated (`~/.claude/CLAUDE.md` links to it).
