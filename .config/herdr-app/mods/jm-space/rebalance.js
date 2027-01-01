// @ts-check
// Gives every pane of a tab the same size along both axes. Herdr's pane.resize only drags one divider by pixels, so
// this edits the tab's split tree in herdr-core's undocumented "herdr-app" doc (doc.get/doc.set over `hc connect`),
// refusing any shape it doesn't know (see balance.js).

import { exec, hc, setShared, shared, terminals } from "herdr";
import { balance, blocks, chromeOf, differs, dragged, findTab, leaves, localId, parseWeight } from "./balance.js";

const DOC = "herdr-app";
/** How often, and how many times, the doc is read again while it doesn't hold the tab's new panes yet. */
const POLL_MS = 15;
const POLLS = 40;
/**
 * How many times, `WATCH_MS` apart, the doc is checked once balanced, balancing again when it changed: the app writes
 * a close in steps and can put its own sizes back over the balance.
 */
const WATCH_MS = 30;
const WATCHES = 10;
/** How often, and how many times at most, the rows are read once the doc changed, until the app settled them. */
const SETTLE_MS = 30;
const SETTLES = 20;
const STEADY = 2;
/** The most rows a pane given lines asks beyond them, either way. */
const MAX_EXTRA = 3;
/** The shared value keeping what the balances learned, `{ chrome, extra }`, for every copy of the mod and the next start. */
const LEARNED = "jm-space.lines-fit";
/** Where the first version kept it, wrongly: cleared. */
const FORMER = "jm-space.balance";
/** The shared value telling which tab a balance is working on, `{ tab, at }`, so another leaves it alone meanwhile. */
const BALANCING = "jm-space.balancing";
/** How long a balance of a tab keeps the others off it, in case it never says it is done. */
const BALANCING_MS = 3000;
/** How many times a pane given lines asks again for the rows it still lacks or has too many. */
const FIXES = 3;

/**
 * The rows a pane takes beyond its terminal's (see `Heights`), learned from the panes' rows once a balance gave them
 * unequal heights: the same in every tab, as the layout draws every pane alike.
 * @type {number | null}
 */
let chrome = null;
/** The rows added to what a pane given lines asks, as measured: the chrome fitted is off by up to a row. */
let extra = 0;

/** Reads what the balances learned (`LEARNED`), when this copy knows nothing yet. */
function recall() {
  if (shared(FORMER) !== null && shared(FORMER) !== undefined) setShared(FORMER, null);
  const learned = /** @type {any} */ (shared(LEARNED));
  if (chrome === null && Number.isFinite(learned?.chrome)) {
    chrome = learned.chrome;
    extra = Number.isFinite(learned.extra) ? Math.max(-MAX_EXTRA, Math.min(MAX_EXTRA, learned.extra)) : 0;
  }
}

/**
 * One JSON-RPC call to herdr-core. `exec` has no stdin, so sh pipes the request in.
 * @param {string} method
 * @param {Record<string, unknown>} params
 * @returns {Promise<any>}
 */
async function rpc(method, params) {
  const request = JSON.stringify({ jsonrpc: "2.0", id: 1, method, params });
  const r = await exec("/bin/sh", ["-c", 'printf "%s\\n" "$1" | hc connect --json', "sh", request], {
    timeout: 10_000,
  });
  const line = r.stdout.split("\n").find((l) => l.trim());
  if (!line) throw new Error(`hc connect gave no reply: ${r.stderr.trim()}`);
  const reply = JSON.parse(line);
  if (reply.error) throw new Error(`${method}: ${reply.error.message ?? JSON.stringify(reply.error)}`);
  return reply.result;
}

/** The label giving a pane its number of lines, or its percentage of its column (`70%`), kept by the balance (jm-pane-lines). */
export const LINES_LABEL = "jm.lines";
/** The weight of an agent's pane when its terminal has no `LINES_LABEL`: at least 70% of its column. */
export const AGENT_WEIGHT = "> 70%";

/**
 * The address of a block's terminal; `machine`'s doc names its terminals bare.
 * @param {import("./balance.js").SplitNode} block
 * @param {string | null} machine
 * @returns {string | undefined}
 */
function addressOf(block, machine) {
  const id = /** @type {any} */ (block.content)?.terminal;
  return id ? (machine ? `${machine}/${id}` : id) : undefined;
}

/**
 * Reads the rows each terminal of `root` shows into `rows`, those not read yet: `terminals()` has no size, as
 * `hc ls` has none, so `hc get` tells.
 * @param {import("./balance.js").SplitNode} root
 * @param {string | null} machine
 * @param {Map<string, number>} rows
 */
async function readRows(root, machine, rows) {
  const missing = /** @type {string[]} */ (
    blocks(root)
      .map((block) => addressOf(block, machine))
      .filter((address) => address && !rows.has(address))
  );
  await Promise.all(
    missing.map(async (address) => {
      const r = await hc(["get", address, "--json"]);
      const n = r.code === 0 ? Number(JSON.parse(r.stdout).rows) : NaN;
      if (Number.isFinite(n) && n > 0) rows.set(address, n);
    }),
  );
}

