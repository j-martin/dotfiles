// @ts-check
// The repositories of a space of ~/src/spaces and the panes of the space tree; no Herdr imports, so node can test it.

/**
 * @typedef {{ path: string, repository?: string, branch?: string, ticket?: string }} RepositoryConfig a `repositories` entry of
 *   space.yaml
 * @typedef {{ url: string, state?: string, title?: string, branch?: string }} PrConfig a `prs` entry of space.yaml
 * @typedef {{ key: string, title?: string, url?: string }} TaskConfig a `tasks` entry of space.yaml
 * @typedef {{ url: string, number: string, state: string, title: string }} Pr a pull request of a repository
 * @typedef {{ key: string, title: string, url: string }} Ticket a ticket of a repository, with its link
 * @typedef {{ name: string, branch: string, folder: string, prs: Pr[], tickets: Ticket[] }} Repository a worktree of a
 *   space: its branch (space.yaml's, empty when unknown), its folder, its pull requests (the open ones first) and
 *   tickets
 */

/** A ticket key in a branch or text, e.g. PLT-7720. */
const TICKET = /\b([A-Z][A-Z0-9]+-\d+)\b/i;

/** The order of PR states: what still needs work first. */
const STATES = ["open", "draft", "merged", "closed"];

/**
 * The `org/repository` of a GitHub PR URL, null for another URL.
 * @param {string} url
 * @returns {string | null}
 */
export const prRepository = (url) =>
  /^https:\/\/github\.com\/([^/]+\/[^/]+)\/pull\/\d+/.exec(url)?.[1].toLowerCase() ?? null;

/**
 * The `org/repository` a repository entry stands for: the last two parts of its checkout (`~/src/github.com/org/repository`) or slug.
 * @param {RepositoryConfig} r
 * @returns {string | null}
 */
export const repositorySlug = (r) => {
  const parts = (r.repository ?? "").replace(/\/+$/, "").split("/").filter(Boolean);
  return parts.length >= 2 ? parts.slice(-2).join("/").toLowerCase() : null;
};

/**
 * The PRs of a repository entry among the space's: those of its GitHub repository and, when both are known, of its branch; the open
 * and draft ones first, then the most recent.
 * @param {RepositoryConfig} r
 * @param {PrConfig[]} prs
 * @returns {Pr[]}
 */
export const prsOf = (r, prs) => {
  const slug = repositorySlug(r);
  const rank = (/** @type {PrConfig} */ p) => {
    const at = STATES.indexOf(p.state ?? "open");
    return at < 0 ? STATES.length : at;
  };
  return prs
    .map((p, i) => ({ p, i }))
    .filter(({ p }) => slug && prRepository(p.url) === slug && (!p.branch || !r.branch || p.branch === r.branch))
    .sort((a, b) => rank(a.p) - rank(b.p) || b.i - a.i)
    .map(({ p }) => ({
      url: p.url,
      number: p.url.split("/").pop() ?? "",
      state: p.state ?? "open",
      title: p.title ?? "",
    }));
};

/**
 * The tickets of a repository entry: its own (`ticket`, else a key in its branch) when the space has it, else the space's.
 * Tickets without a link are left out.
 * @param {RepositoryConfig} r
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
 * The repositories of the space at `spacePath`, from its space.yaml `repositories`, `prs` and `tasks`.
 * @param {string} spacePath
 * @param {RepositoryConfig[]} repositories
 * @param {PrConfig[]} [prs]
 * @param {TaskConfig[]} [tasks]
 * @returns {Repository[]}
 */
export const spaceRepositories = (spacePath, repositories, prs = [], tasks = []) =>
  repositories.map((r) => ({
    name: r.path,
    branch: r.branch ?? "",
    folder: `${spacePath}/${r.path}`,
    prs: prsOf(r, prs),
    tickets: ticketsOf(r, tasks),
  }));

/**
 * The name of a tab opened in a repository: `repository/branch/#PR`, leaving out what it lacks.
 * @param {Pick<Repository, "name" | "branch" | "prs">} repository
 * @returns {string}
 */
export const tabName = (repository) =>
  [repository.name, repository.branch, repository.prs[0] ? `#${repository.prs[0].number}` : ""]
    .filter(Boolean)
    .join("/");

