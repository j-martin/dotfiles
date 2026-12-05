// @ts-check
// The panes' focus and command history: the headers record it, jm-goto's Recent group lists it.

/**
 * @typedef {Record<string, { at: number, commands: string[] }>} History by pane: when it was last focused (epoch ms, 0:
 *   never seen focused) and the commands its shell ran, most recent first
 */

/** The `shared()` key of the panes' `History`, persisted in `shared.json`; jm-goto reads it too. */
export const HISTORY = "jm-pane.history";
const MAX_PANES = 200;
const MAX_COMMANDS = 20;

/**
 * Keeps the `MAX_PANES` most recently focused panes.
 * @param {History} history
 * @returns {History}
 */
const trim = (history) => {
  const entries = Object.entries(history);
  if (entries.length <= MAX_PANES) {
    return history;
  }
  return Object.fromEntries(entries.sort(([, a], [, b]) => b.at - a.at).slice(0, MAX_PANES));
};

/**
 * The pane focused last, or null.
 * @param {History | null | undefined} history
 * @returns {string | null}
 */
export const lastFocused = (history) => {
  let best = null;
  let at = 0;
  for (const [pane, e] of Object.entries(history ?? {})) {
    if (e.at > at) {
      best = pane;
      at = e.at;
    }
  }
  return best;
};

/**
 * The history with the pane focused at `now`.
 * @param {History | null | undefined} history
 * @param {string} pane
 * @param {number} now epoch ms
 * @returns {History}
 */
export const recordFocus = (history, pane, now) =>
  trim({ ...(history ?? {}), [pane]: { at: now, commands: history?.[pane]?.commands ?? [] } });

/**
 * The history with the command its shell ran first in the pane's commands, or the same history when it already is
 * (or is empty).
 * @param {History | null | undefined} history
 * @param {string} pane
 * @param {string} command
 * @returns {History}
 */
export const recordCommand = (history, pane, command) => {
  const c = command.trim();
  const base = history ?? {};
  const entry = base[pane] ?? { at: 0, commands: [] };
  if (!c || entry.commands[0] === c) {
    return base;
  }
  return trim({
    ...base,
    [pane]: { at: entry.at, commands: [c, ...entry.commands.filter((x) => x !== c)].slice(0, MAX_COMMANDS) },
  });
};
