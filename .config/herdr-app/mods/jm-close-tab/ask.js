// A confirmation dialog (kept in sync with ../jm-close-pane/ask.js; mods cannot import across folders): subclasses set
// this.title, this.detail and this.ok (null: nothing to do) in setup(), and this.terminal to show its last lines, like
// ../jm-goto's Recent preview. Enter confirms, Esc cancels.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { props, closeOverlay, hc, settings, theme } from "herdr";

const PREVIEW_LINES = 14;

export class Ask extends View {
  init(_props, cx) {
    this.title = "";
    this.detail = "";
    this.ok = null;
    /** @type {string | null} */
    this.terminal = null;
    /** @type {string[] | null} null while read */
    this.lines = null;
    this.setup();
    this.handle = cx.focus_handle();
    this.handle.focus();
    if (this.terminal) {
      this.readPreview(this.terminal, cx);
    }
  }

  /** Reads the last lines of `terminal` for the preview. */
  readPreview(terminal, cx) {
    cx.spawn(async (cx) => {
      try {
        const read = await hc(["read", terminal]);
        this.lines = read.code === 0 ? read.stdout.replace(/\s+$/, "").split("\n").slice(-PREVIEW_LINES) : [];
      } catch {
        this.lines = [];
      }
      cx.notify();
    });
  }

  preview(t) {
    return v_flex()
      .id("ask-preview")
      .flex_1()
      .min_h(0)
      .justify_end()
      .overflow_hidden()
      .p(8)
      .rounded(6)
      .bg(t.background)
      .font_family(String(settings().font || "JetBrains Mono"))
      .text_size(10.5)
      .text_color(t.muted)
      .children(
        this.lines?.length
          ? this.lines.map((l, i) =>
              div()
                .id(`ask-line-${i}`)
                .whitespace_nowrap()
                .truncate()
                .child(l.replace(/\s+$/, "") || " "),
            )
          : [
              div()
                .text_color(t.dim)
                .child(this.lines ? "No output" : "…"),
            ],
      );
  }

  setup() {}

  close() {
    closeOverlay(props().overlay);
  }

  yes() {
    this.close();
    this.ok?.();
  }

  render(cx) {
    const t = theme();
    const button = (id, label, bg, fg, onClick) =>
      h_flex()
        .id(id)
        .h(32)
        .px(14)
        .items_center()
        .rounded(8)
        .border_1()
        .border_color(id === "no" ? t.input : bg)
        .bg(bg)
        .text_color(fg)
        .cursor_pointer()
        .hover((s) => s.opacity(0.88))
        .on_click(onClick)
        .child(label);
    return v_flex()
      .id("ask")
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.key === "enter") this.yes();
        else if (e.key === "escape") this.close();
        else return;
        cx.stop_propagation();
      })
      .size_full()
      .min_h(0)
      .p(18)
      .gap(12)
      .rounded(8)
      .bg(t.popover)
      .text_size(13)
      .child(
        h_flex()
          .items_center()
          .gap(8)
          .child(
            div().flex_1().min_w(0).truncate().text_size(15).font_semibold().text_color(t.foreground).child(this.title),
          )
          .child(div().text_size(11).text_color(t.dim).child("Esc")),
      )
      .child(
        div()
          .when(!this.terminal, (el) => el.flex_1().min_h(0))
          .text_color(t.muted)
          .child(this.detail),
      )
      .when(Boolean(this.terminal), (el) => el.child(this.preview(t)))
      .child(
        h_flex()
          .justify_end()
          .gap(8)
          .text_size(12)
          .child(button("no", "Cancel", t.raised, t.foreground, () => this.close()))
          .when(Boolean(this.ok), (el) =>
            el.child(button("yes", "Close", t.solid, t.solid_foreground, () => this.yes())),
          ),
      );
  }
}
