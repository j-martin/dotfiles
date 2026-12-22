// @ts-check
// cmd-n (mod.open:jm-space-catchall): opens a new tab in the `catchall` space through `nailgun space open catchall`
// (else `nailgun-core space`), creating the `catchall` space and its Herdr space when missing.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, exec, notify, props } from "herdr";

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

export default class SpaceCatchall extends View {
  init(_props, cx) {
    if (checking()) {
      return;
    }
    cx.spawn(async () => {
      try {
        const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", "herdr", "open", "catchall"]);
        if (r.code !== 0) {
          notify({
            title: "New catchall tab",
            body: r.stderr.trim() || `space open catchall exited with ${r.code}`,
            level: "error",
          });
        }
      } catch (err) {
        notify({
          title: "New catchall tab",
          body: err instanceof Error ? err.message : String(err),
          level: "error",
        });
      } finally {
        const overlay = props()?.overlay;
        if (overlay != null) {
          closeOverlay(overlay);
        }
      }
    });
  }

  render() {
    return div();
  }
}
