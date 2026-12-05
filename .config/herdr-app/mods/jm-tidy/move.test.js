// node --test mods/jm-tidy/move.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  IDLE_HOURS,
  baseName,
  duplicateGroups,
  folderSpace,
  freshId,
  idleShells,
  localId,
  parseIdle,
  shellsIdleFor,
  offersNewTab,
  sortPlan,
  spaceChoices,
  tabChoices,
  unreachableMachines,
  within,
} from "./move.js";

const tab = (id, name = id) => ({ id, name });
const space = (id, name, tabs, machine = null) => ({ id, name, machine, active: false, tabs });

test("unreachableMachines: names the machines hc cannot reach", () => {
  const json = JSON.stringify({
    machines: [
      { name: "jmbp", state: "unreachable" },
      { name: "vps", state: "connected" },
    ],
  });
  assert.deepEqual([...unreachableMachines(json)], ["jmbp"]);
  assert.deepEqual([...unreachableMachines("not json")], []);
});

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

test("folderSpace: the space whose first terminal is in the folder", () => {
  const src = space("a", "api", [tab("t1")]);
  const web = space("b", "web", [tab("t2")]);
  const ps = [
    { tab: "t1", cwd: "/src/api" },
    { tab: "t2", cwd: "/src/web/pkg" },
  ];
  assert.equal(folderSpace([src, web], src, ps, "/src/web")?.id, "b");
  assert.equal(folderSpace([src, web], src, ps, "/src/we"), null);
});

test("folderSpace: else one named after it, on the source's machine only", () => {
  const src = space("a", "api", [tab("t1")]);
  const named = space("b", "web", [tab("t2")]);
  const remote = space("mac/c", "docs", [tab("t3")], "mac");
  const ps = [{ tab: "t3", cwd: "/src/docs" }];
  assert.equal(folderSpace([src, named, remote], src, ps, "/elsewhere/web")?.id, "b");
  assert.equal(folderSpace([src, named, remote], src, ps, "/src/docs"), null);
});

test("duplicateGroups: same name any case, per machine, into the shown one else the first", () => {
  const a = space("a", "infra", [tab("t1")]);
  const b = space("b", "Infra", [tab("t2")]);
  const c = { ...space("c", "infra", [tab("t3")]), active: true };
  const remote = space("mac/d", "infra", [tab("t4")], "mac");
  const lone = space("e", "web", [tab("t5")]);
  const groups = duplicateGroups([a, b, c, remote, lone]);
  assert.deepEqual(
    groups.map((g) => [g.into.id, g.from.map((s) => s.id)]),
    [["c", ["a", "b"]]],
  );
  assert.deepEqual(duplicateGroups([a, lone]), []);
  assert.equal(duplicateGroups([a, b])[0].into.id, "a");
});

const pane = (terminal, tab, cwd) => ({ terminal, tab, cwd });
const plan = (all, ps, roots = {}) =>
  sortPlan(all, ps, roots).map((m) => [
    m.terminals,
    m.to.kind === "space" ? m.to.space.id : `new ${m.to.folder}`,
    m.whole,
  ]);

test("within: same folder or below it, not a sibling prefix", () => {
  assert.equal(within("/src/api", "/src/api"), true);
  assert.equal(within("/src/api/", "/src/api/pkg"), true);
  assert.equal(within("/src/api", "/src/apix"), false);
  assert.equal(within("/", "/src"), true);
});

test("sortPlan: nothing moves when every pane is in its space", () => {
  const api = space("a", "api", [tab("t1")]);
  const web = space("b", "web", [tab("t2")]);
  assert.deepEqual(
    plan([api, web], [pane("x", "t1", "/src/api"), pane("y", "t1", "/src/api/pkg"), pane("z", "t2", "/src/web")]),
    [],
  );
});

test("sortPlan: a tab whose panes all belong elsewhere moves whole", () => {
  const api = space("a", "api", [tab("t1"), tab("t2")]);
  const web = space("b", "web", [tab("t3")]);
  const ps = [
    pane("x", "t1", "/src/api"),
    pane("y", "t2", "/src/web"),
    pane("z", "t2", "/src/web/pkg"),
    pane("w", "t3", "/src/web"),
  ];
  assert.deepEqual(plan([api, web], ps), [[["y", "z"], "b", true]]);
});

