---
type: nailgun, launcher
---

- [x] Clipboard: show a bigger thumbnail of pictures on the right if it's an image.
  - The picker gains a preview pane, shown for image clips.
  - [x] Do not show it in the picker; show it in an overlay on the right of the picker.
    - The highlighted image shows at its size, up to 480 points, in an overlay right of the picker; the overlay moves with the picker.
  - [x] The overlay should scale the image so it doesn't go past the right edge of the screen. Its vertical position should be adjusted so that the center of the image is in line with the center of the picker.
    - Retried: the image view's constraints resized the overlay to the image's full size, whatever frame it was given; its views are now sized by frame.
  - [x] Do the same for multiline text.
    - A multiline text clip shows in the overlay, wrapped to the room right of the picker and cut at 480 points high.
