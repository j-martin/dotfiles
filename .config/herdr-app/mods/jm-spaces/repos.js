// @ts-check
// The repos of a space of ~/src/spaces, for the space tree; no Herdr imports, so node can test it.

/**
 * @typedef {{ path: string, repo?: string, branch?: string, ticket?: string }} RepoConfig a `repos` entry of
 *   space.yaml
 * @typedef {{ url: string, state?: string, title?: string, branch?: string }} PrConfig a `prs` entry of space.yaml
 * @typedef {{ key: string, title?: string, url?: string }} TaskConfig a `tasks` entry of space.yaml
 * @typedef {{ url: string, number: string, state: string, title: string }} Pr a pull request of a repo
 * @typedef {{ key: string, title: string, url: string }} Ticket a ticket of a repo, with its link
 * @typedef {{ name: string, branch: string, folder: string, prs: Pr[], tickets: Ticket[] }} Repo a worktree of a
 *   space: its branch (space.yaml's, empty when unknown), its folder, its pull requests (the open ones first) and
 *   tickets
 */

/** A ticket key in a branch or text, e.g. PLT-7720. */
const TICKET = /\b([A-Z][A-Z0-9]+-\d+)\b/i;

/** The order of PR states: what still needs work first. */
const STATES = ["open", "draft", "merged", "closed"];

/**
 * The `org/repo` of a GitHub PR URL, null for another URL.
 * @param {string} url
 * @returns {string | null}
 */
export const prRepo = (url) => /^https:\/\/github\.com\/([^/]+\/[^/]+)\/pull\/\d+/.exec(url)?.[1].toLowerCase() ?? null;

/**
 * The `org/repo` a repo entry stands for: the last two parts of its checkout (`~/src/github.com/org/repo`) or slug.
 * @param {RepoConfig} r
 * @returns {string | null}
 */
export const repoSlug = (r) => {
  const parts = (r.repo ?? "").replace(/\/+$/, "").split("/").filter(Boolean);
  return parts.length >= 2 ? parts.slice(-2).join("/").toLowerCase() : null;
};

/**
 * The PRs of a repo entry among the space's: those of its GitHub repo and, when both are known, of its branch; the open
 * and draft ones first, then the most recent.
 * @param {RepoConfig} r
 * @param {PrConfig[]} prs
 * @returns {Pr[]}
 */
export const prsOf = (r, prs) => {
  const slug = repoSlug(r);
  const rank = (/** @type {PrConfig} */ p) => {
    const at = STATES.indexOf(p.state ?? "open");
    return at < 0 ? STATES.length : at;
  };
  return prs
    .map((p, i) => ({ p, i }))
    .filter(({ p }) => slug && prRepo(p.url) === slug && (!p.branch || !r.branch || p.branch === r.branch))
    .sort((a, b) => rank(a.p) - rank(b.p) || b.i - a.i)
    .map(({ p }) => ({
      url: p.url,
      number: p.url.split("/").pop() ?? "",
      state: p.state ?? "open",
      title: p.title ?? "",
    }));
};

/**
 * The tickets of a repo entry: its own (`ticket`, else a key in its branch) when the space has it, else the space's.
 * Tickets without a link are left out.
 * @param {RepoConfig} r
 * @param {TaskConfig[]} tasks
 * @returns {Ticket[]}
 */
export const ticketsOf = (r, tasks) => {
  const linked = tasks.filter((t) => t.url);
  const own = (r.ticket ?? TICKET.exec(r.branch ?? "")?.[1] ?? "").toUpperCase();
  const mine = own ? linked.filter((t) => t.key.toUpperCase() === own) : [];
  return (mine.length ? mine : linked).map((t) => ({ key: t.key, title: t.title ?? "", url: t.url ?? "" }));
};

/**
 * The repos of the space at `spacePath`, from its space.yaml `repos`, `prs` and `tasks`.
 * @param {string} spacePath
 * @param {RepoConfig[]} repos
 * @param {PrConfig[]} [prs]
 * @param {TaskConfig[]} [tasks]
 * @returns {Repo[]}
 */
export const spaceRepos = (spacePath, repos, prs = [], tasks = []) =>
  repos.map((r) => ({
    name: r.path,
    branch: r.branch ?? "",
    folder: `${spacePath}/${r.path}`,
    prs: prsOf(r, prs),
    tickets: ticketsOf(r, tasks),
  }));

/**
 * The name of a tab opened in a repo: `repo/branch/#PR`, leaving out what it lacks.
 * @param {Pick<Repo, "name" | "branch" | "prs">} repo
 * @returns {string}
 */
