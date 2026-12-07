// @ts-check
// The repos of a space of ~/src/spaces, for the space tree; no Herdr imports, so node can test it.

/**
 * @typedef {{ path: string, repo?: string, kind?: string }} RepoConfig a `repos` entry of space.yaml
 * @typedef {{ name: string, folder: string, folders: string[] }} Repo a repo of a space: where it opens, and every
 *   folder a terminal in it can report (a symlink's target too: a terminal's folder is its resolved path)
 */

/**
 * `~` and `~/…` as the home folder.
 * @param {string} path
 * @param {string} homeFolder
 * @returns {string}
 */
export const expand = (path, homeFolder) =>
  path === "~" ? homeFolder : path.startsWith("~/") ? homeFolder + path.slice(1) : path;

/**
 * The repos of the space at `spacePath`, from its space.yaml `repos`.
 * @param {string} spacePath
 * @param {RepoConfig[]} repos
 * @param {string} homeFolder
 * @returns {Repo[]}
 */
export const spaceRepos = (spacePath, repos, homeFolder) =>
  repos.map((r) => {
    const folder = `${spacePath}/${r.path}`;
    const target = r.kind === "symlink" && r.repo ? expand(r.repo, homeFolder) : null;
    return { name: r.path, folder, folders: target && target !== folder ? [folder, target] : [folder] };
  });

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
