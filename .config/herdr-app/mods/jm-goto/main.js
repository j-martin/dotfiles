// @ts-check
// cmd-p (mod.open:jm-goto): every space, tab and pane, to go to one. Tab / shift-Tab cycle its
// groups: All, Active (agents, editors, shells running a command, from the zsh hooks' labels),
// Idle (shells at their prompt) and Recent (every pane alone, the last focused first, from the
// history jm-pane records in shared("jm-pane.history"); it starts on the previous pane).
// cmd-o without a selection (jm-open-file) opens it on Active, cmd-e (jm-goto-recent) on Recent.
// The commands a shell ran (that history) match the filter too. Recent shows the last lines of the
// selected pane's terminal beside the list (`hc read`).
// Panes show their agent and session title, or their executable, title (a shell: its last
// command) and folder. Type to filter (every word, in the row or its space and tab), ↑/↓ (or
// ctrl-n/p) and Enter to go, Esc to leave.

import { View, div, svg, image } from "gpui-kit";
import { v_flex, h_flex, InputState, Input, ScrollHandle } from "gpui-base";
import { closeOverlay, hc, home, panes, props, run, settings, shared, spaces, theme } from "herdr";
import { GROUPS, HISTORY, buildRows, filterRows, groupRows, tailLines } from "./goto.js";

/** @typedef {import("./goto.js").Row} Row */

const LIST_HEIGHT = 480;
const PREVIEW_LINES = 30;
const PREVIEW_WIDTH = 380;
const INDENT = 18;

/**
 * A row's height in px.
 * @param {Row} r
 * @returns {number}
 */
const rowHeight = (r) => (r.kind === "space" ? 30 : 26);

/**
 * The program's icon, tinted or in full color.
 * @param {any} program
 * @param {string} color
 */
const icon = (program, color) => {
  if (!program?.icon) {
    return div().w(14).flex_none();
  }
  return program.tint
    ? svg(program.icon).size(14).flex_none().text_color(color)
    : image(program.icon).w(14).h(14).flex_none();
};

