// @ts-check
// cmd-shift-m (mod.open:jm-space): the menu of the shown space. "Move this pane to a new tab", first, moves the
// focused pane, still running, to a new tab of its space (offered when its tab has other panes). "Move each agent of
// this tab to its own tab" keeps the first agent pane of the shown tab and moves every other one, still running, to a
// new tab of the space each, the shells staying (offered when the tab has several agents). "Remove this space
// (space rm)…" runs `msr` on the space holding the focused pane's folder (else the tab's) in a new tab of it, where
// `space rm` asks about its open PRs and tickets, then closes the Herdr space (on this machine only).
// "Move this pane/tab to another space or tab…" moves the focused pane, or the whole shown tab, still
// running, to a tab of a space on its machine, a new tab there, or a new space. First pick what
// to move (skipped when there is nothing to pick between), then a space, then a tab; type to
// filter, ↑/↓ and Enter to choose, Esc to go back, then leave. The first space offered is
// the space holding what moves' folder (`space which`), its Herdr space or a new one for it.
// A move to that space goes through `space adopt` (on this machine), which also labels the
// terminals `jm.space`, so they stay there whatever their folder; moved elsewhere, `space label
// --clear` drops it. Herdr has no command for other moves, so each terminal is parked (no pane,
// its herdr.space/herdr.tab labels dropped), then given a pane where it goes: `terminal.keep`
// below the focused pane (focus follows the new pane, so they stack at the bottom in their
// order), as a new tab of the shown space, or, for a new space, labelled with ids Herdr adopts.
// A moved tab keeps its name when it becomes a new tab; mod panes stay behind.
// "Move every terminal to its space…" (also props { sort: true }) goes through `space plan` (nailgun on macOS, else
// minigun): every terminal, one by one, to its space (its label, else its folder, else catchall; a catchall
// label gives way to a space holding its folder), a whole tab together when none of it stays, else as a new
// tab. It shows each move's first pane and asks: to its space (`space adopt`, opening a Herdr space for one
// without), or, when no space holds its folder, to a new space (`space create` with a worktree of its repo, the
// move's terminals labelled with it, then the rest is planned again) or catchall; or skip it, carry out the
// rest as planned, or stop. Emptied spaces are closed. Terminals several spaces hold stay, and catchall
// terminals sharing a repo are pointed out.
// "Close the idle shells…" first picks how long a shell must have been idle (no command started or ended in it,
// see `idleSeconds`): any time, or 1, 2, 3, 5, 8, 13 or 21 hours. Then it shows each zsh or bash
// pane at its prompt idle that long in turn (see `idleShells`) and asks to close it, close it and all the
// rest, keep it, or stop; then focus goes back where it was. A shell alone in a tab with one agent is left alone.
// "Add a note to this tab…", "Edit this tab's note…" once it has one (also props { note: true }, what jm-menu's row
// and jm-pane's cmd-shift-n open), takes the note in the filter field, filled with the tab's note: Enter runs
// `space note <note>` on the focused pane's terminal (labels it `jm.note`, which jm-tabs, jm-spaces and jm-pane show
// in blue), or, the field emptied, `space note --delete`.
// "Balance the panes of this tab" (also props { balance: true }, what jm-space-balance opens on cmd-alt-=) gives every pane of the
// shown tab the same size (rebalance.js). With props { auto: true } (an invisible floating block of jm-main) it
// stays alive and balances every tab a pane was opened in or closed from, once Herdr has written the new split.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import {
  checking,
  closeOverlay,
  exec,
  focused,
  hc,
  home,
  notify,
  panes,
  props,
  run,
  spaces,
  terminals,
  theme,
} from "herdr";
import { changedTabs } from "./balance.js";
import { balanceTab } from "./rebalance.js";
import {
  IDLE_HOURS,
  agentsToSplit,
  baseName,
  freshId,
  idleShells,
  matches,
  newSpaceFolder,
  offersNewTab,
  pendingMoves,
  idleSeconds,
  shellsIdleFor,
  sortAnswers,
  spaceChoices,
  tabChoices,
  toCatchall,
} from "./move.js";

const TITLE = "Space";
const MAX_ROWS = 12;
const ROW_HEIGHT = 28;
const WAIT_MS = 5000;

/**
 * @typedef {{ kind: "tab", tab: any } | { kind: "new-tab", space: any } | { kind: "new-space", folder?: string, name?: string }} Target
 * @typedef {{ path: string, name: string }} Home the space holding a folder
 * @typedef {{ kind: "close" | "all" | "keep" | "stop" }} Answer
 * @typedef {{ kind: "sort-go" | "sort-new" | "sort-skip" | "sort-rest" | "sort-stop" }} SortAnswer
 * @typedef {{ from: { space: string, tab: string, tabName: string }, terminals: string[], whole: boolean, to: { path: string, name: string, herdrSpace?: string | null } }} PlanMove
 * @typedef {{ moves: PlanMove[], ambiguous: any[], suggestions: { repo: string, terminals: string[] }[] }} Plan
 * @typedef {{ plan: Plan, at: number, current: PlanMove | null, folder: string | null, made: Map<string, string>, moved: number, created: number, skipped: Set<string>, sources: Set<string>, shown: any, was: any, zoomed: string | null }} Sorting
 * @typedef {{ kind: "pane-tab" } | { kind: "split-agents" } | { kind: "rm" } | { kind: "what", what: "tab" | "pane" } | { kind: "sort" } | { kind: "balance" } | { kind: "note" } | { kind: "note-save" } | { kind: "shells" } | { kind: "age", hours: number } | { kind: "space", space: any, folder?: string } | Answer | SortAnswer | Target} Row
 */

/**
 * Polls `check` until it returns something truthy.
 * @template T
 * @param {any} cx
 * @param {() => T | Promise<T>} check
 * @param {string} what what is awaited, for the error
 * @returns {Promise<T>}
 */
const until = async (cx, check, what) => {
  for (let waited = 0; waited < WAIT_MS; waited += 100) {
    const v = await check();
    if (v) {
      return v;
    }
    await cx.sleep(100);
  }
  throw new Error(`Timed out waiting for ${what}.`);
};

