// node --test mods/jm-side/subagents.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { sessionsOf, subagentTerminals } from "./subagents.js";

test("sessionsOf keeps the live terminals of OpenCode sessions", () => {
  const sessions = sessionsOf([
    { address: "t1", state: "live", labels: { "jm.session": "opencode:root" } },
    { address: "t2", state: "live", labels: { "jm.session": "claude:x" } },
    { address: "t3", state: "exited", labels: { "jm.session": "opencode:y" } },
    { address: "t4", state: "live" },
  ]);
  assert.deepEqual([...sessions], [["t1", "opencode:root"]]);
});

test("subagentTerminals nests the sub-agents under their terminal and each other", () => {
  const rows = subagentTerminals(new Map([["t1", "opencode:root"]]), [
    { parent: "opencode:root", tool: "opencode", id: "a", agent: "general", title: "Fix", status: "idle" },
    { parent: "opencode:a", tool: "opencode", id: "b", title: "Look", status: "working" },
    { parent: "opencode:gone", tool: "opencode", id: "c", status: "working" },
  ]);
  assert.deepEqual(
    rows.map((k) => [k.address, k.parent, k.name, k.status, k.shows]),
    [
      ["session:opencode:a", "t1", "general: Fix", "idle", "t1"],
      ["session:opencode:b", "session:opencode:a", "Look", "working", "t1"],
    ],
  );
});
