// cmd-w (mod.open:jm-close-pane): closes the focused pane, or its space when it is the
// space's last pane, without Herdr's own confirmation, then focuses the pane above it (see `close.js`).
// Asks first, showing the pane's last lines, unless zsh is in the foreground or its props say { now: true }, as
// ../jm-close-pane-now opens it.

import { panes, spaces, focused, props } from "herdr";
import { Ask } from "./ask.js";
import { closePane } from "./close.js";

export default class ClosePane extends Ask {
  setup() {
    const paneId = focused()?.pane;
    const pane = paneId ? panes().find((p) => p.pane === paneId) : null;
    if (!pane) {
      this.title = "No pane to close";
      return;
    }
    const space = spaces().find((s) => s.tabs.some((t) => t.id === pane.tab));
    const last = space?.tabs.length === 1 && space.tabs[0].panes === 1;
    const close = () => closePane(pane);
    if (!pane.terminal || pane.program?.name === "zsh" || props()?.now) {
      this.close();
      close();
      return;
    }
    const name = pane.program?.name ?? pane.title;
    this.title = `Close "${name}"?`;
    this.detail = `${pane.status ? `It is ${pane.status}; closing` : "It is still running; closing"} the pane ends it.${last ? ` It is the last pane: the space "${space.name}" closes too.` : ""}`;
    this.ok = close;
    this.terminal = pane.terminal;
  }
}
