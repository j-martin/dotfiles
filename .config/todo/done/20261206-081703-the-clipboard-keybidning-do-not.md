---
type: nailgun, clipboard
---

the clipboard keybindings do not all make sense now with the new space support, review them and ask what to do with them

## Done

The clipboard picker's keys were regrouped, each with its hint always shown:

- `⌘S` opens a space picker: create the Jira issue's space, add the issue to a space, add the pull request to a space, make its review space, check it out in a space, add the page to a space's contexts, or start a scratch space with the text as the prompt (`space scratch`, its title asked).
- `⌘M` opens a paste picker with every paste variant: Markdown link, Markdown, code block, quote, quote as code, unwrapped and CSV. It replaces `⌘L`, `⇧⌘L`, `⌘U` and `⌘T`. The picker shows even when only one variant applies.
- `⌘O` opens and `⇧⌘C` copies the paths, as before; saving as a snippet moves to `⇧⌘S`.
- The previews under a clip list the same variants as `⌘M`.
- `~/.config/AGENTS.md` now says picker key actions always show their hints. `~/AGENTS.md` lists `space scratch`.
