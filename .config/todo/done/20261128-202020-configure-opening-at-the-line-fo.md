---
type: nailgun, editors
---

- [x] Configure opening at the line for GoLand.
  - The built-in `goland` editor passed `{path}:{line}`; it now passes `--line {line} --column {column} {path}`, the JetBrains launcher's options, dropped when unknown.