/**
 * Quotes a word for the shell.
 * @param {string} word
 * @returns {string}
 */
const quote = (word) => `'${word.replaceAll("'", "'\\''")}'`;

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `minigun space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec minigun space "$@"';

/**
 * Runs `space <args>` on a machine, through nailgun (macOS), else minigun. Returns its output.
 * @param {string[]} args
 * @param {string | null} [machine]
 * @returns {Promise<string>}
 */
const spaceCommand = async (args, machine = null) => {
  const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", ...args], { on: machine });
  if (r.code !== 0) {
    throw new Error(`space ${args.join(" ")}: ${r.stderr.trim()}`);
  }
  return r.stdout;
};

/**
 * The one space holding a folder (`space which`, a `root: ~` space not counting), null when none or several do.
 * @param {string} cwd
 * @param {string | null} machine
 * @returns {Promise<Home | null>}
 */
const homeOf = async (cwd, machine) => {
  try {
    const matches = JSON.parse(await spaceCommand(["which", "--json", "--no-home-root", cwd], machine));
    return matches.length === 1 ? { path: matches[0].space.path, name: matches[0].space.name } : null;
  } catch {
    return null;
  }
};

/**
 * The Herdr space of a space: the one opened on its folder, else one named after it.
 * @param {any[]} all
 * @param {Home} home
 * @param {string | null} machine
 * @returns {any}
 */
const herdrSpaceOf = (all, home, machine) => {
  const mine = all.filter((s) => (s.machine ?? null) === machine);
  return mine.find((s) => s.folder === home.path) ?? mine.find((s) => s.name === home.name) ?? null;
};

/**
 * The seconds each shell has been idle, by terminal, see `idleSeconds`; shells it cannot read are left out.
 * @param {any[]} shells panes
 * @returns {Map<string, number>}
 */
const idleTimes = (shells) => {
  const byAddress = new Map(terminals().map((t) => [t.address, t]));
  /** @type {Map<string, number>} */
  const idle = new Map();
  for (const p of shells) {
    const terminal = byAddress.get(p.terminal);
    const seconds = terminal ? idleSeconds(terminal, Date.now()) : null;
    if (seconds !== null) {
      idle.set(p.terminal, seconds);
    }
  }
  return idle;
};

/**
 * The note of the tab holding the terminals `addresses` (`jm.note`, see `space note`), "" without one.
 * @param {string[]} addresses
 * @returns {string}
 */
const tabNote = (addresses) =>
  terminals()
    .filter((t) => addresses.includes(t.address) && t.labels?.["jm.note"])
    .map((t) => t.labels["jm.note"])
    .join(" · ");

/**
 * A terminal's labels.
 * @param {string} terminal
 * @returns {Record<string, string>}
 */
const labels = (terminal) => {
  const found = terminals().find((t) => t.address === terminal);
  if (!found) {
    throw new Error(`No terminal ${terminal}`);
  }
  return found.labels ?? {};
};

/**
 * The tab a terminal's pane is in, once Herdr shows it.
 * @param {any} cx
 * @param {string} terminal
 * @returns {Promise<string>}
 */
const shownTab = (cx, terminal) =>
  until(cx, () => panes().find((p) => p.terminal === terminal)?.tab, `${terminal} to show`);

/**
 * Moves terminals to a target, stacked down in their order, and shows them there.
 * Returns the tab they're in.
 * @param {any} cx
 * @param {string[]} terminals
 * @param {Target} target
 * @returns {Promise<string>}
 */
const moveTerminals = async (cx, terminals, target) => {
  for (const terminal of terminals) {
    run("terminal.park", { terminal });
  }
  // Parking drops the labels once the core replies; placing earlier would be undone.
  for (const terminal of terminals) {
    await until(cx, async () => !labels(terminal)["herdr.space"], `${terminal} to park`);
  }
  let rest = terminals;
  if (target.kind === "tab") {
    run("tab.select", { id: target.tab.id });
    const last = panes()
      .filter((p) => p.tab === target.tab.id)
      .at(-1);
    if (last) {
      run("pane.focus", { pane: last.pane });
    }
  } else {
    const [first] = terminals;
    rest = terminals.slice(1);
    if (target.kind === "new-tab") {
      run("space.select", { id: target.space.id });
      run("terminal.keep", { terminal: first });
    } else {
      const r = await hc(["label", first, `herdr.space=${freshId("sp")}`, `herdr.tab=${freshId("tb")}`]);
      if (r.code !== 0) {
        throw new Error(`hc label ${first}: ${r.stderr.trim()}`);
      }
    }
    run("tab.select", { id: await shownTab(cx, first) });
    run("pane.focus", { terminal: first });
  }
  for (const terminal of rest) {
    run("terminal.keep", { terminal, place: "down" });
    await shownTab(cx, terminal);
  }
  return shownTab(cx, terminals[0]);
};

/**
 * Closes the spaces left with no terminal, then focuses the pane that was focused where it is now
 * (its tab and space shown), else the tab and space that were shown.
 * @param {any[]} sources the spaces terminals left
 * @param {any} shown
 * @param {{ tab: string, pane: string | null, terminal: string | null } | null | undefined} was what was focused
 */
const tidyUp = (sources, shown, was) => {
  for (const space of sources) {
    const now = spaces().find((s) => s.id === space.id);
    const tabs = new Set(now?.tabs.map((t) => t.id));
    if (now && !panes().some((p) => tabs.has(p.tab) && p.terminal)) {
      run("space.close", { id: now.id });
    }
  }
  const pane = panes().find((p) => (was?.terminal ? p.terminal === was.terminal : p.pane === was?.pane));
  const tab = pane?.tab ?? was?.tab;
  const back = spaces().find((s) => s.tabs.some((t) => t.id === tab)) ?? spaces().find((s) => s.id === shown?.id);
  if (!back) {
    return;
  }
  run("space.select", { id: back.id });
  if (back.tabs.some((t) => t.id === tab)) {
    run("tab.select", { id: tab });
  }
  if (pane) {
    run("pane.focus", { pane: pane.pane });
  }
};

/**
 * Closes a pane, or its space without asking when it is the space's last pane.
 * @param {any} pane
 */
const closePane = (pane) => {
  const space = spaces().find((s) => s.tabs.some((t) => t.id === pane.tab));
  const tabs = new Set(space?.tabs.map((t) => t.id));
  if (space && panes().filter((p) => tabs.has(p.tab)).length === 1) {
    run("space.close", { id: space.id, confirmed: true });
  } else {
    run("pane.close", { pane: pane.pane });
  }
};

/**
 * Closes panes at once: a space whose panes are all among them closes whole, so no close waits on
 * `panes()` catching up with the one before. Returns how many panes it closed.
 * @param {any[]} list
 * @returns {number}
 */
const closePanes = (list) => {
  const all = panes();
  const closing = new Set(list.map((p) => p.pane));
  let closed = 0;
  for (const space of spaces()) {
    const tabs = new Set(space.tabs.map((t) => t.id));
    const own = all.filter((p) => tabs.has(p.tab));
    const hit = own.filter((p) => closing.has(p.pane));
    if (!hit.length) {
      continue;
    }
    if (hit.length === own.length) {
      run("space.close", { id: space.id, confirmed: true });
    } else {
      for (const p of hit) {
        run("pane.close", { pane: p.pane });
      }
    }
    closed += hit.length;
  }
  return closed;
};

/**
 * Shows a pane: its space, its tab, then focuses it.
 * @param {any} pane
 */
const showPane = (pane) => {
  const space = spaces().find((s) => s.tabs.some((t) => t.id === pane.tab));
  if (space) {
    run("space.select", { id: space.id });
  }
  run("tab.select", { id: pane.tab });
  run("pane.focus", { pane: pane.pane });
};

/**
 * Shows a pane and, in a split tab, zooms it, so it is plain which one a question is about. Returns the pane zoomed,
 * null when none was.
 * @param {any} pane
 * @returns {string | null}
 */
const spotlight = (pane) => {
  showPane(pane);
  const tab = panes().filter((p) => p.tab === pane.tab);
  if (tab.length < 2 || pane.zoomed) {
    return null;
  }
  run("pane.zoom", { pane: pane.pane });
  return pane.pane;
};

/**
 * Unzooms a pane `spotlight` zoomed, if it is still there and zoomed.
 * @param {string | null} zoomed
 */
const unspotlight = (zoomed) => {
  if (zoomed && panes().some((p) => p.pane === zoomed && p.zoomed)) {
    run("pane.zoom", { pane: zoomed });
  }
};

/**
 * Carries out one move of `space plan` with `space adopt`: its terminals to their space's Herdr space, opened, named
 * after it, for a space without one (remembered in `made`), labelled with it.
 * @param {PlanMove} move
 * @param {Map<string, string>} made Herdr spaces opened, by space folder
 */
const carryOut = async (move, made) => {
  const named = !/^\d+$/.test(move.from.tabName);
  /** @type {{ space: string, tab: string, opened: boolean }} */
  const placed = JSON.parse(
    await spaceCommand([
      "adopt",
      move.to.path,
      ...move.terminals,
      `--name=${move.whole && named ? move.from.tabName : ""}`,
    ]),
  );
  if (placed.opened) {
    made.set(move.to.path, placed.space);
  }
};

/**
 * Creates a space (`space create`) named after `folder`, with a worktree of it when it is a repo, and returns its path
 * and name.
 * @param {string} folder
 * @returns {Promise<{ path: string, name: string }>}
 */
const createSpace = async (folder) => {
  const name = baseName(folder);
  const repos = (await isRepoRoot(folder)) ? ["--repo", folder, "--type", "feat"] : ["--no-repos"];
  const out = await spaceCommand(["create", name, ...repos]);
  const path = out.trim().split("\n").at(-1) ?? "";
  if (!path.startsWith("/")) {
    throw new Error(`space create ${name} printed no folder.`);
  }
  return { path, name };
};

/**
 * Whether `folder` is the top folder of a git repo.
 * @param {string} folder
 * @returns {Promise<boolean>}
 */
const isRepoRoot = async (folder) => {
  try {
    const r = await exec("git", ["-C", folder, "rev-parse", "--show-toplevel"]);
    return r.code === 0 && r.stdout.trim() === folder;
  } catch {
    return false;
  }
};

/**
 * The folder a new space for a terminal is made from: its repo, else its folder, see `newSpaceFolder`.
 * @param {string} cwd
 * @returns {Promise<string>}
 */
const folderForSpace = async (cwd) => {
  try {
    const r = await exec("git", ["-C", cwd, "rev-parse", "--show-toplevel"]);
    return newSpaceFolder(cwd, r.code === 0 ? r.stdout.trim() : null, home());
  } catch {
    return cwd;
  }
};

/**
 * The name of an idle time choice.
 * @param {number} hours
 * @returns {string}
 */
const ageName = (hours) => (hours === 0 ? "Any idle shell" : `Idle for ${hours}h or more`);

/**
 * Balances the focused tab, telling when it fails.
 * @returns {Promise<void>}
 */
const balanceFocused = async () => {
  const f = focused();
  if (!f?.tab) {
    return;
  }
  const machine = spaces().find((s) => s.id === f.space)?.machine ?? null;
  try {
    await balanceTab(f.tab, machine);
  } catch (e) {
    notify({
      title: TITLE,
      body: `Balance panes failed: ${e instanceof Error ? e.message : String(e)}`,
      level: "error",
    });
  }
};

export default class SpaceMenu extends View {
  init(_props, cx) {
    /** Whether it only watches the panes to balance their tabs, see `watch`. */
    this.auto = Boolean(props()?.auto);
    /** @type {Map<string, number> | null} the panes of each tab at the last render, in auto mode */
    this.counts = null;
    if (this.auto) {
      return;
    }
    if (props()?.balance) {
      this.balanceOnly = true;
      if (checking()) {
        return;
      }
      cx.spawn(async () => {
        await balanceFocused();
        this.close();
      });
      return;
    }
    const f = focused();
    this.source = spaces().find((s) => s.active);
    this.tab = this.source?.tabs.find((t) => t.active);
    const own = panes().filter((p) => p.tab === this.tab?.id);
    this.tabTerminals = own.filter((p) => p.terminal).map((p) => /** @type {string} */ (p.terminal));
    this.modPanes = own.length - this.tabTerminals.length;
    this.pane = own.find((p) => p.terminal && p.terminal === f?.terminal);
    this.splitAgents = agentsToSplit(own);
    this.picksWhat = true;
    /** @type {"tab" | "pane" | null} */
    this.what = null;
    /** @type {"move" | "sort"} */
    this.action = "move";
    /** @type {{ queue: string[], total: number, closed: number, current: any, was: any, zoomed: string | null } | null} the idle shells being reviewed, and the pane zoomed to show */
    this.review = null;
    /** Whether it asks how long the shells to close must have been idle. */
    this.picksAge = false;
    /** @type {Map<string, number> | null} the seconds each idle shell has been idle, by terminal, null until read */
    this.ages = null;
    /** @type {Sorting | null} the moves of `space plan` being reviewed */
    this.sorting = null;
    this.space = null;
    this.moving = false;
    this.filter = "";
    this.at = 0;
    /** Whether the filter field takes the tab's note (`space note`) instead. */
    this.noting = false;
    this.makeInput("Filter…");
    /** @type {{ tab?: Home | null, pane?: Home | null }} the space holding what moves' folder */
    this.homes = {};
    const cwdOf = (/** @type {string | undefined} */ t) => own.find((p) => p.terminal === t)?.cwd;
    for (const [what, cwd] of /** @type {const} */ ([
      ["tab", cwdOf(this.tabTerminals[0])],
      ["pane", this.pane?.cwd],
    ])) {
      if (cwd) {
        cx.spawn(async (cx) => {
          this.homes[what] = await homeOf(cwd, this.source?.machine ?? null);
          cx.notify();
        });
      }
    }
    cx.timer.after(600, () => this.input.focus());
    if (props()?.sort) {
      cx.timer.after(0, () => this.choose({ kind: "sort" }, cx));
    }
    if (props()?.note) {
      cx.timer.after(0, () => this.choose({ kind: "note" }, cx));
    }
  }

  /**
   * Makes the filter field, holding `value`, with `placeholder` (an input's placeholder cannot change).
   * @param {string} placeholder
   * @param {string} [value]
   */
  makeInput(placeholder, value = "") {
    this.input = InputState.new({ placeholder });
    this.input.set_value(value);
    this.filter = value;
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      this.at = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.choose(this.rows()[this.at], cx));
    this.input.focus();
  }

  /**
   * The terminal `space note` labels: the focused pane's, else the tab's first.
   * @returns {string | undefined}
   */
  noteTerminal() {
    return this.pane?.terminal ?? this.tabTerminals[0];
  }

  close() {
    closeOverlay(props().overlay);
  }

  /**
   * Shows the next idle shell still open and asks about it, else says how many closed, focuses what was focused
   * and closes.
   * @param {any} cx
   */
  nextShell(cx) {
    const review = /** @type {NonNullable<typeof this.review>} */ (this.review);
    unspotlight(review.zoomed);
    review.zoomed = null;
    while (review.queue.length) {
      const terminal = review.queue.shift();
      const pane = panes().find((p) => p.terminal === terminal);
      if (pane && pane.program?.shell) {
        review.current = pane;
        review.zoomed = spotlight(pane);
        this.step(null);
        cx.timer.after(100, () => this.input.focus());
        cx.notify();
        return;
      }
    }
    notify({
      title: TITLE,
      body: review.closed ? `Closed ${review.closed} of ${review.total} idle shell(s).` : "Kept every idle shell.",
      level: "info",
    });
    const back = panes().find((p) => p.terminal && p.terminal === review.was?.terminal);
    if (back) {
      showPane(back);
    }
    this.close();
  }

  /**
   * Shows the next planned move whose terminals are all still there and asks about it, else finishes.
   * @param {any} cx
   */
  nextMove(cx) {
    const sorting = /** @type {Sorting} */ (this.sorting);
    unspotlight(sorting.zoomed);
    sorting.zoomed = null;
    while (sorting.at < sorting.plan.moves.length) {
      const move = sorting.plan.moves[sorting.at];
      sorting.at += 1;
      const shown = move.terminals.map((t) => panes().find((p) => p.terminal === t));
      const first = shown[0];
      if (!first || shown.some((p) => !p)) {
        continue;
      }
      sorting.current = move;
      sorting.folder = null;
      if (move.terminals.length === 1) {
        sorting.zoomed = spotlight(first);
      } else {
        showPane(first);
      }
      this.step(null);
      if (toCatchall(move.to) && first.cwd) {
        cx.spawn(async (cx) => {
          const folder = await folderForSpace(first.cwd);
          if (sorting.current === move) {
            sorting.folder = folder;
            cx.notify();
          }
        });
      }
      cx.timer.after(100, () => this.input.focus());
      cx.notify();
      return;
    }
    this.finishSort();
  }

  /** Closes the emptied spaces, focuses what was focused, says what moved and closes. */
  finishSort() {
    const sorting = /** @type {Sorting} */ (this.sorting);
    unspotlight(sorting.zoomed);
    tidyUp(
      [...sorting.sources].map((id) => ({ id })),
      sorting.shown,
      sorting.was,
    );
    const { plan, moved, created, made } = sorting;
    const left = [
      ...(plan.ambiguous.length ? [`${plan.ambiguous.length} terminal(s) in a repo several spaces link stayed.`] : []),
      ...plan.suggestions.map(
        (s) => `${s.terminals.length} catchall terminals share ${baseName(s.repo)}: \`msc\` a space for them?`,
      ),
    ].join(" ");
    notify({
      title: TITLE,
      body:
        (moved
          ? `Sorted out spaces: ${moved} move(s), ${made.size + created} new space(s).`
          : plan.moves.length
            ? "Moved nothing."
            : "Every tab and pane is already in its space.") + (left ? ` ${left}` : ""),
      level: moved ? "success" : "info",
    });
    this.close();
  }

  /**
   * Carries out an answer to the shown planned move, then shows the next one.
   * @param {SortAnswer} row
   * @param {any} cx
   */
  answerMove(row, cx) {
    const sorting = /** @type {Sorting} */ (this.sorting);
    const move = sorting.current;
    if (!move || row.kind === "sort-stop") {
      this.finishSort();
      return;
    }
    if (row.kind === "sort-skip") {
      move.terminals.forEach((t) => sorting.skipped.add(t));
      this.nextMove(cx);
      return;
    }
    if (row.kind === "sort-new" && !sorting.folder) {
      return;
    }
    this.moving = true;
    unspotlight(sorting.zoomed);
    sorting.zoomed = null;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        if (row.kind === "sort-new") {
          const created = await createSpace(/** @type {string} */ (sorting.folder));
          await carryOut({ ...move, to: { ...created, herdrSpace: null } }, sorting.made);
          sorting.created += 1;
          sorting.made.delete(created.path);
          // The new space may hold the folders of moves planned to catchall: plan the rest again.
          /** @type {Plan} */
          const fresh = JSON.parse(await spaceCommand(["plan", "--json"]));
          sorting.plan = { ...fresh, moves: pendingMoves(fresh.moves, sorting.skipped) };
          sorting.at = 0;
        } else {
          await carryOut(move, sorting.made);
        }
        sorting.moved += 1;
        sorting.sources.add(move.from.space);
        if (row.kind === "sort-rest") {
          for (const next of sorting.plan.moves.slice(sorting.at)) {
            if (next.terminals.every((t) => panes().some((p) => p.terminal === t))) {
              await carryOut(next, sorting.made);
              sorting.moved += 1;
              sorting.sources.add(next.from.space);
            }
          }
          sorting.at = sorting.plan.moves.length;
        }
      } catch (e) {
        notify({
          title: TITLE,
          body: `${e instanceof Error ? e.message : String(e)} Parked terminals still run: peek and keep them.`,
          level: "error",
        });
        sorting.at = sorting.plan.moves.length;
      }
      this.moving = false;
      this.nextMove(cx);
    });
  }

  /**
   * The terminals that move.
   * @returns {string[]}
   */
  terminals() {
    return this.what === "pane" ? [this.pane.terminal] : this.tabTerminals;
  }

  /**
   * The space `space rm` would remove from here: the one holding the focused pane's folder, else the tab's, on this
   * machine; null when none does.
   * @returns {Home | null}
   */
  removable() {
    return this.source?.machine ? null : (this.homes.pane ?? this.homes.tab ?? null);
  }

  /**
   * The name and hint of a row of the first menu.
   * @param {Row} r
   * @returns {[string, string]}
   */
  menuLabel(r) {
    const paneName = this.pane ? this.pane.name || this.pane.title : "";
    switch (r.kind) {
      case "pane-tab":
        return ["Move this pane to a new tab", `of this space · ${paneName}`];
      case "split-agents":
        return ["Move each agent of this tab to its own tab", `${this.splitAgents.length} agent(s) · the first stays`];
      case "what":
        return r.what === "pane"
          ? ["Move this pane to another space or tab…", paneName]
          : ["Move this tab to another space or tab…", `${this.tab?.name ?? ""} · ${this.tabTerminals.length} pane(s)`];
      case "sort":
        return ["Move every terminal to its space…", "by its label, else its folder, one move at a time"];
      case "shells":
        return ["Close the idle shells…", "each zsh or bash pane at its prompt, one at a time"];
      case "balance":
        return ["Balance the panes of this tab", "every pane the same size (⌥⌘=)"];
      case "note": {
        const note = tabNote(this.tabTerminals);
        return note ? ["Edit this tab's note…", `${note} (⌘⇧N)`] : ["Add a note to this tab…", "shown in blue (⌘⇧N)"];
      }
      case "note-save": {
        const note = this.filter.trim();
        const was = tabNote(this.tabTerminals);
        if (note) {
          return ["Save the note", note];
        }
        return was ? ["Delete the note", was] : ["Type the note", "Esc leaves it"];
      }
      case "rm":
        return ["Remove this space (space rm)…", this.removable()?.name ?? ""];
      default:
        return ["", ""];
    }
  }

  /**
   * Starts a step over: the space list (space null) or that space's tabs.
   * @param {any} space
   */
  step(space) {
    this.space = space;
    this.filter = "";
    this.at = 0;
    this.input.set_value("");
  }

  /**
   * The name and hint of an answer to the shown planned move.
   * @param {SortAnswer} r
   * @returns {[string, string]}
   */
  sortLabel(r) {
    const sorting = /** @type {Sorting} */ (this.sorting);
    const to = sorting.current?.to;
    const there = to && (to.herdrSpace ?? sorting.made.get(to.path));
    switch (r.kind) {
      case "sort-go":
        return to && toCatchall(to)
          ? ["Move to catchall", "no space holds its folder"]
          : [`Move to "${to?.name ?? ""}"`, there ? "its space" : "its space, in a new Herdr space"];
      case "sort-new":
        return [
          `New space "${sorting.folder ? baseName(sorting.folder) : "…"}"`,
          sorting.folder ? `linking ${sorting.folder.replace(home(), "~")}` : "reading its repo…",
        ];
      case "sort-skip":
        return ["Leave it", ""];
      case "sort-rest":
        return ["Move the rest", "this and every other move as planned"];
      default:
        return ["Stop", "leave the rest"];
    }
  }

  /**
   * The current step's choices, filtered: what to move, spaces then a new one, or a new tab then tabs.
   * @returns {Row[]}
   */
  rows() {
    if (this.sorting) {
      const sorting = this.sorting;
      if (!sorting.current) {
        return [];
      }
      return sortAnswers(sorting.current.to, sorting.at < sorting.plan.moves.length)
        .map((kind) => /** @type {Row} */ ({ kind }))
        .filter((r) => matches(this.sortLabel(/** @type {SortAnswer} */ (r))[0], this.filter));
    }
    if (this.review) {
      return /** @type {Row[]} */ ([
        { kind: "close" },
        ...(this.review.queue.length ? [{ kind: "all" }] : []),
        { kind: "keep" },
        { kind: "stop" },
      ]).filter((r) => matches(r.kind === "all" ? "close all" : r.kind, this.filter));
    }
    if (this.picksAge) {
      return IDLE_HOURS.map((hours) => /** @type {Row} */ ({ kind: "age", hours })).filter((r) =>
        matches(ageName(r.hours), this.filter),
      );
    }
    if (!this.source) {
      return [];
    }
    if (this.noting) {
      return [{ kind: "note-save" }];
    }
    if (!this.what) {
      const shells = idleShells(spaces(), panes()).length;
      return /** @type {Row[]} */ ([
        ...(this.pane && this.tabTerminals.length > 1 ? [{ kind: "pane-tab" }] : []),
        ...(this.splitAgents.length ? [{ kind: "split-agents" }] : []),
        ...(this.pane ? [{ kind: "what", what: "pane" }] : []),
        ...(this.tabTerminals.length ? [{ kind: "what", what: "tab" }] : []),
        { kind: "sort" },
        ...(shells ? [{ kind: "shells" }] : []),
        ...(this.tabTerminals.length > 1 ? [{ kind: "balance" }] : []),
        ...(this.tabTerminals.length ? [{ kind: "note" }] : []),
        ...(this.removable() ? [{ kind: "rm" }] : []),
      ]).filter((r) => matches(this.menuLabel(r)[0], this.filter));
    }
    if (!this.space) {
      const all = spaces();
      const choices = spaceChoices(all, this.source, this.tab.id, this.what, this.filter);
      const home = this.homes[this.what];
      if (!home) {
        return [...choices.map((space) => /** @type {Row} */ ({ kind: "space", space })), { kind: "new-space" }];
      }
      const there = herdrSpaceOf(all, home, this.source.machine ?? null);
      const shown = matches(home.name, this.filter) || (there && matches(there.name, this.filter));
      if (there) {
        const allowed = spaceChoices(all, this.source, this.tab.id, this.what, "").some((s) => s.id === there.id);
        return [
          ...(allowed && shown ? [/** @type {Row} */ ({ kind: "space", space: there, folder: home.path })] : []),
          ...choices.filter((s) => s.id !== there.id).map((space) => /** @type {Row} */ ({ kind: "space", space })),
          { kind: "new-space" },
        ];
      }
      return [
        ...(shown ? [/** @type {Row} */ ({ kind: "new-space", folder: home.path, name: home.name })] : []),
        ...choices.map((space) => /** @type {Row} */ ({ kind: "space", space })),
        ...(shown ? [] : [/** @type {Row} */ ({ kind: "new-space" })]),
      ];
    }
    const space = spaces().find((s) => s.id === this.space.id) ?? this.space;
    return [
      ...(offersNewTab(space, this.source, this.what) ? [/** @type {Row} */ ({ kind: "new-tab", space })] : []),
      ...tabChoices(space, this.tab.id, this.filter).map((tab) => /** @type {Row} */ ({ kind: "tab", tab })),
    ];
  }

  /**
   * Picks what to move, goes into a space, or moves to the chosen target, shows it, then closes. The overlay
   * stays open meanwhile: closing a mod cancels its pending calls.
   * @param {Row | undefined} row
   * @param {any} cx
   */
  choose(row, cx) {
    if (!row || this.moving) {
      return;
    }
    if (row.kind === "what") {
      this.what = row.what;
      this.step(null);
      cx.notify();
      return;
    }
    if (row.kind === "space") {
      this.step(row.space);
      cx.notify();
      return;
    }
    if (row.kind === "split-agents") {
      this.moving = true;
      cx.notify();
      cx.spawn(async (cx) => {
        try {
          for (const terminal of this.splitAgents) {
            const tab = await moveTerminals(cx, [terminal], { kind: "new-tab", space: this.source });
            run("tab.rename", { id: tab, name: "" });
          }
          run("tab.select", { id: this.tab.id });
        } catch (e) {
          notify({
            title: TITLE,
            body: `${e instanceof Error ? e.message : String(e)} Parked terminals still run: peek and keep them.`,
            level: "error",
          });
        } finally {
          this.close();
        }
      });
      return;
    }
    if (row.kind === "pane-tab") {
      this.moving = true;
      cx.notify();
      cx.spawn(async (cx) => {
        try {
          const tab = await moveTerminals(cx, [this.pane.terminal], { kind: "new-tab", space: this.source });
          // terminal.keep names a new tab after its terminal ("t67"); "" gives it its number back.
          run("tab.rename", { id: tab, name: "" });
        } catch (e) {
          notify({
            title: TITLE,
            body: `${e instanceof Error ? e.message : String(e)} Parked terminals still run: peek and keep them.`,
            level: "error",
          });
        } finally {
          this.close();
        }
      });
      return;
    }
    if (row.kind === "rm") {
      const home = this.removable();
      if (home) {
        // In a new tab of the space, interactive: `space rm` asks about its open PRs and its tickets, then closes the
        // Herdr space, this tab with it.
        run("tab.new", {
          space: this.source.id,
          folder: home.path,
          name: "rm",
          argv: ["/bin/zsh", "-ic", `msr ${quote(home.path)}; exec zsh -i`],
        });
      }
      this.close();
      return;
    }
    if (row.kind === "note") {
      this.noting = true;
      this.at = 0;
      this.makeInput("Note, e.g. what to look at…", tabNote(this.tabTerminals));
      cx.timer.after(100, () => this.input.focus());
      cx.notify();
      return;
    }
    if (row.kind === "note-save") {
      const terminal = this.noteTerminal();
      const note = this.filter.trim();
      if (!terminal || (!note && !tabNote(this.tabTerminals))) {
        this.close();
        return;
      }
      const args = note ? [note] : ["--delete"];
      this.moving = true;
      cx.spawn(async () => {
        try {
          // A terminal of another machine is `<machine>/<id>` here, `<id>` there.
          const there = this.source?.machine ? terminal.slice(terminal.indexOf("/") + 1) : terminal;
          await spaceCommand(["note", ...args, "--terminal", there], this.source?.machine ?? null);
        } catch (e) {
          notify({ title: TITLE, body: e instanceof Error ? e.message : String(e), level: "error" });
        } finally {
          this.close();
        }
      });
      return;
    }
    if (row.kind === "balance") {
      this.moving = true;
      cx.spawn(async () => {
        await balanceFocused();
        this.close();
      });
      return;
    }
    if (row.kind === "shells") {
      this.picksAge = true;
      this.step(null);
      this.ages = idleTimes(idleShells(spaces(), panes()));
      cx.notify();
      return;
    }
    if (row.kind === "age") {
      if (row.hours > 0 && !this.ages) {
        return;
      }
      this.picksAge = false;
      const queue = shellsIdleFor(idleShells(spaces(), panes()), this.ages ?? new Map(), row.hours).map(
        (p) => /** @type {string} */ (p.terminal),
      );
      this.review = { queue, total: queue.length, closed: 0, current: null, was: focused(), zoomed: null };
      this.nextShell(cx);
      return;
    }
    if (row.kind.startsWith("sort-")) {
      this.answerMove(/** @type {SortAnswer} */ (row), cx);
      return;
    }
    if (row.kind === "close" || row.kind === "all" || row.kind === "keep" || row.kind === "stop") {
      const review = /** @type {NonNullable<typeof this.review>} */ (this.review);
      if (row.kind === "all") {
        const rest = new Set([review.current?.terminal, ...review.queue]);
        review.queue = [];
        review.closed += closePanes(panes().filter((p) => p.terminal && rest.has(p.terminal) && p.program?.shell));
      } else if (row.kind === "stop") {
        review.queue = [];
      } else if (row.kind === "close" && panes().some((p) => p.pane === review.current?.pane)) {
        closePane(review.current);
        review.closed += 1;
      }
      this.nextShell(cx);
      return;
    }
    this.moving = true;
    this.action = row.kind === "sort" ? "sort" : "move";
    cx.notify();
    if (row.kind === "sort") {
      cx.spawn(async (cx) => {
        try {
          /** @type {Plan} */
          const plan = JSON.parse(await spaceCommand(["plan", "--json"]));
          this.sorting = {
            plan,
            at: 0,
            current: null,
            folder: null,
            made: new Map(),
            moved: 0,
            created: 0,
            skipped: new Set(),
            sources: new Set(),
            shown: spaces().find((s) => s.active),
            was: focused(),
            zoomed: null,
          };
          this.moving = false;
          this.nextMove(cx);
        } catch (e) {
          notify({ title: TITLE, body: e instanceof Error ? e.message : String(e), level: "error" });
          this.close();
        }
      });
      return;
    }
    // terminal.keep names a new tab after its terminal ("t67"); "" gives it its number back.
    const name = row.kind === "tab" ? null : this.what === "tab" && this.tab.named ? this.tab.name : "";
    const home = this.homes[this.what];
    const machine = this.source.machine ?? null;
    const there = home ? herdrSpaceOf(spaces(), home, machine) : null;
    const intoHome = Boolean(
      home &&
      ((row.kind === "new-space" && row.folder === home.path) ||
        (row.kind === "new-tab" && row.space.id === there?.id) ||
        (row.kind === "tab" && Boolean(there?.tabs.some((/** @type {any} */ t) => t.id === row.tab.id)))),
    );
    cx.spawn(async (cx) => {
      try {
        const moving = this.terminals();
        if (home && intoHome && !machine) {
          await spaceCommand([
            "adopt",
            home.path,
            ...moving,
            row.kind === "tab" ? `--tab=${row.tab.id}` : `--name=${name ?? ""}`,
          ]);
        } else {
          const tab = await moveTerminals(cx, moving, row);
          if (name !== null) {
            run("tab.rename", { id: tab, name });
          }
          const now = spaces().find((s) => s.tabs.some((t) => t.id === tab));
          if (row.kind === "new-space" && row.name && now) {
            run("space.rename", { id: now.id, name: row.name });
          }
          await spaceCommand(
            ["label", ...(home && intoHome ? [home.path] : ["--clear"]), ...moving.flatMap((t) => ["--terminal", t])],
            machine,
          );
        }
        if (this.what === "tab" && this.modPanes) {
          notify({
            title: TITLE,
            body: `${this.modPanes} mod pane(s) stayed in "${this.source.name}".`,
            level: "info",
          });
        }
      } catch (e) {
        notify({
          title: TITLE,
          body: `${e instanceof Error ? e.message : String(e)} Parked terminals still run: peek and keep them.`,
          level: "error",
        });
      } finally {
        this.close();
      }
    });
  }

  /**
   * In auto mode, balances the tabs whose panes changed since the last render, once Herdr holds their new panes.
   * @param {any} cx
   */
  watch(cx) {
    const { counts, changed } = changedTabs(this.counts, panes());
    this.counts = counts;
    if (checking() || !changed.length) {
      return;
    }
    for (const tab of changed) {
      const machine = spaces().find((s) => s.tabs.some((t) => t.id === tab))?.machine ?? null;
      const panes = counts.get(tab);
      cx.spawn(async (/** @type {any} */ task) => {
        try {
          await balanceTab(tab, machine, { panes, sleep: (/** @type {number} */ ms) => task.sleep(ms) });
        } catch (e) {
          console.log(`jm-space: balancing ${tab}: ${e?.message ?? e}`);
        }
      });
    }
  }

  render(cx) {
    if (this.auto) {
      this.watch(cx);
      return div();
    }
    if (this.balanceOnly) {
      return div();
    }
    const t = theme();
    const list = this.rows();
    this.at = Math.max(0, Math.min(this.at, list.length - 1));
    const first = Math.max(0, Math.min(this.at - MAX_ROWS + 1, list.length - MAX_ROWS));
    const shown = list.slice(first, first + MAX_ROWS);
    const paneName = this.pane ? this.pane.name || this.pane.title : "";
    const review = this.review;
    const sorting = this.sorting;
    const moving = sorting?.current;
    const movingPane = moving ? panes().find((p) => p.terminal === moving.terminals[0]) : null;
    const shortPath = (/** @type {string} */ f) =>
      !this.source?.machine && (f === home() || f.startsWith(`${home()}/`)) ? `~${f.slice(home().length)}` : f;

    /** @param {Row} r */
    const label = (r) => {
      switch (r.kind) {
        case "pane-tab":
        case "split-agents":
        case "what":
        case "sort":
        case "shells":
        case "balance":
        case "note":
        case "note-save":
        case "rm":
          return this.menuLabel(r);
        case "age": {
          const shells = idleShells(spaces(), panes());
          return [
            ageName(r.hours),
            this.ages || r.hours === 0
              ? `${shellsIdleFor(shells, this.ages ?? new Map(), r.hours).length} shell(s)`
              : "reading…",
          ];
        }
        case "sort-go":
        case "sort-new":
        case "sort-skip":
        case "sort-rest":
        case "sort-stop":
          return this.sortLabel(r);
        case "close":
          return ["Close it", ""];
        case "all":
          return ["Close all", `this and the ${this.review?.queue.length ?? 0} other idle shell(s)`];
        case "keep":
          return ["Keep it", ""];
        case "stop":
          return ["Stop", "keep the rest"];
        case "space":
          if (r.folder) {
            return [r.space.name, shortPath(r.folder)];
          }
          return [r.space.name, r.space.id === this.source.id ? "this space" : `${r.space.tabs.length} tab(s)`];
        case "tab":
          return [r.tab.name, `${r.tab.panes} pane(s)`];
        case "new-tab":
          return ["New tab", ""];
        default:
          return r.folder ? [`New space "${r.name ?? baseName(r.folder)}"`, shortPath(r.folder)] : ["New space", ""];
      }
    };

    const row = (/** @type {Row} */ r, /** @type {number} */ i) => {
      const [name, hint] = label(r);
      const isNew = r.kind === "new-tab" || r.kind === "new-space";
      return h_flex()
        .id(`jmt-${i}`)
        .mx(4)
        .px(10)
        .h(ROW_HEIGHT)
        .flex_none()
        .rounded(6)
        .items_center()
        .gap(8)
        .cursor_pointer()
        .when(i === this.at, (el) => el.bg(t.hover))
        .hover((s) => s.bg(t.hover))
        .on_click((_e, cx) => this.choose(r, cx))
        .child(
          div()
            .flex_1()
            .truncate()
            .text_color(isNew ? t.dim : t.foreground)
            .when(!isNew, (el) => el.font_semibold())
            .child(name),
        )
        .child(div().max_w(240).truncate().text_size(11).text_color(t.dim).child(hint));
    };

    return v_flex()
      .id("jm-space")
      .w_full()
      .min_h(0)
      .p(12)
      .gap(8)
      .bg(t.popover)
      .text_size(13)
      .on_key_down((e, cx) => {
        const k = e.key;
        const n = list.length || 1;
        if (k === "escape") {
          if (this.noting && !props()?.note) {
            this.noting = false;
            this.makeInput("Filter…");
            this.step(null);
          } else if (this.noting) {
            return this.close();
          } else if (this.picksAge) {
            this.picksAge = false;
            this.step(null);
          } else if (this.sorting) {
            this.choose({ kind: "sort-stop" }, cx);
          } else if (this.review) {
            this.choose({ kind: "stop" }, cx);
          } else if (this.space) {
            this.step(null);
          } else if (this.what && this.picksWhat) {
            this.what = null;
            this.step(null);
          } else {
            return this.close();
          }
        } else if (k === "down" || (k === "n" && e.modifiers.control)) {
          this.at = (this.at + 1) % n;
        } else if (k === "up" || (k === "p" && e.modifiers.control)) {
          this.at = (this.at + n - 1) % n;
        } else {
          return;
        }
        cx.stop_propagation();
        cx.notify();
      })
      .child(
        div()
          .px(4)
          .truncate()
          .font_semibold()
          .child(
            moving
              ? `Move ${moving.whole ? `tab "${moving.from.tabName}"` : `${moving.terminals.length} pane(s)`}? ${sorting.at} of ${sorting.plan.moves.length}`
              : review
                ? `Close this shell? ${review.total - review.queue.length} of ${review.total}`
                : this.noting
                  ? `Tab "${this.tab?.name ?? ""}"`
                  : this.what === "pane"
                    ? `Pane "${paneName}"`
                    : this.what === "tab"
                      ? `Tab "${this.tab?.name ?? ""}"`
                      : "Space…",
          ),
      )
      .child(
        div()
          .px(4)
          .truncate()
          .text_color(t.dim)
          .child(
            moving
              ? `${movingPane?.cwd ? shortPath(movingPane.cwd) : ""} · in "${spaces().find((s) => s.id === moving.from.space)?.name ?? ""}"`
              : review
                ? `${review.current?.cwd ? shortPath(review.current.cwd) : ""} · ${spaces().find((s) => s.tabs.some((t) => t.id === review.current?.tab))?.name ?? ""}`
                : this.noting
                  ? "Type a note, Enter to leave it, Esc to go back"
                  : !this.what
                    ? "What to tidy?"
                    : this.space
                      ? `To a tab in "${this.space.name}"…`
                      : `From "${this.source?.name ?? ""}" to a space…`,
          ),
      )
      .child(
        h_flex()
          .h(32)
          .flex_none()
          .px(10)
          .items_center()
          .rounded(8)
          .border_1()
          .border_color(t.accent)
          .bg(t.background)
          .child(Input.new(this.input).flex_1().h_full().text_size(12.8).text_color(t.foreground)),
      )
      .child(
        this.moving
          ? div().px(10).text_color(t.dim).child({ move: "Moving…", sort: "Sorting…" }[this.action])
          : v_flex()
              .flex_none()
              .children(shown.map((r, i) => row(r, first + i))),
      );
  }
}
