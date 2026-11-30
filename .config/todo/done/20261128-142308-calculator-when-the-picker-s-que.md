---
type: nailgun, launcher
---

- [x] Calculator: when the picker's query is arithmetic, the first row shows the result and Enter copies it to the clipboard, evaluated natively by macOS. It can live in the app switcher picker, like Alfred.
  - Both are the `launcher` action: apps, browser web apps and System Settings panes ranked by match then frecency (`~/.local/share/nailgun/launcher.json`), ⌘Enter reveals in Finder, ⌥Enter quits; the calculator has functions, pasted figures and `=` to continue from the result. It is parsed by nailgun rather than `NSExpression`, whose syntax errors would crash the daemon.
