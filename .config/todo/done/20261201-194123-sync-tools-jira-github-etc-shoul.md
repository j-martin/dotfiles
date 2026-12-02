---
type: nailgun
---

- [x] sync tools (jira, github), etc. should automatically add their URLs to the clipboard without modifying the current corrent of the cliboard (the last entry)
  - `nailgun sync jira` and `nailgun sync github-reviews` take `-clipboard`, which the schedule passes: they print a `clipboard-url<TAB>url<TAB>title` line per matching issue or pull request. The schedule takes those lines out of the logged output (`ScheduleOutput.links`) and adds each URL not already in the clipboard history below its latest entry, so the clipboard and ⌘V are left alone and the entries already there do not move every 5 minutes (`ClipboardMonitor.recordBelowLatestIfMissing`). They are then looked up like copied ones: pull requests, and Jira issues once `jiraClipboard` is set.
  - Checked live: after the restart's syncs, the 5 pull requests and 17 Jira issues were in the history below the unchanged latest entry.
