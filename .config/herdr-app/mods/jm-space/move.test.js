// node --test mods/jm-space/move.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  IDLE_HOURS,
  adoptable,
  agentsToSplit,
  spaceLabelOf,
  baseName,
  freshId,
  idleShells,
  localId,
  idleSeconds,
  shellsIdleFor,
  offersNewTab,
  spaceChoices,
  tabChoices,
} from "./move.js";

const tab = (id, name = id) => ({ id, name });
const space = (id, name, tabs, machine = null) => ({ id, name, machine, active: false, tabs });

test("localId: drops a remote machine prefix", () => {
  assert.equal(localId("mac/sp1"), "sp1");
  assert.equal(localId("sp1"), "sp1");
});

test("freshId: a new id each time, shaped like Herdr's", () => {
  const a = freshId("tb");
  assert.match(a, /^tb[0-9a-f]{32}$/);
  assert.notEqual(a, freshId("tb"));
});

test("spaceChoices: a tab's spaces on its machine, its own while it has another tab", () => {
  const src = space("a", "api", [tab("t1"), tab("t2")]);
  const all = [src, space("b", "web", [tab("t3")]), space("mac/c", "remote", [tab("t4")], "mac")];
  assert.deepEqual(
    spaceChoices(all, src, "t1", "tab", "").map((s) => s.id),
    ["a", "b"],
  );
  const alone = space("a", "api", [tab("t1")]);
  assert.deepEqual(
    spaceChoices([alone, all[1]], alone, "t1", "tab", "").map((s) => s.id),
    ["b"],
  );
});

test("spaceChoices: a pane can always stay in its space (to a new tab)", () => {
  const alone = space("a", "api", [tab("t1")]);
  assert.deepEqual(
    spaceChoices([alone, space("b", "web", [tab("t2")])], alone, "t1", "pane", "").map((s) => s.id),
    ["a", "b"],
  );
});

test("spaceChoices: filters by name, any case", () => {
  const src = space("a", "api", [tab("t1")]);
  const all = [src, space("b", "Web", [tab("t2")]), space("d", "docs", [tab("t3")])];
  assert.deepEqual(
    spaceChoices(all, src, "t1", "tab", " WE ").map((s) => s.id),
    ["b"],
  );
});

test("offersNewTab: not for a whole tab in its own space", () => {
  const src = space("a", "api", [tab("t1")]);
  const other = space("b", "web", [tab("t2")]);
  assert.equal(offersNewTab(src, src, "tab"), false);
  assert.equal(offersNewTab(src, src, "pane"), true);
  assert.equal(offersNewTab(other, src, "tab"), true);
});

test("tabChoices: the space's other tabs, filtered by name", () => {
  const s = space("a", "api", [tab("t1", "build"), tab("t2", "Logs"), tab("t3", "shell")]);
  assert.deepEqual(
    tabChoices(s, "t1", "").map((t) => t.id),
    ["t2", "t3"],
  );
  assert.deepEqual(
    tabChoices(s, "t1", "log").map((t) => t.id),
    ["t2"],
  );
});

test("baseName: the last part, trailing slash or not", () => {
  assert.equal(baseName("/src/api/"), "api");
  assert.equal(baseName("/"), "/");
});

test("idleShells: zsh and bash panes at their prompt, in space then tab order", () => {
  const shell = (name) => ({ name, shell: true });
  const a = space("a", "api", [tab("t1"), tab("t2")]);
  const b = space("b", "web", [tab("t3")]);
  const ps = [
    { pane: "p3", tab: "t3", terminal: "x3", program: shell("bash") },
    { pane: "p1", tab: "t1", terminal: "x1", program: shell("zsh") },
    { pane: "p2", tab: "t1", terminal: "x2", program: { name: "Claude Code", shell: false } },
    { pane: "p4", tab: "t2", terminal: "x4", program: shell("fish") },
    { pane: "p5", tab: "t2", terminal: null, program: shell("zsh") },
  ];
  assert.deepEqual(
    idleShells([a, b], ps).map((p) => p.pane),
    ["p1", "p3"],
  );
});