export const tabName = (repo) =>
  [repo.name, repo.branch, repo.prs[0] ? `#${repo.prs[0].number}` : ""].filter(Boolean).join("/");

/**
 * Whether `cwd` is in `folder` or under it.
 * @param {string} cwd
 * @param {string} folder
 * @returns {boolean}
 */
export const within = (cwd, folder) => cwd === folder || cwd.startsWith(folder + "/");

/**
 * The panes in a repo: those whose folder is in its folder or under it.
 * @template {{ cwd?: string | null }} P
 * @param {Repo} repo
 * @param {P[]} panes
 * @returns {P[]}
 */
export const panesIn = (repo, panes) => panes.filter((p) => p.cwd && within(p.cwd, repo.folder));

/**
 * The tabs holding panes `inside` (e.g. a repo's), in the order of `tabs`, each with those of its panes.
 * @template {{ tab: string }} P
 * @template {{ id: string }} T
 * @param {P[]} inside
 * @param {T[]} tabs
 * @returns {{ tab: T, panes: P[] }[]}
 */
export const tabsIn = (inside, tabs) =>
  tabs.map((tab) => ({ tab, panes: inside.filter((p) => p.tab === tab.id) })).filter((t) => t.panes.length);

/**
 * The panes whose folder is outside the space at `spacePath` (its root and what is under it count as in it), in the
 * order of their tabs in `tabs`, each with its tab; panes without a folder or of another tab are left out.
 * @template {{ tab: string, cwd?: string | null }} P
 * @template {{ id: string }} T
 * @param {string} spacePath
 * @param {P[]} panes
 * @param {T[]} tabs
 * @returns {{ tab: T, pane: P }[]}
 */
export const elsewhere = (spacePath, panes, tabs) =>
  tabs.flatMap((tab) =>
    panes.filter((p) => p.tab === tab.id && p.cwd && !within(p.cwd, spacePath)).map((pane) => ({ tab, pane })),
  );

/**
 * A folder with the home folder written `~`.
 * @param {string} folder
 * @param {string} home
 * @returns {string}
 */
export const shortPath = (folder, home) => {
  const root = home.replace(/\/+$/, "");
  return root && within(folder, root) ? `~${folder.slice(root.length)}` : folder;
};

/** The label the zsh `preexec` hook (`~/.config/shell/functions/herdr`) sets on its terminal to the command it runs. */
export const LAST_COMMAND = "jm.last-command";

/**
 * What a pane is called in the tree: the name someone gave it, else its program's, else its title, else its terminal;
 * for a shell, followed by its last command in parentheses, when known.
 * @param {{ name?: string | null, program?: { name?: string, shell?: boolean } | null, title?: string,
 *   terminal?: string | null }} pane
 * @param {string} [lastCommand] its terminal's `jm.last-command` label
 * @returns {string}
 */
export const paneLabel = (pane, lastCommand = "") => {
  const name = pane.name || pane.program?.name || pane.title || pane.terminal || "";
  const command = pane.program?.shell ? lastCommand.trim() : "";
  return command ? `${name} (${command})` : name;
};

/**
 * Where `cwd` is under `folder`, e.g. `src/app`; empty when it is `folder` itself or not under it.
 * @param {string} cwd
 * @param {string} folder
 * @returns {string}
 */
export const relativeFolder = (cwd, folder) => (cwd.startsWith(folder + "/") ? cwd.slice(folder.length + 1) : "");

/**
 * The panes with a folder: their own, else their terminal's (Herdr's panes only know it once their view is attached,
 * e.g. not in a tab never shown since the app started).
 * @template {{ terminal?: string | null, cwd?: string | null }} P
 * @param {P[]} panes
 * @param {{ address: string, cwd?: string | null }[]} terminals
 * @returns {P[]}
 */
export const withFolders = (panes, terminals) => {
  const cwds = new Map(terminals.map((t) => [t.address, t.cwd ?? null]));
  return panes.map((p) => (p.cwd || !p.terminal || !cwds.get(p.terminal) ? p : { ...p, cwd: cwds.get(p.terminal) }));
};

/**
 * The panes in the space at `spacePath` but in none of its repos, e.g. at its root or in its notes.
 * @template {{ cwd?: string | null }} P
 * @param {string} spacePath
 * @param {Repo[]} repos
 * @param {P[]} panes
 * @returns {P[]}
 */
export const outsideRepos = (spacePath, repos, panes) =>
  panes.filter((p) => p.cwd && within(p.cwd, spacePath) && !repos.some((r) => within(p.cwd ?? "", r.folder)));
