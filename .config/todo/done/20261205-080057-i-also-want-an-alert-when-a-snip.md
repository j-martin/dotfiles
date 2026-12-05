---
type: nailgun
---

I also want an alert when a snippet is triggered. It needs to say which trigger was done. Log that. Let's use sqlite for logs. 

## Done

An expanded snippet shows an alert naming the trigger and the snippet, and logs its trigger, group and file under the `snippets` logger, never its text (`SnippetMatcher.expandedAlert`/`expandedLog`, commit `c8fde0e4`).

Every nailgun log is now SQLite, as decided: `~/Library/Logs/nailgun/logs.sqlite` (`LogDatabase`, `.nailgun/Sources/NailgunCore/Logs/LogDatabase.swift`, WAL mode), a `logs` table with `timestamp`, `level`, `logger`, `message` columns to query with `sqlite3` and the whole entry as JSON in `entry`. `Log.write` and `StructuredLog` (the activity events) write to it; its first use imported the 6218 entries of `logs.jsonl`, renamed `logs.jsonl.migrated`. Show Logs… reads `.sqlite` logs (following its WAL) as well as JSON Lines files (`logFiles` now defaults to the SQLite one), `activity-hours` reads both formats, and the new `nailgun logs [--lines n] [--follow]` prints JSON lines, used by `ngl`. Tests in `LogDatabaseTests`. Built and installed: checked `nailgun logs`, the row count and `activity-hours`; the Show Logs… window was not opened.
