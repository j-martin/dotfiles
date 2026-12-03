// @ts-check
// Which pane gets the focus once one closes, without Herdr, so `node --test` can check it.

/**
 * The pane focus goes to once `pane` closes: the one before it in its tab, the one above in a stacked tab, else
 * the one after it, null when it is alone.
 * @template {{ pane: string, tab: string }} P
 * @param {P} pane
 * @param {P[]} all
 * @returns {P | null}
 */
export const paneAbove = (pane, all) => {
  const tab = all.filter((p) => p.tab === pane.tab);
  const at = tab.findIndex((p) => p.pane === pane.pane);
  return at < 0 ? null : (tab[at - 1] ?? tab[at + 1] ?? null);
};
