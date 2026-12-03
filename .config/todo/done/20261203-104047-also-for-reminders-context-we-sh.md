---
type: nailgun, clipboard
---

also for reminders context, we should get the branch, cwd, etc. from herdr when creating reminders

## Done

- `AppContexts` takes async providers (`register(bundleID:async:)`, `windowContext(of:completion:)`), so a provider asking Herdr does not block the main thread.
- `HerdrModule` registers one for `dev.herdr.app`: the focused pane's `<space> - <branch> - <tab> - <agent: summary>` as the title, then `Folder: <live cwd>` and `Branch: <branch>` as details.
- `reminders.add` uses it, so a reminder created from Herdr carries the pane, folder and branch in its notes.
- Pure parts in `HerdrFinder.findPaneMatch` and `HerdrFinder.paneContext`, with tests.
