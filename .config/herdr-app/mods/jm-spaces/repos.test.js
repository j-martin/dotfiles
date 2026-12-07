// node --test mods/jm-spaces/repos.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { expand, panesIn, prRepo, prsOf, repoSlug, spaceRepos } from "./repos.js";

const SPACE = "/h/src/spaces/20261207-a";

test("expand: the home folder for ~", () => {
  assert.equal(expand("~", "/h"), "/h");
  assert.equal(expand("~/src/x", "/h"), "/h/src/x");
  assert.equal(expand("/abs", "/h"), "/abs");
});

test("spaceRepos: a worktree opens in the space, a symlink also matches its target", () => {
  const repos = spaceRepos(
    SPACE,
    [
      { path: "api-feat", repo: "~/src/org/api", kind: "worktree" },
      { path: "web", repo: "~/src/org/web", kind: "symlink" },
    ],
    "/h",
  );
  assert.deepEqual(repos, [
    { name: "api-feat", folder: `${SPACE}/api-feat`, folders: [`${SPACE}/api-feat`], prs: [] },
    { name: "web", folder: `${SPACE}/web`, folders: [`${SPACE}/web`, "/h/src/org/web"], prs: [] },
  ]);
});

test("panesIn: panes under a repo's folders, the deepest repo winning", () => {
  const repos = spaceRepos(
    SPACE,
    [
      { path: "jm", repo: "~", kind: "symlink" },
      { path: "web", repo: "~/src/org/web", kind: "symlink" },
    ],
    "/h",
  );
  const panes = [{ cwd: "/h/src/org/web/src" }, { cwd: "/h/.config" }, { cwd: SPACE }, { cwd: null }];
  assert.deepEqual(panesIn(repos[1], repos, SPACE, panes), [panes[0]]);
  assert.deepEqual(panesIn(repos[0], repos, SPACE, panes), [panes[1]]);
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

test("prsOf: the repo's PRs, open first, then the most recent", () => {
  const prs = [
    { url: "https://github.com/org/api/pull/1", state: "merged" },
    { url: "https://github.com/org/web/pull/2", state: "open" },
    { url: "https://github.com/org/api/pull/3", state: "merged" },
    { url: "https://github.com/org/api/pull/4", state: "open" },
  ];
  assert.deepEqual(prsOf({ path: "api-feat", repo: "~/src/github.com/org/api" }, prs), [
    "https://github.com/org/api/pull/4",
    "https://github.com/org/api/pull/3",
    "https://github.com/org/api/pull/1",
  ]);
});
