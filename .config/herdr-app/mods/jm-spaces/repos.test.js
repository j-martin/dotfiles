// node --test mods/jm-spaces/repos.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { expand, panesIn, spaceRepos } from "./repos.js";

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
    { name: "api-feat", folder: `${SPACE}/api-feat`, folders: [`${SPACE}/api-feat`] },
    { name: "web", folder: `${SPACE}/web`, folders: [`${SPACE}/web`, "/h/src/org/web"] },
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
