// node --test mods/jm-process-tree/tree.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { memory, parse, tree } from "./tree.js";

const ps = `
    1     0   0.0  1000   10-01:00:00 /sbin/launchd
  100     1   0.0  2000      01:00:00 /bin/zsh -li
  300   100  12.5 52000         00:05 npm test
  200   100   0.1  3000         02:00 vim notes.md
  301   300   3.0  9000         00:04 node runner.js --watch
  400     1   0.0  1000         00:01 other
`;

test("parse: one process per line, the command with its spaces", () => {
  const p = parse(ps);
  assert.equal(p.length, 6);
  assert.deepEqual(p[4], {
    pid: 301,
    ppid: 300,
    cpu: "3.0",
    rss: 9000,
    elapsed: "00:04",
    command: "node runner.js --watch",
  });
});

test("tree: the shell then its descendants, depth first, by pid", () => {
  assert.deepEqual(
    tree(parse(ps), 100).map((r) => [r.pid, r.depth]),
    [
      [100, 0],
      [200, 1],
      [300, 1],
      [301, 2],
    ],
  );
});

test("tree: nothing when the process is gone", () => {
  assert.deepEqual(tree(parse(ps), 999), []);
});

test("memory: KiB, MiB or GiB", () => {
  assert.equal(memory(900), "900K");
  assert.equal(memory(52000), "51M");
  assert.equal(memory(3 * 1024 * 1024), "3.0G");
});
