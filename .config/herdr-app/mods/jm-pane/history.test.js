// node --test mods/jm-pane/history.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { lastFocused, recordCommand, recordFocus } from "./history.js";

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
