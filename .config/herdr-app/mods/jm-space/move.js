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

/** The folder name of the space a terminal no space holds goes to. */
const CATCHALL = "catchall";

/**
 * Whether `space plan` sends a move to catchall: no space holds its terminals' folder.
 * @param {{ path: string }} to the move's target
 * @returns {boolean}
 */
export const toCatchall = (to) => baseName(to.path) === CATCHALL;

/**
 * The answers to a move `space plan` proposes, the first one the default: to its space, or, when no space holds its
 * folder, to a new space for its repo first and catchall second; then skip it, carry out the rest as planned (when
 * more follow) and stop.
 * @param {{ path: string }} to the move's target
 * @param {boolean} more whether other moves follow
 * @returns {("sort-go" | "sort-new" | "sort-skip" | "sort-rest" | "sort-stop")[]}
 */
export const sortAnswers = (to, more) => [
  ...(toCatchall(to) ? /** @type {const} */ (["sort-new", "sort-go"]) : /** @type {const} */ (["sort-go"])),
  "sort-skip",
  ...(more ? /** @type {const} */ (["sort-rest"]) : []),
  "sort-stop",
];

/**
 * The folder a new space for a terminal is made from: its repo, else its own folder (the home folder's repo is no repo).
 * @param {string} cwd
 * @param {string | null} repo `git rev-parse --show-toplevel` of it, null outside a repo
 * @param {string} homeFolder
 * @returns {string}
 */
export const newSpaceFolder = (cwd, repo, homeFolder) => (repo && repo !== homeFolder ? repo : cwd);

/**
 * The moves of a fresh `space plan` still to ask about: those of terminals the user did not all skip already.
 * @template {{ terminals: string[] }} M
 * @param {M[]} moves
 * @param {Set<string>} skipped
 * @returns {M[]}
 */
export const pendingMoves = (moves, skipped) => moves.filter((m) => !m.terminals.every((t) => skipped.has(t)));
