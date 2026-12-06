// @ts-check
// The rows of the jm-goto picker: every space, its tabs and their panes, the filter over them, and its groups.

/**
 * @typedef {{ kind: "space", id: string, depth: 0, label: string, detail: string, status: string | null, active: boolean, text: string }} SpaceRow
 * @typedef {{ kind: "tab", id: string, space: string, depth: 1, label: string, detail: string, status: string | null, active: boolean, text: string }} TabRow
 * @typedef {{ kind: "pane", id: string, space: string, tab: string, depth: 0 | 2, label: string, title: string, detail: string, status: string | null, active: boolean, program: any, busy: boolean, text: string, where: string, at: number, terminal: string | null }} PaneRow
 * @typedef {SpaceRow | TabRow | PaneRow} Row
 * @typedef {Record<string, { at: number, commands: string[] }>} History by pane, recorded by jm-pane (its history.js):
 *   when it was last focused (epoch ms) and the commands its shell ran, most recent first
 */

/**
 * The session summary agents put in the terminal title, without the agent name or status symbol.
 * @param {string | null | undefined} title
 * @returns {string}
 */
export const cleanTitle = (title) =>
  (title || "")
    .replace(/\s+-\s+GitHub Copilot$/, "")
    .replace(/^[^\p{L}\p{N}\p{P}\s]+\s*/u, "")
    .trim();

/**
 * A folder with the home folder shown as `~`.
 * @param {string | null | undefined} cwd
 * @param {string} home
 * @returns {string}
 */
export const shortPath = (cwd, home) => {
  if (!cwd) {
    return "";
  }
  if (cwd === home) {
    return "~";
  }
  return cwd.startsWith(home + "/") ? "~" + cwd.slice(home.length) : cwd;
};

/** The label the zsh `preexec` hook (`~/.config/shell/functions/herdr`) sets on its terminal. */
export const LAST_COMMAND = "jm.last-command";
/** The label the zsh `precmd` hook sets to the last exit code, and `preexec` clears while a command runs. */
export const EXIT = "jm.exit";

/** The `shared()` key of the panes' `History`, which jm-pane records (a mod can't import another mod's files). */
export const HISTORY = "jm-pane.history";

/** The groups Tab cycles through: every pane, the busy ones, the shells waiting at their prompt, the last focused. */
export const GROUPS = ["All", "Active", "Idle", "Recent"];

/**
 * How long ago, short: `now`, `5m`, `3h`, `2d`.
 * @param {number} at epoch ms
 * @param {number} now epoch ms
 * @returns {string}
 */
export const ago = (at, now) => {
  const minutes = Math.floor((now - at) / 60000);
  if (minutes < 1) {
    return "now";
  }
  if (minutes < 60) {
    return `${minutes}m`;
  }
  const hours = Math.floor(minutes / 60);
  return hours < 24 ? `${hours}h` : `${Math.floor(hours / 24)}d`;
};

/**
 * Whether a shell runs a command, e.g. a function, from its labels: a last command without its exit code yet.
 * @param {Record<string, string> | undefined} labels
 * @returns {boolean}
 */
export const shellBusy = (labels) => Boolean(labels?.[LAST_COMMAND]) && !labels?.[EXIT];

/**
 * What a pane shows: its agent (or executable, or mod), its session title (or a shell's last
 * command), and where it runs.
 * @param {any} p a `panes()` entry
 * @param {string} home
 * @param {string} [lastCommand] the command its shell last ran
 * @returns {{ label: string, title: string, detail: string }}
 */
export const describePane = (p, home, lastCommand = "") => {
  if (!p.terminal) {
    return { label: p.name || p.mod || p.title || "mod", title: "", detail: "mod" };
  }
  const program = p.program?.name || "shell";
  const label = p.name ? `${p.name} · ${program}` : program;
  const raw = p.program?.agent ? cleanTitle(p.title) : (p.title || "").trim();
  const where = shortPath(p.cwd, home);
  const repeats =
    raw === program ||
    raw === p.name ||
    (where && !p.program?.agent && (raw.endsWith(where) || raw.endsWith(p.cwd ?? "")));
  const title = p.program?.shell && lastCommand ? `$ ${lastCommand}` : repeats ? "" : raw;
  const detail = p.branch ? `${where} (${p.branch})` : where;
  return { label, title, detail };
};

/**
 * Every space, then each of its tabs, then each tab's panes, in order.
 * @param {any[]} spaces `spaces()`
 * @param {any[]} panes `panes()`
 * @param {string} home
 * @param {any[]} [terminals] `terminals()`, for the shells' last commands
 * @param {History | null} [history] when the panes were focused and the commands they ran, which match the filter too
 * @returns {Row[]}
 */
