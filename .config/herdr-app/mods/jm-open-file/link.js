// Ctrl/Cmd-click on a link in a terminal. File paths in a local terminal open like cmd-o (see paths.js),
// at their line with `nailgun open`; URLs and paths it can't find pass to Herdr's opener.
// File paths in a terminal on another machine (`hc machine`) are looked up there and open in the local Emacs
// through Tramp, `/ssh:<target>:<path>`, with the machine's ssh target: Emacs's ssh reads ~/.ssh/config, so a
// Host alias target needs its entry there, and a machine that asks a password asks it in Emacs's minibuffer.
// Every click touches ~/.cache/herdr-link-handled, for nailgun's Herdr module fallback on what Herdr doesn't
// detect, like bare filenames.

import { exec, hc, home, notify } from "herdr";
import { candidates, open, openRemote, resolve, sshTarget } from "./paths.js";

/**
 * Opens a file clicked in a terminal on the machine `machine` in the local Emacs, through Tramp.
 * @param {import("herdr").LinkClick["link"] & { kind: "file" }} link
 * @param {string} machine
 * @param {string | null} cwd
 * @returns {Promise<"handled">}
 */
async function openOnMachine(link, machine, cwd) {
  const warn = (body) => notify({ title: "Open file", body, level: "warning" });
  const machines = JSON.parse((await hc(["machine", "ls", "--json"])).stdout).machines;
  const target = sshTarget(machines, machine);
  if (!target) {
    warn(`${machine} is not reached with ssh, Tramp can't open its files`);
    return "handled";
  }
  /** @type {import("./paths.js").Exec} */
  const there = (cmd, args, opts) => exec(cmd, args, { ...opts, on: machine });
  const remoteHome = (await there("printenv", ["HOME"])).stdout.trim();
  const raw = link.raw.startsWith("file://") ? decodeURIComponent(link.raw.replace(/^file:\/\/[^/]*/, "")) : link.raw;
  const hit = await resolve(candidates(raw), cwd, remoteHome, there);
  if (!hit) {
    warn(`No file found on ${machine} for: ${raw.slice(0, 120)}`);
    return "handled";
  }
  const line = hit.line ?? link.line?.toString();
  const col = hit.line ? hit.col : link.column?.toString();
  const r = await openRemote({ ...hit, line, col }, target, home(), exec);
  if (r.code !== 0)
    notify({ title: "Open file", body: r.stderr.trim() || `Could not open ${hit.path}`, level: "error" });
  return "handled";
}

/** @type {import("herdr").HandleLink} */
export async function handleLink({ link, source }) {
  await exec("touch", [`${home()}/.cache/herdr-link-handled`]);
  if (link.kind !== "file") return "pass";
  if (source.machine) return openOnMachine(link, source.machine, source.cwd);
  const list = [...candidates(link.raw), ...(link.path ? [{ path: link.path }] : [])];
  const hit = await resolve(list, source.cwd, home(), exec);
  if (!hit) return "pass";
  const r = await open(hit, home(), exec);
  if (r.code !== 0)
    notify({ title: "Open file", body: r.stderr.trim() || `Could not open ${hit.path}`, level: "error" });
  return "handled";
}
