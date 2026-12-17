// @ts-check

/**
 * Returns the zoomed pane to unzoom when focus leaves a pane or tab, or null when it did not move.
 * Herdr moves a tab's zoom to the newly focused pane when focus moves within that tab.
 * @param {{ tab: string, pane: string | null, zoomed: boolean } | null} previous
 * @param {{ tab: string, pane: string | null } | null} current
 * @param {{ tab: string, pane: string, zoomed: boolean }[]} panes
 * @returns {string | null}
 */
export const unzoomOnNavigation = (previous, current, panes) => {
  if (!previous?.tab || !previous.zoomed || !current?.tab) {
    return null;
  }
  if (previous.tab !== current.tab) {
    return panes.find((pane) => pane.tab === previous.tab && pane.zoomed)?.pane ?? null;
  }
  if (previous.pane && current.pane && previous.pane !== current.pane) {
    return panes.find((pane) => pane.tab === current.tab && pane.pane === current.pane && pane.zoomed)?.pane ?? null;
  }
  return null;
};
