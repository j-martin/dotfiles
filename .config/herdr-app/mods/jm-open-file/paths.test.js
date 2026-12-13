// node --test mods/jm-open-file/paths.test.js
import { test } from "node:test";
import assert from "node:assert/strict";
import { candidates, open, openRemote, resolve, rowColumns, sshTarget, trampPath, wrappedLine } from "./paths.js";

test("candidates: a clicked path keeps its line and column", () => {
  assert.deepEqual(candidates("src/a.lua:12:3")[0], { path: "src/a.lua", line: "12", col: "3" });
});

test("candidates: a clicked git diff path drops its a/ prefix first", () => {
  assert.deepEqual(
    candidates("a/src/a.lua").map((c) => c.path),
    ["src/a.lua", "a/src/a.lua"],
  );
});

test("candidates: an agent mention keeps its line", () => {
  assert.deepEqual(candidates("@~/a.sh#L136-159")[0], { path: "~/a.sh", line: "136", col: undefined });
});

test("resolve: tries the terminal folder before home", async () => {
  const tested = [];
  const exec = async (cmd, args) => {
    if (cmd === "test") tested.push(args[1]);
    return { code: cmd === "test" && args[1] === "/home/a.lua" ? 0 : 1, stdout: "", stderr: "" };
  };
  assert.deepEqual(await resolve([{ path: "a.lua" }], "/work", "/home", exec), { path: "/home/a.lua" });
  assert.deepEqual(tested, ["/work/a.lua", "/home/a.lua"]);
});

test("open: a text file without a line opens in the editor, not the default app", async () => {
  const calls = [];
  const exec = async (cmd, args) => {
    calls.push(cmd);
    if (cmd === "test") return { code: args[0] === "-s" ? 0 : 1, stdout: "", stderr: "" };
    if (cmd === "file") return { code: 0, stdout: "us-ascii\n", stderr: "" };
    return { code: 0, stdout: "", stderr: "" };
  };
  await open({ path: "/h/a.md" }, "/h", exec);
  assert.equal(calls.at(-1), "/h/bin/nailgun");
});

test("open: a binary file without a line opens with the default app", async () => {
  const calls = [];
  const exec = async (cmd, args) => {
    calls.push(cmd);
    if (cmd === "test") return { code: args[0] === "-s" ? 0 : 1, stdout: "", stderr: "" };
    if (cmd === "file") return { code: 0, stdout: "binary\n", stderr: "" };
    return { code: 0, stdout: "", stderr: "" };
  };
  await open({ path: "/h/a.png" }, "/h", exec);
  assert.equal(calls.at(-1), "open");
});

test("sshTarget: a machine reached with ssh gives its target", () => {
  assert.equal(sshTarget([{ name: "vps", target: "can@10.0.0.7:2222" }], "vps"), "can@10.0.0.7:2222");
});

test("sshTarget: a machine reached with a command has no ssh target", () => {
  assert.equal(sshTarget([{ name: "app", target: "fly ssh console -a app", via: true }], "app"), null);
});

test("trampPath: a Host of ~/.ssh/config is used as is", () => {
  assert.equal(trampPath("vps", "/home/can/a.lua"), "/ssh:vps:/home/can/a.lua");
});

test("trampPath: a user and port become user@host#port", () => {
  assert.equal(trampPath("can@10.0.0.7:2222", "/srv/a.lua"), "/ssh:can@10.0.0.7#2222:/srv/a.lua");
});

test("trampPath: an IPv6 host keeps its brackets", () => {
  assert.equal(trampPath("can@[fe80::1]:22", "/a"), "/ssh:can@[fe80::1]#22:/a");
});

test("openRemote: opens the Tramp path in Emacs at its line, whatever its type", async () => {
  const calls = [];
  const exec = async (cmd, args) => {
    calls.push([cmd, ...args]);
    return { code: 0, stdout: "", stderr: "" };
  };
  await openRemote({ path: "/srv/a.png", line: "12", col: "3" }, "vps", "/h", exec);
  assert.deepEqual(calls, [["/h/bin/nailgun", "open", "--editor", "emacs", "/ssh:vps:/srv/a.png", "12", "3"]]);
});

/** @param {string} text @param {boolean} [wrapped] */
const row = (text, wrapped = false) => ({
  cells: [...text].map((t) => ({ text: t === " " ? "" : t, wide: false })),
  wrapped,
});

test("rowColumns: a wide grapheme covers two columns", () => {
  assert.deepEqual(
    rowColumns([
      { text: "界", wide: true },
      { text: "", wide: false },
      { text: "a", wide: false },
    ]),
    ["界", "", " ", "a"],
  );
});

test("wrappedLine: joins the rows a long path wraps over, with the clicked column in it", () => {
  const rows = [row("ls"), row("see src/lo", true), row("ng/a.lua:3", true), row("done")];
  const { line, offset } = wrappedLine(rows, 2, 1);
  assert.equal(line, "see src/long/a.lua:3done");
  assert.equal(line[offset], "g");
});

test("wrappedLine: a column after a wide grapheme points at its own cell", () => {
  const rows = [
    {
      cells: [
        { text: "界", wide: true },
        { text: "a", wide: false },
      ],
      wrapped: false,
    },
  ];
  const { line, offset } = wrappedLine(rows, 0, 2);
  assert.equal(line[offset], "a");
});
