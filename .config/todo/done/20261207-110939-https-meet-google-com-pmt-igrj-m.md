---
type: nailgun, windows
---

https://meet.google.com/pmt-igrj-mwd?authuser=0&pli=1 tabs should always be moved to Google Meet, launch it if it is not running

## Done

The URL matched (`braveMeetUrlPrefixes`), and the logs show it moved at 11:20:24, right after nailgun restarted, with no Brave log at all from 10:55 while the media module kept saying "Brave or Now Playing still busy": a Brave Apple Event hung, blocking the serial `BrowserSupport.queue` shared with the other browser jobs, so `moveTabs` stayed `moving` and every title change only re-armed its debouncer.

- `BraveModule.moveTabs` runs on its own queue, each of its Apple Events times out after 10 seconds (`AppleScriptSource.withTimeout`, `AppsCommand.closeTabs(timeout:)`), and a failed run is retried after 5 seconds, 3 times in a row at most.
- `GoogleMeet.open` launches Google Chrome through Launch Services when it is not running (`GoogleMeetLinks.launch`): running its executable made Chrome a child of nailgun, killed by launchd when nailgun restarts.
