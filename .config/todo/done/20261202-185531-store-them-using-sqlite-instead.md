---
type: nailgun, clipboard
---

- [x] store them using sqlite instead of file. Migrate the current file to sqlite. Images should stay as files
  - The clipboard history is saved in `~/.local/share/nailgun/clipboard.sqlite` (`ClipboardDatabase`): a `clips` table with one row per entry, newest first, its `text`, `date` and `app` as columns for `sqlite3`, and the whole entry as JSON. Each save replaces the rows in one transaction, in the background.
  - On first read, `clipboard.yaml` is migrated into it and renamed `clipboard.yaml.migrated`; a configured `.yaml` path is read as the `.sqlite` next to it. Images and HTML stay files in `clipboard-images/` and `clipboard-html/`.
  - Migrated the 929 entries here.
  - Incident during the switch: editing `nailgun.yaml` before the rebuild let the running daemon reload it, write its YAML into `clipboard.sqlite` and delete the 9 images and 121 HTML files of the history as unused. No snapshot or Time Machine copy was reachable, so they are lost; every text entry was kept.
  - To prevent it from happening again, an unreadable history file now stops the saving and the file cleanup, with an error alert, instead of being replaced by an empty history.
