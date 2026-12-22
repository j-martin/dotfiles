// Deletes notes in bulk (`space note --pick` in Herdr): every pane, tab and space note of the terminals (see
// ./notes.js), where it is and when it was updated, none picked. Typing filters them, Enter or a click picks or unpicks
// the highlighted one, cmd-a picks every shown one (or unpicks them when all are), cmd-enter deletes the picked ones
// (`space note --scope <scope> --terminal <terminal> --delete`, on the terminal's machine), Esc closes. Opened by
// jm-note's "Delete notes…" and jm-menu's note rows.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { closeOverlay, exec, notify, panes, props, spaces, terminals, theme } from "herdr";
import { NOTE_BLUE, noteCommand, noteList, updatedLine } from "./notes.js";

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

const NAMES = { pane: "Pane", tab: "Tab", space: "Space" };

/** @param {{ scope: string, terminal: string }} e */
const keyOf = (e) => `${e.scope}:${e.terminal}`;

export default class Notes extends View {
  init(_props, cx) {
    this.entries = noteList(terminals(), panes(), spaces());
    /** @type {Set<string>} the picked notes, by keyOf */
    this.picked = new Set();
    this.at = 0;
    this.deleting = false;
    this.input = InputState.new({ placeholder: "Filter the notes…" });
    this.input.on("change", (_e, cx) => {
      this.at = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.toggle(this.shown()[this.at], cx));
    cx.timer.after(100, () => this.input.focus());
  }

  close() {
    closeOverlay(props().overlay);
  }

  /** The notes whose scope, place or text hold every word typed, case ignored. */
  shown() {
    const words = this.input.value().toLowerCase().split(/\s+/).filter(Boolean);
    return this.entries.filter((e) => {
      const text = `${e.scope} ${e.place} ${e.note}`.toLowerCase();
      return words.every((w) => text.includes(w));
    });
  }

  toggle(entry, cx) {
    if (!entry) {
      return;
    }
    const key = keyOf(entry);
    if (this.picked.has(key)) {
      this.picked.delete(key);
    } else {
      this.picked.add(key);
    }
    cx.notify();
  }

  /** Picks every shown note, or unpicks them when they all are. */
  toggleAll(cx) {
    const keys = this.shown().map(keyOf);
    const all = keys.every((k) => this.picked.has(k));
    for (const k of keys) {
      if (all) {
        this.picked.delete(k);
      } else {
        this.picked.add(k);
      }
    }
    cx.notify();
  }

  /** Deletes the picked notes one after the other, then closes. */
  remove(cx) {
    const doomed = this.entries.filter((e) => this.picked.has(keyOf(e)));
    if (this.deleting || !doomed.length) {
      return;
    }
    this.deleting = true;
    cx.notify();
    cx.spawn(async () => {
      try {
        for (const e of doomed) {
          const { on, args } = noteCommand(e.scope, e.terminal, "");
          const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", ...args], { on });
          if (r.code !== 0) {
            notify({ title: "Notes", body: r.stderr.trim() || "space note failed", level: "error" });
          }
        }
        notify({ title: "Notes", body: `Deleted ${doomed.length} note${doomed.length === 1 ? "" : "s"}` });
      } finally {
        this.close();
      }
    });
  }

  row(t, e, i, cx) {
    const on = this.picked.has(keyOf(e));
    return h_flex()
      .id(`note-${i}`)
      .gap(8)
      .px(8)
      .py(4)
      .rounded(6)
      .items_start()
      .cursor_pointer()
      .when(i === this.at, (el) => el.bg(t.hover))
      .on_click((_e, cx) => {
        this.at = i;
        this.toggle(e, cx);
      })
      .child(
        div()
          .w(18)
          .text_size(16)
          .text_color(on ? NOTE_BLUE : t.muted)
          .child(on ? "☑" : "☐"),
      )
      .child(
        v_flex()
          .flex_1()
          .min_w(0)
          .child(
            h_flex()
              .gap(6)
              .child(div().text_size(11.5).text_color(t.dim).child(NAMES[e.scope]))
              .child(div().text_size(11.5).text_color(t.muted).truncate().child(e.place)),
          )
          .child(div().text_size(12.5).text_color(NOTE_BLUE).truncate().child(e.note.split("\n")[0]))
          .when(e.at !== null, (el) =>
            el.child(div().text_size(11).text_color(t.dim).child(updatedLine(e.at, Date.now()))),
          ),
      );
  }

  render(cx) {
    const t = theme();
    const shown = this.shown();
    const n = shown.length;
    const count = this.picked.size;
    return v_flex()
      .id("jm-notes")
      .size_full()
      .p(12)
      .gap(8)
      .bg(t.popover)
      .text_size(13)
      .on_key_down((e, cx) => {
        const k = e.key;
        if (k === "escape") {
          return this.close();
        } else if (k === "enter" && e.modifiers.platform) {
          this.remove(cx);
        } else if (k === "a" && e.modifiers.platform) {
          this.toggleAll(cx);
        } else if (n && (k === "down" || (k === "n" && e.modifiers.control))) {
          this.at = (this.at + 1) % n;
        } else if (n && (k === "up" || (k === "p" && e.modifiers.control))) {
          this.at = (this.at + n - 1) % n;
        } else {
          return;
        }
        cx.stop_propagation();
        cx.notify();
      })
      .child(
        div()
          .font_semibold()
          .child(
            this.deleting
              ? "Deleting…"
              : `Delete notes${count ? ` · ${count} picked` : ""} · ${this.entries.length} in all`,
          ),
      )
      .child(Input.new(this.input).w_full())
      .child(
        v_flex()
          .id("jm-notes-list")
          .flex_1()
          .gap(2)
          .overflow_y_scrollbar()
          .when(n === 0, (el) =>
            el.child(
              div()
                .text_color(t.dim)
                .child(this.entries.length ? "No note matches" : "No notes"),
            ),
          )
          .children(shown.map((e, i) => this.row(t, e, i, cx))),
      )
      .child(
        div()
          .text_color(t.dim)
          .text_size(11.5)
          .child("⏎ or a click picks · ⌘A picks every shown one · ⌘↩ deletes the picked ones · Esc closes"),
      );
  }
}
