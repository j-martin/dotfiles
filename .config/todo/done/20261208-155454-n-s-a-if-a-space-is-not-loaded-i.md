---
type: nailgun, space/herdr
---

n s a, If a space is not loaded in a header, ask what to do. For example, we may want to open it or delete the space itself.

## Done

`space arrange` (`n s a`, and the Spaces menu's Arrange Herdr After the Spaces through `--prompts json`) no longer opens a Herdr space for every space without one: for each dated one it asks through `Prompter` (the terminal picker, else nailgun's) to Open it in Herdr, Remove the space (`space rm` flow, archiving it), Skip it, Open it and every remaining one, or Skip it and every remaining one; Esc skips the rest. Undated spaces (`catchall`, `dotfiles`) still open without asking. `--dry-run` only reports (`Would ask what to do with …`), `--open-missing` keeps the old behaviour for callers that cannot prompt. The pure logic is `SpaceArrange.decide`, tested in `SpaceArrangeDecideTests`.
