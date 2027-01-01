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
// With props { movePane: terminal } (what a click on a pane outside its space opens in jm-spaces' tree), it goes straight
// to picking where that pane moves, the space holding its folder first. With { toHome: true } too (jm-pane's "wrong
// space" pill), it opens on the tabs of the Herdr space of the space holding its folder: a new tab or an existing one.
// With props { adopt: true } (what jm-space-adopt opens on cmd-shift-a), it lists this machine's terminals outside the
// shown Herdr space, those in another one's panes then those in no pane (parked, or a sub-agent in the background); the
// one picked moves into it as a new tab with `space adopt`, labeled with the space the shown Herdr space is of, else,
// in a Herdr space that is no space's, as the other moves do, unlabeled.
// "Arrange every terminal to its space (space arrange)…" opens a new tab of the shown space, named "arrange", running
// `space arrange` (nailgun on macOS, else nailgun-core) in an interactive zsh: it moves every terminal to its space (its
// label, else its folder), closes the emptied Herdr spaces and leaves the spaces without one, told once (`--ask-missing`
// asks), then goes back to
// the pane it was asked from (`--return-to`); the shell stays.
// "Close the idle shells…" first picks how long a shell must have been idle (no command started or ended in it,
// see `idleSeconds`): any time, or 1, 2, 3, 5, 8, 13 or 21 hours. Then it shows each zsh or bash
// pane at its prompt idle that long in turn (see `idleShells`), shown and focused, so it gets the focus frame, under a
// short popup (props { review }), and
// asks to close it, close it and all the rest, keep it, or stop; then focus goes back where it was. A shell alone in a tab with one agent is left alone.
// "Note on this tab, pane or space…" opens jm-note on the shown tab's note (its Pane and Space switch to theirs).
// "Balance the panes of this tab" (also props { balance: true }, what jm-space-balance opens on cmd-alt-=) gives every pane of the
// shown tab the same size (rebalance.js), a pane given lines (jm-pane-lines, cmd-alt-l, its `jm.lines` label)
// keeping them. With props { auto: true } (an invisible floating block of jm-main) it
// stays alive and balances every tab a pane was opened in or closed from, once Herdr has written the new split, and
// every tab whose panes' `jm.lines` changed (e.g. `nailgun mesh status --watch` sizing its own pane). Once a drag ends
// (any left mouse-up), the panes of the focused tab whose share of their column moved from the balance's get it as
// their `jm.lines` percentage (`35%`), so the balances keep the size dragged to.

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
  openOverlay,
  panes,
  props,
  run,
  spaces,
  terminals,
  theme,
} from "herdr";
import { changedLines, changedTabs } from "./balance.js";
import { balanceTab, LINES_LABEL, recordDrag } from "./rebalance.js";
import {
  IDLE_HOURS,
  adoptable,
  agentsToSplit,
  spaceLabelOf,
  baseName,
  freshId,
  idleShells,
  matches,
  offersNewTab,
  idleSeconds,
  shellsIdleFor,
  spaceChoices,
  tabChoices,
} from "./move.js";

const TITLE = "Space";
/** How long after a drag ends Herdr has written the tab's new sizes. */
const DRAG_SETTLE_MS = 300;
const MAX_ROWS = 12;
const ROW_HEIGHT = 28;
/**
 * The height of the popup reviewing the idle shells: its title, the shell's folder, the filter and its four answers,
 * so the shell it shows stays visible below it.
 */
const REVIEW_HEIGHT = 12 * 2 + 18 + 18 + 32 + 8 * 3 + 4 * ROW_HEIGHT + 8;
const WAIT_MS = 5000;

