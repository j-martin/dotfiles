---
type: nailgun, space/herdr
---

If in a repo and a branch, `n s create` should ask if we want to create a new space from the current repo and branch.

## Done

`space create` (`n s create`, `msc`) run in a checkout on a branch other than its repo's default one (from `origin/HEAD`, else `main`/`master`), without repos given, a PR URL, or being in the spaces folder, asks whether to create the space from that repo and branch. Yes: the name is asked, offered from the branch (`feat/plt-12/fix-login` offers `PLT-12 fix login`), the checkout is detached and the space gets a worktree on that very branch (`RepoRequest.branch`). Uncommitted changes are asked about first: move them along (stash, then pop in the worktree), link the repo instead (the branch stays checked out there), or cancel. A failed create puts the checkout back on its branch with its changes. `--from <folder>` does it without asking; `--from-checkout` picks among the clones on a non-default branch, which is what the new Spaces menu / hyper + x command, Create a Space from a Checkout…, runs (the menu runs from `~`, so it cannot use the current folder). Logic in `MinigunCore/Spaces/SpaceFromCheckout.swift`, tested in `SpaceFromCheckoutTests`.
