// @ts-check
// The notes on panes, tabs and spaces: a terminal's `jm.note.pane`, `jm.note.tab` and `jm.note.space` labels
// (`space note`); no Herdr imports, so node can test it.
// A mod cannot import from another mod's folder: jm-tabs, jm-spaces, jm-pane, jm-note, jm-notes and jm-side keep this
// same file.

/**
 * @typedef {{ address: string, parent?: string | null, labels?: Record<string, string> | null }} Terminal
 * @typedef {{ pane: string, terminal: string | null, tab: string, name?: string | null, title?: string }} Pane
 * @typedef {{ id: string, name?: string, tabs?: { id: string, name?: string }[] | null }} Space
 * @typedef {{ pane: Map<string, number>, tab: Map<string, number>, space: Map<string, number> }} Times
 * @typedef {{ pane: Map<string, string>, tab: Map<string, string>, space: Map<string, string>, at: Times }} Notes
 * @typedef {{ scope: Scope, id: string, label: string, note: string, at: number | null }} Block
 * @typedef {{ scope: Scope, terminal: string, where: { pane: string | null, tab: string | null, space: string | null }, place: string, note: string, at: number | null }} Entry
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
  /** @type {Record<Scope, Map<string, string[]>>} */
  const found = { pane: new Map(), tab: new Map(), space: new Map() };
  /** @type {Times} */
  const at = { pane: new Map(), tab: new Map(), space: new Map() };
  for (const entry of noteList(terminals, panes, spaces)) {
    const id = entry.where[entry.scope];
    if (id) {
      found[entry.scope].set(id, [...(found[entry.scope].get(id) ?? []), entry.note]);
      if (entry.at !== null) {
        at[entry.scope].set(id, Math.max(entry.at, at[entry.scope].get(id) ?? 0));
      }
    }
  }
  /** @param {Map<string, string[]>} map */
  const joined = (map) => new Map([...map].map(([id, list]) => [id, [...new Set(list)].join(" · ")]));
  return { pane: joined(found.pane), tab: joined(found.tab), space: joined(found.space), at };
};

/**
 * Every note of the terminals' labels, one per terminal and scope, with the pane, tab and space its terminal is in
 * (`where`, each null when unknown) and `place`, their names (e.g. `dotfiles › review › claude`); listed space by
 * space and tab by tab as `spaces` orders them, then the unplaced ones. A terminal belongs to its pane's tab, else to
 * its `herdr.tab` label's, else to its parent's (a sub-agent has no pane); a tab to the space listing it.
 * @param {Terminal[]} terminals
 * @param {Pane[]} panes
 * @param {Space[]} spaces
 * @returns {Entry[]}
 */
export const noteList = (terminals, panes, spaces) => {
  const paneOf = new Map(panes.filter((p) => p.terminal).map((p) => [p.terminal, p]));
  const tabs = spaces.flatMap((s) => (s.tabs ?? []).map((tab) => ({ space: s, tab })));
  const tabAt = new Map(tabs.map((t, i) => [t.tab.id, { ...t, order: i }]));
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
  /** @type {(Entry & { order: number })[]} */
  const found = [];
  for (const t of terminals) {
    for (const scope of SCOPES) {
      const note = t.labels?.[noteLabel(scope)]?.trim();
      if (!note) {
        continue;
      }
      const pane = paneOf.get(t.address) ?? null;
      const tab = tabOf(t, new Set());
      const at = tab ? tabAt.get(tab) : undefined;
      const where = { pane: pane?.pane ?? null, tab, space: at?.space.id ?? null };
      const names = {
        space: at ? (at.space.name ?? at.space.id) : null,
        tab: at ? (at.tab.name ?? at.tab.id) : tab,
        pane: pane ? pane.name || pane.title || pane.pane : null,
      };
      const parts =
        scope === "space"
          ? [names.space]
          : scope === "tab"
            ? [names.space, names.tab]
            : [names.space, names.tab, names.pane];
      const shown = parts.filter(Boolean);
      const when = Date.parse(t.labels?.[`${noteLabel(scope)}.at`] ?? "");
      found.push({
        scope,
        terminal: t.address,
        where,
        place: shown.length ? shown.join(" › ") : t.address,
        note,
        at: Number.isNaN(when) ? null : when,
        order: (at?.order ?? tabs.length) * SCOPES.length + SCOPES.indexOf(scope),
      });
    }
  }
  return found.sort((a, b) => a.order - b.order).map(({ order: _order, ...entry }) => entry);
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

/**
 * Where and how to run `space note` putting `text` on `scope` through `terminal` (`<machine>/<id>` for another
 * machine's, which runs it there with `<id>`), or deleting it when `text` is blank.
 * @param {Scope} scope
 * @param {string} terminal
 * @param {string} text
 * @returns {{ on: string | null, args: string[] }}
 */
export const noteCommand = (scope, terminal, text) => {
  const slash = terminal.indexOf("/");
  const note = text.trim();
  return {
    on: slash < 0 ? null : terminal.slice(0, slash),
    args: [
      "notes",
      note ? "set" : "delete",
      "--scope",
      scope,
      "--terminal",
      terminal.slice(slash + 1),
      ...(note ? ["--", note] : []),
    ],
  };
};
