---
type: nailgun, clipboard
---

- [x] if from Brave, add code quote hotkey which adds a link to the selection and use triple back ticks to quote the code/selection
  - For a clip copied from a page (Brave or another browser): its copied HTML tells whether it is code (`HTMLCode.isMonospaced`: all its text in `<pre>`/`<code>`/... or under a monospaced `font-family`, as Chromium copies it). Then ⌘L pastes `[title](url)` and the clip in a ``` block (`ClipMarkdown.codeQuote`), its overlay saying `⌘L quotes as code with its page, it looks like code`; else the `>` quote as before. ⇧⌘L always quotes as code, shown in the shortcuts. A clip copied without HTML, e.g. with a Copy button, is never taken as code.
