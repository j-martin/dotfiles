// @ts-check
// The notes on panes, tabs and spaces: a terminal's `jm.note.pane`, `jm.note.tab` and `jm.note.space` labels
// (`space note`); no Herdr imports, so node can test it.
// A mod cannot import from another mod's folder: jm-tabs, jm-spaces, jm-pane, jm-note and jm-side keep this same file.

/**
 * @typedef {{ address: string, parent?: string | null, labels?: Record<string, string> | null }} Terminal
 * @typedef {{ pane: string, terminal: string | null, tab: string, name?: string | null, title?: string }} Pane
 * @typedef {{ id: string, tabs?: { id: string, name?: string }[] | null }} Space
 * @typedef {{ pane: Map<string, number>, tab: Map<string, number>, space: Map<string, number> }} Times
 * @typedef {{ pane: Map<string, string>, tab: Map<string, string>, space: Map<string, string>, at: Times }} Notes
 * @typedef {{ scope: Scope, id: string, label: string, note: string, at: number | null }} Block
 * @typedef {"pane" | "tab" | "space"} Scope
 */

/** The blue notes are shown in: a fixed one, since a theme's blue (`ansi4`) can be any color, even gray. */
export const NOTE_BLUE = "#3b82f6";

/** What a note can be on, in the order the note editor offers them. */
export const SCOPES = /** @type {const} */ (["pane", "tab", "space"]);

/**
 * The label `space note --scope <scope>` sets, its value the note.
 * @param {Scope} scope
 * @returns {string}
 */
export const noteLabel = (scope) => `jm.note.${scope}`;

/**
 * The notes of the panes, tabs and spaces their terminals' labels give, by pane, tab and space id: the notes of a
 * tab's or a space's labeled terminals joined with " · ", empty ones dropped; in `at`, when each was last put (ms
 * since the epoch, from `<label>.at`), for those that say. A terminal belongs to its pane's tab,
 * else to its `herdr.tab` label's, else to its parent's (a sub-agent has no pane); a tab to the space listing it.
 * @param {Terminal[]} terminals
 * @param {Pane[]} panes
 * @param {Space[]} spaces
 * @returns {Notes}
 */
export const notesOf = (terminals, panes, spaces) => {
  const paneOf = new Map(panes.filter((p) => p.terminal).map((p) => [p.terminal, p]));
  const spaceOf = new Map(spaces.flatMap((s) => (s.tabs ?? []).map((tab) => [tab.id, s.id])));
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
    const pane = paneOf.get(t.address);
    if (pane) {
      return pane.tab;
    }
    const label = t.labels?.["herdr.tab"];
    if (label) {
      // Labels omit the machine prefix that a remote terminal's address and its tab id carry.
      const slash = t.address.lastIndexOf("/");
      return slash < 0 ? label : `${t.address.slice(0, slash)}/${label}`;
    }
    return t.parent ? tabOf(byAddress.get(t.parent), seen) : null;
  };
  /** @type {Record<Scope, Map<string, string[]>>} */
  const found = { pane: new Map(), tab: new Map(), space: new Map() };
  /** @type {Times} */
  const at = { pane: new Map(), tab: new Map(), space: new Map() };
  for (const t of terminals) {
    for (const scope of SCOPES) {
      const note = t.labels?.[noteLabel(scope)]?.trim();
      if (!note) {
        continue;
      }
      const tab = tabOf(t, new Set());
      const id = scope === "pane" ? paneOf.get(t.address)?.pane : scope === "tab" ? tab : tab && spaceOf.get(tab);
      if (id) {
        found[scope].set(id, [...(found[scope].get(id) ?? []), note]);
        const when = Date.parse(t.labels?.[`${noteLabel(scope)}.at`] ?? "");
        if (!Number.isNaN(when)) {
          at[scope].set(id, Math.max(when, at[scope].get(id) ?? 0));
        }
      }
    }
  }
  /** @param {Map<string, string[]>} map */
  const joined = (map) => new Map([...map].map(([id, list]) => [id, [...new Set(list)].join(" · ")]));
  return { pane: joined(found.pane), tab: joined(found.tab), space: joined(found.space), at };
};

