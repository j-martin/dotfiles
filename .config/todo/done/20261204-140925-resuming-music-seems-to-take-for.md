---
type: nailgun, hotkeys
---

resuming music seems to take forever. can we just check what was playing before by storing the outcome of the mute and if it was just apple music, resume it immediately?

## Done

The play/pause key first paused everything (Music, then every Brave tab and the Now Playing session, up to 3s) before resuming when nothing was paused. Now, when the last pause paused only Music and the players watcher sees nothing playing (`MediaPlayback.resumesMusicAtOnce`), it resumes Music at once. Other cases keep the full pause check. Not tested with the key on this machine yet.