/**
 * Whether `cwd` is in `folder` or under it.
 * @param {string} cwd
 * @param {string} folder
 * @returns {boolean}
 */
export const within = (cwd, folder) => cwd === folder || cwd.startsWith(folder + "/");

/**
 * The panes in a repository: those whose folder is in its folder or under it.
 * @template {{ cwd?: string | null }} P
 * @param {Repository} repository
 * @param {P[]} panes
 * @returns {P[]}
 */
export const panesIn = (repository, panes) => panes.filter((p) => p.cwd && within(p.cwd, repository.folder));

/**
 * The tabs holding panes `inside` (e.g. a repository's), in the order of `tabs`, each with those of its panes.
 * @template {{ tab: string }} P
 * @template {{ id: string }} T
 * @param {P[]} inside
 * @param {T[]} tabs
 * @returns {{ tab: T, panes: P[] }[]}
 */
export const tabsIn = (inside, tabs) =>
  tabs.map((tab) => ({ tab, panes: inside.filter((p) => p.tab === tab.id) })).filter((t) => t.panes.length);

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
 * A terminal's live title without the status marks agents put first (the shipped Agents list's rule, as jm-side's).
 * @param {string | null | undefined} title
 * @returns {string}
 */
export const cleanTitle = (title) =>
  (title ?? "")
    .replace(
      /^(?:\[ [!.] \] |[✋⏳]\uFE0F?(?=\s)|(?!(?:\p{Emoji}\uFE0F|[#*]\u20E3))[^\p{L}\p{N}\p{Ps}\p{Pi}\p{Emoji_Presentation}])+/u,
      "",
    )
    .trim();

/**
 * @typedef {{ name?: string | null, program?: { name?: string, shell?: boolean, agent?: boolean, key?: string } | null,
 *   title?: string, terminal?: string | null }} TreePane a pane of the tree
 * @typedef {{ name: string, named?: boolean }} TreeTab a tab of the tree
 */

/**
 * The title of an agent's pane, what `space title` names: the pane's name, else its tab's when named, else its live
 * title when it tells something (not its program, terminal or a path); empty for a pane that is no agent.
 * @param {TreePane} pane
 * @param {TreeTab | null} [tab]
 * @returns {string}
 */
export const agentTitle = (pane, tab = null) => {
  if (!pane.program?.agent) return "";
  if (pane.name) return pane.name;
  if (tab?.named && tab.name) return tab.name;
  const live = cleanTitle(pane.title);
  const program = pane.program?.name;
  const path = /^[~/]/.test((pane.title ?? "").replace(/^[^\p{L}\p{N}~/]+/u, ""));
  const telling =
    live &&
    live !== pane.terminal &&
    live !== program &&
    !path &&
    !live.includes("@") &&
    live.toLowerCase() !== pane.program?.key;
  return telling ? live : "";
};

/**
 * What a pane is called in the tree: an agent's program then its title (see agentTitle); another pane's name someone
 * gave it, else its program's, else its title, else its terminal, for a shell followed by its last command in
 * parentheses, when known.
 * @param {TreePane} pane
 * @param {string} [lastCommand] its terminal's `jm.last-command` label
 * @param {TreeTab | null} [tab] its tab
 * @returns {string}
 */
export const paneLabel = (pane, lastCommand = "", tab = null) => {
  if (pane.program?.agent) {
    const program = pane.program.name || pane.title || pane.terminal || "";
    const title = agentTitle(pane, tab);
    return title && title !== program ? `${program} \u00b7 ${title}` : program;
  }
  const name = pane.name || pane.program?.name || pane.title || pane.terminal || "";
  const command = pane.program?.shell ? lastCommand.trim() : "";
  return command ? `${name} (${command})` : name;
};

/**
 * What a tab is called in the tree: its name when someone named it, else the title of its first agent with one (see
 * agentTitle), else its name.
 * @param {TreeTab} tab
 * @param {TreePane[]} panes its panes
 * @returns {string}
 */
export const tabLabel = (tab, panes) => {
  if (tab.named) return tab.name;
  return panes.map((p) => agentTitle(p, tab)).find(Boolean) || tab.name;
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
