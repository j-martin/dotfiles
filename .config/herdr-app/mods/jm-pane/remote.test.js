// node --test mods/jm-pane/remote.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { isRemote } from "./remote.js";

test("isRemote: a pane of a remote Herdr machine", () => {
  assert.equal(isRemote({ key: "shell", name: "zsh" }, "jmbp1624"), true);
});

test("isRemote: a local pane running ssh or mosh", () => {
  assert.equal(isRemote({ key: "program", name: "ssh" }, null), true);
  assert.equal(isRemote({ key: "program", name: "mosh-client" }, null), true);
});

test("isRemote: a local shell, agent or no program", () => {
  assert.equal(isRemote({ key: "shell", name: "zsh" }, null), false);
  assert.equal(isRemote({ key: "claude", name: "Claude Code" }, null), false);
  assert.equal(isRemote(null, null), false);
});
