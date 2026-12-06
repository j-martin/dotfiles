---
type: nailgun, clipboard
---

all groups/views should show the metadata (e.g. which app it came from)

## Done

The clipboard picker (every tab, grouped ones included), the snippet picker's `Clipboard` and `All` tabs and the `⌘⏎` copies picker already built their rows with `clipRow`. The views that didn't were the `⌘S` (space) and `⌘M` (paste as) follow-up pickers, whose rows showed only the clip's raw text. `clipRow`'s subtext is now a shared `clipMetadata` (kind, reference, when, app, page host, lines, copies) and its title a shared `clipTitle`. The follow-up pickers show `<title> · <metadata>` under each action, and the copies picker builds its subtext from the same helper, with the clip's icon.
