// @ts-check
// What jm-note's notes are on; no Herdr imports, so node can test it.

/**
 * @typedef {import("./notes.js").Scope} Scope
 * @typedef {{ pane: string, terminal: string | null, tab: string, focused?: boolean }} Pane
 * @typedef {{ id: string, tabs?: { id: string, active?: boolean }[] | null }} Space
 * @typedef {{ pane?: string | null, tab?: string | null, space?: string | null }} Asked
 * @typedef {{ pane: string | null, tab: string | null, space: string | null, terminal: Record<Scope, string | null> }} Targets
 */

/**
 * The pane, tab and space a note can go on, from the one asked for (a pane, else a tab, else a space), each with the
 * terminal `space note` labels for it: the pane's own, else a terminal of the tab or of the space, the focused pane's
 * first. A tab or a space alone stands for its focused pane, else its first; a space for its active tab, else its first.
 * @param {Asked} asked
 * @param {Pane[]} panes
 * @param {Space[]} spaces
 * @returns {Targets}
 */
export const targets = (asked, panes, spaces) => {
  const spaceOfTab = (/** @type {string | null} */ tab) =>
    spaces.find((s) => (s.tabs ?? []).some((t) => t.id === tab))?.id ?? null;
  const best = (/** @type {Pane[]} */ list) =>
    list.find((p) => p.focused && p.terminal) ?? list.find((p) => p.terminal);
  let pane = panes.find((p) => p.pane === asked.pane) ?? null;
  let tab = pane?.tab ?? asked.tab ?? null;
  let space = asked.space ?? spaceOfTab(tab);
  if (!tab && space) {
    const tabs = spaces.find((s) => s.id === space)?.tabs ?? [];
    tab = (tabs.find((t) => t.active) ?? tabs[0])?.id ?? null;
  }
  if (!space) {
    space = spaceOfTab(tab);
  }
  if (!pane && !asked.pane) {
    pane = best(panes.filter((p) => p.tab === tab)) ?? null;
  }
  const spaceTabs = new Set((spaces.find((s) => s.id === space)?.tabs ?? []).map((t) => t.id));
  return {
    pane: pane?.pane ?? null,
    tab,
    space,
    terminal: {
      pane: pane?.terminal ?? null,
      tab: best(panes.filter((p) => p.tab === tab))?.terminal ?? null,
      space:
        best(panes.filter((p) => p.tab === tab))?.terminal ??
        best(panes.filter((p) => spaceTabs.has(p.tab)))?.terminal ??
        null,
    },
  };
};
