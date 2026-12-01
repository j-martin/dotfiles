---
type: nailgun, clipboard
---

- [x] if raw text (not rich text) show raw text not markdown. If there are some markdown rendering options, show each of them as overly below the raw version (with the matching keyboard shortcut). Have the same concept for Rich Text if there are other options (like CSV output)
  - The clipboard picker's preview now shows the clip as copied, titled with its kind (`Text`, `Rich Text`, `Pull Request`), and under it one overlay per way to paste it, titled with its shortcut: `⌘M pastes as Markdown` (rich text, tables) or `as Markdown link` (pull requests, page URLs), `⌘T pastes as CSV`, `⌘L quotes with its page`, then `Metadata`. The options come from `ClipOptions` (tested), cached per clip; the preview gets shorter so the stack fits the screen (`PreviewPlacement.stacked`).
