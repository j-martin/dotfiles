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

/**
 * @typedef {{ panes: string[], index: number }} Trail The panes `step` goes through, most recently focused first, as
 *   they were when going back started, and where it is in them
 */

/**
 * Goes back (`by` 1) or forward (`by` -1) in the panes focused, like a browser's history: from the trail kept while
 * stepping, or, once another pane got the focus (`current` is not where the trail is), from a new one of the panes of
 * `history` still `existing`, the latest first. Panes gone since are skipped.
 * @param {Trail | null} trail
 * @param {History | null | undefined} history
 * @param {string} current the focused pane
 * @param {Set<string>} existing
 * @param {1 | -1} by
 * @returns {{ trail: Trail, pane: string } | null} null at either end
 */
export const step = (trail, history, current, existing, by) => {
  let t = trail;
  if (!t || t.panes[t.index] !== current) {
    const recent = Object.entries(history ?? {})
      .filter(([pane, e]) => e.at > 0 && pane !== current && existing.has(pane))
      .sort(([, a], [, b]) => b.at - a.at)
      .map(([pane]) => pane);
    t = { panes: [current, ...recent], index: 0 };
  }
  let index = t.index + by;
  while (index >= 0 && index < t.panes.length && !existing.has(t.panes[index])) {
    index += by;
  }
  if (index < 0 || index >= t.panes.length) {
    return null;
  }
  return { trail: { panes: t.panes, index }, pane: t.panes[index] };
};
