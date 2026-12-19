import { test } from "node:test";
import * as assert from "node:assert/strict";
import * as fs from "node:fs";
import { ago, blocksShort, blocksText, noteBlocks, noteCommand, noteList, notesOf, shortNote } from "./notes.js";

test("jm-spaces, jm-pane, jm-note, jm-notes and jm-side keep the same notes.js", () => {
  const read = (mod) => fs.readFileSync(new URL(`../${mod}/notes.js`, import.meta.url), "utf8");
  assert.equal(read("jm-spaces"), read("jm-tabs"));
  assert.equal(read("jm-pane"), read("jm-tabs"));
  assert.equal(read("jm-note"), read("jm-tabs"));
  assert.equal(read("jm-side"), read("jm-tabs"));
  assert.equal(read("jm-notes"), read("jm-tabs"));
});

const spaces = [{ id: "s1", tabs: [{ id: "tb1" }] }];

test("a terminal's labels note its pane, its pane's tab and that tab's space", () => {
  const notes = notesOf(
    [{ address: "t1", labels: { "jm.note.pane": "p", "jm.note.tab": "t", "jm.note.space": "s" } }],
    [{ pane: "p1", terminal: "t1", tab: "tb1" }],
    spaces,
  );
  assert.deepEqual([...notes.pane], [["p1", "p"]]);
  assert.deepEqual([...notes.tab], [["tb1", "t"]]);
  assert.deepEqual([...notes.space], [["s1", "s"]]);
});

test("an empty note notes nothing", () => {
  const notes = notesOf(
    [{ address: "t1", labels: { "jm.note.tab": " " } }],
    [{ pane: "p1", terminal: "t1", tab: "tb1" }],
    spaces,
  );
  assert.equal(notes.tab.size, 0);
});

test("the notes of a tab's terminals are joined", () => {
  const notes = notesOf(
    [
      { address: "t1", labels: { "jm.note.tab": "one" } },
      { address: "t2", labels: { "jm.note.tab": "two" } },
      { address: "t3", labels: { "jm.note.tab": "one" } },
    ],
    [
      { pane: "p1", terminal: "t1", tab: "tb1" },
      { pane: "p2", terminal: "t2", tab: "tb1" },
      { pane: "p3", terminal: "t3", tab: "tb1" },
    ],
    spaces,
  );
  assert.deepEqual([...notes.tab], [["tb1", "one · two"]]);
});

test("a sub-agent without a pane notes its parent's tab, but no pane", () => {
  const notes = notesOf(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", parent: "t1", labels: { "jm.note.tab": "check", "jm.note.pane": "lost" } },
    ],
    [],
    spaces,
  );
  assert.deepEqual([...notes.tab], [["tb1", "check"]]);
  assert.equal(notes.pane.size, 0);
});

test("a remote terminal's tab label gets its machine prefix", () => {
  const notes = notesOf([{ address: "vps/t7", labels: { "herdr.tab": "tb1", "jm.note.tab": "x" } }], [], []);
  assert.deepEqual([...notes.tab], [["vps/tb1", "x"]]);
});

test("terminals without a note or a tab note nothing", () => {
  const notes = notesOf(
    [
      { address: "t1", labels: { "herdr.tab": "tb1" } },
      { address: "t2", labels: { "jm.note.tab": "lost" } },
      { address: "t3", parent: "t3", labels: { "jm.note.space": "loop" } },
    ],
    [],
    spaces,
  );
  assert.equal(notes.tab.size + notes.space.size, 0);
});

test("shortNote keeps the first few words of the first line", () => {
  assert.equal(shortNote("look at the plan again tomorrow"), "look at the plan …");
  assert.equal(shortNote("one\ntwo"), "one …");
  assert.equal(shortNote(" short note "), "short note");
});

