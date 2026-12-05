// @ts-check
// cmd-n (mod.open:jm-space-create): runs `msc` (`space create`) in a new tab of the shown space, which closes once
// the space is made and shown in its own Herdr space, or stays as a shell when `msc` fails or is cancelled.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, props, run } from "herdr";

export default class SpaceCreate extends View {
  init() {
    if (checking()) {
      return;
    }
    run("tab.new", { name: "new space", argv: ["/bin/zsh", "-ic", "msc && exit; exec zsh -i"] });
    closeOverlay(props().overlay);
  }

  render() {
    return div();
  }
}
