// Whether a pane works on another machine: a pane of a remote Herdr machine, or a local one running a remote shell.

/** The programs that are a shell on another machine, by process name. */
export const REMOTE_PROGRAMS = new Set(["ssh", "mosh", "mosh-client", "autossh", "et"]);

/**
 * Whether a pane works on another machine: its tab's space is on a remote Herdr `machine`, or its terminal runs a
 * remote shell (`ssh`, `mosh`, ...), e.g. `sshr` or `nailgun-core utils ssh back`.
 * @param {{ name?: string, key?: string } | null | undefined} program the terminal's program
 * @param {string | null | undefined} machine the remote Herdr machine of its space, null for this Mac
 * @returns {boolean}
 */
export function isRemote(program, machine) {
  if (machine) {
    return true;
  }
  return REMOTE_PROGRAMS.has(program?.key ?? "") || REMOTE_PROGRAMS.has(program?.name ?? "");
}
