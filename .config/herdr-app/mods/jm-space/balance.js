// @ts-check
// Pure split-tree math for jm-space's pane balancing; no Herdr imports, so node can test it.
// A tab's `root` in herdr-core's "herdr-app" doc is a tree of
// { type: "row" | "column", children } and { type: "block" } (a pane). A child's
// `size` is { weight } (relative, flex-grow); the app omits it for weight 1.

/**
 * @typedef {{ type: string, id?: string, size?: unknown, children?: SplitNode[], [key: string]: unknown }} SplitNode
 * @typedef {{ row: number, column: number }} Span
 * @typedef {{ id?: string, root?: SplitNode, [key: string]: unknown }} DocTab
 * @typedef {{ spaces?: { tabs?: DocTab[] }[], [key: string]: unknown }} AppDoc
 */

const KNOWN = new Set(["row", "column", "block"]);
const EPSILON = 1e-6;
/** The fewest rows a pane without lines of its own keeps next to panes with theirs. */
export const MIN_ROWS = 3;
/** The least share of a column each pane without a percentage keeps next to panes with theirs. */
export const MIN_SHARE = 0.1;

/**
 * A pane's height, by its block: the rows it shows now, the lines it was given (`jm.lines`), if any, and the
 * percentage of its column it takes (`jm.lines` as `70%`, 70 for an agent without the label), if any; `chrome`, the
 * rows each pane takes beyond its terminal's (its header, padding, border and gap, and the part of a row its
 * terminal cannot use), 0 when unknown.
 * @typedef {{
 *   rows: (block: SplitNode) => number | undefined,
 *   lines: (block: SplitNode) => number | undefined,
 *   percent?: (block: SplitNode) => number | undefined,
 *   bound?: (block: SplitNode) => Bound | undefined,
 *   chrome?: number,
 * }} Heights
 * @typedef {{ op: ">" | "<", value: number, percent: boolean }} Bound A pane's least (`>`) or most (`<`) lines, or
 *   percentage of its column: it takes them only when the even split would give it fewer (`>`) or more (`<`).
 */

/**
 * Reads a pane's balance weight (`jm.lines`): lines (`20`), a percentage of its column (`70%`), or either as a least
 * (`> 70%`) or most (`< 20`) it takes; null for anything else.
 * @param {string} text
 * @returns {{ op: "=" | ">" | "<", value: number, percent: boolean } | null}
 */
export function parseWeight(text) {
  const match = /^([<>]?)\s*(\d+(?:\.\d+)?)\s*(%?)$/.exec(String(text).trim());
  if (!match) return null;
  const value = Number(match[2]);
  const percent = match[3] === "%";
  if (!(value > 0) || (percent && value >= 100)) return null;
  return { op: /** @type {"=" | ">" | "<"} */ (match[1] || "="), value, percent };
}

/**
 * `heights` with the bounds of a column's panes settled: a bound the even split breaks becomes the pane's lines or
 * percentage, one it keeps leaves the pane free.
 * @param {SplitNode[]} kids
 * @param {number[]} spans the leaf panes of each child along the column
 * @param {Heights} heights
 * @returns {Heights}
 */
function settleBounds(kids, spans, heights) {
  if (!heights.bound) return heights;
  const total = spans.reduce((a, b) => a + b, 0);
  const chrome = Math.max(0, heights.chrome ?? 0);
  const columnRows = kids.reduce((sum, kid, i) => sum + (rowsOf(kid, heights) ?? NaN) + spans[i] * chrome, 0);
  /** @type {Map<SplitNode, { lines?: number, percent?: number }>} */
  const settled = new Map();
  kids.forEach((kid, i) => {
    const bound = kid.type === "block" ? heights.bound?.(kid) : undefined;
    if (!bound) return;
    const even = bound.percent ? (100 * spans[i]) / total : (columnRows * spans[i]) / total - spans[i] * chrome;
    const broken = Number.isFinite(even) && (bound.op === ">" ? even < bound.value : even > bound.value);
    settled.set(kid, broken ? (bound.percent ? { percent: bound.value } : { lines: bound.value }) : {});
  });
  if (settled.size === 0) return heights;
  return {
    ...heights,
    lines: (block) => (settled.has(block) ? settled.get(block)?.lines : heights.lines(block)),
    percent: (block) => (settled.has(block) ? settled.get(block)?.percent : heights.percent?.(block)),
  };
}