/**
 * @typedef {{ kind: "tab", tab: any } | { kind: "new-tab", space: any } | { kind: "new-space", folder?: string, name?: string }} Target
 * @typedef {{ path: string, name: string }} Home the space holding a folder
 * @typedef {{ kind: "close" | "all" | "keep" | "stop" }} Answer
 * @typedef {{ kind: "pane-tab" } | { kind: "split-agents" } | { kind: "rm" } | { kind: "what", what: "tab" | "pane" } | { kind: "sort" } | { kind: "balance" } | { kind: "lines" } | { kind: "note" } | { kind: "notes" } | { kind: "shells" } | { kind: "age", hours: number } | { kind: "space", space: any, folder?: string } | { kind: "adopt", terminal: string, name: string, where: string } | Answer | Target} Row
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

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

/**
 * Runs `space <args>` on a machine, through nailgun (macOS), else nailgun-core. Returns its output.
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
 * The name of an idle time choice.
 * @param {number} hours
 * @returns {string}
 */
const ageName = (hours) => (hours === 0 ? "Any idle shell" : `Idle for ${hours}h or more`);

/**
 * Balances the focused tab, telling when it fails.
 * @returns {Promise<void>}
 */
/**
 * Balances the focused tab.
 * @param {(ms: number) => Promise<void>} sleep
 */
