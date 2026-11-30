---
type: nailgun, snippets
---

- [x] show if a snippet is private or not, add a mechanism to switch back and forth
  - The snippet pickers (snippets with tabs, emojis, and the snippets after the clips in the clipboard picker) start
    each snippet's subtext with `Public` or `Private` and, when it can move, `⌘P makes private` / `⌘P makes public`;
    the placeholders list ⌘P.
  - ⌘P moves the snippet to the file of the same name in the other directory (public: first of
    `snippets.directories`, private: the directory of `snippets.newSnippetsFile`), appended, or in a new file with
    the same group header, then removes it from its file, keeping the comments (`SnippetMover`, tested).
  - File snippets (`code/*.sh`) and generated snippets cannot be moved. Documented in `nailgun.yaml` and
    `snippets/AGENTS.md`.