export class UnknownShape extends Error {}

/**
 * Leaf count of a node along each axis: a row sums its children's widths and
 * takes the widest column, a column the other way round.
 * @param {SplitNode} node
 * @returns {Span}
 */
export function span(node) {
  if (!node || !KNOWN.has(node.type)) throw new UnknownShape(`unknown node type ${JSON.stringify(node?.type)}`);
  if (node.type === "block") return { row: 1, column: 1 };
  const kids = node.children;
  if (!Array.isArray(kids) || kids.length === 0) throw new UnknownShape(`${node.type} ${node.id} has no children`);
  const spans = kids.map(span);
  /** @param {keyof Span} axis */
  const sum = (axis) => spans.reduce((total, s) => total + s[axis], 0);
  /** @param {keyof Span} axis */
  const max = (axis) => Math.max(...spans.map((s) => s[axis]));
  return node.type === "row" ? { row: sum("row"), column: max("column") } : { row: max("row"), column: sum("column") };
}

/**
 * The number of panes of a split tree.
 * @param {SplitNode} node
 * @returns {number}
 */
export function leaves(node) {
  return node.type === "block" ? 1 : (node.children ?? []).reduce((total, kid) => total + leaves(kid), 0);
}

/**
 * The panes of a split tree, in order.
 * @param {SplitNode} node
 * @returns {SplitNode[]}
 */
export function blocks(node) {
  return node.type === "block" ? [node] : (node.children ?? []).flatMap(blocks);
}

/**
 * The rows a node shows now: a pane's own, a column's summed, a row's tallest; undefined when one is unknown.
 * @param {SplitNode} node
 * @param {Heights} heights
 * @returns {number | undefined}
 */
export function rowsOf(node, heights) {
  if (node.type === "block") return heights.rows(node);
  const kids = (node.children ?? []).map((kid) => rowsOf(kid, heights));
  if (kids.some((rows) => rows === undefined)) return undefined;
  const known = /** @type {number[]} */ (kids);
  return node.type === "column" ? known.reduce((a, b) => a + b, 0) : Math.max(...known);
}

/**
 * The lines a node was given: a pane's own, a row's tallest pane's, a column's summed when each child has some;
 * undefined when it has none, so it takes what is left.
 * @param {SplitNode} node
 * @param {Heights} heights
 * @returns {number | undefined}
 */
export function linesOf(node, heights) {
  if (node.type === "block") return heights.lines(node);
  const kids = (node.children ?? []).map((kid) => linesOf(kid, heights));
  if (node.type === "row") {
    const given = /** @type {number[]} */ (kids.filter((lines) => lines !== undefined));
    return given.length ? Math.max(...given) : undefined;
  }
  return kids.every((lines) => lines !== undefined)
    ? /** @type {number[]} */ (kids).reduce((a, b) => a + b, 0)
    : undefined;
}

/**
 * The height shares of a column's children: a pane given a percentage (`Heights.percent`) gets that share of the
 * column, the others sharing the rest (`MIN_SHARE` of the column a pane at least) as below; null when no child has
 * either, for the even split.
 * @param {SplitNode[]} kids
 * @param {number[]} spans the leaf panes of each child along the column
 * @param {Heights} heights
 * @returns {number[] | null}
 */