export const buildRows = (spaces, panes, home, terminals = [], history = {}) => {
  const labels = new Map(terminals.map((t) => [t.address, t.labels ?? {}]));
  /** @type {Row[]} */
  const rows = [];
  for (const s of spaces) {
    const where = [s.machine, s.branch].filter(Boolean).join(" · ");
    const spaceText = [s.name, where].join(" ");
    rows.push({
      kind: "space",
      id: s.id,
      depth: 0,
      label: s.name,
      detail: where,
      status: s.status,
      active: s.active,
      text: spaceText,
    });
    for (const t of s.tabs) {
      const own = panes.filter((p) => p.tab === t.id);
      const agents = [...new Set(own.filter((p) => p.program?.agent).map((p) => p.program.name))];
      rows.push({
        kind: "tab",
        id: t.id,
        space: s.id,
        depth: 1,
        label: t.name,
        detail: `${own.length} pane${own.length === 1 ? "" : "s"}`,
        status: t.status,
        active: s.active && t.active,
        text: [spaceText, t.name, ...agents].join(" "),
      });
      for (const p of own) {
        const own = labels.get(p.terminal);
        const past = history?.[p.pane];
        const d = describePane(p, home, own?.[LAST_COMMAND] || past?.commands[0] || "");
        rows.push({
          kind: "pane",
          id: p.pane,
          space: s.id,
          tab: t.id,
          depth: 2,
          ...d,
          status: p.status,
          active: s.active && t.active && p.focused,
          program: p.program,
          busy: Boolean(p.terminal) && (p.program?.shell ? shellBusy(own) : Boolean(p.program)),
          text: [spaceText, t.name, d.label, d.title, d.detail, ...(past?.commands ?? [])].join(" "),
          where: `${s.name} › ${t.name}`,
          at: past?.at ?? 0,
          terminal: p.terminal ?? null,
        });
      }
    }
  }
  return rows;
};

/**
 * The rows matching every word of the query (in their own text, which includes their space's and
 * tab's), each with the space and tab it's in.
 * @param {Row[]} rows
 * @param {string} query
 * @returns {Row[]}
 */
export const filterRows = (rows, query) => {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) {
    return rows;
  }
  const keep = new Set();
  for (const r of rows) {
    const text = r.text.toLowerCase();
    if (!words.every((w) => text.includes(w))) {
      continue;
    }
    keep.add(r.id);
    if (r.kind !== "space") {
      keep.add(r.space);
    }
    if (r.kind === "pane") {
      keep.add(r.tab);
    }
  }
  return rows.filter((r) => keep.has(r.id));
};

/**
 * Every pane, alone, the last focused first (the never seen focused last, in order), with its space and tab and how
 * long ago in its detail.
 * @param {Row[]} rows
 * @param {number} now epoch ms
 * @returns {PaneRow[]}
 */
export const recentRows = (rows, now) =>
  rows
    .filter((r) => r.kind === "pane")
    .sort((a, b) => b.at - a.at)
    .map((r) => ({
      ...r,
      depth: 0,
      detail: [r.at ? ago(r.at, now) : "", r.where, r.detail].filter(Boolean).join(" · "),
    }));

/**
 * The rows of the `group`'s panes, each with the space and tab it's in: `Active`, the panes running something, an
 * agent, an editor, or a shell running a command; `Idle`, the shells waiting at their prompt; `Recent`, see
 * `recentRows`; `All`, every row.
 * @param {Row[]} rows
 * @param {string} group one of `GROUPS`
 * @param {number} [now] epoch ms
 * @returns {Row[]}
 */
export const groupRows = (rows, group, now = Date.now()) => {
  if (group === "Recent") {
    return recentRows(rows, now);
  }
  if (group !== "Active" && group !== "Idle") {
    return rows;
  }
  const keep = new Set();
  for (const r of rows) {
    if (r.kind === "pane" && r.program && r.busy === (group === "Active")) {
      keep.add(r.id).add(r.space).add(r.tab);
    }
  }
  return rows.filter((r) => keep.has(r.id));
};

/**
 * The last `count` lines of a terminal's text (`hc read`), its trailing blank lines left out.
 * @param {string} text
 * @param {number} count
 * @returns {string[]}
 */
export const tailLines = (text, count) => {
  const lines = text.replace(/\s+$/, "").split("\n");
  return lines.slice(-count).map((l) => l.replace(/\s+$/, ""));
};
