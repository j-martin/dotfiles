// The note editor: the notes of a pane, its tab and their space (`space note`, a terminal's `jm.note.<scope>` label, see
// ./notes.js), shown in blue by jm-tabs, jm-spaces, jm-side and jm-pane, stacked in one view. Opened as a popup with
// props { scope?: "pane" | "tab" | "space", pane?, tab?, space?, delete? } (jm-menu's right-click rows, a click on a
// note, jm-space's row; with delete: true, it deletes that note and closes), else on the focused pane
// (cmd-shift-n, keys.json's `jm-pane.note`). Each note that exists gets a section, and so does the one asked for; "+"
// adds the others, and cmd-shift-n again (keys.json's `mod:jm-note` `jm-note.cycle`) moves to the next one, adding it.
// Enter adds a line, cmd-enter saves every changed note (`space note --scope <scope> -- <note>`), an emptied one is
// deleted (`--delete`), Esc closes without saving. Under them, the other notes of the space (or the tab) show in blocks,
// and under each, when it was last updated. "Delete notes…" opens jm-notes, to delete several at once.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, TextareaState, Textarea } from "gpui-base";
import {
  closeOverlay,
  exec,
  focused,
  nextCommand,
  notify,
  openOverlay,
  panes,
  props,
  spaces,
  terminals,
  theme,
} from "herdr";
import { NOTE_BLUE, SCOPES, noteBlocks, noteCommand, notesOf, updatedLine } from "./notes.js";
import { targets } from "./target.js";

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

const NAMES = { pane: "Pane", tab: "Tab", space: "Space" };

export default class Note extends View {
  init(_props, cx) {
    const p = props() ?? {};
    const f = focused();
    const asked =
      p.pane || p.tab || p.space ? p : { pane: f?.pane ?? null, tab: f?.tab ?? null, space: f?.space ?? null };
    this.targets = targets(asked, panes(), spaces());
    this.notes = notesOf(terminals(), panes(), spaces());
    /** @type {Record<string, string>} each scope's note as saved */
    this.saved = Object.fromEntries(
      SCOPES.map((scope) => [scope, this.notes[scope].get(this.targets[scope] ?? "") ?? ""]),
    );
    this.usable = SCOPES.filter((scope) => this.targets.terminal[scope]);
    this.scope = this.usable.includes(p.scope) ? p.scope : this.usable[0];
    /** @type {Set<string>} the scopes with a section */
    this.shown = new Set(this.usable.filter((scope) => scope === this.scope || this.saved[scope].trim()));
    this.saving = false;
    /** @type {Record<string, any>} each scope's field */
    this.areas = {};
    for (const scope of this.usable) {
      const area = TextareaState.new({ placeholder: `${NAMES[scope]} note…`, value: this.saved[scope] });
      area.set_auto_grow(2, 8);
      area.on("focus", (_e, cx) => {
        this.scope = scope;
        cx.notify();
      });
      area.on("submit", (e, cx) => {
        if (e.secondary) {
          this.save(cx);
        }
      });
      this.areas[scope] = area;
    }
    if (p.delete) {
      this.areas[this.scope]?.set_value("");
      this.save(cx);
      return;
    }
    cx.timer.after(100, () => this.areas[this.scope]?.focus());
    cx.spawn(async (cx) => {
      for (;;) {
        if ((await nextCommand()) === "cycle") {
          this.cycle(cx);
        }
      }
    });
  }

  close() {
    closeOverlay(props().overlay);
  }

  /** Closes, opening jm-notes to delete several notes at once. */
  bulk() {
    this.close();
    openOverlay({ mod: "jm-notes", kind: "popup", at: "top", offset: 40, width: 760, height: 0.7 });
  }

  /** Moves to the next note, Pane, Tab, Space, then Pane again, adding its section. */
  cycle(cx) {
    const at = this.usable.indexOf(this.scope);
    this.pick(this.usable[(at + 1) % this.usable.length], cx);
  }

  /**
   * Shows the section of `scope` and puts the keyboard in it.
   * @param {string} scope
   */
  pick(scope, cx) {
    if (!this.areas[scope]) {
      return;
    }
    this.scope = scope;
    this.shown.add(scope);
    this.areas[scope].focus();
    cx.notify();
  }

  /** Puts every note whose field changed, deleting the emptied ones, then closes. */
  save(cx) {
    if (this.saving) {
      return;
    }
    const changed = this.usable.filter((scope) => this.areas[scope].value().trim() !== this.saved[scope].trim());
    if (!changed.length) {
      this.close();
      return;
    }
    this.saving = true;
    cx.notify();
    cx.spawn(async () => {
      try {
        for (const scope of changed) {
          const { on, args } = noteCommand(scope, this.targets.terminal[scope], this.areas[scope].value());
          const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", ...args], { on });
          if (r.code !== 0) {
            notify({ title: "Note", body: r.stderr.trim() || "space note failed", level: "error" });
          }
        }
      } finally {
        this.close();
      }
    });
  }

