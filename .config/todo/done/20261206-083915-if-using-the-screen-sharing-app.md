---
type: nailgun, hotkeys
---

if using the `Screen Sharing` app, pass all hyper directly to the app. in other word, if I press hyper+whatever I want the remote machine to get them.

I want an exception for a hyper+key to effectively move out of screensharing. Once out the regular host hyperkey will work as normal. Suggest the key.

## Done

Suggested and used key: hyper + Escape (it is free, and Escape reads as "leave").

- `hotkeys.yaml` has a `passThrough` section: `apps` (bundle identifiers, `com.apple.ScreenSharing`) and `release` (hyper + `escape` by default). Removing the section turns the feature off.
- While a pass through app is frontmost, `Automation` unregisters every hyper Carbon hotkey (global ones, app ones and mode triggers, anything holding cmd+alt+ctrl, with or without shift), so the app (the remote Mac) gets them. Non-hyper hotkeys such as ⌘Space stay. It registers only the release chord, which activates the app that was frontmost before (the Finder when that one quit). Activating any other app, by the release chord, ⌘Tab or a click, puts every hotkey back. An alert says when it starts.
- Fallback: if Screen Sharing grabs the global hotkeys while frontmost (remote desktop apps can), the key monitor's listen-only event tap sees hyper + Escape and releases after 0.2 s when the hotkey did not fire. In that case the remote Mac also gets that one hyper + Escape.
- `HotkeyConfig` tests cover parsing, defaults, an unknown release key and `isHyper`.