function columnShares(kids, spans, heights) {
  heights = settleBounds(kids, spans, heights);
  const percents = kids.map((kid) => (kid.type === "block" ? heights.percent?.(kid) : undefined));
  if (percents.every((p) => p === undefined)) {
    return lineShares(kids, spans, heights);
  }
  const free = (/** @type {number} */ i) => percents[i] === undefined;
  const fixed = percents.reduce((/** @type {number} */ sum, p) => sum + (p ?? 0), 0) / 100;
  const restKids = kids.filter((_, i) => free(i));
  if (restKids.length === 0) {
    return percents.map((p) => (p ?? 0) / 100 / fixed);
  }
  const restSpans = spans.filter((_, i) => free(i));
  const restSpan = restSpans.reduce((a, b) => a + b, 0);
  const rest = Math.min(1, Math.max(1 - fixed, MIN_SHARE * restSpan));
  const chrome = Math.max(0, heights.chrome ?? 0);
  const columnRows = kids.reduce((sum, kid, i) => sum + (rowsOf(kid, heights) ?? NaN) + spans[i] * chrome, 0);
  const restShares =
    lineShares(restKids, restSpans, heights, columnRows * rest) ?? restSpans.map((span) => span / restSpan);
  let next = 0;
  return percents.map((p) => (p === undefined ? restShares[next++] * rest : ((p / 100) * (1 - rest)) / fixed));
}

/**
 * The height shares of a column's children by their lines: the ones given lines get those lines, and the chrome of
 * their panes, out of `columnRows` (by default the column's rows and chrome), the others share what is left by their
 * leaf panes along the column, `MIN_ROWS` a pane at least; null when no child has lines or a pane's rows are unknown.
 * @param {SplitNode[]} kids
 * @param {number[]} spans the leaf panes of each child along the column
 * @param {Heights} heights
 * @param {number} [columnRows]
 * @returns {number[] | null}
 */
function lineShares(kids, spans, heights, columnRows) {
  const lines = kids.map((kid) => linesOf(kid, heights));
  if (lines.every((l) => l === undefined)) return null;
  const chrome = Math.max(0, heights.chrome ?? 0);
  const total = columnRows ?? kids.reduce((sum, kid, i) => sum + (rowsOf(kid, heights) ?? NaN) + spans[i] * chrome, 0);
  if (!Number.isFinite(total) || total <= 0) return null;
  const boxes = lines.map((l, i) => (l === undefined ? undefined : l + spans[i] * chrome));
  const freeSpan = spans.reduce((sum, span, i) => sum + (lines[i] === undefined ? span : 0), 0);
  const given = boxes.reduce((/** @type {number} */ sum, b) => sum + (b ?? 0), 0);
  const left = Math.max(total - given, freeSpan * (MIN_ROWS + chrome));
  const shares = kids.map((_, i) => boxes[i] ?? (freeSpan ? (left * spans[i]) / freeSpan : 0));
  const sum = shares.reduce((a, b) => a + b, 0);
  return shares.map((share) => share / sum);
}

/**
 * A copy of root where every row gives each child a width share equal to its
 * leaf panes along the row, and every column likewise for heights, so all
 * panes end up the same size along both axes (vim's <C-w>=); with `heights`, a pane
 * given a number of lines (`jm.lines`) keeps them, the other panes of its column
 * sharing the rest.
 * @param {SplitNode} root
 * @param {Heights} [heights]
 * @returns {SplitNode}
 */
export function balance(root, heights) {
  span(root);
  /** @type {SplitNode} */
  const tree = JSON.parse(JSON.stringify(root));
  /** @param {SplitNode} node */
  const walk = (node) => {
    if (node.type === "block") return;
    const kids = node.children ?? [];
    kids.forEach(walk);
    const axis = /** @type {keyof Span} */ (node.type);
    const spans = kids.map((k) => span(k)[axis]);
    const total = spans.reduce((a, b) => a + b, 0);
    const shares = (node.type === "column" && heights && columnShares(kids, spans, heights)) || null;
    kids.forEach((kid, i) => {
      const size = kid.size ?? { weight: 1 };
      if (typeof size !== "object" || Object.keys(size).join() !== "weight") {
        throw new UnknownShape(`pane ${kid.id} has size ${JSON.stringify(size)}`);
      }
      kid.size = { weight: shares ? shares[i] : spans[i] / total };
    });
  };
  walk(tree);
  return tree;
}

