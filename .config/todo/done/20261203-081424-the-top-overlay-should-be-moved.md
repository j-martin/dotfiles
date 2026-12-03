---
type: nailgun, clipboard
---

- [x] the top overlay should be moved on the side, but on top. If we have two, the second ovelay may duplicate the same data. If so do not show the second one.
  - The header overlay (a clip's `Copied text`) moved from above the picker to the top of the overlays beside it, above the preview and the details (`PreviewPlacement.stacked(header:)`). An overlay whose text repeats the one of an overlay above it is not shown (`PreviewPlacement.shown`), e.g. the preview of a multiline text clip repeating its copied text.
