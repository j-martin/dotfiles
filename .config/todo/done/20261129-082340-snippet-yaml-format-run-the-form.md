---
type: nailgun, snippets
---

- [x] Snippet YAML format: run the formatter async on load.
  - Every load formats the snippet files like `nailgun snippets fmt` on a background queue (`SnippetFormatter.formatFiles`), logging each file rewritten; a rewritten file reloads the snippets once, then is left alone.
