// @ts-check
// cmd-alt-= (mod.open:jm-space-balance): opens jm-space as a 1x1 popup with props { balance: true }, which gives every
// pane of the focused tab the same size and closes itself, since mod.open can't pass props. Closes itself at once.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, openOverlay, props } from "herdr";

export default class SpaceBalance extends View {
  init() {
    if (!checking()) {
      openOverlay({ mod: "jm-space", props: { balance: true }, kind: "popup", width: 1, height: 1, frame: "none" });
    }
    const overlay = props()?.overlay;
    if (overlay != null) {
      closeOverlay(overlay);
    }
  }

  render() {
    return div();
  }
}
