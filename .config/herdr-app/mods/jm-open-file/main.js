// Opens the file named by the focused terminal's selection, see paths.js for what it recognizes:
// cmd-o (mod.open:jm-open-file), the jm-menu right-click item "Open file", and cmd-click on what
// Herdr doesn't detect as a link, like bare filenames: nailgun's Herdr module touches
// ~/.cache/herdr-cmd-click, double-clicks the word, then presses cmd-o; that run clears the selection
// it made and, when no file exists for the word, says so.
// Without a selection, cmd-o opens jm-goto on its Active group instead.
// Other cmd-clicks go through link.js. The word under the cursor is tried first, then the selection, then
// its whole line, read from the screen for a selection on one row, else copied.

import { View, div } from "gpui-kit";
import { props, run, exec, focused, closeOverlay, home, notify, openOverlay, terminalRows, terminals } from "herdr";
import { candidates, open, resolve, rowColumns, tokenAt, wrappedLine } from "./paths.js";

async function copied() {
  run("terminal.copy");
  return (await exec("pbpaste")).stdout;
}

const CONTEXT_ROWS = 20;

/**
 * The selected word and its candidates, best first: the token under the selection, the word, then its
 * whole line. A selection on one row is read from the screen, leaving the clipboard alone; another one
 * (several rows, or no view to read) is copied.
 * @param {string} terminal
 * @param {{ start: { row: number, col: number }, end: { row: number, col: number } }} sel
 */
async function selected(terminal, sel) {
  const from = Math.max(0, sel.start.row - CONTEXT_ROWS);
  const read = sel.start.row === sel.end.row ? terminalRows(terminal, from, 2 * CONTEXT_ROWS + 1) : null;
  const at = sel.start.row - from;
  if (!read || at >= read.rows.length) {
    const word = await copied();
    return { word, list: candidates(word) };
  }
  const start = Math.min(sel.start.col, sel.end.col);
  const end = Math.max(sel.start.col, sel.end.col);
  const word = rowColumns(read.rows[at].cells)
    .slice(start, end + 1)
    .join("");
  const { line, offset } = wrappedLine(read.rows, at, start);
  return { word, list: [...candidates(tokenAt(line, offset)), ...candidates(word), ...candidates(line)] };
}

export default class OpenFile extends View {
  init(_props, cx) {
    const f = focused();
    cx.spawn(async () => {
      try {
        const marker = `${home()}/.cache/herdr-cmd-click`;
        const clicked = (await exec("rm", [marker])).code === 0;
        const warn = (body) => notify({ title: "Open file", body, level: "warning" });
        const sel = f?.terminal ? f.selection : null;
        if (clicked && sel) {
          run("terminal.clear_selection", { terminal: f.terminal });
        }
        if (!f?.terminal || !sel) {
          if (!clicked)
            openOverlay({
              mod: "jm-goto",
              kind: "popup",
              at: "top",
              offset: 40,
              width: 760,
              height: 0.8,
              props: { group: "Active" },
            });
          return;
        }
        const { word, list } = await selected(f.terminal, sel);
        const address = word.trim().match(/^(?:[\w.-]+\/)?t\d+$/)?.[0];
        if (address && clicked) return;
        if (address && terminals().some((t) => t.address === address)) return run("pane.focus", { terminal: address });
        const hit = await resolve(list, f.cwd, home(), exec);
        if (!hit) return warn(`No file found for: ${word.trim().slice(0, 120)}`);
        const r = await open(hit, home(), exec);
        if (r.code !== 0)
          notify({ title: "Open file", body: r.stderr.trim() || `Could not open ${hit.path}`, level: "error" });
      } finally {
        closeOverlay(props().overlay);
      }
    });
  }

  render() {
    return div();
  }
}
