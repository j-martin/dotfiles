// node --test mods/jm-space/balance.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  balance,
  blocks,
  changedLines,
  changedTabs,
  chromeOf,
  fitChrome,
  differs,
  dragged,
  findTab,
  leaves,
  localId,
  parseWeight,
  UnknownShape,
} from "./balance.js";

const pane = (id, weight) => ({
  type: "block",
  id,
  content: { terminal: id },
  ...(weight ? { size: { weight } } : {}),
});
const weights = (node) => node.children.map((k) => k.size.weight);

test("row with a nested row: every pane gets the same width", () => {
  const root = {
    type: "row",
    id: "r",
    children: [pane("a", 0.5), { type: "row", id: "n", size: { weight: 0.5 }, children: [pane("b"), pane("c")] }],
  };
  const out = balance(root);
  assert.deepEqual(weights(out), [1 / 3, 2 / 3]);
  assert.deepEqual(weights(out.children[1]), [0.5, 0.5]);
  assert.equal(root.children[0].size.weight, 0.5, "input is not mutated");
});

test("evens both axes at once in a mixed tree", () => {
  // A | (B over C over D): A takes 1/2 width, B/C/D 1/3 height each.
  const right = {
    type: "column",
    id: "col",
    size: { weight: 0.8 },
    children: [pane("b", 0.7), pane("c", 0.2), pane("d", 0.1)],
  };
  const out = balance({ type: "row", id: "r", children: [pane("a", 0.2), right] });
  assert.deepEqual(weights(out), [0.5, 0.5]);
  assert.deepEqual(weights(out.children[1]), [1 / 3, 1 / 3, 1 / 3]);
});

test("a balanced tree does not differ beyond f32 noise", () => {
  const root = {
    type: "column",
    id: "c",
    children: [pane("a", 0.3333333432674408), pane("b", 0.3333333432674408), pane("c", 0.3333333432674408)],
  };
  assert.equal(differs(balance(root), root), false);
  assert.equal(differs(root, { ...root, children: [pane("a", 0.6), ...root.children.slice(1)] }), true);
});

test("refuses shapes it doesn't know", () => {
  assert.throws(() => balance({ type: "stack", children: [pane("a")] }), UnknownShape);
  assert.throws(() => balance({ type: "row", children: [] }), UnknownShape);
  assert.throws(
    () => balance({ type: "row", children: [{ ...pane("a"), size: { px: 200 } }, pane("b")] }),
    UnknownShape,
  );
});

test("finds remote tabs by their bare id", () => {
  assert.equal(localId("box/t1", "box"), "t1");
  assert.equal(localId("t1", null), "t1");
  const doc = { spaces: [{ tabs: [{ id: "t0" }] }, { tabs: [{ id: "t1", root: pane("a") }] }] };
  assert.equal(findTab(doc, "t1").root.id, "a");
  assert.throws(() => findTab(doc, "nope"), UnknownShape);
});

test("changedTabs: nothing on the first call", () => {
  assert.deepEqual(changedTabs(null, [{ tab: "a" }, { tab: "a" }]).changed, []);
});

test("changedTabs: a tab gaining or losing a pane, while it keeps several", () => {
  const before = new Map([
    ["a", 2],
    ["b", 3],
    ["c", 2],
  ]);
  const now = [{ tab: "a" }, { tab: "a" }, { tab: "a" }, { tab: "b" }, { tab: "b" }, { tab: "c" }];
  assert.deepEqual(changedTabs(before, now).changed, ["a", "b"]);
});

test("changedTabs: a new tab is left alone", () => {
  assert.deepEqual(changedTabs(new Map(), [{ tab: "n" }, { tab: "n" }]).changed, []);
});

test("leaves: counts the panes of a split tree", () => {
  const block = { type: "block" };
  assert.equal(leaves(block), 1);
  assert.equal(leaves({ type: "row", children: [block, { type: "column", children: [block, block] }] }), 3);
});

/** Heights from `rows` and `lines`, by pane id. */
const heightsOf = (rows, lines = {}) => ({ rows: (b) => rows[b.id], lines: (b) => lines[b.id] });

test("a pane given lines keeps them, the others of its column sharing the rest", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b"), pane("c")] };
  const out = balance(root, heightsOf({ a: 20, b: 20, c: 20 }, { a: 10 }));
  assert.deepEqual(weights(out), [10 / 60, 25 / 60, 25 / 60]);
});

