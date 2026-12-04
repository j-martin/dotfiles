// The process tree of a pane's terminal, like iTerm2's: its shell, then what runs under it, with their pid, CPU,
// memory and age, refreshed every 2s, each but the shell with a button to kill it. The `jm-pane` header opens it on a click of the program name, with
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
    /** The processes sent SIGTERM, whose button sends SIGKILL. */
    this.terminated = new Set();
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

  /**
   * Kills the process `pid`: SIGTERM, then SIGKILL when asked again while it still runs.
   * @param {any} cx
   * @param {number} pid
   */
  kill(cx, pid) {
    const signal = this.terminated.has(pid) ? "-KILL" : "-TERM";
    this.terminated.add(pid);
    cx.spawn(async (cx) => {
      const r = await exec("kill", [signal, String(pid)], { timeout: 3000 });
      if (r.code !== 0) this.error = `kill ${signal} ${pid}: ${r.stderr.trim()}`;
      this.loading = false;
      this.refresh(cx);
    });
    cx.notify();
  }

  render(cx) {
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
      .w_full()
      .p(10)
      .gap(6)
      .bg(t.popover)
      .text_size(11.5)
      .child(
        h_flex().gap(8).text_size(10.5).text_color(t.dim)
          .child(div().flex_none().w(44).text_right().child("PID"))
          .child(div().flex_1().child(`Processes of ${this.name}`))
          .child(div().flex_none().w(40).text_right().child("CPU %"))
          .child(div().flex_none().w(40).text_right().child("Mem"))
          .child(div().flex_none().w(60).text_right().child("Age"))
          .child(div().flex_none().w(36)))
      .when(Boolean(this.error), (el) => el.child(div().text_color(t.muted).child(this.error)))
      .child(
        v_flex().id("process-rows").max_h(260).overflow_y_scroll().gap(1)
          .children(this.rows.map((r) => {
            const again = this.terminated.has(r.pid);
            return h_flex().id(`process-${r.pid}`).gap(8).h(22).items_center().rounded(4)
              .hover((s) => s.bg(t.hover))
              .tooltip(r.command)
              .child(cell(44, String(r.pid)))
              .child(div().flex_1().min_w(0).truncate().pl(r.depth * 12)
                .text_color(r.depth === 0 ? t.muted : t.foreground)
                .child((r.depth ? "└ " : "") + r.command))
              .child(cell(40, r.cpu))
              .child(cell(40, memory(r.rss)))
              .child(cell(60, r.elapsed))
              .child(r.depth === 0
                ? div().flex_none().w(36)
                : div().id(`kill-${r.pid}`).flex_none().w(36).h(18).flex().items_center().justify_center().rounded(4)
                  .text_size(10.5).font_semibold().text_color(t.blocked).bg(t.blocked + (again ? "40" : "1a"))
                  .cursor_pointer().hover((s) => s.bg(t.blocked + "4d"))
                  .tooltip(again ? "Still running: kill it with SIGKILL" : "Kill it (SIGTERM)")
                  .on_click((_e, cx) => {
                    cx.stop_propagation();
                    this.kill(cx, r.pid);
                  })
                  .child(again ? "-9" : "Kill"));
          })));
  }
}
