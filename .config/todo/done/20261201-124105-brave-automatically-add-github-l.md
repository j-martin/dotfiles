---
type: nailgun, clipboard
---

- [x] brave, automatically add github links to clipboard. They should not overwrite the top entry (if you press cmd+v), but should be inserted after (well, before) it. Use the window watcher for that.
  - Brave's `WindowWatcher` also starts a 1 second debounce, then `BraveModule.recordActiveTabLink` reads the active tab and adds its URL to the clipboard history with `ClipboardMonitor.recordBelowLatest` (`ClipboardHistory.recordBelowLatest`): second, below the latest entry, the pasteboard and ⌘V untouched, no alert, older duplicates removed, nothing when the latest entry is the same URL.
  - Only URLs starting with one of `braveClipboardUrlPrefixes` (`nailgun.yaml`, default `["https://github.com/"]`), once per visit (`TabLinks`): title changes of other tabs, e.g. Slack, do not add the active tab again.
  - The clip keeps the tab as its page and is enriched like a copy (pull request, comment); `ClipboardEnricher` no longer replaces a known page with the focused window's. Skipped while clipboard recording is paused.
