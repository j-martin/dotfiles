---
type: nailgun, hotkeys
synchronous: true
---

When I hold F3 to do the voice over or the voice the speech to text from granola, make sure that whatever is playing stops. I'm not sure if we can intercept the F3 and then send it back to whichever app that depends on it. let me know if that's possible. 

## Done

Possible without catching F3: `MediaController.pauseWhileHeld` (`.nailgun/Sources/Nailgun/Modules/Audio/MediaController.swift`) adds a listen-only event tap, so Granola still gets the key. A key of `audioPauseWhileHeldKeys` (`nailgun.yaml`, default `[99]`, F3; 160 is the Mission Control key) going down runs `pauseAll`; its release resumes what that pause paused (`MediaPlayback.resumeChoice`), also when released before the pause is done. Key repeats are ignored. Tested by the user: paused while held, resumed on release.
