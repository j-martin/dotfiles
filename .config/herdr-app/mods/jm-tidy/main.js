// @ts-check
// cmd-shift-m (mod.open:jm-tidy): moves the focused pane, or the whole shown tab, still
// running, to a tab of a space on its machine, a new tab there, or a new space. First pick what
// to move (skipped when there is nothing to pick between), then a space, then a tab; type to
// filter, ↑/↓ and Enter to choose, Esc to go back, then leave. The first space offered is
// the space holding what moves' folder (`space which`), its Herdr space or a new one for it.
// Herdr has no command for it, so each terminal is parked (no pane, its herdr.space/herdr.tab
// labels dropped), then given a pane where it goes: `terminal.keep` below the focused pane
// (focus follows the new pane, so they stack at the bottom in their order), as a new tab of
// the shown space, or, for a new space, labelled with ids Herdr adopts. A moved tab keeps its
// name when it becomes a new tab; mod panes stay behind. A terminal moved to a space gets its
// `jm.space` label, so it stays there whatever its folder; moved elsewhere, it loses it.
// "Sort out spaces" (also props { sort: true }) carries out `space plan` (nailgun on macOS, else
// minigun): every terminal to its space (its label, else its folder, else catchall), a whole tab
// together when none of it stays, else as a new tab; a Herdr space is made for spaces without one,
// and emptied ones are closed. Terminals several spaces hold stay, and catchall terminals sharing
// a repo are pointed out.
// "Close idle shells" first picks how long a shell must have been idle (no key typed nor output on its
// terminal, see `IDLE_SCRIPT`): any time, or 1, 2, 3, 5, 8, 13 or 21 hours. Then it shows each zsh or bash
// pane at its prompt idle that long in turn (see `idleShells`) and asks to close it, close it and all the
// rest, keep it, or stop; then focus goes back where it was. A shell alone in a tab with one agent is left alone.
// "Balance panes" (also props { balance: true }, what jm-tidy-balance opens on cmd-alt-=) gives every pane of the
// shown tab the same size (rebalance.js). With props { auto: true } (an invisible floating block of jm-main) it
// stays alive and balances every tab a pane was opened in or closed from, once Herdr has written the new split.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { checking, closeOverlay, exec, focused, hc, home, notify, panes, props, run, spaces, theme } from "herdr";
import { changedTabs } from "./balance.js";
import { balanceTab } from "./rebalance.js";
import {
  IDLE_HOURS,
  IDLE_SCRIPT,
  baseName,
  freshId,
  idleShells,
  matches,
  offersNewTab,
  parseIdle,
  shellsIdleFor,
  spaceChoices,
  tabChoices,
} from "./move.js";

const TITLE = "Tidy";
const MAX_ROWS = 12;
const ROW_HEIGHT = 28;
const WAIT_MS = 5000;
/**
 * When a tab is balanced after a pane opens or closes: at once, then again a moment later, since Herdr has not always
 * written the new split by the render that sees the pane; the second pass changes nothing when the first was right.
 */
const SETTLE_MS = [0, 300];

/**
 * @typedef {{ kind: "tab", tab: any } | { kind: "new-tab", space: any } | { kind: "new-space", folder?: string, name?: string }} Target
 * @typedef {{ path: string, name: string }} Home the space holding a folder
 * @typedef {{ kind: "close" | "all" | "keep" | "stop" }} Answer
 * @typedef {{ kind: "what", what: "tab" | "pane" } | { kind: "sort" } | { kind: "balance" } | { kind: "shells" } | { kind: "age", hours: number } | { kind: "space", space: any, folder?: string } | Answer | Target} Row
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
 * Sets the `jm.space` label of terminals to a space's folder, or removes it (null).
 * @param {string[]} terminals
 * @param {string | null} path
 */
const labelSpace = async (terminals, path) => {
  for (const terminal of terminals) {
    const r = await hc(["label", terminal, `jm.space=${path ?? ""}`]);
    if (r.code !== 0) {
      throw new Error(`hc label ${terminal}: ${r.stderr.trim()}`);
    }
  }
};

/**
 * The seconds each shell's terminal has been idle, by terminal, read on its machine; shells it cannot read are left out.
 * @param {any[]} shells panes
 * @returns {Promise<Map<string, number>>}
 */
