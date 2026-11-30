---
type: nailgun, snippets
---

- [x] Remove `snippets convert`.
  - `nailgun snippets convert` is gone; snippet files are written as YAML, and `snippets fmt` formats them.

  - [x] Quick-save should list groups/files in `~/.private/snippets/`.
    - It only listed list files; group files with a `name` and a `snippets` list, e.g. `nesto.yaml` and `personal.yaml`, are now listed too, the snippet added to their list and the file formatted as `snippets fmt` does, comments kept.
    - [x] We do not need the `new.yaml` default if it doesn't exist.
      - `newSnippetsFile` is listed first only when it exists; it still names the directory listed and where new groups are created.
