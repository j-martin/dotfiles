// @ts-check
// cmd-shift-w (mod.open:jm-close-pane-now): closes the focused pane (e.g. an agent), or its space when it is
// the space's last pane, without asking, then focuses the pane above it. Mods can't import each other, so this
// opens ../jm-close-pane, which cmd-w opens to ask first, with { now: true }, then closes itself.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, openOverlay, props } from "herdr";

export default class ClosePaneNow extends View {
  init() {
    if (checking()) {
      return;
    }
    openOverlay({ mod: "jm-close-pane", kind: "dialog", width: 400, height: 150, props: { now: true } });
    closeOverlay(props().overlay);
  }

  render() {
    return div();
  }
}
