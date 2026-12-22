// @ts-check
// Gives every pane of a tab the same size along both axes. Herdr's pane.resize only drags one divider by pixels, so
// this edits the tab's split tree in herdr-core's undocumented "herdr-app" doc (doc.get/doc.set over `hc connect`),
// refusing any shape it doesn't know (see balance.js).

import { exec, hc, terminals } from "herdr";
import { balance, blocks, chromeOf, differs, findTab, leaves, localId } from "./balance.js";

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
/** How long the app takes to give the panes their new rows once the doc changed, before they are measured. */
const SETTLE_MS = 250;
/** How many times a pane given lines asks again for the rows it still lacks or has too many. */
const FIXES = 3;

/**
 * The rows a pane takes beyond its terminal's (see `Heights`), learned from the panes' rows once a balance gave them
 * unequal heights: the same in every tab, as the layout draws every pane alike.
 * @type {number | null}
 */
let chrome = null;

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

/** The label giving a pane its number of lines, kept by the balance (jm-pane-lines). */
export const LINES_LABEL = "jm.lines";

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
  /** @param {unknown} value */
  const positive = (value) => {
    const n = Number(value);
    return Number.isFinite(n) && n > 0 ? n : undefined;
  };
  return {
    chrome: chrome ?? 0,
    rows: (block) => rows.get(addressOf(block, machine) ?? ""),
    lines: (block) => {
      const address = addressOf(block, machine);
      const id = /** @type {any} */ (block.content)?.terminal;
      const t = (address && byAddress.get(address)) ?? byAddress.get(id);
      return positive(t?.labels?.[LINES_LABEL]);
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
  /** The rows added to what each pane given lines asks, as measured: the chrome fitted is off by up to a row. */
  let extra = 0;
  /** Each pane's heights, those given lines asking `extra` more. */
  const sized = () => {
    const given = heights(machine, rows);
    return {
      ...given,
      lines: (/** @type {import("./balance.js").SplitNode} */ block) => {
        const lines = given.lines(block);
        return lines === undefined ? undefined : Math.max(1, lines + extra);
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
  /** @param {Awaited<ReturnType<typeof read>>} doc */
  const write = async (doc) => {
    await readRows(doc.tab.root, machine, rows);
    if (chrome === null) await measure(doc.tab.root);
    for (let attempt = 1; ; attempt++) {
      const root = balance(doc.tab.root, sized());
      if (!differs(root, doc.tab.root)) return;
      doc.tab.root = root;
      try {
        await rpc("doc.set", { name: DOC, value: doc.value, version: doc.version, ...on });
        return;
      } catch (e) {
        // The app wrote in between: read the new version and retry once.
        if (attempt >= 2) throw e;
        doc = await read();
      }
    }
  };
  const { panes, sleep } = options;
  let doc = await read();
  for (let polls = 0; panes && sleep && leaves(doc.tab.root) !== panes && polls < POLLS; polls++) {
    await sleep(POLL_MS);
    doc = await read();
  }
  await write(doc);
  const lined = blocks(doc.tab.root).some((block) => heights(machine, rows).lines(block) !== undefined);
  if (lined && sleep) {
    // The lines fit only once the chrome is known: measured on the heights this balance gave, then balanced again,
    // then asked for the rows a pane given lines still lacks or has too many (the terminal floors its rows).
    await sleep(SETTLE_MS);
    doc = await read();
    await measure(doc.tab.root);
    for (let fixes = 0; fixes < FIXES; fixes++) {
      await write(doc);
      await sleep(SETTLE_MS);
      doc = await read();
      const off = await linesOff(doc.tab.root);
      if (Math.round(off) === 0) break;
      extra += Math.round(off);
    }
  }
  for (let watches = 0; sleep && watches < WATCHES; watches++) {
    await sleep(WATCH_MS);
    await write(await read());
  }
}