/**
 * The panes of `root` whose share of their column moved more than `threshold` percentage points away from `balanced`
 * (what `balance` makes of it), e.g. a divider dragged, each with its share of the column as a whole percentage.
 * @param {SplitNode} root
 * @param {SplitNode} balanced
 * @param {number} [threshold]
 * @returns {{ block: SplitNode, percent: number }[]}
 */
export function dragged(root, balanced, threshold = 2) {
  /** @type {{ block: SplitNode, percent: number }[]} */
  const found = [];
  const weight = (/** @type {SplitNode} */ k) => /** @type {any} */ (k.size)?.weight ?? 1;
  /** @param {SplitNode[]} kids */
  const shares = (kids) => {
    const total = kids.reduce((sum, k) => sum + weight(k), 0);
    return kids.map((k) => weight(k) / total);
  };
  /** @param {SplitNode} node @param {SplitNode} even */
  const walk = (node, even) => {
    const kids = node.children ?? [];
    const evenKids = even.children ?? [];
    if (node.type === "block" || kids.length !== evenKids.length) return;
    if (node.type === "column") {
      const now = shares(kids);
      const before = shares(evenKids);
      kids.forEach((kid, i) => {
        const percent = Math.round(now[i] * 100);
        if (kid.type === "block" && Math.abs(now[i] - before[i]) * 100 > threshold && percent >= 1 && percent <= 99) {
          found.push({ block: kid, percent });
        }
      });
    }
    kids.forEach((kid, i) => walk(kid, evenKids[i]));
  };
  walk(root, balanced);
  return found;
}

/**
 * Whether two trees differ beyond float noise (the app stores weights as f32).
 * @param {unknown} a
 * @param {unknown} b
 * @returns {boolean}
 */
export function differs(a, b) {
  if (typeof a === "number" && typeof b === "number") return Math.abs(a - b) > EPSILON;
  if (Array.isArray(a) && Array.isArray(b)) return a.length !== b.length || a.some((x, i) => differs(x, b[i]));
  if (a && b && typeof a === "object" && typeof b === "object") {
    const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
    return [...keys].some((k) => differs(/** @type {any} */ (a)[k], /** @type {any} */ (b)[k]));
  }
  return a !== b;
}

/**
 * The app shows a remote tab as "<machine>/<id>"; that machine's own doc stores the bare id.
 * @param {string} tabId
 * @param {string | null | undefined} machine
 * @returns {string}
 */
export function localId(tabId, machine) {
  const prefix = machine ? `${machine}/` : "";
  return prefix && tabId.startsWith(prefix) ? tabId.slice(prefix.length) : tabId;
}

/**
 * @param {AppDoc} doc
 * @param {string} tabId
 * @returns {DocTab}
 */
export function findTab(doc, tabId) {
  for (const space of doc?.spaces ?? []) {
    for (const tab of space.tabs ?? []) if (tab.id === tabId) return tab;
  }
  throw new UnknownShape(`tab ${tabId} not found`);
}

/**
 * The number of panes of each tab, and the tabs whose count changed since `before` (a pane opened or closed) that
 * still have several panes to balance. Nothing changed on the first call, when `before` is null.
 * @param {Map<string, number> | null} before
 * @param {{ tab: string }[]} panes `panes()`
 * @returns {{ counts: Map<string, number>, changed: string[] }}
 */
export const changedTabs = (before, panes) => {
  const counts = new Map();
  for (const p of panes) {
    counts.set(p.tab, (counts.get(p.tab) ?? 0) + 1);
  }
  if (!before) {
    return { counts, changed: [] };
  }
  const changed = [...counts].filter(([tab, n]) => n > 1 && before.has(tab) && before.get(tab) !== n).map(([t]) => t);
  return { counts, changed };
};

