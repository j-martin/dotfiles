// @ts-check
// Pure logic for jm-space; no Herdr imports, so node can test it.

import { randomBytes } from "crypto";

/**
 * @typedef {{ id: string, name: string }} Tab
 * @typedef {{ id: string, name: string, folder?: string, machine: string | null, active: boolean, tabs: Tab[] }} Space
 */

/**
 * An id as the labels on its machine write it: remote ids drop their `machine/` prefix.
 * @param {string} id
 * @returns {string}
 */
export const localId = (id) => id.slice(id.lastIndexOf("/") + 1);

/**
 * A space or tab id Herdr doesn't know yet, so a terminal labelled with it gets a new one.
 * @param {"sp" | "tb"} prefix
 * @returns {string}
 */
export const freshId = (prefix) => `${prefix}${randomBytes(16).toString("hex")}`;

/**
 * Whether the text contains the filter, any case.
 * @param {string} text
 * @param {string} filter
 * @returns {boolean}
 */
export const matches = (text, filter) => text.toLowerCase().includes(filter.trim().toLowerCase());

/**
 * The spaces a tab or pane can move to: those on its space's machine (labels and panes are
 * local), in order, filtered by name. A tab's own space counts only while it has another tab
 * to join; a pane can always go to a new tab of its own space.
 * @param {Space[]} all
 * @param {Space} source
 * @param {string} tab the source tab's id
 * @param {"tab" | "pane"} what
 * @param {string} filter
 * @returns {Space[]}
 */
export const spaceChoices = (all, source, tab, what, filter) =>
  all.filter(
    (s) =>
      (s.machine ?? null) === (source.machine ?? null) &&
      (what === "pane" || s.id !== source.id || s.tabs.some((t) => t.id !== tab)) &&
      matches(s.name, filter),
  );

/**
 * The tabs of a space to join (never the source tab), filtered by name.
 * @param {Space} space
 * @param {string} tab the source tab's id
 * @param {string} filter
 * @returns {Tab[]}
 */
export const tabChoices = (space, tab, filter) => space.tabs.filter((t) => t.id !== tab && matches(t.name, filter));

/**
 * Whether "New tab" makes sense in a space: not for a whole tab already in it.
 * @param {Space} space
 * @param {Space} source
 * @param {"tab" | "pane"} what
 * @returns {boolean}
 */
export const offersNewTab = (space, source, what) => what === "pane" || space.id !== source.id;

/**
 * The last part of a path.
 * @param {string} path
 * @returns {string}
 */
export const baseName = (path) => path.replace(/\/+$/, "").split("/").pop() || path;

/**
 * The agent terminals of a tab's panes to give a tab each: every agent pane but the first, in their order.
 * @param {{ terminal?: string | null, program?: { agent?: boolean } | null }[]} tabPanes
 * @returns {string[]}
 */
export const agentsToSplit = (tabPanes) =>
  tabPanes
    .filter((p) => p.terminal && p.program?.agent)
    .slice(1)
    .map((p) => /** @type {string} */ (p.terminal));

/** The shells whose panes count as idle at their prompt. */
const SHELLS = new Set(["zsh", "bash"]);

/**
 * The terminal panes sitting at a zsh or bash prompt, nothing else running in the foreground, in space then tab order.
 * A shell sharing its tab with only one agent is left out: it is the agent's companion shell, e.g. from `hrun`.
 * @template {{ tab: string, terminal?: string | null, program?: { name: string, shell: boolean, agent?: boolean } | null }} P
 * @param {Space[]} all
 * @param {P[]} panes
 * @returns {P[]}
 */
export const idleShells = (all, panes) =>
  all
    .flatMap((s) => s.tabs)
    .flatMap((t) => {
      const terminals = panes.filter((p) => p.tab === t.id && p.terminal);
      const shells = terminals.filter((p) => p.program?.shell && SHELLS.has(p.program.name));
      const companion = terminals.length === 2 && shells.length === 1 && terminals.some((p) => p.program?.agent);
      return companion ? [] : shells;
    });