test("without lines, or with a pane's rows unknown, the column splits evenly", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b")] };
  assert.deepEqual(weights(balance(root, heightsOf({ a: 20, b: 20 }))), [0.5, 0.5]);
  assert.deepEqual(weights(balance(root, heightsOf({ a: 20 }, { a: 10 }))), [0.5, 0.5]);
});

test("a row in a column is as tall as its tallest pane given lines", () => {
  const row = { type: "row", id: "r", children: [pane("a"), pane("b")] };
  const root = { type: "column", id: "c", children: [row, pane("c")] };
  const out = balance(root, heightsOf({ a: 30, b: 30, c: 30 }, { a: 12, b: 6 }));
  assert.deepEqual(weights(out), [12 / 60, 48 / 60]);
  assert.deepEqual(weights(out.children[0]), [0.5, 0.5]);
});

test("the panes without lines keep a few rows each when the lines ask for too many", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b")] };
  const out = balance(root, heightsOf({ a: 10, b: 10 }, { a: 40 }));
  assert.deepEqual(weights(out), [40 / 43, 3 / 43]);
});

test("blocks lists the panes of a tree in order", () => {
  const root = {
    type: "row",
    children: [
      { type: "block", id: "a" },
      {
        type: "column",
        children: [
          { type: "block", id: "b" },
          { type: "block", id: "c" },
        ],
      },
    ],
  };
  assert.deepEqual(
    blocks(root).map((b) => b.id),
    ["a", "b", "c"],
  );
});

test("a pane given lines in a column of three keeps them, from the rows the panes show", () => {
  const block = (id) => ({ type: "block", id, size: { weight: 1 / 3 } });
  const root = {
    type: "row",
    children: [{ type: "column", size: { weight: 1 }, children: [block("a"), block("b"), block("c")] }],
  };
  const heights = { rows: () => 19, lines: (b) => (b.id === "b" ? 10 : undefined) };
  const weights = balance(root, heights).children[0].children.map((kid) => kid.size.weight * 57);
  assert.deepEqual(
    weights.map((w) => Math.round(w * 10) / 10),
    [23.5, 10, 23.5],
  );
});

test("changedLines: nothing on the first call", () => {
  const panes = [
    { tab: "a", terminal: "t1" },
    { tab: "a", terminal: "t2" },
  ];
  assert.deepEqual(changedLines(null, panes, [{ address: "t1", labels: { "jm.lines": "5" } }], "jm.lines").changed, []);
});

test("changedLines: a tab whose pane's lines changed, while it has several panes", () => {
  const panes = [
    { tab: "a", terminal: "t1" },
    { tab: "a", terminal: "t2" },
    { tab: "b", terminal: "t3" },
    { tab: "c", terminal: "t4" },
    { tab: "c", terminal: null },
  ];
  const at = (t1, t3) => [
    { address: "t1", labels: { "jm.lines": t1 } },
    { address: "t2", labels: {} },
    { address: "t3", labels: { "jm.lines": t3 } },
    { address: "t4" },
  ];
  const { lines } = changedLines(null, panes, at("5", "5"), "jm.lines");
  assert.deepEqual(changedLines(lines, panes, at("5", "5"), "jm.lines").changed, []);
  assert.deepEqual(changedLines(lines, panes, at("7", "9"), "jm.lines").changed, ["a"]);
});

test("fitChrome: the rows a pane takes beyond its terminal's, from panes of unequal heights", () => {
  // A column of 71 rows, each pane losing 5 to its header and padding, the rows its terminal shows floored.
  const samples = [0.4553571428571429, 0.08928571428571429, 0.4553571428571429, 0.3].map((share) => ({
    share,
    rows: Math.floor(share * 71 - 5),
  }));
  const chrome = fitChrome(samples);
  assert.ok(chrome !== null && chrome >= 4.5 && chrome < 6.5, `chrome ${chrome}`);
  assert.equal(
    fitChrome([
      { share: 0.5, rows: 30 },
      { share: 0.5, rows: 30 },
    ]),
    null,
    "equal heights tell nothing",
  );
});

test("a pane given lines gets them and its chrome, the others share the rest", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b"), pane("c")] };
  const heights = { ...heightsOf({ a: 27, b: 1, c: 27 }, { b: 5 }), chrome: 5 };
  const out = weights(balance(root, heights)).map((w) => w * 70);
  assert.ok(Math.abs(out[1] - 10) < 1e-9, `the lined pane's box is its 5 lines and 5 of chrome: ${out[1]}`);
  assert.ok(Math.abs(out[0] - 30) < 1e-9 && Math.abs(out[2] - 30) < 1e-9);
});

