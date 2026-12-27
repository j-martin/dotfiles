// @ts-check
// Sets the number of lines of a pane, or its percentage of its column (`70%`), kept in its terminal's `jm.lines` label, which every balance of its tab keeps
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
    this.height = 0;
    this.output = 0;
    this.set = t?.labels?.[LINES_LABEL] ?? "";
    this.error = "";
    this.input = InputState.new({ value: this.set });
    this.input.on("submit", (_e, cx) => this.submit(cx));
    this.input.focus();
    cx.timer.after(300, () => this.input.focus());
    this.handle = cx.focus_handle();
    cx.spawn(async (cx) => {
      await this.measure();
      cx.notify();
    });
  }

  /** Reads the rows the pane shows, which `terminals()` lacks, and its output's lines, then offers them. */
  async measure() {
    if (!this.terminal) {
      return;
    }
    const r = await hc(["get", this.terminal, "--json"]);
    this.height = r.code === 0 ? Number(JSON.parse(r.stdout).rows) || 0 : 0;
    this.output = outputLines(screen(this.terminal, this.height));
    if (this.input.value() === this.set) {
      const offered = String(suggestedLines(this.output, this.height));
      this.input.set_value(offered);
      this.input.set_selected_range({ start: 0, end: offered.length });
    }
  }

  close() {
    closeOverlay(props()?.overlay);
  }

  /** @param {any} cx */
  async submit(cx) {
    const lines = parseLines(this.input.value());
    if (lines === null) {
      this.error = "A whole number of lines, a percentage (70%), or nothing to balance it evenly";
      cx.notify();
      return;
    }
    const terminal = this.terminal;
    if (!terminal) {
      this.close();
      return;
    }
    // Closing a mod cancels its pending calls: it closes once the label is set and the balance asked for.
    const r = await hc(["label", terminal, `${LINES_LABEL}=${lines}`]);
    if (r.code !== 0) {
      notify({ title: "Pane lines", body: r.stderr.trim() || `hc label exited with ${r.code}`, level: "error" });
      this.close();
      return;
    }
    this.close();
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
      .child(
        div()
          .text_size(15)
          .font_semibold()
          .child(`Lines of ${this.name || "the pane"}`),
      )
      .child(
        div()
          .pt(6)
          .text_size(11.5)
          .text_color(t.dim)
          .child(hint + "; lines, or a percentage (70%); empty balances it evenly (agents 70%)."),
      )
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
