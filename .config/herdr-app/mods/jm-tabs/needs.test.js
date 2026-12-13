import { test } from "node:test";
import * as assert from "node:assert/strict";
import * as fs from "node:fs";
import { tabNeeds } from "./needs.js";

test("jm-spaces and jm-pane keep the same needs.js", () => {
  const read = (mod) => fs.readFileSync(new URL(`../${mod}/needs.js`, import.meta.url), "utf8");
  assert.equal(read("jm-spaces"), read("jm-tabs"));
  assert.equal(read("jm-pane"), read("jm-tabs"));
});

test("a terminal in a pane marks its pane's tab with its note", () => {
  const needs = tabNeeds(
    [{ address: "t1", labels: { "jm.needs": "review the plan" } }],
    [{ terminal: "t1", tab: "tb1" }],
  );
  assert.deepEqual([...needs], [["tb1", "review the plan"]]);
});

test("a mark without a note still marks the tab", () => {
  const needs = tabNeeds([{ address: "t1", labels: { "jm.needs": "" } }], [{ terminal: "t1", tab: "tb1" }]);
  assert.deepEqual([...needs], [["tb1", ""]]);
});

test("the notes of a tab's marked terminals are joined", () => {
  const needs = tabNeeds(
    [
      { address: "t1", labels: { "jm.needs": "one" } },
      { address: "t2", labels: { "jm.needs": "two" } },
      { address: "t3", labels: { "jm.needs": "one" } },
    ],
    [
      { terminal: "t1", tab: "tb1" },
      { terminal: "t2", tab: "tb1" },
      { terminal: "t3", tab: "tb1" },
    ],
  );
  assert.deepEqual([...needs], [["tb1", "one · two"]]);
});

test("a sub-agent without a pane marks its parent's tab", () => {
  const needs = tabNeeds(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", parent: "t1", labels: { "jm.needs": "check" } },
    ],
    [],
  );
  assert.deepEqual([...needs], [["tb1", "check"]]);
});

test("a remote terminal's tab label gets its machine prefix", () => {
  const needs = tabNeeds([{ address: "vps/t7", labels: { "herdr.tab": "tb1", "jm.needs": "x" } }], []);
  assert.deepEqual([...needs], [["vps/tb1", "x"]]);
});

test("unmarked terminals and terminals without a tab mark nothing", () => {
  const needs = tabNeeds(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", labels: { "jm.needs": "lost" } },
      { address: "t3", parent: "t3", labels: { "jm.needs": "loop" } },
    ],
    [],
  );
  assert.equal(needs.size, 0);
});