test("chromeOf: fitted from the first column whose panes have unequal heights", () => {
  const sized = (id, weight) => ({ ...pane(id), size: { weight } });
  const root = {
    type: "row",
    id: "r",
    children: [{ type: "column", id: "c", children: [sized("a", 0.45), sized("b", 0.1), sized("c", 0.45)] }],
  };
  const rows = { a: Math.floor(0.45 * 71 - 5), b: Math.floor(0.1 * 71 - 5), c: Math.floor(0.45 * 71 - 5) };
  const chrome = chromeOf(root, (b) => rows[b.id]);
  assert.ok(chrome !== null && chrome >= 4.5 && chrome < 6.5, `chrome ${chrome}`);
});

/** Heights from `rows`, `lines` and `percent`, by pane id. */
const percentOf = (rows, percent, lines = {}) => ({ ...heightsOf(rows, lines), percent: (b) => percent[b.id] });
const close = (actual, expected) =>
  assert.ok(
    actual.every((w, i) => Math.abs(w - expected[i]) < 1e-9),
    `${actual} is not ${expected}`,
  );

test("a pane given a percentage takes it, the others of its column sharing the rest", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b"), pane("c")] };
  close(weights(balance(root, percentOf({ a: 20, b: 20, c: 20 }, { a: 70 }))), [0.7, 0.15, 0.15]);
  close(weights(balance(root, percentOf({}, { a: 70 }))), [0.7, 0.15, 0.15]);
});

test("a percentage and lines in one column: the lines come out of what the percentage leaves", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b"), pane("c")] };
  close(weights(balance(root, percentOf({ a: 20, b: 20, c: 20 }, { a: 50 }, { b: 6 }))), [0.5, 0.1, 0.4]);
});

test("panes all given percentages share the column in proportion", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b")] };
  close(weights(balance(root, percentOf({}, { a: 70, b: 70 }))), [0.5, 0.5]);
});

test("the panes without a percentage keep a share each when it asks for too much", () => {
  const root = { type: "column", id: "c", children: [pane("a"), pane("b")] };
  close(weights(balance(root, percentOf({}, { a: 99 }))), [0.9, 0.1]);
});

test("a percentage in a row leaves the row's widths even", () => {
  const root = { type: "row", id: "r", children: [pane("a"), pane("b")] };
  close(weights(balance(root, percentOf({}, { a: 70 }))), [0.5, 0.5]);
});

test("a pane's weight reads as lines, a percentage, or a least or most of either", () => {
  assert.deepEqual(parseWeight("20"), { op: "=", value: 20, percent: false });
  assert.deepEqual(parseWeight(" > 70 % "), { op: ">", value: 70, percent: true });
  assert.deepEqual(parseWeight("<12"), { op: "<", value: 12, percent: false });
  assert.equal(parseWeight("100%"), null);
  assert.equal(parseWeight("=5"), null);
});

/** Heights from `rows` and `bound`, by pane id. */
const boundOf = (rows, bound) => ({ ...heightsOf(rows), bound: (b) => bound[b.id] });

test("a least percentage applies only when the even split gives less", () => {
  const two = {
    type: "column",
    children: [
      { type: "block", id: "a" },
      { type: "block", id: "b" },
    ],
  };
  const at = (value) => ({ a: { op: ">", value, percent: true } });
  close(weights(balance(two, boundOf({ a: 20, b: 20 }, at(70)))), [0.7, 0.3]);
  close(weights(balance(two, boundOf({ a: 20, b: 20 }, at(40)))), [0.5, 0.5]);
});

test("a most of lines applies only when the even split gives more", () => {
  const two = {
    type: "column",
    children: [
      { type: "block", id: "a" },
      { type: "block", id: "b" },
    ],
  };
  close(weights(balance(two, boundOf({ a: 20, b: 20 }, { a: { op: "<", value: 10, percent: false } }))), [0.25, 0.75]);
  close(weights(balance(two, boundOf({ a: 20, b: 20 }, { a: { op: "<", value: 30, percent: false } }))), [0.5, 0.5]);
});

test("dragged: the panes of a column moved from the balance, with their share", () => {
  const root = { type: "column", id: "c", children: [pane("a", 0.3), pane("b", 0.7)] };
  const even = balance(root);
  assert.deepEqual(
    dragged(root, even).map(({ block, percent }) => [block.id, percent]),
    [
      ["a", 30],
      ["b", 70],
    ],
  );
  assert.deepEqual(dragged(even, even), []);
  const row = { type: "row", id: "r", children: [pane("a", 0.3), pane("b", 0.7)] };
  assert.deepEqual(dragged(row, balance(row)), []);
});
