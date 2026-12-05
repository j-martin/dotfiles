---
type: shell
---

create an alias that takes a command and copies the command and output to the clipboard as markdown. The command should start with `$ ....`. The whole thing should be using triple backticks

## Done

`pcr <command>` (`_clipboard_copy_run` in `functions/base`) runs the command, showing its output, then copies a markdown code block with `$ <command>` and its output (stderr included, colors stripped), and returns its exit code. A single quoted argument runs as shell code, so pipes work: `pcr 'ls | head'`.
