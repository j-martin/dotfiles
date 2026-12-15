// @ts-check
// cmd-shift-a (mod.open:jm-space-adopt): opens jm-space with props { adopt: true }, which lists this machine's terminals
// outside the shown Herdr space and moves the one picked into it with `space adopt`, since mod.open can't pass props.
// Closes itself at once.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, openOverlay, props } from "herdr";

export default class SpaceAdopt extends View {
  init() {
    if (!checking()) {
      openOverlay({
        mod: "jm-space",
        props: { adopt: true },
        kind: "popup",
        at: "top",
        offset: 40,
        width: 760,
        height: 0.6,
      });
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
