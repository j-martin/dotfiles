// @ts-check
// The repos of a space of ~/src/spaces, for the space tree; no Herdr imports, so node can test it.

/**
 * @typedef {{ path: string, repo?: string, kind?: string, branch?: string, ticket?: string }} RepoConfig a `repos`
 *   entry of space.yaml
 * @typedef {{ url: string, state?: string, title?: string, branch?: string }} PrConfig a `prs` entry of space.yaml
 * @typedef {{ key: string, title?: string, url?: string }} TaskConfig a `tasks` entry of space.yaml
 * @typedef {{ url: string, number: string, state: string, title: string }} Pr a pull request of a repo
 * @typedef {{ key: string, title: string, url: string }} Ticket a ticket of a repo, with its link
 * @typedef {{ name: string, branch: string, folder: string, folders: string[], prs: Pr[], tickets: Ticket[] }} Repo
 *   a repo of a space: its branch (space.yaml's, empty when unknown), where it opens, every folder a terminal in it
 *   can report (a symlink's target too: a terminal's folder is its resolved path), its pull requests (the open ones
 *   first) and tickets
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
 * `~` and `~/…` as the home folder.
 * @param {string} path
 * @param {string} homeFolder
 * @returns {string}
 */
export const expand = (path, homeFolder) =>
  path === "~" ? homeFolder : path.startsWith("~/") ? homeFolder + path.slice(1) : path;

/**
 * The repos of the space at `spacePath`, from its space.yaml `repos`, `prs` and `tasks`.
 * @param {string} spacePath
 * @param {RepoConfig[]} repos
 * @param {string} homeFolder
 * @param {PrConfig[]} [prs]
 * @param {TaskConfig[]} [tasks]
 * @returns {Repo[]}
 */
export const spaceRepos = (spacePath, repos, homeFolder, prs = [], tasks = []) =>
  repos.map((r) => {
    const folder = `${spacePath}/${r.path}`;
    const target = r.kind === "symlink" && r.repo ? expand(r.repo, homeFolder) : null;
    return {
      name: r.path,
      branch: r.branch ?? "",
      folder,
      folders: target && target !== folder ? [folder, target] : [folder],
      prs: prsOf(r, prs),
      tickets: ticketsOf(r, tasks),
    };
  });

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
const within = (cwd, folder) => cwd === folder || cwd.startsWith(folder + "/");

/**
 * The panes in a repo: those whose folder is in one of its folders, the deepest repo winning, so a repo linking the
 * home folder holds only the panes no other repo of the space holds. In the space's folder, only its own links count.
 * @template {{ cwd?: string | null }} P
 * @param {Repo} repo
 * @param {Repo[]} all the space's repos
 * @param {string} spacePath
 * @param {P[]} panes
 * @returns {P[]}
 */
export const panesIn = (repo, all, spacePath, panes) => {
  const deepest = (/** @type {string} */ cwd) =>
    all
      .flatMap((r) =>
        r.folders
          .filter((f) => within(cwd, f) && (!within(cwd, spacePath) || within(f, spacePath)))
          .map((f) => ({ r, depth: f.length })),
      )
      .sort((a, b) => b.depth - a.depth)[0]?.r;
  return panes.filter((p) => p.cwd && deepest(p.cwd) === repo);
};
