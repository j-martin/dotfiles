// @ts-check
// The pure parts of jm-pane-lines: the number of lines to offer a pane, and reading the one typed.

/** The terminal label holding a pane's lines, which every balance of its tab keeps (jm-space's rebalance.js). */
export const LINES_LABEL = "jm.lines";
/** The fewest lines a pane gets. */
export const LINES_MIN = 3;

/**
 * Returns how many lines the output on `screen` takes, from its first line with text to its last one.
 * @param {string[]} screen the rows of the terminal's screen, as text
 * @returns {number}
 */
export function outputLines(screen) {
  const first = screen.findIndex((row) => row.trim() !== "");
  if (first < 0) {
    return 0;
  }
  const last = screen.findLastIndex((row) => row.trim() !== "");
  return last - first + 1;
}

/**
 * Returns the lines to offer a pane showing `height` rows: its output's lines when they fit, else its height.
 * @param {number} output the lines its output takes, see `outputLines`
 * @param {number} height the rows it shows
 * @returns {number}
 */
export function suggestedLines(output, height) {
  if (output > 0 && output < height) {
    return Math.max(LINES_MIN, output);
  }
  return Math.max(LINES_MIN, height);
}

/** The weight of an agent's pane without one of its own (jm-space's rebalance.js): at least 70% of its column. */
export const AGENT_WEIGHT = "> 70%";

/**
 * Returns the label value of the balance weight typed: a whole number of lines, at least `LINES_MIN`, a percentage of
 * the pane's column (`70%`, 1 to 99), either after `>` for the least the pane takes or `<` for the most (`> 70%`,
 * `< 20`), or "" for an empty text, which drops it and lets the tab balance the pane evenly (an agent's pane taking
 * `AGENT_WEIGHT`); null for anything else.
 * @param {string} text
 * @returns {string | null}
 */
export function parseLines(text) {
  const trimmed = text.trim();
  if (trimmed === "") {
    return "";
  }
  const match = /^([<>]?)\s*(\d+)\s*(%?)$/.exec(trimmed);
  if (!match) {
    return null;
  }
  const op = match[1] ? `${match[1]} ` : "";
  const n = Number(match[2]);
  if (match[3]) {
    return n >= 1 && n <= 99 ? `${op}${n}%` : null;
  }
  return `${op}${Math.max(LINES_MIN, n)}`;
}