test("sortPlan: a lone wrong pane moves on its own", () => {
  const api = space("a", "api", [tab("t1")]);
  const web = space("b", "web", [tab("t2")]);
  const ps = [pane("x", "t1", "/src/api"), pane("y", "t1", "/src/web/pkg"), pane("w", "t2", "/src/web")];
  assert.deepEqual(plan([api, web], ps), [[["y"], "b", false]]);
});

test("sortPlan: the deepest space wins, a parent one is enough", () => {
  const home = space("h", "~", [tab("t1")]);
  const api = space("a", "api", [tab("t2")]);
  const ps = [
    pane("x", "t1", "/u"),
    pane("y", "t1", "/u/notes"),
    pane("z", "t1", "/u/src/api/pkg"),
    pane("w", "t2", "/u/src/api"),
  ];
  assert.deepEqual(plan([home, api], ps), [[["z"], "a", false]]);
});

test("sortPlan: no matching space means a new one at the repo root", () => {
  const api = space("a", "api", [tab("t1"), tab("t2")]);
  const ps = [pane("x", "t1", "/src/api"), pane("y", "t2", "/src/web/pkg")];
  assert.deepEqual(plan([api], ps, { "/src/web/pkg": "/src/web" }), [[["y"], "new /src/web", true]]);
});

test("sortPlan: a repo gets its own space rather than the home one holding it", () => {
  const home = space("h", "~", [tab("t1")]);
  const ps = [pane("x", "t1", "/u"), pane("y", "t1", "/u/src/mdlive/cmd")];
  assert.deepEqual(plan([home], ps, { "/u/src/mdlive/cmd": "/u/src/mdlive" }), [[["y"], "new /u/src/mdlive", false]]);
});

test("sortPlan: a folder outside any repo may still go to the home space", () => {
  const home = space("h", "~", [tab("t1")]);
  const api = space("a", "api", [tab("t2")]);
  const ps = [pane("x", "t1", "/u"), pane("w", "t2", "/u/src/api"), pane("y", "t2", "/u/Downloads")];
  assert.deepEqual(plan([home, api], ps, { "/u/src/api": "/u/src/api" }), [[["y"], "h", false]]);
});

test("sortPlan: a space in the repo, even below its root, holds the repo's panes", () => {
  const home = space("h", "~", [tab("t1")]);
  const pkg = space("p", "pkg", [tab("t2")]);
  const ps = [pane("v", "t1", "/u"), pane("x", "t1", "/u/src/api/cmd"), pane("w", "t2", "/u/src/api/pkg")];
  const roots = { "/u/src/api/cmd": "/u/src/api", "/u/src/api/pkg": "/u/src/api" };
  assert.deepEqual(plan([home, pkg], ps, roots), [[["x"], "p", false]]);
});

test("sortPlan: spaces sharing a folder keep their panes", () => {
  const a = space("a", "api", [tab("t1")]);
  const b = space("b", "api", [tab("t2")]);
  assert.deepEqual(plan([a, b], [pane("x", "t1", "/src/api"), pane("y", "t2", "/src/api")]), []);
});

test("sortPlan: only spaces on the pane's machine count", () => {
  const api = space("a", "api", [tab("t1"), tab("t2")]);
  const remote = space("mac/b", "web", [tab("t3")], "mac");
  const ps = [pane("x", "t1", "/src/api"), pane("y", "t2", "/src/web"), pane("z", "t3", "/src/web")];
  assert.deepEqual(plan([api, remote], ps), [[["y"], "new /src/web", true]]);
});

test("sortPlan: panes without a folder stay", () => {
  const api = space("a", "api", [tab("t1")]);
  const web = space("b", "web", [tab("t2")]);
  assert.deepEqual(
    plan([api, web], [pane("x", "t1", "/src/api"), pane("y", "t1", null), pane("w", "t2", "/src/web")]),
    [],
  );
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

test("parseIdle: seconds since the last key or output, by process", () => {
  const idle = parseIdle("10 1000 400 900\n11 1000 990 100\nbad line\n");
  assert.deepEqual(
    [...idle],
    [
      ["10", 100],
      ["11", 10],
    ],
  );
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
