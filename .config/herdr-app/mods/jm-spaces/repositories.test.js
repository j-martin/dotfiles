// node --test mods/jm-spaces/repositories.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  agentTitle,
  paneLabel,
  tabLabel,
  panesIn,
  prRepository,
  prsOf,
  relativeFolder,
  repositorySlug,
  shortPath,
  spaceRepositories,
  tabName,
  tabsIn,
  ticketsOf,
  withFolders,
} from "./repositories.js";

const SPACE = "/h/src/spaces/20261207-a";

test("spaceRepositories: a worktree opens in its folder of the space", () => {
  const repositories = spaceRepositories(SPACE, [{ path: "api-feat", repository: "~/src/org/api", branch: "feat/x" }]);
  assert.deepEqual(repositories, [
    { name: "api-feat", branch: "feat/x", folder: `${SPACE}/api-feat`, prs: [], tickets: [] },
  ]);
});

test("panesIn: panes in a worktree's folder or under it", () => {
  const repositories = spaceRepositories(SPACE, [{ path: "api" }, { path: "web" }]);
  const panes = [
    { cwd: `${SPACE}/web/src` },
    { cwd: `${SPACE}/api` },
    { cwd: SPACE },
    { cwd: `${SPACE}/webx` },
    { cwd: null },
  ];
  assert.deepEqual(panesIn(repositories[1], panes), [panes[0]]);
  assert.deepEqual(panesIn(repositories[0], panes), [panes[1]]);
});

test("prRepository: the org/repository of a GitHub PR URL", () => {
  assert.equal(prRepository("https://github.com/Org/Api/pull/12"), "org/api");
  assert.equal(prRepository("https://example.com/browse/PLT-1"), null);
});

test("repositorySlug: the last two parts of a checkout or a slug", () => {
  assert.equal(repositorySlug({ path: "x", repository: "~/src/github.com/org/api" }), "org/api");
  assert.equal(repositorySlug({ path: "x", repository: "org/api" }), "org/api");
  assert.equal(repositorySlug({ path: "jm", repository: "~" }), null);
});

const pr = (n, state, extra = {}) => ({ url: `https://github.com/org/api/pull/${n}`, state, ...extra });

test("prsOf: the repository's PRs, open first, then the most recent", () => {
  const prs = [
    pr(1, "merged"),
    { url: "https://github.com/org/web/pull/2", state: "open" },
    pr(3, "merged"),
    pr(4, "open"),
  ];
  assert.deepEqual(
    prsOf({ path: "api-feat", repository: "~/src/github.com/org/api" }, prs).map((p) => p.number),
    ["4", "3", "1"],
  );
});

test("prsOf: only its branch's when both branches are known, with the title", () => {
  const prs = [
    pr(1, "open", { branch: "feat/a", title: "A" }),
    pr(2, "open", { branch: "feat/b", title: "B" }),
    pr(3, "open"),
  ];
  assert.deepEqual(prsOf({ path: "api-a", repository: "~/src/github.com/org/api", branch: "feat/a" }, prs), [
    { url: pr(3).url, number: "3", state: "open", title: "" },
    { url: pr(1).url, number: "1", state: "open", title: "A" },
  ]);
});

const tasks = [
  { key: "PLT-1", title: "One", url: "https://j/browse/PLT-1" },
  { key: "PLT-2", title: "Two", url: "https://j/browse/PLT-2" },
  { key: "PLT-3", title: "No link" },
];

test("ticketsOf: the repository's own ticket, from its ticket or branch", () => {
  assert.deepEqual(ticketsOf({ path: "a", ticket: "PLT-2" }, tasks), [
    { key: "PLT-2", title: "Two", url: "https://j/browse/PLT-2" },
  ]);
  assert.deepEqual(
    ticketsOf({ path: "a", branch: "feat/plt-1/do-it" }, tasks).map((t) => t.key),
    ["PLT-1"],
  );
});

test("ticketsOf: else every linked ticket of the space", () => {
  assert.deepEqual(
    ticketsOf({ path: "a", branch: "main" }, tasks).map((t) => t.key),
    ["PLT-1", "PLT-2"],
  );
});

test("tabName: repository/branch/#PR", () => {
  const pr = { url: "https://github.com/org/api/pull/7", number: "7", state: "open", title: "" };
  assert.equal(tabName({ name: "api", branch: "feat/PLT-1/x", prs: [pr] }), "api/feat/PLT-1/x/#7");
});

test("tabName: leaves out a missing branch and PR", () => {
  assert.equal(tabName({ name: "web", branch: "", prs: [] }), "web");
});

const TABS = [
  { id: "t1", name: "1" },
  { id: "t2", name: "web/feat" },
  { id: "t3", name: "3" },
];

