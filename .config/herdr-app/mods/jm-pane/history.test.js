// node --test mods/jm-pane/history.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { lastFocused, recordCommand, recordFocus, step } from "./history.js";

test("recordFocus: the pane becomes the last focused and keeps its commands", () => {
  const history = { p1: { at: 10, commands: ["ls"] }, p2: { at: 20, commands: [] } };
  const next = recordFocus(history, "p1", 30);
  assert.equal(lastFocused(next), "p1");
  assert.deepEqual(next.p1, { at: 30, commands: ["ls"] });
});

test("recordFocus: starts a history", () => {
  assert.deepEqual(recordFocus(undefined, "p1", 5), { p1: { at: 5, commands: [] } });
});

test("recordFocus: keeps the 200 most recently focused panes", () => {
  let history = {};
  for (let i = 1; i <= 201; i++) {
    history = recordFocus(history, `p${i}`, i);
  }
  assert.equal(Object.keys(history).length, 200);
  assert.equal(history.p1, undefined);
});

test("lastFocused: null without history", () => {
  assert.equal(lastFocused(null), null);
});

test("recordCommand: the command goes first, once, without changing when the pane was focused", () => {
  const history = { p1: { at: 10, commands: ["ls", "make"] } };
  assert.deepEqual(recordCommand(history, "p1", "make").p1, { at: 10, commands: ["make", "ls"] });
});

test("recordCommand: the same history when the command is already the last one or empty", () => {
  const history = { p1: { at: 10, commands: ["ls"] } };
  assert.equal(recordCommand(history, "p1", "ls"), history);
  assert.equal(recordCommand(history, "p1", "  "), history);
});

test("recordCommand: keeps a pane's 20 last commands", () => {
  let history = {};
  for (let i = 1; i <= 21; i++) {
    history = recordCommand(history, "p1", `c${i}`);
  }
  assert.equal(history.p1.commands.length, 20);
  assert.equal(history.p1.commands[0], "c21");
  assert.equal(history.p1.at, 0);
});

test("step: goes back through the panes focused, latest first, then forward again", () => {
  const history = { a: { at: 30, commands: [] }, b: { at: 20, commands: [] }, c: { at: 10, commands: [] } };
  const existing = new Set(["a", "b", "c"]);
  const back = step(null, history, "a", existing, 1);
  assert.equal(back?.pane, "b");
  // Focusing b records it as the latest: the trail keeps the order it started with.
  const later = recordFocus(history, "b", 40);
  const backAgain = step(back?.trail ?? null, later, "b", existing, 1);
  assert.equal(backAgain?.pane, "c");
  assert.equal(step(backAgain?.trail ?? null, later, "c", existing, 1), null);
  const forward = step(backAgain?.trail ?? null, later, "c", existing, -1);
  assert.equal(forward?.pane, "b");
  assert.equal(step(forward?.trail ?? null, later, "b", existing, -1)?.pane, "a");
});

test("step: another pane focused starts a new trail, skipping the panes gone and the ones never focused", () => {
  const history = {
    a: { at: 30, commands: [] },
    gone: { at: 25, commands: [] },
    b: { at: 20, commands: [] },
    never: { at: 0, commands: [] },
  };
  const trail = { panes: ["a", "b"], index: 1 };
  const next = step(trail, history, "d", new Set(["a", "b", "d", "never"]), 1);
  assert.deepEqual(next, { trail: { panes: ["d", "a", "b"], index: 1 }, pane: "a" });
  assert.equal(step(null, history, "a", new Set(["a"]), -1), null);
});
