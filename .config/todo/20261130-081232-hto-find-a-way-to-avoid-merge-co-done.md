---
type: shell
---

- [x] hto, find a way to avoid merge conflicts on the TODO.md when working with multiple machines. I am thinking of hashing the machine hostname and have distinct sections in the file OR having a file per machine. I don't think that will solve the issue. Maybe a directory and a file per task.
  - A file per task: `.config/TODO.md` became `.config/todo/`, with `<timestamp>-<slug>.md` files holding the `type` frontmatter and `- [ ] <task>`, the types in `types.yaml`. `hto` picks the type, asks the task and commits a new file, so two machines never edit the same lines. A done task is checked, summarized and renamed `-done.md`; feedback on it is a new `- [ ]` item in that file. The old `DONE.md` files stay as an archive.
