---
type: nailgun, snippets
---

if I start typing while an alert is showing, move the alert to the bottom. Or just away from the cursor. If we can't tell where the cursor is, move it to the bottom of the screen. 

## Done

While alerts show, `Alert` (`.nailgun/Sources/Nailgun/Automation/Alert.swift`) watches key presses (an `NSEvent` global monitor, removed once they are all closed): on the first typed key (no ⌘ or ⌃), it asks where the text cursor is (`Caret.point`, Accessibility on a background queue) and moves them to the bottom of the screen, stacked upward above the Dock, unless the cursor is in the lower half of the screen; an unknown cursor also sends them to the bottom. New alerts follow, and the next ones go back to the top once all are closed. The placement is `AlertLayout.bottomOrigins` and `AlertLayout.edge(awayFromCaretY:frame:)`, with tests. Built and installed.