  /** What a section is on: "Pane "api"", "Tab "fix login"", "Space "dotfiles"". */
  title(scope) {
    const id = this.targets[scope];
    const name =
      scope === "pane"
        ? (() => {
            const p = panes().find((pane) => pane.pane === id);
            return p?.name || p?.program?.name || p?.title;
          })()
        : scope === "tab"
          ? spaces()
              .flatMap((s) => s.tabs)
              .find((tab) => tab.id === id)?.name
          : spaces().find((s) => s.id === id)?.name;
    return name ? `${NAMES[scope]} "${name}"` : NAMES[scope];
  }

  /** The other notes of the space (else the tab) than the ones with a section, in blocks (see ./notes.js). */
  others() {
    const scope = this.targets.space ? "space" : "tab";
    const id = this.targets[scope];
    if (!id) {
      return [];
    }
    const edited = new Set(this.usable.map((s) => `${s}:${this.targets[s]}`));
    return noteBlocks(this.notes, scope, id, panes(), spaces()).filter((b) => !edited.has(`${b.scope}:${b.id}`));
  }

  /** The section of `scope`: what it is on, its field, then when its note was last updated. */
  section(t, scope) {
    const on = scope === this.scope;
    const at = this.saved[scope].trim() ? (this.notes.at[scope].get(this.targets[scope] ?? "") ?? null) : null;
    return v_flex()
      .gap(4)
      .child(
        div()
          .text_size(11.5)
          .text_color(on ? NOTE_BLUE : t.dim)
          .child(this.title(scope)),
      )
      .child(
        div()
          .rounded(8)
          .border_1()
          .border_color(on ? NOTE_BLUE : t.border)
          .bg(t.background)
          .p(6)
          .child(Textarea.new(this.areas[scope]).w_full().text_size(12.8).text_color(t.foreground)),
      )
      .when(Boolean(at), (el) => el.child(div().text_size(11).text_color(t.dim).child(updatedLine(at, Date.now()))));
  }

  /** Another note of the space: its label, its text, then when it was last updated. */
  block(t, b) {
    return v_flex()
      .gap(2)
      .child(div().text_size(11.5).text_color(t.dim).child(b.label))
      .child(div().text_size(12.5).text_color(NOTE_BLUE).child(b.note))
      .when(Boolean(b.at), (el) =>
        el.child(div().text_size(11).text_color(t.dim).child(updatedLine(b.at, Date.now()))),
      );
  }

  render(cx) {
    const t = theme();
    const hidden = this.usable.filter((scope) => !this.shown.has(scope));
    const others = this.others();
    return v_flex()
      .id("jm-note")
      .size_full()
      .p(12)
      .gap(10)
      .bg(t.popover)
      .text_size(13)
      .overflow_y_scrollbar()
      .on_key_down((e, cx) => {
        if (e.key === "escape") {
          this.close();
        } else if (e.key === "enter" && e.modifiers.platform) {
          this.save(cx);
        }
      })
      .children(this.usable.filter((scope) => this.shown.has(scope)).map((scope) => this.section(t, scope)))
      .child(
        h_flex()
          .gap(6)
          .children(
            hidden.map((scope) =>
              div()
                .id(`note-add-${scope}`)
                .px(8)
                .h(22)
                .flex()
                .items_center()
                .rounded(6)
                .border_1()
                .border_color(t.border)
                .text_size(11.5)
                .text_color(t.muted)
                .cursor_pointer()
                .hover((s) => s.bg(t.hover))
                .on_click((_e, cx) => this.pick(scope, cx))
                .child(`+ ${NAMES[scope]}`),
            ),
          )
          .child(div().flex_1())
          .child(
            div()
              .id("notes-delete")
              .px(8)
              .h(22)
              .flex()
              .items_center()
              .rounded(6)
              .border_1()
              .border_color(t.border)
              .text_size(11.5)
              .text_color(t.muted)
              .cursor_pointer()
              .hover((s) => s.bg(t.hover))
              .on_click(() => this.bulk())
              .child("Delete notes…"),
          ),
      )
      .when(others.length > 0, (el) =>
        el
          .child(div().h(1).bg(t.border))
          .child(div().text_size(11.5).text_color(t.dim).child("Other notes here"))
          .children(others.map((b) => this.block(t, b))),
      )
      .child(
        div()
          .text_color(t.dim)
          .text_size(11.5)
          .child(this.saving ? "Saving…" : "⌘⇧N next note · ⌘↩ saves · emptied, a note is deleted · Esc closes"),
      );
  }
}
