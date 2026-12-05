// The process tree of a pane's terminal, like iTerm2's: its shell, then what runs under it, with their pid, CPU,
// memory and age, refreshed every 2s, each but the shell with a button to kill it. A click on a PID or a command copies
// it. The `jm-pane` header opens it on a click of the program name, with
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
    /** What was copied last, e.g. `pid-123` or `command-123`, shown as "Copied" for a moment. */
    this.copied = null;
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
          this.pid = r.code === 0 ? (JSON.parse(r.stdout).pid ?? 0) : 0;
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

  /**
   * Copies `text` to the clipboard and says so in place of `what` for a moment.
   * @param {any} cx
   * @param {string} what
   * @param {string} text
   */
  copy(cx, what, text) {
    cx.spawn(async (cx) => {
      await exec("sh", ["-c", 'printf %s "$1" | LANG=en_US.UTF-8 pbcopy', "sh", text]);
      this.copied = what;
      cx.notify();
      await cx.sleep(1200);
      if (this.copied === what) this.copied = null;
      cx.notify();
    });
  }

  render(cx) {
    const t = theme();
    const cell = (/** @type {number} */ w, /** @type {string} */ text) =>
      div().flex_none().w(w).text_right().truncate().text_color(t.dim).child(text);
    const copyable = (/** @type {string} */ what, /** @type {string} */ text, /** @type {string} */ shown) =>
      div()
        .id(what)
        .cursor_pointer()
        .rounded(3)
        .hover((s) => s.text_color(t.foreground).bg(t.hover))
        .on_click((_e, cx) => {
          cx.stop_propagation();
          this.copy(cx, what, text);
        })
        .when(this.copied === what, (el) => el.text_color(t.done))
        .child(this.copied === what ? "Copied" : shown);
    return (
      v_flex()
        .id("process-tree")
        .track_focus(this.handle)
        .on_key_down((e, cx) => {
          if (e.key !== "escape") return;
          closeOverlay(props().overlay);
          cx.stop_propagation();
        })
        .w_full()
        // The popup keeps the height it measured first, before the rows loaded: size it for them.
        .h(Math.min(300, 20 + 6 + 32 + Math.max(1, this.rows.length + (this.error ? 1 : 0)) * 23))
        .p(10)
        .gap(6)
        .bg(t.popover)
        .text_size(11.5)
        .child(
          h_flex()
            .gap(8)
            .text_size(10.5)
            .text_color(t.dim)
            .child(div().flex_none().w(44).text_right().child("PID"))
            .child(div().flex_1().child(`Processes of ${this.name}`))
            .child(div().flex_none().w(40).text_right().child("CPU %"))
            .child(div().flex_none().w(40).text_right().child("Mem"))
            .child(div().flex_none().w(88).text_right().child("Age"))
            .child(div().flex_none().w(36)),
        )
        .when(Boolean(this.error), (el) => el.child(div().text_color(t.muted).child(this.error)))
        .child(
          v_flex()
            .id("process-rows")
            .flex_1()
            .min_h(0)
            .overflow_y_scroll()
            .gap(1)
            .children(
              this.rows.map((r) => {
                const again = this.terminated.has(r.pid);
                return h_flex()
                  .id(`process-${r.pid}`)
                  .gap(8)
                  .h(22)
                  .items_center()
                  .rounded(4)
                  .hover((s) => s.bg(t.hover))
                  .tooltip(r.command)
                  .child(
                    div()
                      .flex_none()
                      .w(44)
                      .flex()
                      .justify_end()
                      .text_color(t.dim)
                      .child(copyable(`pid-${r.pid}`, String(r.pid), String(r.pid))),
                  )
                  .child(
                    h_flex()
                      .flex_1()
                      .min_w(0)
                      .pl(r.depth * 12)
                      .text_color(r.depth === 0 ? t.muted : t.foreground)
                      .when(r.depth > 0, (el) => el.child(div().flex_none().child("└ ")))
                      .child(copyable(`command-${r.pid}`, r.command, r.command).min_w(0).truncate()),
                  )
                  .child(cell(40, r.cpu))
                  .child(cell(40, memory(r.rss)))
                  .child(cell(88, r.elapsed))
                  .child(
                    r.depth === 0
                      ? div().flex_none().w(36)
                      : div()
                          .id(`kill-${r.pid}`)
                          .flex_none()
                          .w(36)
                          .h(18)
                          .flex()
                          .items_center()
                          .justify_center()
                          .rounded(4)
                          .text_size(10.5)
                          .font_semibold()
                          .text_color(t.blocked)
                          .bg(t.blocked + (again ? "40" : "1a"))
                          .cursor_pointer()
                          .hover((s) => s.bg(t.blocked + "4d"))
                          .tooltip(again ? "Still running: kill it with SIGKILL" : "Kill it (SIGTERM)")
                          .on_click((_e, cx) => {
                            cx.stop_propagation();
                            this.kill(cx, r.pid);
                          })
                          .child(again ? "-9" : "Kill"),
                  );
              }),
            ),
        )
    );
  }
}
