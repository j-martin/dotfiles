// @ts-check
// Closes a pane, or its space when it is the space's last pane, then focuses the pane above it.

import { run, panes, spaces } from "herdr";
import { paneAbove } from "./above.js";

/**
 * Closes `pane`, or its space when it is the space's last pane, without Herdr's confirmation, focusing the pane
 * above it.
 * @param {import("herdr").PaneInfo} pane
 */
export const closePane = (pane) => {
  const space = spaces().find((s) => s.tabs.some((t) => t.id === pane.tab));
  if (space?.tabs.length === 1 && space.tabs[0].panes === 1) {
    run("space.close", { id: space.id, confirmed: true });
    return;
  }
  const above = paneAbove(pane, panes());
  run("pane.close", { pane: pane.pane });
  if (above) {
    run("pane.focus", { pane: above.pane });
  }
};
