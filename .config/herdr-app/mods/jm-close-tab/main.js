// Opened as a dialog by mod.open:jm-close-tab (unbound; cmd-shift-w closes the pane without asking)
// asks before closing the shown tab, showing the last lines of its focused pane.
// cmd-w closes a pane (or its space) in ../jm-close-pane.

import { focused, run, spaces } from "herdr";
import { Ask } from "./ask.js";

export default class CloseTab extends Ask {
  setup() {
    const space = spaces().find((s) => s.active);
    const tab = space?.tabs.find((t) => t.active);
    if (!tab) {
      this.title = "No tab to close";
      return;
    }
    this.title = `Close tab "${tab.name}"?`;
    this.detail =
      space.tabs.length === 1
        ? `It is the last tab: the space "${space.name}" closes too.`
        : `Its ${tab.panes} pane(s) and their programs end.`;
    this.ok = () => run("tab.close", { id: tab.id, confirmed: true });
    this.terminal = focused()?.terminal ?? null;
  }
}
