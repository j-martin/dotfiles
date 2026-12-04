// The process tree of a terminal, from `ps -A -o pid=,ppid=,pcpu=,rss=,etime=,command=`.

/**
 * @typedef {{ pid: number, ppid: number, cpu: string, rss: number, elapsed: string, command: string }} Process
 * @typedef {Process & { depth: number }} Row
 */

/**
 * Parses the output of `ps -A -o pid=,ppid=,pcpu=,rss=,etime=,command=`.
 * @param {string} output
 * @returns {Process[]}
 */
export function parse(output) {
  const processes = [];
  for (const line of output.split("\n")) {
    const m = line.trim().match(/^(\d+)\s+(\d+)\s+(\S+)\s+(\d+)\s+(\S+)\s+(.*)$/);
    if (m) {
      processes.push({ pid: +m[1], ppid: +m[2], cpu: m[3], rss: +m[4], elapsed: m[5], command: m[6] });
    }
  }
  return processes;
}

/**
 * The process `pid` then its descendants, depth first, children by pid, each with its depth under `pid`.
 * @param {Process[]} processes
 * @param {number} pid
 * @returns {Row[]}
 */
export function tree(processes, pid) {
  const children = new Map();
  for (const p of processes) {
    if (!children.has(p.ppid)) children.set(p.ppid, []);
    children.get(p.ppid).push(p);
  }
  const root = processes.find((p) => p.pid === pid);
  if (!root) return [];
  /** @type {Row[]} */
  const rows = [];
  const seen = new Set();
  const visit = (/** @type {Process} */ p, /** @type {number} */ depth) => {
    if (seen.has(p.pid)) return;
    seen.add(p.pid);
    rows.push({ ...p, depth });
    for (const c of (children.get(p.pid) ?? []).sort((a, b) => a.pid - b.pid)) visit(c, depth + 1);
  };
  visit(root, 0);
  return rows;
}

/**
 * The resident memory of `ps`, in KiB, as e.g. `12M`.
 * @param {number} kib
 */
export function memory(kib) {
  if (kib >= 1024 * 1024) return `${(kib / 1024 / 1024).toFixed(1)}G`;
  if (kib >= 1024) return `${Math.round(kib / 1024)}M`;
  return `${kib}K`;
}
