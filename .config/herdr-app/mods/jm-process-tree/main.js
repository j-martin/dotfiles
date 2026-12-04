// The process tree of a pane's terminal, like iTerm2's: its shell, then what runs under it, with their pid, CPU,
// memory and age, refreshed every 2s. The `jm-pane` header opens it on a click of the program name, with
// props { terminal, name }; without them, e.g. from `mod.open`, it shows the focused pane's. Esc closes it.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { closeOverlay, exec, focused, hc, panes, props, theme } from "herdr";
import { memory, parse, tree } from "./tree.js";

export default class ProcessTree extends View {
  init(_props, cx) {
    const pane = panes().find((p) => p.pane === focused()?.pane);
    this.terminal = props()?.terminal ?? pane?.terminal;
    this.name = props()?.name ?? pane?.program?.name ?? this.terminal ?? "";
    /** @type {import("./tree.js").Row[]} */
    this.rows = [];
    this.error = "Loading…";
    this.pid = 0;
    this.handle = cx.focus_handle();
    this.handle.focus();
    this.refresh(cx);
    cx.timer.every(2000, (cx) => this.refresh(cx));
  }

  refresh(cx) {
    const terminal = this.terminal;
    if (!terminal || this.loading) return;
    this.loading = true;
    cx.spawn(async (cx) => {
      try {
        if (!this.pid) {
          const r = await hc(["get", terminal, "--json"]);
          this.pid = r.code === 0 ? JSON.parse(r.stdout).pid ?? 0 : 0;
        }
        const r = await exec("ps", ["-A", "-o", "pid=,ppid=,pcpu=,rss=,etime=,command="], { timeout: 3000 });
        this.rows = this.pid && r.code === 0 ? tree(parse(r.stdout), this.pid) : [];
        this.error = this.rows.length ? "" : `No process for ${terminal}`;
      } catch (e) {
        this.error = String(e);
      }
      this.loading = false;
      cx.notify();
    });
  }

  render() {
    const t = theme();
    const cell = (/** @type {number} */ w, /** @type {string} */ text) =>
      div().flex_none().w(w).text_right().text_color(t.dim).child(text);
    return v_flex()
      .id("process-tree")
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.key !== "escape") return;
        closeOverlay(props().overlay);
        cx.stop_propagation();
      })
      .size_full()
      .min_h(0)
      .p(16)
      .gap(10)
      .bg(t.popover)
      .text_size(12)
      .child(
        h_flex().items_center().gap(8)
          .child(div().flex_1().min_w(0).truncate().text_size(15).font_semibold().text_color(t.foreground)
            .child(`Processes of ${this.name}`))
          .child(div().text_size(11).text_color(t.dim).child("Esc")))
      .child(
        h_flex().gap(10).text_size(11).text_color(t.dim)
          .child(div().flex_none().w(56).text_right().child("PID"))
          .child(div().flex_1().child("Command"))
          .child(div().flex_none().w(48).text_right().child("CPU %"))
          .child(div().flex_none().w(52).text_right().child("Memory"))
          .child(div().flex_none().w(76).text_right().child("Age")))
      .child(
        div().flex_1().min_h(0).relative().child(
          v_flex().id("process-rows").absolute().inset_0().overflow_y_scroll().gap(2)
            .when(Boolean(this.error), (el) => el.child(div().text_color(t.muted).child(this.error)))
            .children(this.rows.map((r) =>
              h_flex().id(`process-${r.pid}`).gap(10).h(22).items_center().rounded(4).px(0)
                .hover((s) => s.bg(t.hover))
                .tooltip(r.command)
                .child(cell(56, String(r.pid)))
                .child(div().flex_1().min_w(0).truncate().pl(r.depth * 16)
                  .text_color(r.depth === 0 ? t.muted : t.foreground)
                  .child((r.depth ? "└ " : "") + r.command))
                .child(cell(48, r.cpu))
                .child(cell(52, memory(r.rss)))
                .child(cell(76, r.elapsed))))));
  }
}
