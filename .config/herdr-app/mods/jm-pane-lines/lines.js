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

/**
 * Returns the label value of the lines typed: a whole number, at least `LINES_MIN`, a percentage of the pane's column
 * (`70%`, 1 to 99), or "" for an empty text, which drops them and lets the tab balance the pane evenly (an agent's
 * pane taking 70%); null for anything else.
 * @param {string} text
 * @returns {string | null}
 */
export function parseLines(text) {
  const trimmed = text.trim();
  if (trimmed === "") {
    return "";
  }
  const percent = /^(\d+)\s*%$/.exec(trimmed);
  if (percent) {
    const n = Number(percent[1]);
    return n >= 1 && n <= 99 ? `${n}%` : null;
  }
  if (!/^\d+$/.test(trimmed)) {
    return null;
  }
  return String(Math.max(LINES_MIN, Number(trimmed)));
}
