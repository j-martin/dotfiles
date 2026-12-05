// @ts-check
// cmd-e (mod.open:jm-goto-recent): opens ../jm-goto on its Recent group, the panes the last focused first, on the
// previous one, then closes itself. `mod.open` takes no props, hence this mod.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, openOverlay, props } from "herdr";

export default class GotoRecent extends View {
  init() {
    if (checking()) {
      return;
    }
    openOverlay({
      mod: "jm-goto",
      kind: "popup",
      at: "top",
      offset: 40,
      width: 760,
      height: 0.8,
      props: { group: "Recent" },
    });
    closeOverlay(props().overlay);
  }

  render() {
    return div();
  }
}
