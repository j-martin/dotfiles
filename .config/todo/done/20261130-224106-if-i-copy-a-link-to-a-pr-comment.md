---
type: nailgun, clipboard
---

- [x] if I copy a link to a PR comment fetch the comment itself and allow to use it as metadata to generate a markdown quote (similar to selecting text and copying it)
  - A copied pull request URL linking to a comment (`#issuecomment-<id>`, `#discussion_r<id>`, `#r<id>` in the Files view, `#pullrequestreview-<id>`) also fetches the comment (`ClipComment`, tested): its kind, author, Markdown, file and line, or review state. The row shows `Comment by @author on <title> (repo#42)`, the preview the comment, ⌘M pastes a link to the comment and ⌘L `[Comment by @author on …](url)` then the comment quoted. Checked with a real comment of `nestoca/rfc#121`.
  - Also: the page of a copy is only kept for web pages (`http(s)`), not the file paths and folders editors and terminals give.