test("a space without a note of its own shows its tabs' and panes' notes, in blocks", () => {
  const panes = [
    { pane: "p1", terminal: "t1", tab: "tb1", name: "api" },
    { pane: "p2", terminal: "t2", tab: "tb2", title: "zsh" },
  ];
  const spaces2 = [
    {
      id: "s1",
      tabs: [
        { id: "tb1", name: "one" },
        { id: "tb2", name: "two" },
      ],
    },
  ];
  const notes = notesOf(
    [
      { address: "t1", labels: { "jm.note.pane": "check the logs please now" } },
      { address: "t2", labels: { "jm.note.tab": "merge it" } },
    ],
    panes,
    spaces2,
  );
  const blocks = noteBlocks(notes, "space", "s1", panes, spaces2);
  assert.deepEqual(
    blocks.map((b) => b.label),
    ['Pane "api"', 'Tab "two"'],
  );
  assert.equal(blocksShort(blocks), "check the logs please … +1");
  assert.equal(blocksText(blocks), 'Pane "api": check the logs please now\n\nTab "two": merge it');
  assert.deepEqual(noteBlocks(notes, "tab", "tb2", panes, spaces2)[0].scope, "tab");
});

test("a note's block ends with when it was last updated", () => {
  const panes = [{ pane: "p1", terminal: "t1", tab: "tb1" }];
  const notes = notesOf(
    [{ address: "t1", labels: { "jm.note.tab": "merge it", "jm.note.tab.at": "2026-12-13T10:00:00Z" } }],
    panes,
    spaces,
  );
  const blocks = noteBlocks(notes, "tab", "tb1", panes, spaces);
  assert.equal(blocksText(blocks, Date.parse("2026-12-13T13:00:00Z")), "Tab: merge it\nUpdated 3h ago");
});

test("ago counts minutes, hours, then days", () => {
  const now = Date.parse("2026-12-13T13:00:00Z");
  assert.equal(ago(now - 30000, now), "just now");
  assert.equal(ago(now - 5 * 60000, now), "5m ago");
  assert.equal(ago(now - 50 * 3600000, now), "2d ago");
});

test("noteList lists each note with where it is, in the spaces' order", () => {
  const panes = [
    { pane: "p1", terminal: "t1", tab: "tb1", name: "api" },
    { pane: "p2", terminal: "t2", tab: "tb2" },
  ];
  const spaces2 = [
    { id: "s1", name: "dotfiles", tabs: [{ id: "tb1", name: "review" }] },
    { id: "s2", name: "infra", tabs: [{ id: "tb2", name: "fix" }] },
  ];
  const list = noteList(
    [
      { address: "t2", labels: { "jm.note.tab": "merge it" } },
      {
        address: "t1",
        labels: { "jm.note.space": "ship", "jm.note.pane": "logs", "jm.note.pane.at": "2026-12-13T10:00:00Z" },
      },
      { address: "t9", labels: { "jm.note.pane": "lost" } },
    ],
    panes,
    spaces2,
  );
  assert.deepEqual(
    list.map((e) => [e.scope, e.terminal, e.place]),
    [
      ["pane", "t1", "dotfiles › review › api"],
      ["space", "t1", "dotfiles"],
      ["tab", "t2", "infra › fix"],
      ["pane", "t9", "t9"],
    ],
  );
  assert.equal(list[0].at, Date.parse("2026-12-13T10:00:00Z"));
  assert.deepEqual(list[2].where, { pane: "p2", tab: "tb2", space: "s2" });
});

test("noteCommand puts the note after --, so a note starting with - stays text", () => {
  assert.deepEqual(noteCommand("pane", "t1", " -x\ny "), {
    on: null,
    args: ["notes", "set", "--scope", "pane", "--terminal", "t1", "--", "-x\ny"],
  });
});

test("noteCommand deletes a blank note, on the terminal's machine", () => {
  assert.deepEqual(noteCommand("space", "vps/t7", " "), {
    on: "vps",
    args: ["notes", "delete", "--scope", "space", "--terminal", "t7"],
  });
});
