// @ts-check
// Gives every pane of a tab the same size along both axes. Herdr's pane.resize only drags one divider by pixels, so
// this edits the tab's split tree in herdr-core's undocumented "herdr-app" doc (doc.get/doc.set over `hc connect`),
// refusing any shape it doesn't know (see balance.js).

import { exec, terminals } from "herdr";
import { balance, differs, findTab, leaves, localId } from "./balance.js";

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

/** The label giving a pane its number of lines, kept by the balance (`jm-pane`'s shorter and taller). */
export const LINES_LABEL = "jm.lines";

/**
 * Each pane's rows and given lines, from its terminal as Herdr has it now; `machine`'s doc names its terminals bare.
 * @param {string | null} machine
 * @returns {import("./balance.js").Heights}
 */
function heights(machine) {
  const byAddress = new Map(terminals().map((t) => [t.address, t]));
  /** @param {import("./balance.js").SplitNode} block */
  const terminal = (block) => {
    const id = /** @type {any} */ (block.content)?.terminal;
    return id ? (byAddress.get(machine ? `${machine}/${id}` : id) ?? byAddress.get(id)) : undefined;
  };
  /** @param {unknown} value */
  const positive = (value) => {
    const n = Number(value);
    return Number.isFinite(n) && n > 0 ? n : undefined;
  };
  return {
    rows: (block) => positive(terminal(block)?.rows),
    lines: (block) => positive(terminal(block)?.labels?.[LINES_LABEL]),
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
  /** @param {Awaited<ReturnType<typeof read>>} doc */
  const write = async (doc) => {
    for (let attempt = 1; ; attempt++) {
      const root = balance(doc.tab.root, heights(machine));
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
  for (let watches = 0; sleep && watches < WATCHES; watches++) {
    await sleep(WATCH_MS);
    await write(await read());
  }
}