/**
 * Each pane's rows, as read before balancing (`readRows`), and given lines, from its terminal's label.
 * @param {string | null} machine
 * @param {Map<string, number>} rows
 * @returns {import("./balance.js").Heights}
 */
function heights(machine, rows) {
  const byAddress = new Map(terminals().map((t) => [t.address, t]));
  /** @param {import("./balance.js").SplitNode} block */
  const terminalOf = (block) => {
    const address = addressOf(block, machine);
    const id = /** @type {any} */ (block.content)?.terminal;
    return (address && byAddress.get(address)) ?? byAddress.get(id);
  };
  /** @param {import("./balance.js").SplitNode} block */
  const weightOf = (block) => {
    const t = terminalOf(block);
    const value = t?.labels?.[LINES_LABEL] ?? "";
    return value === "" ? (t?.program?.agent ? parseWeight(AGENT_WEIGHT) : null) : parseWeight(value);
  };
  return {
    chrome: chrome ?? 0,
    rows: (block) => rows.get(addressOf(block, machine) ?? ""),
    lines: (block) => {
      const weight = weightOf(block);
      return weight?.op === "=" && !weight.percent ? weight.value : undefined;
    },
    percent: (block) => {
      const weight = weightOf(block);
      return weight?.op === "=" && weight.percent ? weight.value : undefined;
    },
    bound: (block) => {
      const weight = weightOf(block);
      return weight && weight.op !== "=" ? { op: weight.op, value: weight.value, percent: weight.percent } : undefined;
    },
  };
}

/**
 * Gives every pane of the tab the same size, a pane given lines (`LINES_LABEL`) keeping them. With `panes`, the number of panes the app shows in it, and `sleep`, first
 * waits, up to `POLLS` reads of the doc `POLL_MS` apart, for the doc to hold that many, since the app writes a new
 * split there a moment after showing it; then, once balanced, checks it `WATCHES` times, balancing it again when the app
 * changed it.
 * @param {string} tabId as the app shows it
 * @param {string | null} machine
 * @param {{ panes?: number, sleep?: (ms: number) => Promise<void> }} [options]
 * @returns {Promise<void>}
 */
