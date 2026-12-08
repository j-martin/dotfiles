---
type: nailgun, hotkeys
---

I want a hotkey to make whichever current song on Apple Music playing be a favorite. Right now I have to switch to Apple Music, click on the little star on the title screen at the bottom of the screen, and it is annoying.

## Done

- New `audio.favorite` action favorites Music's current track in-process (`NSAppleScript` on the audio Apple Events queue, never launching Music) by setting its `favorited` property (`loved` before macOS 14), and shows an alert with the song and artist, or "Already a favorite".
- Hotkey: Hyper `f` (`hotkeys.yaml`). Menu bar: Favorite Current Song.
- The script and alert text live in `NailgunCore` (`MusicFavorite`) with tests.