const idleTimes = async (shells) => {
  const machineOf = (/** @type {any} */ p) => spaces().find((s) => s.tabs.some((t) => t.id === p.tab))?.machine ?? null;
  /** @type {Map<string | null, Map<string, string>>} terminal by pid, by machine */
  const byMachine = new Map();
  for (const p of shells) {
    const r = await hc(["get", p.terminal, "--json"]);
    const pid = r.code === 0 ? JSON.parse(r.stdout).pid : null;
    if (pid) {
      const machine = machineOf(p);
      byMachine.set(machine, (byMachine.get(machine) ?? new Map()).set(String(pid), p.terminal));
    }
  }
  /** @type {Map<string, number>} */
  const idle = new Map();
  for (const [machine, terminals] of byMachine) {
    try {
      const r = await exec("sh", ["-c", IDLE_SCRIPT, "sh", ...terminals.keys()], { on: machine });
      for (const [pid, seconds] of parseIdle(r.stdout)) {
        idle.set(/** @type {string} */ (terminals.get(pid)), seconds);
      }
    } catch {
      // Unknown idle times: those shells are only offered for any time.
    }
  }
  return idle;
};

/**
 * A terminal's labels.
 * @param {string} terminal
 * @returns {Promise<Record<string, string>>}
 */
const labels = async (terminal) => {
  const r = await hc(["get", terminal, "--json"]);
  if (r.code !== 0) {
    throw new Error(`hc get ${terminal}: ${r.stderr.trim()}`);
  }
  return JSON.parse(r.stdout).labels ?? {};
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
    await until(cx, async () => !(await labels(terminal))["herdr.space"], `${terminal} to park`);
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
 * Carries out `space plan`: moves every terminal not in its space there, labelled with it, making a
 * Herdr space once per space without one, then closes the emptied spaces. Returns what it did and left.
 * @param {any} cx
 * @returns {Promise<{ moves: number, made: number, ambiguous: number, suggestions: { repo: string, terminals: string[] }[] }>}
 */
const sortSpaces = async (cx) => {
  const plan = JSON.parse(await spaceCommand(["plan", "--json"]));
  const shown = spaces().find((s) => s.active);
  const was = focused();
  /** @type {Map<string, string>} Herdr spaces made, by space folder */
  const made = new Map();
  for (const move of plan.moves) {
    const id = move.to.herdrSpace ?? made.get(move.to.path);
    const space = id ? spaces().find((s) => s.id === id) : null;
    const tab = await moveTerminals(cx, move.terminals, space ? { kind: "new-tab", space } : { kind: "new-space" });
    const named = !/^\d+$/.test(move.from.tabName);
    run("tab.rename", { id: tab, name: move.whole && named ? move.from.tabName : "" });
    if (!space) {
      const now = spaces().find((s) => s.tabs.some((t) => t.id === tab));
      if (now) {
        run("space.rename", { id: now.id, name: move.to.name });
        made.set(move.to.path, now.id);
      }
    }
    await labelSpace(move.terminals, move.to.path);
  }
  const sources = [...new Set(plan.moves.map((m) => m.from.space))].map((id) => ({ id }));
  tidyUp(sources, shown, was);
  return { moves: plan.moves.length, made: made.size, ambiguous: plan.ambiguous.length, suggestions: plan.suggestions };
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

export default class Move extends View {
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
    this.picksWhat = true;
    /** @type {"tab" | "pane" | null} */
    this.what = null;
    /** @type {"move" | "sort"} */
    this.action = "move";
    /** @type {{ queue: string[], total: number, closed: number, current: any, was: any } | null} the idle shells being reviewed */
    this.review = null;
    /** Whether it asks how long the shells to close must have been idle. */
    this.picksAge = false;
    /** @type {Map<string, number> | null} the seconds each idle shell has been idle, by terminal, null until read */
    this.ages = null;
    this.space = null;
    this.moving = false;
    this.filter = "";
    this.at = 0;
    this.input = InputState.new({ placeholder: "Filter…" });
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      this.at = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.choose(this.rows()[this.at], cx));
    this.input.focus();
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
    while (review.queue.length) {
      const terminal = review.queue.shift();
      const pane = panes().find((p) => p.terminal === terminal);
      if (pane && pane.program?.shell) {
        review.current = pane;
        showPane(pane);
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
   * The terminals that move.
   * @returns {string[]}
   */
  terminals() {
    return this.what === "pane" ? [this.pane.terminal] : this.tabTerminals;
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
   * The current step's choices, filtered: what to move, spaces then a new one, or a new tab then tabs.
   * @returns {Row[]}
   */
  rows() {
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
    if (!this.what) {
      const shells = idleShells(spaces(), panes()).length;
      return /** @type {Row[]} */ ([
        ...(this.pane ? [{ kind: "what", what: "pane" }] : []),
        ...(this.tabTerminals.length ? [{ kind: "what", what: "tab" }] : []),
        { kind: "sort" },
        ...(shells ? [{ kind: "shells" }] : []),
        ...(this.tabTerminals.length > 1 ? [{ kind: "balance" }] : []),
      ]).filter((r) =>
        matches(
          r.kind === "what"
            ? r.what
            : r.kind === "shells"
              ? "close idle shells"
              : r.kind === "balance"
                ? "balance panes"
                : "sort out spaces",
          this.filter,
        ),
      );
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
      this.ages = null;
      this.step(null);
      cx.spawn(async (cx) => {
        this.ages = await idleTimes(idleShells(spaces(), panes()));
        cx.notify();
      });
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
      this.review = { queue, total: queue.length, closed: 0, current: null, was: focused() };
      this.nextShell(cx);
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
          const { moves, made, ambiguous, suggestions } = await sortSpaces(cx);
          const left = [
            ...(ambiguous ? [`${ambiguous} terminal(s) in a repo several spaces link stayed.`] : []),
            ...suggestions.map(
              (s) => `${s.terminals.length} catchall terminals share ${baseName(s.repo)}: \`msc\` a space for them?`,
            ),
          ].join(" ");
          notify({
            title: TITLE,
            body:
              (moves
                ? `Sorted out spaces: ${moves} move(s), ${made} new space(s).`
                : "Every tab and pane is already in its space.") + (left ? ` ${left}` : ""),
            level: moves ? "success" : "info",
          });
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
    // terminal.keep names a new tab after its terminal ("t67"); "" gives it its number back.
    const name = row.kind === "tab" ? null : this.what === "tab" && this.tab.named ? this.tab.name : "";
    cx.spawn(async (cx) => {
      try {
        const tab = await moveTerminals(cx, this.terminals(), row);
        if (name !== null) {
          run("tab.rename", { id: tab, name });
        }
        const home = this.homes[this.what];
        const now = spaces().find((s) => s.tabs.some((t) => t.id === tab));
        if (row.kind === "new-space" && row.name && now) {
          run("space.rename", { id: now.id, name: row.name });
        }
        const intoHome =
          home &&
          ((row.kind === "new-space" && row.folder === home.path) ||
            now?.id === herdrSpaceOf(spaces(), home, this.source.machine ?? null)?.id);
        await labelSpace(this.terminals(), intoHome ? home.path : null);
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
   * In auto mode, balances the tabs whose panes changed since the last render, see `SETTLE_MS`.
   * @param {any} cx
   */
  watch(cx) {
    const { counts, changed } = changedTabs(this.counts, panes());
    this.counts = counts;
    if (checking() || !changed.length) {
      return;
    }
    for (const ms of SETTLE_MS) {
      cx.timer.after(ms, () => {
        for (const tab of changed) {
          const machine = spaces().find((s) => s.tabs.some((t) => t.id === tab))?.machine ?? null;
          balanceTab(tab, machine).catch((e) => console.log(`jm-tidy: balancing ${tab}: ${e?.message ?? e}`));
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
    const shortPath = (/** @type {string} */ f) =>
      !this.source?.machine && (f === home() || f.startsWith(`${home()}/`)) ? `~${f.slice(home().length)}` : f;

    /** @param {Row} r */
    const label = (r) => {
      switch (r.kind) {
        case "what":
          return r.what === "pane"
            ? ["Current pane", paneName]
            : ["Current tab", `${this.tab?.name ?? ""} · ${this.tabTerminals.length} pane(s)`];
        case "sort":
          return ["Sort out spaces", "every terminal to its space, by label, else folder"];
        case "shells":
          return ["Close idle shells", "each zsh or bash pane at its prompt, one at a time"];
        case "balance":
          return ["Balance panes", `every pane of this tab the same size (⌥⌘=)`];
        case "age": {
          const shells = idleShells(spaces(), panes());
          return [
            ageName(r.hours),
            this.ages || r.hours === 0
              ? `${shellsIdleFor(shells, this.ages ?? new Map(), r.hours).length} shell(s)`
              : "reading…",
          ];
        }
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
        .child(div().text_size(11).text_color(t.dim).child(hint));
    };

    return v_flex()
      .id("jm-tidy")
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
          if (this.picksAge) {
            this.picksAge = false;
            this.step(null);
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
            review
              ? `Close this shell? ${review.total - review.queue.length} of ${review.total}`
              : this.what === "pane"
                ? `Pane "${paneName}"`
                : this.what === "tab"
                  ? `Tab "${this.tab?.name ?? ""}"`
                  : "Tidy…",
          ),
      )
      .child(
        div()
          .px(4)
          .truncate()
          .text_color(t.dim)
          .child(
            review
              ? `${review.current?.cwd ? shortPath(review.current.cwd) : ""} · ${spaces().find((s) => s.tabs.some((t) => t.id === review.current?.tab))?.name ?? ""}`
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