export async function balanceTab(tabId, machine, options = {}) {
  const on = machine ? { on: machine } : {};
  const id = localId(tabId, machine);
  const read = async () => {
    const { value, version } = await rpc("doc.get", { name: DOC, ...on });
    const tab = findTab(value, id);
    if (!tab.root) throw new Error(`tab ${id} has no root`);
    return { value, version, tab };
  };
  /** The rows each pane showed before the first balance: what its column shares, whatever the balance makes them. */
  const rows = new Map();
  /** Each pane's heights, those given lines asking `extra` more. */
  const sized = () => {
    const given = heights(machine, rows);
    return {
      ...given,
      lines: (/** @type {import("./balance.js").SplitNode} */ block) => {
        const lines = given.lines(block);
        return lines === undefined ? undefined : Math.max(1, lines + extra);
      },
      bound: (/** @type {import("./balance.js").SplitNode} */ block) => {
        const bound = given.bound(block);
        return bound && !bound.percent ? { ...bound, value: Math.max(1, bound.value + extra) } : bound;
      },
    };
  };
  /**
   * Learns the chrome from the rows the panes of `root` show now, when its columns' panes have unequal heights.
   * @param {import("./balance.js").SplitNode} root
   */
  const measure = async (root) => {
    const now = new Map();
    await readRows(root, machine, now);
    const fitted = chromeOf(root, (block) => now.get(addressOf(block, machine) ?? ""));
    if (fitted !== null) chrome = fitted;
  };
  /**
   * The rows the panes of `root` given lines lack on average (negative when they have too many), as they show now.
   * @param {import("./balance.js").SplitNode} root
   */
  const linesOff = async (root) => {
    const now = new Map();
    await readRows(root, machine, now);
    const given = heights(machine, now);
    const offs = blocks(root)
      .map((block) => [given.lines(block), given.rows(block)])
      .filter(([lines, shown]) => lines !== undefined && shown !== undefined)
      .map(([lines, shown]) => /** @type {number} */ (lines) - /** @type {number} */ (shown));
    return offs.length ? offs.reduce((a, b) => a + b, 0) / offs.length : 0;
  };
  /**
   * Balances the tab of `doc` again, and tells whether that changed its sizes.
   * @param {Awaited<ReturnType<typeof read>>} doc
   * @returns {Promise<boolean>}
   */
  const write = async (doc) => {
    await readRows(doc.tab.root, machine, rows);
    if (chrome === null) await measure(doc.tab.root);
    for (let attempt = 1; ; attempt++) {
      const root = balance(doc.tab.root, sized());
      if (!differs(root, doc.tab.root)) return false;
      doc.tab.root = root;
      try {
        await rpc("doc.set", { name: DOC, value: doc.value, version: doc.version, ...on });
        return true;
      } catch (e) {
        // The app wrote in between: read the new version and retry once.
        if (attempt >= 2) throw e;
        doc = await read();
      }
    }
  };
  /**
   * The rows the terminals of `root` show now, by address, as JSON to compare.
   * @param {import("./balance.js").SplitNode} root
   */
  const shown = async (root) => {
    const now = new Map();
    await readRows(root, machine, now);
    return JSON.stringify([...now].sort());
  };
  /**
   * Waits for the app to give the panes of `root` their new rows: until they differ from `before`, then `STEADY` reads
   * in a row, `SETTLE_MS` apart, agree; at most `SETTLES` reads.
   * @param {import("./balance.js").SplitNode} root
   * @param {string} before what `shown` gave before the sizes changed
   * @param {(ms: number) => Promise<void>} sleep
   */
  const settle = async (root, before, sleep) => {
    let last = before;
    let same = 0;
    for (let polls = 0; polls < SETTLES; polls++) {
      await sleep(SETTLE_MS);
      const seen = await shown(root);
      if (seen === before && last === before) continue;
      same = seen === last ? same + 1 : 1;
      if (same >= STEADY) return;
      last = seen;
    }
  };
  /**
   * Balances `doc`'s tab, then waits for the app to show it when it changed.
   * @param {Awaited<ReturnType<typeof read>>} doc
   * @param {((ms: number) => Promise<void>) | undefined} sleep
   */
  const apply = async (doc, sleep) => {
    const before = sleep ? await shown(doc.tab.root) : "";
    if ((await write(doc)) && sleep) await settle(doc.tab.root, before, sleep);
  };
  const { panes, sleep } = options;
  const busy = /** @type {any} */ (shared(BALANCING));
  if (busy?.tab === id && Date.now() - busy.at < BALANCING_MS) return;
  setShared(BALANCING, { tab: id, at: Date.now() });
  try {
    recall();
    let doc = await read();
    for (let polls = 0; panes && sleep && leaves(doc.tab.root) !== panes && polls < POLLS; polls++) {
      await sleep(POLL_MS);
      doc = await read();
    }
    const lined = blocks(doc.tab.root).some((block) => heights(machine, rows).lines(block) !== undefined);
    await apply(doc, lined ? sleep : undefined);
    if (lined && sleep) {
      // With what earlier balances learned, the lines fit at once. Else the chrome is learned from the heights this
      // balance gave (once), then a pane given lines asks for the rows it still lacks or has too many (the terminal
      // floors its rows); what fits is kept for the next balances.
      for (let fixes = 0; fixes <= FIXES; fixes++) {
        doc = await read();
        const off = Math.round(await linesOff(doc.tab.root));
        if (off === 0) {
          setShared(LEARNED, { chrome, extra });
          break;
        }
        if (fixes === FIXES) break;
        if (chrome === null) {
          await measure(doc.tab.root);
        } else {
          extra = Math.max(-MAX_EXTRA, Math.min(MAX_EXTRA, extra + off));
        }
        await apply(doc, sleep);
      }
    }
    for (let watches = 0; sleep && watches < WATCHES; watches++) {
      await sleep(WATCH_MS);
      await write(await read());
    }
  } finally {
    setShared(BALANCING, null);
  }
}

/**
 * Records the share of their column each pane of the tab was dragged to, as its `LINES_LABEL` percentage (`35%`), so
 * the balances keep it: the panes whose share moved away from what the balance makes of the tab. Nothing while a
 * balance works on the tab, as it moves the panes itself.
 * @param {string} tabId as the app shows it
 * @param {string | null} machine
 * @returns {Promise<string[]>} the terminals given a percentage
 */
export async function recordDrag(tabId, machine) {
  const id = localId(tabId, machine);
  const busy = /** @type {any} */ (shared(BALANCING));
  if (busy?.tab === id && Date.now() - busy.at < BALANCING_MS) return [];
  recall();
  const { value } = await rpc("doc.get", { name: DOC, ...(machine ? { on: machine } : {}) });
  const root = findTab(value, id).root;
  if (!root || leaves(root) < 2) return [];
  const rows = new Map();
  await readRows(root, machine, rows);
  const given = heights(machine, rows);
  const balanced = balance(root, {
    ...given,
    lines: (block) => {
      const lines = given.lines(block);
      return lines === undefined ? undefined : Math.max(1, lines + extra);
    },
  });
  /** @type {string[]} */
  const recorded = [];
  for (const { block, percent } of dragged(root, balanced)) {
    const address = addressOf(block, machine);
    if (!address) continue;
    const r = await hc(["label", address, `${LINES_LABEL}=${percent}%`]);
    if (r.code === 0) recorded.push(address);
  }
  return recorded;
}
