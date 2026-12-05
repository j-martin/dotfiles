// @ts-check
// Pure logic for jm-tidy; no Herdr imports, so node can test it.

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

/** The idle times offered after "Close idle shells", in hours: any, then Fibonacci numbers under a day. */
export const IDLE_HOURS = [0, 1, 2, 3, 5, 8, 13, 21];

/**
 * A `sh -c` script printing, for each process id given, `<pid> <now> <access> <modification>` of its terminal device
 * in seconds: a key typed reads it, an output writes it. macOS `stat -f`, else GNU `stat -c`; processes without a
 * terminal are left out.
 */
export const IDLE_SCRIPT = `now=$(date +%s)
for p in "$@"; do
  t=$(ps -o tty= -p "$p" 2>/dev/null | tr -d ' ')
  case "$t" in ""|"?"|"??") continue ;; esac
  s=$(stat -f '%a %m' "/dev/$t" 2>/dev/null || stat -c '%X %Y' "/dev/$t" 2>/dev/null) || continue
  echo "$p $now $s"
done`;

/**
 * The seconds each process's terminal has been idle, no key typed nor output, from the output of `IDLE_SCRIPT`.
 * @param {string} stdout
 * @returns {Map<string, number>} by process id
 */
export const parseIdle = (stdout) => {
  const idle = new Map();
  for (const line of stdout.split("\n")) {
    const [pid, now, access, modification] = line.trim().split(/\s+/);
    const times = [now, access, modification].map(Number);
    if (pid && times.every(Number.isFinite)) {
      idle.set(pid, Math.max(0, times[0] - Math.max(times[1], times[2])));
    }
  }
  return idle;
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
