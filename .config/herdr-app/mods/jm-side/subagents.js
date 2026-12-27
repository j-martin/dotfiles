// The sub-agents an agent runs in its own process (OpenCode's child sessions), which Herdr shows no terminal for: read
// through `space agents subagents` for the live terminals whose `jm.session` label names such a session.

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

/** The tools whose sessions have in-process sub-agents `space agents subagents` knows. */
const TOOLS = ["opencode"];

/** The `jm.session` of each live terminal of a tool with in-process sub-agents, by address. */
export const sessionsOf = (terminals) =>
  new Map(
    terminals
      .filter((k) => k.state === "live" && TOOLS.includes(k.labels?.["jm.session"]?.split(":")[0]))
      .map((k) => [k.address, k.labels["jm.session"]]),
  );

/** The sub-agents of `found` (the command's JSON) under each terminal of `sessions`, as pseudo-terminals the agent list
 *  nests (`parent` the terminal, or the sub-agent, running it), a click showing the terminal running them. */
export const subagentTerminals = (sessions, found) => {
  // Each session's row: its address and the terminal running it.
  const owners = new Map([...sessions].map(([address, session]) => [session, { address, shows: address }]));
  const result = [];
  for (const s of found) {
    const owner = owners.get(s.parent);
    if (!owner) continue;
    const address = `session:${s.tool}:${s.id}`;
    owners.set(`${s.tool}:${s.id}`, { address, shows: owner.shows });
    result.push({
      address,
      parent: owner.address,
      state: "live",
      status: s.status,
      name: [s.agent, s.title].filter(Boolean).join(": ") || s.id,
      program: { name: s.tool },
      shows: owner.shows,
    });
  }
  return result;
};

/** The sub-agents of the terminals' sessions, `[]` when the command fails. */
export const readSubagents = async (exec, sessions) => {
  if (!sessions.size) return [];
  try {
    const r = await exec("sh", [
      "-c",
      SPACE_SCRIPT,
      "space",
      "agents",
      "subagents",
      ...new Set(sessions.values()),
      "--output",
      "json",
    ]);
    return r.code === 0 ? subagentTerminals(sessions, JSON.parse(r.stdout || "[]")) : [];
  } catch {
    return [];
  }
};