test("idleShells: leaves out the shell of a tab holding only it and one agent", () => {
  const shell = { name: "zsh", shell: true };
  const agent = { name: "Claude Code", shell: false, agent: true };
  const a = space("a", "api", [tab("t1"), tab("t2"), tab("t3")]);
  const ps = [
    { pane: "p1", tab: "t1", terminal: "x1", program: agent },
    { pane: "p2", tab: "t1", terminal: "x2", program: shell },
    { pane: "p3", tab: "t2", terminal: "x3", program: agent },
    { pane: "p4", tab: "t2", terminal: "x4", program: shell },
    { pane: "p5", tab: "t2", terminal: "x5", program: shell },
    { pane: "p6", tab: "t3", terminal: "x6", program: { name: "nvim", shell: false, agent: false } },
    { pane: "p7", tab: "t3", terminal: "x7", program: shell },
  ];
  assert.deepEqual(
    idleShells([a], ps).map((p) => p.pane),
    ["p4", "p5", "p7"],
  );
});

test("IDLE_HOURS: any, then Fibonacci hours under a day", () => {
  assert.deepEqual(IDLE_HOURS, [0, 1, 2, 3, 5, 8, 13, 21]);
});

test("idleSeconds: since the shell's last command, else since its terminal started", () => {
  const now = 10_000_000;
  assert.equal(idleSeconds({ labels: { "jm.active": "4000" }, created_ms: 1_000 }, now), 6000);
  assert.equal(idleSeconds({ labels: {}, created_ms: 4_000_000 }, now), 6000);
  assert.equal(idleSeconds({ labels: { "jm.active": "" }, created_ms: 4_000_000 }, now), 6000);
  assert.equal(idleSeconds({}, now), null);
});

test("shellsIdleFor: the shells idle long enough, unknown ones only for any", () => {
  const shells = [{ terminal: "a" }, { terminal: "b" }, { terminal: "c" }];
  const idle = new Map([
    ["a", 7200],
    ["b", 600],
  ]);
  assert.deepEqual(
    shellsIdleFor(shells, idle, 1).map((p) => p.terminal),
    ["a"],
  );
  assert.deepEqual(
    shellsIdleFor(shells, idle, 0).map((p) => p.terminal),
    ["a", "b", "c"],
  );
});

test("agentsToSplit: every agent pane but the first, the shells staying", () => {
  const agent = (terminal) => ({ terminal, program: { name: "claude", shell: false, agent: true } });
  const shell = (terminal) => ({ terminal, program: { name: "zsh", shell: true } });
  assert.deepEqual(agentsToSplit([shell("t1"), agent("t2"), agent("t3"), shell("t4"), agent("t5")]), ["t3", "t5"]);
  assert.deepEqual(agentsToSplit([agent("t2"), shell("t4")]), []);
  assert.deepEqual(agentsToSplit([{ terminal: null, program: null }, agent("t2"), agent("t3")]), ["t3"]);
});

test("adoptable lists the terminals of other spaces' panes, then those without a pane, never another machine's", () => {
  const all = [space("s1", "dotfiles", [tab("tb1", "review")]), space("s2", "infra", [tab("tb2", "fix")])];
  const panes = [
    { pane: "p1", terminal: "t1", tab: "tb1" },
    { pane: "p2", terminal: "t2", tab: "tb2", name: "api" },
    {
      pane: "p5",
      terminal: "t5",
      tab: "tb2",
      title: "jm@host:~/src",
      cwd: "/home/jm/src",
      program: { name: "zsh", shell: true },
    },
  ];
  const terminals = [
    { address: "t9", program: { name: "claude" } },
    { address: "t5", program: { name: "zsh" } },
    { address: "t1", program: { name: "zsh" } },
    { address: "t2", program: { name: "zsh" } },
    { address: "vps/t3", program: { name: "zsh" } },
  ];
  assert.deepEqual(adoptable(terminals, panes, all, "s1", "/home/jm"), [
    { terminal: "t5", name: "zsh · ~/src", where: "infra › fix" },
    { terminal: "t2", name: "api", where: "infra › fix" },
    { terminal: "t9", name: "claude", where: "no pane" },
  ]);
});

test("spaceLabelOf is the jm.space label most terminals in a Herdr space's panes carry", () => {
  const herdr = space("s1", "dotfiles", [tab("tb1")]);
  const panes = [
    { pane: "p1", terminal: "t1", tab: "tb1" },
    { pane: "p2", terminal: "t2", tab: "tb1" },
    { pane: "p3", terminal: "t3", tab: "tb1" },
    { pane: "p4", terminal: "t4", tab: "tb9" },
  ];
  const labeled = (address, label) => ({ address, labels: label ? { "jm.space": label } : {} });
  const terminals = [labeled("t1", "/s/a"), labeled("t2", "/s/b"), labeled("t3", "/s/b"), labeled("t4", "/s/c")];
  assert.equal(spaceLabelOf(terminals, panes, herdr), "/s/b");
  assert.equal(spaceLabelOf([labeled("t1", null)], panes, herdr), null);
});
