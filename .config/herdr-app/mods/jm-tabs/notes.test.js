import { test } from "node:test";
import * as assert from "node:assert/strict";
import * as fs from "node:fs";
import { tabNotes } from "./notes.js";

test("jm-spaces and jm-pane keep the same notes.js", () => {
  const read = (mod) => fs.readFileSync(new URL(`../${mod}/notes.js`, import.meta.url), "utf8");
  assert.equal(read("jm-spaces"), read("jm-tabs"));
  assert.equal(read("jm-pane"), read("jm-tabs"));
});

test("a terminal in a pane gives its pane's tab its note", () => {
  const notes = tabNotes(
    [{ address: "t1", labels: { "jm.note": "review the plan" } }],
    [{ terminal: "t1", tab: "tb1" }],
  );
  assert.deepEqual([...notes], [["tb1", "review the plan"]]);
});

test("an empty note notes nothing", () => {
  const notes = tabNotes([{ address: "t1", labels: { "jm.note": " " } }], [{ terminal: "t1", tab: "tb1" }]);
  assert.equal(notes.size, 0);
});

test("the notes of a tab's terminals are joined", () => {
  const notes = tabNotes(
    [
      { address: "t1", labels: { "jm.note": "one" } },
      { address: "t2", labels: { "jm.note": "two" } },
      { address: "t3", labels: { "jm.note": "one" } },
    ],
    [
      { terminal: "t1", tab: "tb1" },
      { terminal: "t2", tab: "tb1" },
      { terminal: "t3", tab: "tb1" },
    ],
  );
  assert.deepEqual([...notes], [["tb1", "one · two"]]);
});

test("a sub-agent without a pane notes its parent's tab", () => {
  const notes = tabNotes(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", parent: "t1", labels: { "jm.note": "check" } },
    ],
    [],
  );
  assert.deepEqual([...notes], [["tb1", "check"]]);
});

test("a remote terminal's tab label gets its machine prefix", () => {
  const notes = tabNotes([{ address: "vps/t7", labels: { "herdr.tab": "tb1", "jm.note": "x" } }], []);
  assert.deepEqual([...notes], [["vps/tb1", "x"]]);
});

test("terminals without a note or a tab note nothing", () => {
  const notes = tabNotes(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", labels: { "jm.note": "lost" } },
      { address: "t3", parent: "t3", labels: { "jm.note": "loop" } },
    ],
    [],
  );
  assert.equal(notes.size, 0);
});
