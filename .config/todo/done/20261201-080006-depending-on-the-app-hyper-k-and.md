---
type: nailgun, windows
---

- [x] depending on the app, hyper+k and hyper+shift+k (same with the  equiv) is not cycling thorugh the window size correctly.
  - Matching the window to a position rounded its frame up to tenths, so a window a few pixels off (sizes snapped to
    terminal cells, minimum widths, pushed back on screen) never matched, and every press went back to the first
    position. Right-side positions, like hyper+k, were hit most. `WindowGeometry.index` now uses the position the
    last press applied while the window keeps the frame the app gave it, else the position overlapping it most.