export default class Goto extends View {
  init(_props, cx) {
    this.filter = "";
    this.group = Math.max(0, GROUPS.indexOf(props()?.group ?? "All"));
    /** @type {{ address: string, labels: Record<string, string> }[]} */
    this.labels = [];
    /** @type {Map<string, string[]>} the last lines of each terminal previewed, empty while read */
    this.previews = new Map();
    this.loadLabels(cx);
    /** @type {string | null} */
    this.selected = null;
    this.scroll = ScrollHandle.new();
    this.input = InputState.new({ placeholder: "Go to a space, tab or pane…" });
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      const shown = this.rows();
      this.selected = (shown.find((r) => r.kind === "pane") ?? shown[0])?.id ?? null;
      this.reveal(shown);
      this.loadPreview(cx);
      cx.notify();
    });
    this.input.on("submit", () => this.go(this.rows().find((r) => r.id === this.selected)));
    this.input.focus();
    cx.timer.after(600, () => this.input.focus());
    this.selected = null;
    this.selectFirst(this.rows());
    this.loadPreview(cx);
  }

  close() {
    closeOverlay(props().overlay);
  }

  /**
   * The shown rows.
   * @returns {Row[]}
   */
  rows() {
    const history = /** @type {import("./goto.js").History | null} */ (shared(HISTORY));
    const all = buildRows(spaces(), panes(), home(), this.labels, history);
    return filterRows(groupRows(all, GROUPS[this.group]), this.filter);
  }

  /**
   * Reads the terminals' labels, which `terminals()` lacks, for the shells' last commands and whether they run one.
   * @param {any} cx
   */
  loadLabels(cx) {
    const addresses = panes()
      .map((p) => p.terminal)
      .filter(Boolean);
    cx.spawn(async (cx) => {
      const read = await Promise.all(
        addresses.map(async (address) => {
          try {
            const r = await hc(["get", address, "--json"]);
            return { address, labels: r.code === 0 ? (JSON.parse(r.stdout).labels ?? {}) : {} };
          } catch {
            return { address, labels: {} };
          }
        }),
      );
      this.labels = read;
      this.selectFirst(this.rows());
      this.loadPreview(cx);
      cx.notify();
    });
  }

  /**
   * In Recent, reads the last lines of the selected pane's terminal once, for the preview beside the list.
   * @param {any} cx
   */
  loadPreview(cx) {
    if (GROUPS[this.group] !== "Recent") {
      return;
    }
    const r = this.rows().find((r) => r.id === this.selected);
    const terminal = r?.kind === "pane" ? r.terminal : null;
    if (!terminal || this.previews.has(terminal)) {
      return;
    }
    this.previews.set(terminal, []);
    cx.spawn(async (cx) => {
      try {
        const read = await hc(["read", terminal]);
        this.previews.set(terminal, read.code === 0 ? tailLines(read.stdout, PREVIEW_LINES) : []);
      } catch {
        this.previews.set(terminal, []);
      }
      cx.notify();
    });
  }

  /**
   * Selects the focused pane (in Recent, the last focused other pane), else the first pane, else the first row, when
   * the selected row isn't shown.
   * @param {Row[]} shown
   */
  selectFirst(shown) {
    if (shown.some((r) => r.id === this.selected)) {
      return;
    }
    const recent = GROUPS[this.group] === "Recent";
    const preferred = shown.find((r) => r.kind === "pane" && r.active !== recent);
    this.selected = (preferred ?? shown.find((r) => r.kind === "pane") ?? shown[0])?.id ?? null;
    this.reveal(shown);
  }

  /**
   * Shows the next group, or the previous one with `back`.
   * @param {boolean} back
   */
  cycle(back) {
    this.group = (this.group + (back ? GROUPS.length - 1 : 1)) % GROUPS.length;
    this.selected = null;
    this.selectFirst(this.rows());
  }

  /**
   * Scrolls the selected row into view.
   * @param {Row[]} shown
   */
  reveal(shown) {
    const i = shown.findIndex((r) => r.id === this.selected);
    if (i >= 0) {
      this.scroll.scroll_to_item(i);
    }
  }

  /**
   * Shows the row's space, tab or pane, then closes.
   * @param {Row | undefined} r
   */
  go(r) {
    if (!r) {
      return;
    }
    this.close();
    if (r.kind === "space") {
      run("space.select", { id: r.id });
    } else if (r.kind === "tab") {
      run("tab.select", { id: r.id });
    } else {
      run("tab.select", { id: r.tab });
      run("pane.focus", { pane: r.id });
    }
  }

  /**
   * A status mark: a spinner while working, else a dot in the status color.
   * @param {Record<string, string>} t
   * @param {string | null} st
   */
  mark(t, st) {
    if (st === "working") {
      return svg("mods/workspace-chrome/spinner.svg").size(10).flex_none().text_color(t.working).spin(900);
    }
    return div()
      .w(10)
      .flex_none()
      .text_size(10)
      .text_color(st ? (t[st] ?? t.dim) : t.dim)
      .child(st && st !== "idle" ? "●" : "");
  }

  /**
   * The list, with the last lines of the selected pane's terminal beside it in Recent.
   * @param {Record<string, string>} t
   * @param {Row | undefined} selected
   * @param {any} list
   */
  withPreview(t, selected, list) {
    if (GROUPS[this.group] !== "Recent") {
      return list;
    }
    const terminal = selected?.kind === "pane" ? selected.terminal : null;
    const lines = terminal ? (this.previews.get(terminal) ?? []) : [];
    return h_flex()
      .gap(8)
      .items_start()
      .child(div().flex_1().min_w(0).child(list))
      .child(
        v_flex()
          .id("jmg-preview")
          .w(PREVIEW_WIDTH)
          .h(LIST_HEIGHT)
          .flex_none()
          .justify_end()
          .overflow_hidden()
          .p(8)
          .rounded(6)
          .bg(t.background)
          .font_family(String(settings().font || "JetBrains Mono"))
          .text_size(10.5)
          .text_color(t.muted)
          .children(
            lines.length
              ? lines.map((l, i) =>
                  div()
                    .id(`jmg-line-${i}`)
                    .whitespace_nowrap()
                    .truncate()
                    .child(l || " "),
                )
              : [
                  div()
                    .text_color(t.dim)
                    .child(terminal ? "…" : "No terminal"),
                ],
          ),
      );
  }

  render() {
    const t = theme();
    const shown = this.rows();
    if (!shown.some((r) => r.id === this.selected)) {
      this.selected = shown[0]?.id ?? null;
    }
    const at = shown.findIndex((r) => r.id === this.selected);

    const row = (/** @type {Row} */ r) => {
      const on = r.id === this.selected;
      const base = h_flex()
        .id(`jmg-${r.id}`)
        .mx(4)
        .pl(10 + r.depth * INDENT)
        .pr(10)
        .h(rowHeight(r))
        .flex_none()
        .rounded(6)
        .gap(8)
        .items_center()
        .cursor_pointer()
        .when(on, (el) => el.bg(t.hover))
        .hover((s) => s.bg(t.hover))
        .on_click(() => this.go(r))
        .child(this.mark(t, r.status));
      if (r.kind === "space") {
        return base
          .child(
            div()
              .flex_none()
              .font_bold()
              .text_color(t.foreground)
              .when(r.active, (d) => d.text_color(t.accent))
              .child(r.label),
          )
          .child(div().flex_1().truncate().text_size(11).text_color(t.dim).child(r.detail));
      }
      if (r.kind === "tab") {
        return base
          .child(
            div()
              .flex_none()
              .font_semibold()
              .text_color(r.active ? t.accent : t.foreground)
              .child(`Tab ${r.label}`),
          )
          .child(div().flex_1().truncate().text_size(11).text_color(t.dim).child(r.detail));
      }
      return base
        .child(icon(r.program, t.dim))
        .child(
          div()
            .flex_none()
            .max_w(200)
            .truncate()
            .font_medium()
            .text_color(r.active ? t.accent : t.foreground)
            .child(r.label),
        )
        .child(div().flex_shrink(1).min_w(0).truncate().text_color(t.muted).child(r.title))
        .child(div().flex_1().min_w(40).truncate().text_size(11).text_color(t.dim).child(r.detail));
    };

    const listHeight = Math.min(
      LIST_HEIGHT,
      shown.reduce((sum, r) => sum + rowHeight(r), 0),
    );
    const list = v_flex()
      .id("jmg-list")
      .h(listHeight)
      .min_h(0)
      .overflow_y_scrollbar()
      .track_scroll(this.scroll)
      .children(shown.map(row));

    return v_flex()
      .id("jm-goto")
      .w_full()
      .min_h(0)
      .p(12)
      .gap(8)
      .bg(t.popover)
      .text_size(12.5)
      .on_key_down((e, cx) => {
        const k = e.key;
        const n = shown.length || 1;
        if (k === "escape") {
          return this.close();
        }
        if (k === "tab") {
          this.cycle(e.modifiers.shift);
          this.loadPreview(cx);
          cx.stop_propagation();
          cx.notify();
          return;
        }
        if (k === "down" || (k === "n" && e.modifiers.control)) {
          this.selected = shown[(at + 1) % n]?.id ?? null;
        } else if (k === "up" || (k === "p" && e.modifiers.control)) {
          this.selected = shown[(at + n - 1) % n]?.id ?? null;
        } else {
          return;
        }
        this.reveal(shown);
        this.loadPreview(cx);
        cx.stop_propagation();
        cx.notify();
      })
      .child(
        h_flex()
          .h(32)
          .flex_none()
          .px(10)
          .gap(8)
          .items_center()
          .rounded(8)
          .border_1()
          .border_color(t.accent)
          .bg(t.background)
          .child(svg("mods/workspace-chrome/search.svg").size(14).text_color(t.dim))
          .child(Input.new(this.input).flex_1().h_full().text_size(12.8).text_color(t.foreground)),
      )
      .child(
        h_flex()
          .flex_none()
          .px(4)
          .gap(6)
          .items_center()
          .children(
            GROUPS.map((g, i) =>
              div()
                .id(`jmg-group-${g}`)
                .px(8)
                .h(20)
                .flex()
                .items_center()
                .rounded(5)
                .text_size(11.5)
                .cursor_pointer()
                .text_color(i === this.group ? t.foreground : t.dim)
                .when(i === this.group, (d) => d.bg(t.hover).font_semibold())
                .hover((d) => d.text_color(t.foreground))
                .on_click((_e, cx) => {
                  this.group = i;
                  this.selected = null;
                  this.selectFirst(this.rows());
                  this.loadPreview(cx);
                  cx.notify();
                })
                .child(g),
            ),
          )
          .child(div().flex_1())
          .child(div().text_size(11).text_color(t.dim).child("⇥ next group")),
      )
      .child(
        this.withPreview(
          t,
          shown[at],
          shown.length ? list : div().px(10).py(6).text_color(t.dim).child("Nothing matches."),
        ),
      );
  }
}