/**
 * The lines asked of each tab's panes (their terminals' `label`, e.g. `jm.lines`), and the tabs where they changed
 * since `before` (a program or jm-pane-lines setting its pane's lines) that have several panes to balance. Nothing
 * changed on the first call, when `before` is null.
 * @param {Map<string, string> | null} before
 * @param {{ tab: string, terminal: string | null }[]} panes `panes()`
 * @param {{ address: string, labels?: Record<string, string> }[]} terminals `terminals()`
 * @param {string} label
 * @returns {{ lines: Map<string, string>, changed: string[] }}
 */
export const changedLines = (before, panes, terminals, label) => {
  const byAddress = new Map(terminals.map((t) => [t.address, t.labels?.[label] ?? ""]));
  /** @type {Map<string, string[]>} */
  const perTab = new Map();
  for (const p of panes) {
    const asked = p.terminal ? (byAddress.get(p.terminal) ?? "") : "";
    perTab.set(p.tab, [...(perTab.get(p.tab) ?? []), `${p.terminal}=${asked}`]);
  }
  const lines = new Map([...perTab].map(([tab, each]) => [tab, each.sort().join(",")]));
  if (!before) {
    return { lines, changed: [] };
  }
  const changed = [...lines]
    .filter(([tab, sig]) => (perTab.get(tab)?.length ?? 0) > 1 && before.has(tab) && before.get(tab) !== sig)
    .map(([tab]) => tab);
  return { lines, changed };
};

/**
 * The chrome of a pane, in rows (see `Heights`), fitted from the panes of a column, each its share of the column's
 * height (its weight over its siblings') and the rows its terminal shows: rows = share × the column's rows − chrome.
 * Null when the shares are too close to tell, or the fit makes no sense.
 * @param {{ share: number, rows: number }[]} samples
 * @returns {number | null}
 */
export const fitChrome = (samples) => {
  if (samples.length < 2) return null;
  const n = samples.length;
  const meanShare = samples.reduce((sum, s) => sum + s.share, 0) / n;
  const meanRows = samples.reduce((sum, s) => sum + s.rows, 0) / n;
  const spread = samples.reduce((sum, s) => sum + (s.share - meanShare) ** 2, 0);
  if (Math.max(...samples.map((s) => s.share)) - Math.min(...samples.map((s) => s.share)) < 0.05) return null;
  const height = samples.reduce((sum, s) => sum + (s.share - meanShare) * (s.rows - meanRows), 0) / spread;
  const chrome = meanShare * height - meanRows;
  return height > 0 && chrome >= 0 && chrome < height / 2 ? chrome : null;
};

/**
 * The samples `fitChrome` takes from a tree: for each column, its panes' shares of it and their rows, the first
 * column with panes of distinct enough shares.
 * @param {SplitNode} root
 * @param {(block: SplitNode) => number | undefined} rows
 * @returns {number | null}
 */
export const chromeOf = (root, rows) => {
  /** @param {SplitNode} node @returns {number | null} */
  const walk = (node) => {
    if (node.type === "block") return null;
    const kids = node.children ?? [];
    if (node.type === "column") {
      const weight = (/** @type {SplitNode} */ k) => /** @type {any} */ (k.size)?.weight ?? 1;
      const total = kids.reduce((sum, k) => sum + weight(k), 0);
      const samples = kids
        .filter((k) => k.type === "block" && rows(k) !== undefined)
        .map((k) => ({ share: weight(k) / total, rows: /** @type {number} */ (rows(k)) }));
      const fitted = samples.length === kids.length ? fitChrome(samples) : null;
      if (fitted !== null) return fitted;
    }
    for (const kid of kids) {
      const found = walk(kid);
      if (found !== null) return found;
    }
    return null;
  };
  return walk(root);
};