test("tabsIn: the tabs holding the panes, in tab order, with their panes", () => {
  const inside = [
    { tab: "t3", pane: "p1" },
    { tab: "t2", pane: "p2" },
    { tab: "t3", pane: "p3" },
  ];
  assert.deepEqual(tabsIn(inside, TABS), [
    { tab: TABS[1], panes: [inside[1]] },
    { tab: TABS[2], panes: [inside[0], inside[2]] },
  ]);
});

test("shortPath: the home folder as ~", () => {
  assert.equal(shortPath("/h/src/x", "/h"), "~/src/x");
  assert.equal(shortPath("/h", "/h/"), "~");
  assert.equal(shortPath("/hx/src", "/h"), "/hx/src");
  assert.equal(shortPath("/tmp", ""), "/tmp");
});

test("paneLabel: its own name, else its program's, else its title, else its terminal", () => {
  assert.equal(paneLabel({ name: "review", program: { name: "Claude Code" }, title: "x", terminal: "t1" }), "review");
  assert.equal(paneLabel({ name: null, program: { name: "Claude Code" }, title: "x", terminal: "t1" }), "Claude Code");
  assert.equal(paneLabel({ name: null, program: null, title: "vim", terminal: "t1" }), "vim");
  assert.equal(paneLabel({ name: null, title: "", terminal: "t1" }), "t1");
});

test("relativeFolder: the folder under the repository's, empty at its root or outside it", () => {
  assert.equal(relativeFolder(`${SPACE}/api/src/app`, `${SPACE}/api`), "src/app");
  assert.equal(relativeFolder(`${SPACE}/api`, `${SPACE}/api`), "");
  assert.equal(relativeFolder(`${SPACE}/apix`, `${SPACE}/api`), "");
});

test("paneLabel: a shell's last command in parentheses", () => {
  const zsh = { name: null, program: { name: "zsh", shell: true }, title: "", terminal: "t1" };
  assert.equal(paneLabel(zsh, "git status"), "zsh (git status)");
  assert.equal(paneLabel(zsh, ""), "zsh");
  assert.equal(paneLabel({ ...zsh, program: { name: "Neovim", shell: false } }, "nvim ."), "Neovim");
});

test("withFolders: a pane without a folder takes its terminal's", () => {
  const panes = [
    { pane: "p1", terminal: "t1", cwd: null },
    { pane: "p2", terminal: "t2", cwd: "/a" },
    { pane: "p3", terminal: "t3", cwd: null },
    { pane: "p4", terminal: null, cwd: null },
  ];
  const terminals = [
    { address: "t1", cwd: "/b" },
    { address: "t2", cwd: "/c" },
  ];
  assert.deepEqual(withFolders(panes, terminals), [
    { pane: "p1", terminal: "t1", cwd: "/b" },
    panes[1],
    panes[2],
    panes[3],
  ]);
});

test("agentTitle: the pane's name, else its named tab's, else a telling live title", () => {
  const claude = {
    name: null,
    program: { name: "Claude Code", agent: true, key: "claude" },
    title: "✳ Fix login",
    terminal: "t1",
  };
  assert.equal(agentTitle({ ...claude, name: "PLT-1 - review" }, { name: "x", named: true }), "PLT-1 - review");
  assert.equal(agentTitle(claude, { name: "PLT-1 - api", named: true }), "PLT-1 - api");
  assert.equal(agentTitle(claude, { name: "1", named: false }), "Fix login");
  assert.equal(agentTitle({ ...claude, title: "~/src/x" }, { name: "1", named: false }), "");
  assert.equal(agentTitle({ ...claude, program: { name: "zsh", shell: true } }, { name: "a", named: true }), "");
});

test("paneLabel: an agent's program then its title", () => {
  const claude = { name: null, program: { name: "Claude Code", agent: true }, title: "", terminal: "t1" };
  assert.equal(paneLabel(claude, "", { name: "dotfiles - todos", named: true }), "Claude Code \u00b7 dotfiles - todos");
  assert.equal(paneLabel(claude, "", { name: "1", named: false }), "Claude Code");
});

test("tabLabel: its name when named, else its first agent's title", () => {
  const oc = { name: null, program: { name: "OpenCode", agent: true }, title: "OC | Find stacks", terminal: "t2" };
  const zsh = { name: null, program: { name: "zsh", shell: true }, title: "zsh", terminal: "t1" };
  assert.equal(tabLabel({ name: "1", named: false }, [zsh, oc]), "OC | Find stacks");
  assert.equal(tabLabel({ name: "api", named: true }, [zsh, oc]), "api");
  assert.equal(tabLabel({ name: "1", named: false }, [zsh]), "1");
});
