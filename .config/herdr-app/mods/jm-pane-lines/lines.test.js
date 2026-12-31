import { test } from "node:test";
import * as assert from "node:assert/strict";
import { outputLines, parseLines, suggestedLines } from "./lines.js";

test("the output spans its first to its last line with text", () => {
  assert.equal(outputLines(["", "a", "", "b", "", ""]), 3);
  assert.equal(outputLines(["", " "]), 0);
});

test("offers the output's lines when they fit, else the height", () => {
  assert.equal(suggestedLines(5, 20), 5);
  assert.equal(suggestedLines(30, 20), 20);
  assert.equal(suggestedLines(20, 20), 20);
  assert.equal(suggestedLines(0, 20), 20);
  assert.equal(suggestedLines(1, 20), 3);
});

test("reads the lines typed", () => {
  assert.equal(parseLines(" 8 "), "8");
  assert.equal(parseLines("1"), "3");
  assert.equal(parseLines(""), "");
  assert.equal(parseLines("x"), null);
  assert.equal(parseLines("-4"), null);
});

test("reads a percentage typed", () => {
  assert.equal(parseLines(" 70% "), "70%");
  assert.equal(parseLines("70 %"), "70%");
  assert.equal(parseLines("0%"), null);
  assert.equal(parseLines("100%"), null);
  assert.equal(parseLines("7.5%"), null);
});

test("reads a least or a most typed", () => {
  assert.equal(parseLines(">70%"), "> 70%");
  assert.equal(parseLines(" < 20 "), "< 20");
  assert.equal(parseLines("> 1"), "> 3");
  assert.equal(parseLines(">> 5"), null);
});