const balanceFocused = async (sleep) => {
  const f = focused();
  if (!f?.tab) {
    return;
  }
  const machine = spaces().find((s) => s.id === f.space)?.machine ?? null;
  try {
    await balanceTab(f.tab, machine, { sleep });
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
    /** @type {Map<string, string> | null} the lines asked of each tab's panes at the last render, in auto mode */
    this.lines = null;
    if (this.auto) {
      return;
    }
    if (props()?.balance) {
      this.balanceOnly = true;
      if (checking()) {
        return;
      }
      cx.spawn(async (/** @type {any} */ task) => {
        await balanceFocused((/** @type {number} */ ms) => task.sleep(ms));
        this.close();
      });
      return;
    }
    const f = focused();
    this.source = spaces().find((s) => s.active);
    // props { movePane: terminal } (a click on a pane outside its space in jm-spaces' tree): that pane moves.
    const pinned = props()?.movePane ? panes().find((p) => p.terminal === props().movePane) : null;
    this.tab = this.source?.tabs.find((t) => (pinned ? t.id === pinned.tab : t.active));
    const own = panes().filter((p) => p.tab === this.tab?.id);
    this.tabTerminals = own.filter((p) => p.terminal).map((p) => /** @type {string} */ (p.terminal));
    this.modPanes = own.length - this.tabTerminals.length;
    this.pane = own.find((p) => p.terminal && p.terminal === (pinned?.terminal ?? f?.terminal));
    this.splitAgents = agentsToSplit(own);
    this.picksWhat = !this.pane || !pinned;
    /** @type {"tab" | "pane" | null} */
    this.what = this.picksWhat ? null : "pane";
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
          const home = this.homes[what];
          if (what === "pane" && pinned && props()?.toHome && home && !this.space) {
            const there = herdrSpaceOf(spaces(), home, this.source?.machine ?? null);
            if (there && there.id !== this.source?.id) {
              this.step(there);
            }
          }
          cx.notify();
        });
      }
    }
    /** @type {{ home: Home | null, read: boolean } | null} the space the shown Herdr space is of, while adopting */
    this.adopting = null;
    if (props()?.adopt) {
      this.startAdopting(cx);
    }
    const reviewing = props()?.review;
    if (reviewing) {
      this.review = { ...reviewing, total: reviewing.queue.length, closed: 0, current: null };
      this.nextShell(cx);
      return;
    }
    cx.timer.after(600, () => this.input.focus());
  }

  /**
   * Makes the filter field, empty, with `placeholder` (an input's placeholder cannot change).
   * @param {string} placeholder
   */
  makeInput(placeholder) {
    this.input = InputState.new({ placeholder });
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      this.at = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.choose(this.rows()[this.at], cx));
    this.input.focus();
  }

  /**
   * Starts picking a terminal to adopt into the shown Herdr space, reading the space it is a Herdr space of: the one
   * its terminals are labeled with, else the one holding its folder.
   * @param {any} cx
   */
  startAdopting(cx) {
    this.adopting = { home: null, read: false };
    const folder = spaceLabelOf(terminals(), panes(), this.source) ?? this.source?.folder;
    if (!folder || this.source?.machine) {
      this.adopting.read = true;
      return;
    }
    cx.spawn(async (cx) => {
      const adopting = /** @type {NonNullable<typeof this.adopting>} */ (this.adopting);
      adopting.home = await homeOf(folder, null);
      adopting.read = true;
      cx.notify();
    });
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
        // Shown and focused, never zoomed: alone in its tab, a pane gets no focus frame (`focus_lone: false`).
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
        return ["Arrange every terminal to its space (space arrange)…", "by its label, else its folder, in a new tab"];
      case "shells":
        return ["Close the idle shells…", "each zsh or bash pane at its prompt, one at a time"];
      case "balance":
        return ["Balance the panes of this tab", "every pane the same size (⌥⌘=)"];
      case "lines":
        return ["Set the balance weight of this pane…", "lines or %, > at least, < at most (⌥⌘L)"];
      case "note":
        return ["Note on this tab, pane or space…", "shown in blue (⌘⇧N)"];
      case "notes":
        return ["Delete notes…", "pick the ones to delete, from every space"];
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
   * The current step's choices, filtered: what to move, spaces then a new one, or a new tab then tabs.
   * @returns {Row[]}
   */
  rows() {
    if (this.adopting) {
      return adoptable(terminals(), panes(), spaces(), this.source?.id ?? "", home())
        .map((t) => /** @type {Row} */ ({ kind: "adopt", ...t }))
        .filter((r) => r.kind === "adopt" && matches(`${r.name} ${r.where}`, this.filter));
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
        ...(this.pane && this.tabTerminals.length > 1 ? [{ kind: "lines" }] : []),
        ...(this.tabTerminals.length ? [{ kind: "note" }] : []),
        { kind: "notes" },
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
    if (row.kind === "adopt") {
      this.adopt(row.terminal, cx);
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
    if (row.kind === "sort") {
      // `space arrange` goes back to the pane it was asked from once done, not to its own tab.
      const back = focused()?.terminal ? ` --return-to ${quote(focused().terminal)}` : "";
      run("tab.new", {
        space: this.source.id,
        name: "arrange",
        argv: [
          "/bin/zsh",
          "-ic",
          `if command -v nailgun > /dev/null 2>&1; then nailgun space herdr arrange${back}; else nailgun-core space herdr arrange${back}; fi; exec zsh -i`,
        ],
      });
      this.close();
      return;
    }
    if (row.kind === "note") {
      this.close();
      openOverlay({ mod: "jm-note", kind: "popup", at: "top", offset: 40, width: 640, height: 0.7 });
      return;
    }
    if (row.kind === "notes") {
      this.close();
      openOverlay({ mod: "jm-notes", kind: "popup", at: "top", offset: 40, width: 760, height: 0.7 });
      return;
    }
    if (row.kind === "lines") {
      this.close();
      openOverlay({
        mod: "jm-pane-lines",
        props: { terminal: this.pane.terminal },
        kind: "popup",
        at: "top",
        offset: 40,
        width: 420,
        height: 230,
      });
      return;
    }
    if (row.kind === "balance") {
      this.moving = true;
      cx.spawn(async (/** @type {any} */ task) => {
        await balanceFocused((/** @type {number} */ ms) => task.sleep(ms));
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
      // A popup cannot resize: a short one asks about each shell, so the shell it shows stays visible below it.
      openOverlay({
        mod: "jm-space",
        props: { review: { queue, was: focused() } },
        kind: "popup",
        at: "top",
        offset: 40,
        width: 760,
        height: REVIEW_HEIGHT,
      });
      this.close();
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
    cx.notify();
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
            "herdr",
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
            [
              "herdr",
              "label",
              ...(home && intoHome ? [home.path] : ["--clear"]),
              ...moving.flatMap((t) => ["--terminal", t]),
            ],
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
   * Moves a running terminal into the shown Herdr space as a new tab, then closes: with `space adopt`, labeled with
   * its space, else, in a Herdr space that is no space's (e.g. one opened by hand), as jm-space's other moves do, its
   * `jm.space` label dropped. Tells why when it cannot: still reading, or a Herdr space of another machine.
   * @param {string} terminal
   * @param {any} cx
   */
  adopt(terminal, cx) {
    const home = this.adopting?.home;
    if (!this.adopting?.read || this.source?.machine) {
      notify({
        title: TITLE,
        body: this.source?.machine
          ? `"${this.source.name}" is on ${this.source.machine}: only this machine's terminals move, into its Herdr spaces.`
          : "Still reading the space of this Herdr space: try again.",
        level: "error",
      });
      return;
    }
    this.moving = true;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        if (home) {
          await spaceCommand(["herdr", "adopt", home.path, terminal, "--name="]);
        } else {
          const tab = await moveTerminals(cx, [terminal], { kind: "new-tab", space: this.source });
          run("tab.rename", { id: tab, name: "" });
          await spaceCommand(["herdr", "label", "--clear", "--terminal", terminal]);
        }
      } catch (e) {
        notify({ title: TITLE, body: e instanceof Error ? e.message : String(e), level: "error" });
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
    const shown = panes();
    const { counts, changed: resized } = changedTabs(this.counts, shown);
    const { lines, changed: asked } = changedLines(this.lines, shown, terminals(), LINES_LABEL);
    this.counts = counts;
    this.lines = lines;
    const changed = [...new Set([...resized, ...asked])];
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

  /**
   * In auto mode, once a click or drag ends, records the share of their column the focused tab's panes were dragged
   * to (`recordDrag`), once Herdr wrote their new sizes.
   */
  recordDrag() {
    const f = focused();
    if (checking() || !f?.tab) {
      return;
    }
    const machine = spaces().find((s) => s.id === f.space)?.machine ?? null;
    const tab = f.tab;
    return (/** @type {any} */ task) =>
      (async () => {
        await task.sleep(DRAG_SETTLE_MS);
        try {
          await recordDrag(tab, machine);
        } catch (e) {
          console.log(`jm-space: recording the drag in ${tab}: ${e?.message ?? e}`);
        }
      })();
  }

  render(cx) {
    if (this.auto) {
      this.watch(cx);
      return div()
        .id("jm-space-auto")
        .on_window_mouse_up("left", (/** @type {any} */ _e, /** @type {any} */ cx) => {
          const work = this.recordDrag();
          if (work) {
            cx.spawn(work);
          }
        });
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
        case "pane-tab":
        case "split-agents":
        case "what":
        case "sort":
        case "shells":
        case "balance":
        case "lines":
        case "note":
        case "notes":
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
        case "close":
          return ["Close it", ""];
        case "all":
          return ["Close all", `this and the ${this.review?.queue.length ?? 0} other idle shell(s)`];
        case "keep":
          return ["Keep it", ""];
        case "stop":
          return ["Stop", "keep the rest"];
        case "adopt":
          return [r.name, r.where];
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
            this.adopting
              ? `Adopt a terminal into "${this.source?.name ?? ""}"`
              : review
                ? `Close this shell? ${review.total - review.queue.length} of ${review.total}`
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
            this.adopting
              ? !this.adopting.read
                ? "Reading its space…"
                : this.adopting.home
                  ? `As a new tab, labeled with the space "${this.adopting.home.name}" (space adopt)`
                  : this.source?.machine
                    ? `On ${this.source.machine}: only this machine's Herdr spaces adopt`
                    : "As a new tab (not a space's Herdr space, so unlabeled)"
              : review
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
          ? div().px(10).text_color(t.dim).child("Moving…")
          : v_flex()
              .flex_none()
              .children(shown.map((r, i) => row(r, first + i))),
      );
  }
}
