---
type: nailgun, clipboard
synchronous: true
---

- [x] Instead of Brave custom hotkey cmd+ctrl+c which roughly does that. add the ability store extra metadata when things are copied from the clipboard.


That would allow us to have other clipbard viewer hotkeys to create markdown like this:

```
[<page title>](<url>)

> <copied text>
> <more copied text>
```

There would be more added in the future.
  - A text copied in a browser keeps the page it was copied from (`ClipSource`: title and URL, from the app context providers), URLs copied from the address bar included. ⌘L in the clipboard picker pastes `[<page title>](<url>)` then the text quoted, its rich text as Markdown; ⌘M on a page URL pastes `[<page title>](<url>)`. Clips with a page or pull request show it in a `Metadata` overlay under the preview.
  - The same text copied from another page no longer replaces the earlier copy: an older copy is dropped only once the new one has the same page and pull request. What ⌘M, ⌘L and ⌘T paste is not recorded.
  - Also: ⌘T pastes a table clip as CSV (`CSVTable`), and Markdown tables are pretty-printed, columns aligned.