/** The idle times offered after "Close the idle shells…", in hours: any, then Fibonacci numbers under a day. */
export const IDLE_HOURS = [0, 1, 2, 3, 5, 8, 13, 21];

/**
 * The seconds a shell has been idle, from its terminal as `hc get --json` gives it: since its last command started or
 * ended (the `jm.active` label its shell sets, in seconds, see `functions/herdr`), else since the terminal started;
 * null when neither is known.
 * @param {{ labels?: Record<string, string>, created_ms?: number }} terminal
 * @param {number} nowMs
 * @returns {number | null}
 */
export const idleSeconds = (terminal, nowMs) => {
  const active = Number(terminal?.labels?.["jm.active"] || NaN);
  const since = Number.isFinite(active) ? active * 1000 : terminal?.created_ms;
  return typeof since === "number" && since > 0 ? Math.max(0, Math.floor((nowMs - since) / 1000)) : null;
};

/**
 * The shells idle for at least `hours`, from their idle seconds by terminal; a shell of unknown idle time only for 0.
 * @template {{ terminal?: string | null }} P
 * @param {P[]} shells
 * @param {Map<string, number>} idle
 * @param {number} hours
 * @returns {P[]}
 */
export const shellsIdleFor = (shells, idle, hours) =>
  shells.filter((p) => hours === 0 || (idle.get(p.terminal ?? "") ?? 0) >= hours * 3600);

/**
 * The terminals of this machine `space adopt` can move into the Herdr space `spaceId`: those in a pane of another
 * Herdr space, then those in no pane (parked, or a sub-agent run in the background), each with its name and where it
 * runs (`<space> › <tab>`, else "no pane"); a shell is named after its program and folder (`zsh · ~/src`).
 * @param {any[]} terminals
 * @param {any[]} panes
 * @param {any[]} all spaces
 * @param {string} spaceId
 * @param {string} [home] the home folder, shown as `~`
 * @returns {{ terminal: string, name: string, where: string }[]}
 */
export const adoptable = (terminals, panes, all, spaceId, home = "") => {
  const short = (/** @type {string} */ f) =>
    home && (f === home || f.startsWith(`${home}/`)) ? `~${f.slice(home.length)}` : f;
  const tabs = new Map(all.flatMap((s) => (s.tabs ?? []).map((/** @type {any} */ t) => [t.id, { space: s, tab: t }])));
  const paneOf = new Map(panes.filter((p) => p.terminal).map((p) => [p.terminal, p]));
  const local = terminals.filter((t) => !t.address.includes("/"));
  const placed = local.filter((t) => paneOf.has(t.address));
  const unplaced = local.filter((t) => !paneOf.has(t.address));
  return [
    ...placed.flatMap((t) => {
      const pane = paneOf.get(t.address);
      const at = tabs.get(pane.tab);
      if (!at || at.space.id === spaceId) {
        return [];
      }
      const shell = pane.program?.shell && pane.cwd ? `${pane.program.name} · ${short(pane.cwd)}` : null;
      const name = pane.name || shell || pane.title || t.name || t.program?.name || t.address;
      return [{ terminal: t.address, name, where: `${at.space.name} › ${at.tab.name}` }];
    }),
    ...unplaced.map((t) => ({ terminal: t.address, name: t.name || t.program?.name || t.address, where: "no pane" })),
  ];
};

/**
 * The space folder the terminals in the panes of a Herdr space are labeled with (`jm.space`, what `space adopt` and
 * `space arrange` set), the most common one; null when none is.
 * @param {any[]} terminals
 * @param {any[]} panes
 * @param {any} space a Herdr space
 * @returns {string | null}
 */
export const spaceLabelOf = (terminals, panes, space) => {
  const tabs = new Set((space?.tabs ?? []).map((/** @type {any} */ t) => t.id));
  const inside = new Set(panes.filter((p) => p.terminal && tabs.has(p.tab)).map((p) => p.terminal));
  /** @type {Map<string, number>} */
  const counts = new Map();
  for (const t of terminals) {
    const label = t.labels?.["jm.space"];
    if (label && inside.has(t.address)) {
      counts.set(label, (counts.get(label) ?? 0) + 1);
    }
  }
  return [...counts].sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;
};
