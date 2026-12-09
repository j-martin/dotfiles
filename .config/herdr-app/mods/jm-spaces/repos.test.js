// node --test mods/jm-spaces/repos.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { panesIn, prRepo, prsOf, repoSlug, spaceRepos, tabName, ticketsOf } from "./repos.js";

const SPACE = "/h/src/spaces/20261207-a";

test("spaceRepos: a worktree opens in its folder of the space", () => {
  const repos = spaceRepos(SPACE, [{ path: "api-feat", repo: "~/src/org/api", branch: "feat/x" }]);
  assert.deepEqual(repos, [{ name: "api-feat", branch: "feat/x", folder: `${SPACE}/api-feat`, prs: [], tickets: [] }]);
});

test("panesIn: panes in a worktree's folder or under it", () => {
  const repos = spaceRepos(SPACE, [{ path: "api" }, { path: "web" }]);
  const panes = [
    { cwd: `${SPACE}/web/src` },
    { cwd: `${SPACE}/api` },
    { cwd: SPACE },
    { cwd: `${SPACE}/webx` },
    { cwd: null },
  ];
  assert.deepEqual(panesIn(repos[1], panes), [panes[0]]);
  assert.deepEqual(panesIn(repos[0], panes), [panes[1]]);
});

test("prRepo: the org/repo of a GitHub PR URL", () => {
  assert.equal(prRepo("https://github.com/Org/Api/pull/12"), "org/api");
  assert.equal(prRepo("https://example.com/browse/PLT-1"), null);
});

test("repoSlug: the last two parts of a checkout or a slug", () => {
  assert.equal(repoSlug({ path: "x", repo: "~/src/github.com/org/api" }), "org/api");
  assert.equal(repoSlug({ path: "x", repo: "org/api" }), "org/api");
  assert.equal(repoSlug({ path: "jm", repo: "~" }), null);
});

const pr = (n, state, extra = {}) => ({ url: `https://github.com/org/api/pull/${n}`, state, ...extra });

test("prsOf: the repo's PRs, open first, then the most recent", () => {
  const prs = [
    pr(1, "merged"),
    { url: "https://github.com/org/web/pull/2", state: "open" },
    pr(3, "merged"),
    pr(4, "open"),
  ];
  assert.deepEqual(
    prsOf({ path: "api-feat", repo: "~/src/github.com/org/api" }, prs).map((p) => p.number),
    ["4", "3", "1"],
  );
});

test("prsOf: only its branch's when both branches are known, with the title", () => {
  const prs = [
    pr(1, "open", { branch: "feat/a", title: "A" }),
    pr(2, "open", { branch: "feat/b", title: "B" }),
    pr(3, "open"),
  ];
  assert.deepEqual(prsOf({ path: "api-a", repo: "~/src/github.com/org/api", branch: "feat/a" }, prs), [
    { url: pr(3).url, number: "3", state: "open", title: "" },
    { url: pr(1).url, number: "1", state: "open", title: "A" },
  ]);
});

const tasks = [
  { key: "PLT-1", title: "One", url: "https://j/browse/PLT-1" },
  { key: "PLT-2", title: "Two", url: "https://j/browse/PLT-2" },
  { key: "PLT-3", title: "No link" },
];

test("ticketsOf: the repo's own ticket, from its ticket or branch", () => {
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

test("tabName: repo/branch/#PR", () => {
  const pr = { url: "https://github.com/org/api/pull/7", number: "7", state: "open", title: "" };
  assert.equal(tabName({ name: "api", branch: "feat/PLT-1/x", prs: [pr] }), "api/feat/PLT-1/x/#7");
});

test("tabName: leaves out a missing branch and PR", () => {
  assert.equal(tabName({ name: "web", branch: "", prs: [] }), "web");
});