/** How many words of a note show where it sits beside a name. */
export const NOTE_WORDS = 4;

/**
 * The first few words of a note's first line, with "…" when it has more, for where it sits beside a name.
 * @param {string} note
 * @returns {string}
 */
export const shortNote = (note) => {
  const words = note.trim().split(/\s+/);
  const line = note.trim().split("\n")[0].trim().split(/\s+/);
  const shown = line.slice(0, NOTE_WORDS);
  return shown.length < words.length ? `${shown.join(" ")} …` : shown.join(" ");
};

/**
 * The notes of `scope` `id` and of what it holds, in blocks: its own first, then, for a space, each of its tabs' and
 * that tab's panes', and for a tab, its panes'; a note bubbles up to what holds it.
 * @param {Notes} notes
 * @param {Scope} scope
 * @param {string} id
 * @param {Pane[]} panes
 * @param {Space[]} spaces
 * @returns {Block[]}
 */
export const noteBlocks = (notes, scope, id, panes, spaces) => {
  /** @type {Block[]} */
  const blocks = [];
  const add = (/** @type {Scope} */ s, /** @type {string} */ key, /** @type {string} */ label) => {
    const note = notes[s].get(key);
    if (note) {
      blocks.push({ scope: s, id: key, label, note, at: notes.at?.[s].get(key) ?? null });
    }
  };
  const tabPanes = (/** @type {string} */ tab) => {
    for (const p of panes.filter((pane) => pane.tab === tab)) {
      add("pane", p.pane, `Pane "${p.name || p.title || p.pane}"`);
    }
  };
  if (scope === "pane") {
    add("pane", id, "Pane");
  } else if (scope === "tab") {
    add("tab", id, "Tab");
    tabPanes(id);
  } else {
    add("space", id, "Space");
    for (const tab of spaces.find((s) => s.id === id)?.tabs ?? []) {
      add("tab", tab.id, `Tab "${tab.name ?? tab.id}"`);
      tabPanes(tab.id);
    }
  }
  return blocks;
};

/**
 * What shows beside a name for `blocks`: the first one's first words, and "+N" for the N others.
 * @param {Block[]} blocks
 * @returns {string}
 */
export const blocksShort = (blocks) =>
  blocks.length ? `${shortNote(blocks[0].note)}${blocks.length > 1 ? ` +${blocks.length - 1}` : ""}` : "";

/**
 * How long ago `at` (ms since the epoch) was, at `now`: "just now", "5m ago", "3h ago", "2d ago".
 * @param {number} at
 * @param {number} now
 * @returns {string}
 */
export const ago = (at, now) => {
  const minutes = Math.floor((now - at) / 60000);
  if (minutes < 1) {
    return "just now";
  }
  if (minutes < 60) {
    return `${minutes}m ago`;
  }
  const hours = Math.floor(minutes / 60);
  return hours < 24 ? `${hours}h ago` : `${Math.floor(hours / 24)}d ago`;
};

/**
 * The line under a note saying when it was last updated ("Updated 3h ago"), "" when unknown.
 * @param {number | null} at
 * @param {number} now
 * @returns {string}
 */
export const updatedLine = (at, now) => (at ? `Updated ${ago(at, now)}` : "");

/**
 * What hovering `blocks` shows: each block's label and note, then when it was last updated, a blank line between them.
 * @param {Block[]} blocks
 * @param {number} [now]
 * @returns {string}
 */
export const blocksText = (blocks, now = Date.now()) =>
  blocks.map((b) => [`${b.label}: ${b.note}`, updatedLine(b.at, now)].filter(Boolean).join("\n")).join("\n\n");
