import { test } from "node:test";
import * as assert from "node:assert/strict";
import { noteCommand, targets } from "./target.js";

const panes = [
  { pane: "p1", terminal: "t1", tab: "tb1" },
  { pane: "p2", terminal: "t2", tab: "tb1", focused: true },
  { pane: "p3", terminal: null, tab: "tb2" },
  { pane: "p4", terminal: "t4", tab: "tb2" },
];
const spaces = [{ id: "s1", tabs: [{ id: "tb1" }, { id: "tb2", active: true }] }];

test("a pane asked for gives its tab and space, its own terminal for the pane", () => {
  assert.deepEqual(targets({ pane: "p1" }, panes, spaces), {
    pane: "p1",
    tab: "tb1",
    space: "s1",
    terminal: { pane: "t1", tab: "t2", space: "t2" },
  });
});

test("a tab asked for stands for its focused pane", () => {
  assert.equal(targets({ tab: "tb1" }, panes, spaces).pane, "p2");
});

test("a space asked for stands for its active tab's first terminal pane", () => {
  const got = targets({ space: "s1" }, panes, spaces);
  assert.equal(got.tab, "tb2");
  assert.equal(got.pane, "p4");
  assert.equal(got.terminal.space, "t4");
});

test("a mod pane has no terminal to note", () => {
  assert.equal(targets({ pane: "p3" }, panes, spaces).terminal.pane, null);
});

test("noteCommand puts the note after --, so a note starting with - stays text", () => {
  assert.deepEqual(noteCommand("pane", "t1", " -x\ny "), {
    on: null,
    args: ["note", "--scope", "pane", "--terminal", "t1", "--", "-x\ny"],
  });
});

test("noteCommand deletes a blank note, on the terminal's machine", () => {
  assert.deepEqual(noteCommand("space", "vps/t7", " "), {
    on: "vps",
    args: ["note", "--scope", "space", "--terminal", "t7", "--delete"],
  });
});
