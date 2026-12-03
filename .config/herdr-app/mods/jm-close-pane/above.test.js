// node --test mods/jm-close-pane/above.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { paneAbove } from "./above.js";

const pane = (pane, tab = "t1") => ({ pane, tab });
const all = [pane("a"), pane("x", "t2"), pane("b"), pane("c")];

test("paneAbove: the pane before it in its tab", () => {
  assert.equal(paneAbove(pane("c"), all)?.pane, "b");
  assert.equal(paneAbove(pane("b"), all)?.pane, "a");
});

test("paneAbove: the next one for the top pane, none when alone", () => {
  assert.equal(paneAbove(pane("a"), all)?.pane, "b");
  assert.equal(paneAbove(pane("x", "t2"), all), null);
});
