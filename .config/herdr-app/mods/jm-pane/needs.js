// @ts-check
// The tabs left as "Needs you": a terminal's `jm.needs` label (`space needs`); no Herdr imports, so node can test it.
// A mod cannot import from another mod's folder: jm-tabs, jm-spaces and jm-pane each keep this same file.

/**
 * @typedef {{ address: string, parent?: string | null, labels?: Record<string, string> | null }} Terminal
 * @typedef {{ terminal: string | null, tab: string }} Pane
 */

/** The label `space needs` sets, its value the note. */
export const NEEDS = "jm.needs";

/**
 * The note of each tab one of its terminals marks, by tab id: the notes of its marked terminals joined with " · ",
 * empty when none has one. A terminal belongs to its pane's tab, else to its `herdr.tab` label's, else to its parent's
 * (a sub-agent has no pane).
 * @param {Terminal[]} terminals
 * @param {Pane[]} panes
 * @returns {Map<string, string>}
 */
export const tabNeeds = (terminals, panes) => {
  const paneTab = new Map(panes.filter((p) => p.terminal).map((p) => [p.terminal, p.tab]));
  const byAddress = new Map(terminals.map((t) => [t.address, t]));
  /**
   * @param {Terminal | undefined} t
   * @param {Set<string>} seen
   * @returns {string | null}
   */
  const tabOf = (t, seen) => {
    if (!t || seen.has(t.address)) {
      return null;
    }
    seen.add(t.address);
    const tab = paneTab.get(t.address);
    if (tab) {
      return tab;
    }
    const label = t.labels?.["herdr.tab"];
    if (label) {
      // Labels omit the machine prefix that a remote terminal's address and its tab id carry.
      const slash = t.address.lastIndexOf("/");
      return slash < 0 ? label : `${t.address.slice(0, slash)}/${label}`;
    }
    return t.parent ? tabOf(byAddress.get(t.parent), seen) : null;
  };
  /** @type {Map<string, string[]>} */
  const notes = new Map();
  for (const t of terminals) {
    const note = t.labels?.[NEEDS];
    if (typeof note !== "string") {
      continue;
    }
    const tab = tabOf(t, new Set());
    if (tab) {
      notes.set(tab, [...(notes.get(tab) ?? []), note.trim()]);
    }
  }
  return new Map([...notes].map(([tab, list]) => [tab, [...new Set(list.filter(Boolean))].join(" · ")]));
};
