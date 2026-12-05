// @ts-check
// Pure logic for jm-tidy; no Herdr imports, so node can test it.

import { randomBytes } from "crypto";

/**
 * @typedef {{ id: string, name: string }} Tab
 * @typedef {{ id: string, name: string, folder?: string, machine: string | null, active: boolean, tabs: Tab[] }} Space
 * @typedef {{ tab: string, cwd: string | null, terminal?: string | null }} Pane
 * @typedef {{ kind: "space", space: Space } | { kind: "new-space", folder: string }} SortTarget
 * @typedef {{ from: Space, tab: Tab & { named?: boolean }, terminals: string[], to: SortTarget, whole: boolean }} SortMove
 */

/**
 * The names of the machines `hc machine ls --json` reports unreachable, none when its output is not that.
 * @param {string} json
 * @returns {Set<string>}
 */
export const unreachableMachines = (json) => {
  try {
    return new Set((JSON.parse(json).machines ?? []).filter((m) => m.state === "unreachable").map((m) => m.name));
  } catch {
    return new Set();
  }
};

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
 * Whether a path is a folder or inside it.
 * @param {string} folder
 * @param {string} path
 * @returns {boolean}
 */
export const within = (folder, path) => {
  const root = folder.replace(/\/+$/, "");
  return path === root || path.startsWith(`${root}/`);
};

/**
 * Where a space is now: its first terminal's live folder, else where it was made.
 * @param {Space} space
 * @param {Pane[]} panes
 * @returns {string}
 */
export const spacePlace = (space, panes) => {
  const tabs = new Set(space.tabs.map((t) => t.id));
  return panes.find((p) => tabs.has(p.tab) && p.cwd)?.cwd || space.folder || "";
};

/**
 * The space on the source's machine for a folder (a repo's root, else a cwd): one that is
 * in it now, else one named after it, else null.
 * @param {Space[]} all
 * @param {Space} source
 * @param {Pane[]} panes those that stay, so what moves doesn't count
 * @param {string} folder
 * @returns {Space | null}
 */
export const folderSpace = (all, source, panes, folder) => {
  const mine = all.filter((s) => (s.machine ?? null) === (source.machine ?? null));
  return (
    mine.find((s) => within(folder, spacePlace(s, panes))) ??
    mine.find((s) => s.name === baseName(folder.replace(/\/+$/, ""))) ??
    null
  );
};

/**
 * Spaces sharing a name (any case) on one machine, each group as the space its tabs go to (the
 * shown one, else the first) and the others, in order.
 * @param {Space[]} all
 * @returns {{ into: Space, from: Space[] }[]}
 */
export const duplicateGroups = (all) => {
  /** @type {Map<string, Space[]>} */
  const groups = new Map();
  for (const s of all) {
    const key = `${s.machine ?? ""}\n${s.name.toLowerCase()}`;
    groups.set(key, [...(groups.get(key) ?? []), s]);
  }
  return [...groups.values()]
    .filter((g) => g.length > 1)
    .map((g) => {
      const into = g.find((s) => s.active) ?? g[0];
      return { into, from: g.filter((s) => s !== into) };
    });
};

/**
 * The moves that put every terminal in its space. A space's folder is its place's repo root (else
 * the place); a terminal belongs to the deepest space on its machine whose folder holds its cwd,
 * its own on a tie, else to a new space at its repo root. A terminal in a repo only goes to a space
 * in that repo, not one around it like the home one, which gets only what no repo holds. A tab's wrong terminals going to one
 * place move together: as the whole tab when none stays, else as a new tab.
 * @param {Space[]} all
 * @param {Pane[]} panes
 * @param {Record<string, string>} roots a cwd's repo root, where known
 * @returns {SortMove[]}
 */
export const sortPlan = (all, panes, roots) => {
  /** @type {Map<string, string>} */
  const folders = new Map();
  for (const s of all) {
    const place = spacePlace(s, panes);
    if (place) {
      folders.set(s.id, roots[place] ?? place);
    }
  }
  /**
   * @param {string} cwd
   * @param {Space} source
   * @returns {SortTarget}
   */
  const targetOf = (cwd, source) => {
    const root = roots[cwd];
    const fits = all.filter(
      (s) =>
        (s.machine ?? null) === (source.machine ?? null) &&
        folders.has(s.id) &&
        within(folders.get(s.id), cwd) &&
        (!root || within(root, folders.get(s.id))),
    );
    if (!fits.length) {
      return { kind: "new-space", folder: roots[cwd] ?? cwd };
    }
    const depth = (/** @type {Space} */ s) => folders.get(s.id).replace(/\/+$/, "").length;
    const deepest = Math.max(...fits.map(depth));
    const best = fits.filter((s) => depth(s) === deepest);
    return { kind: "space", space: best.find((s) => s.id === source.id) ?? best[0] };
  };
  /** @type {SortMove[]} */
  const moves = [];
  for (const from of all) {
    for (const tab of from.tabs) {
      const terminals = panes.filter((p) => p.tab === tab.id && p.terminal);
      /** @type {Map<string, SortMove>} */
      const groups = new Map();
      for (const p of terminals) {
        if (!p.cwd) {
          continue;
        }
        const to = targetOf(p.cwd, from);
        if (to.kind === "space" && to.space.id === from.id) {
          continue;
        }
        const key = to.kind === "space" ? to.space.id : `\n${to.folder}`;
        const group = groups.get(key) ?? { from, tab, terminals: [], to, whole: false };
        group.terminals.push(/** @type {string} */ (p.terminal));
        groups.set(key, group);
      }
      for (const group of groups.values()) {
        group.whole = group.terminals.length === terminals.length;
        moves.push(group);
      }
    }
  }
  return moves;
};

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
