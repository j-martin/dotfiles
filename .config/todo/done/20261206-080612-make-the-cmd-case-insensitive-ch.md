---
type: herdr
---

make the cmd+; case insensitive, change the casing if it changed. e.g. I typed `imp`, but the match I was looking for was `IMPLEMENTATION_PLAN.md`

## Done

⌘; (`jm-complete`) matches the word before the cursor ignoring case, for screen words and folder entries (`completions`, `pathCompletions` in `words.js`). A completion in another case, e.g. `IMPLEMENTATION_PLAN.md` for `imp`, erases what was typed and types the completion, so the casing is changed. At the same depth, completions in the typed case come first. Tested in `words.test.js`, not tried by hand.
