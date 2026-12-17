import { test } from "node:test";
import * as assert from "node:assert/strict";
import { unzoomOnNavigation } from "./unzoom.js";

const focus = (tab, pane, zoomed = true) => ({ tab, pane, zoomed });
const pane = (tab, pane, zoomed = false) => ({ tab, pane, zoomed });

test("unzooms the old tab when navigating to another tab or space", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("b", "p3"), [pane("a", "p1", true), pane("b", "p3")]), "p1");
});

test("unzooms the new focused pane when navigation moves zoom within a tab", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("a", "p2"), [pane("a", "p1"), pane("a", "p2", true)]), "p2");
});

test("does not toggle zoom without a navigation", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("a", "p1"), [pane("a", "p1", true)]), null);
  assert.equal(unzoomOnNavigation(null, focus("a", "p1"), [pane("a", "p1", true)]), null);
  assert.equal(unzoomOnNavigation(focus("a", "p1"), null, [pane("a", "p1", true)]), null);
});

test("keeps a new zoom that changes focus from an unzoomed pane", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1", false), focus("a", "p2"), [pane("a", "p2", true)]), null);
});

test("ignores a temporary loss of pane focus and missing panes", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("a", null), [pane("a", "p1", true)]), null);
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("b", "p2"), [pane("b", "p2")]), null);
});

test("leaves already unzoomed tabs and destination tabs alone", () => {
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("b", "p2"), [pane("a", "p1"), pane("b", "p2", true)]), null);
  assert.equal(unzoomOnNavigation(focus("a", "p1"), focus("a", "p2"), [pane("a", "p1"), pane("a", "p2")]), null);
});
