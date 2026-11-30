---
type: nailgun
---

- [x] would it possible or feasible to convert an html table (or part of, from GSheet for example) in the clipboard to markdown?
  - Answer: yes, feasible, about 150 lines plus tests. Copying cells from Google Sheets (or Excel, Numbers) puts two formats on the clipboard: `public.html` (a `<table>`) and plain text as TSV. A table selected in a web page only has the HTML.
  - Options:
    1. TSV to Markdown: simplest, pure logic in `NailgunCore/Text/Markdown.swift`. Covers spreadsheets only, and loses links and bold.
    2. HTML to Markdown with Foundation's `XMLDocument` (`.documentTidyHTML`, works off the main thread): covers spreadsheets and web pages, keeps links, `|` escaped, line breaks in cells as `<br>`. Falls back to TSV when there is no HTML. Merged cells (`colspan`/`rowspan`) are filled with empty cells. Recommended.
  - Either way: a `clipboard.tableToMarkdown` action (hotkey in `hotkeys.yaml`, `nailgun action clipboard.tableToMarkdown`, and a menu bar entry) that replaces the clipboard with the table, first row as the header.
  - Built option 2: `MarkdownTable` in `NailgunCore/Text` (tested) converts the copied HTML table, else the tab-separated text, to Markdown. The `clipboard.tableToMarkdown` action replaces the clipboard with it: hyper+⇧C, `nailgun clipboard table-to-markdown`, and Convert Clipboard Table to Markdown in the menu bar.
- [x] Make it a generic paste as Markdown keybinding in the clipboard picker.
  - ⌘M in the clipboard picker pastes the highlighted text clip as Markdown. The history now keeps the HTML copied with a text (Google Docs, Sheets, web pages) as a file in `clipboard-html/`, like images, and `HTMLMarkdown` converts paragraphs, headings, emphasis, links, images, lists, quotes, code and tables, else tab-separated text as a table. hyper+⇧C (`clipboard.toMarkdown`, `nailgun clipboard to-markdown`, Convert Clipboard to Markdown in the menu bar) converts the current clipboard the same way.
- [x] The clipboard viewer should mark and group those as `Rich Text`, and state the type in the line below.
  - Clips copied with HTML are a `Rich Text` kind with its own tab, after `Text`. Each picker row starts its details with the clip's type (`Text`, `Rich Text`, `Image`, `Files`).
- [x] Show the ⌘M keyboard shortcut, and render the rich text as Markdown in the preview, saying so.
  - Rich Text rows say `⌘M pastes as Markdown` after their type, and their preview shows the converted Markdown under `Markdown preview, ⌘M pastes it`, cached per clip, for HTML up to 256 KB.
- [x] Show the ⌘O shortcut too.
  - Image rows say `⌘O opens in Preview` and Files rows `⌘O opens` after their type, like the ⌘M hint of Rich Text rows.
