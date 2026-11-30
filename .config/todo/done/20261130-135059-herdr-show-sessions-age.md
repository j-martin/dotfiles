---
type: nailgun, herdr
---

- [x] herdr, show sessions age in the hyper+shift+i picker
  - Each agent row of the hyper+⇧I picker (`herdr.sendFileReference`) shows how long ago its Herdr terminal started, after its status, e.g. `claude t1h0  working  3h old  ~ / 4  ~/.config`, from Herdr's `created_ms` (`HerdrFinder.age`, tested).
