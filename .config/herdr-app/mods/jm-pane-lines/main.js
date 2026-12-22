// @ts-check
// Sets the number of lines of a pane, kept in its terminal's `jm.lines` label, which every balance of its tab keeps
// (jm-space's rebalance.js), the other panes of its column sharing the rest. Opened as a popup with props { terminal }
// (jm-menu's "Set lines…" on a pane, jm-space's row), else on the focused pane (cmd-alt-l, keys.json's
// `mod.open:jm-pane-lines`). It offers the lines the pane's output takes when they fit, else the rows it shows (see
// ./lines.js); Enter sets them and balances the tab, an empty field drops them, Esc closes.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { closeOverlay, focused, hc, notify, props, run, terminalRows, terminals, theme } from "herdr";
import { LINES_LABEL, outputLines, parseLines, suggestedLines } from "./lines.js";

/** The most rows `terminalRows` reads at once. */
const MOST_ROWS = 128;

/**
 * Returns the rows of the screen of `terminal`, showing `height` of them, as text.
 * @param {string} terminal
 * @param {number} height
 * @returns {string[]}
 */
function screen(terminal, height) {
  const total = terminalRows(terminal, 0, 0)?.total ?? 0;
  const count = Math.min(height, MOST_ROWS);
  const read = terminalRows(terminal, Math.max(0, total - count), count);
  return (read?.rows ?? []).map((row) => row.cells.map((cell) => cell.text || " ").join(""));
}

export default class PaneLines extends View {
  init(_props, cx) {
    const p = props() ?? {};
    this.terminal = p.terminal ?? focused()?.terminal ?? null;
    const t = terminals().find((x) => x.address === this.terminal);
    this.name = t ? t.name || t.title || t.address : "";
    this.height = Number(t?.rows) || 0;
    this.set = t?.labels?.[LINES_LABEL] ?? "";
    this.output = this.terminal ? outputLines(screen(this.terminal, this.height)) : 0;
    const offered = String(suggestedLines(this.output, this.height));
    this.error = "";
    this.input = InputState.new({ value: offered });
    this.input.set_selected_range({ start: 0, end: offered.length });
    this.input.on("submit", (_e, cx) => this.submit(cx));
    this.input.focus();
    cx.timer.after(300, () => this.input.focus());
    this.handle = cx.focus_handle();
  }

  close() {
    closeOverlay(props()?.overlay);
  }

  /** @param {any} cx */
  async submit(cx) {
    const lines = parseLines(this.input.value());
    if (lines === null) {
      this.error = "A whole number of lines, or nothing to balance it evenly";
      cx.notify();
      return;
    }
    const terminal = this.terminal;
    this.close();
    if (!terminal) {
      return;
    }
    const r = await hc(["label", terminal, `${LINES_LABEL}=${lines}`]);
    if (r.code !== 0) {
      notify({ title: "Pane lines", body: r.stderr.trim() || `hc label exited with ${r.code}`, level: "error" });
      return;
    }
    run("pane.focus", { terminal });
    run("mod.open", { name: "jm-space-balance" });
  }

  render() {
    const t = theme();
    const hint = [
      `It shows ${this.height} lines` + (this.output ? `, its output takes ${this.output}` : ""),
      this.set ? `set to ${this.set}` : "",
    ]
      .filter(Boolean)
      .join(", ");
    return v_flex()
      .id("jm-pane-lines")
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.key === "escape") {
          this.close();
          cx.stop_propagation();
        }
      })
      .w_full()
      .p(18)
      .bg(t.popover)
      .text_color(t.foreground)
      .child(div().text_size(15).font_semibold().child(`Lines of ${this.name || "the pane"}`))
      .child(div().pt(6).text_size(11.5).text_color(t.dim).child(hint + "; empty balances it evenly."))
      .child(
        Input.new(this.input)
          .mt(14)
          .h(36)
          .px(10)
          .rounded(9)
          .border_1()
          .border_color(t.accent)
          .bg(t.background)
          .text_size(12.8),
      )
      .when(Boolean(this.error), (el) => el.child(div().pt(6).text_size(11.5).text_color(t.dim).child(this.error)))
      .child(h_flex().pt(12).justify_end().text_size(11).text_color(t.dim).child("Enter sets · Esc closes"));
  }
}
