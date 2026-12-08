---
type: nailgun, clipboard
---

The action in each group should be consistent. If I can do an action for GitHub, I should be able to do it in the main view. Same thing with Jira. Therefore, all the keyboard shortcuts need to be consistent across groups.

## Done

The key actions on clips now come from one table, `ClipKeyAction` (`NailgunCore/Clipboard/ClipKeyAction.swift`), keyed by what the clip holds and used by every view listing clips (the clipboard picker's tabs, the snippet picker's `All` and `Clipboard` tabs, and the ⌘⏎ copies picker), with the hints generated from it:

| Key | Action | Applies to |
| --- | --- | --- |
| ⏎ / ⌘1–9 | Paste | any clip |
| ⌘C | Copy | any clip |
| fn⌫ | Delete the clip | any clip (now also in the copies picker) |
| ⌘⏎ | Pick one of its copies | a pull request, Jira issue or Confluence page copied several times, now in every tab, not only the grouped ones |
| ⌘S | Space… (create, add task/PR/context, review, check out, scratch) | Jira issues, pull requests, URLs, text |
| ⌘M | Paste as… | links, rich text, tables, terminal text, quotes |
| ⌘O | Open (browser, Preview, default app) | URLs, Jira, PRs, commits, images, files |
| ⇧⌘C | Copy the paths | images, files |
| ⇧⌘S | Save as a snippet | any text clip, now also in the snippet picker and copies picker |
| ⇧⌘D | Delete all the secrets | a secret clip, in any tab, not only `Secrets` |

Snippet rows keep ⌘O (open its file) and ⌘P (make public/private). The copy count of an item is now counted over the whole history, so `N copies` shows in every tab.
