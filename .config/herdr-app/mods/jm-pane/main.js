// The shipped `pane` header plus iTerm2-style pane numbers:
//   { "tab": "active", "pane": { "header": { "content": { "mod": "jm-pane" } } } }
// Each header shows its pane's number in the tab; keys.json binds
// "alt-<n>": "jm-pane.<n>", and the header whose number is <n> focuses its pane.
// A click on the program's name shows the process tree of its terminal (../jm-process-tree).
// It also shows the pane's folder and git branch, instead of the shell prompt; a click copies either. A warning
// follows the branch while its repository has uncommitted changes, then the exit code of the shell's last command, green when
// 0, red otherwise, which ~/.config/shell/functions/herdr puts in the terminal's `jm.exit` label; a click on it copies
// that command, from its `jm.last-command` label.
// At a space root (~/src/spaces, `space which`), the branch gives way to the space's summary: its ticket, repository count and
// uncommitted changes across its repositories. A terminal labelled with a space (`jm.space`) whose folder is outside it (its
// folder and the repositories it links) gets an orange-ish dark header, flagging a shell that wandered off its space.
// The focused pane's header records when it got the focus, and every header the commands its shell runs (that label),
// in the history jm-goto's Recent group lists (`HISTORY`, persisted in shared.json).
// A pane with a note (its terminal's `jm.note.pane` label, see ./notes.js) shows its first words in a blue pill, all
// of it on hover; a click shows it (jm-note), a right-click offers to edit or delete it (jm-menu). cmd-shift-n (keys.json's `jm-pane.note`) opens jm-note on the focused pane's tab's
// note, its Pane and Space switching to theirs.
// A pane whose folder is in a space (`space which`) other than the one its Herdr space is of gets an orange "⇄ <space>"
// pill; a click opens jm-space's move picker on that space's tabs: a new tab or an existing one.

import { View, div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import {
  agents,
  exec,
  openOverlay,
  focused,
  machines,
  panes,
  props,
  run,
  spaces,
  theme,
  home,
  layout,
  nextCommand,
  notify,
  shared,
  setShared,
  terminals,
} from "herdr";
import { HISTORY, lastFocused, recordCommand, recordFocus, step } from "./history.js";
import { isRemote } from "./remote.js";
import { NOTE_BLUE, blocksText, noteBlocks, notesOf, shortNote } from "./notes.js";

// Match the first visible tab frame, including the active child of a stack.
function paneFrame(node) {
  if (!node || node.hidden) return null;
  if (node.content?.tab && node.content.pane) return node.content.pane;
  let children = node.children ?? [];
  if (node.type === "stack") {
    const visible = children.filter((child) => !child.hidden);
    children = [visible.find((child) => child.id === node.active) ?? visible[0]];
  }
  for (const child of children) {
    const frame = paneFrame(child);
    if (frame) return frame;
  }
  return null;
}

function icon(p, size, color) {
  if (!p?.icon) return null;
  return p.tint ? svg(p.icon).size(size).flex_none().text_color(color) : image(p.icon).w(size).h(size).flex_none();
}

// The session summary agents put in the terminal title, without the agent name or status symbol.
function clean(title) {
  return (title || "")
    .replace(/\s+-\s+GitHub Copilot$/, "")
    .replace(/^[^\p{L}\p{N}\p{P}\s]+\s*/u, "")
    .trim();
}

function summary(p, name) {
  if (!p.program?.agent) return "";
  const text = clean(p.title);
  return text === name ? "" : text;
}

// Every agent's summary by terminal address, persisted in shared.json for other tools (nailgun's Herdr agent picker).
const SUMMARIES = "jm-pane.summaries";

function publishSummaries() {
  const summaries = {};
  for (const a of agents()) {
    const text = clean(a.title);
    if (text) summaries[a.address] = text;
  }
  const sorted = (o) => JSON.stringify(Object.entries(o ?? {}).sort());
  if (sorted(shared(SUMMARIES)) !== sorted(summaries)) setShared(SUMMARIES, summaries);
}

// The text size of the whole header: the program, its summary and every pill.
const TEXT_SIZE = 14;
// While the shown tab is zoomed over hidden panes, its header is tinted with this alpha of the zoom color.
const ZOOM_ALPHA = "80";

function zoomColor(t) {
  return (t.ansi3 ?? "#e5c07b").slice(0, 7);
}

// keys.json binds "jm-pane.split-right" / "jm-pane.split-down"; the focused pane's header handles it.
const SPLITS = { "split-right": "right", "split-down": "down" };

/**
 * Splits the pane then gives every pane of its tab the same size (jm-space-balance), or only unzooms it when zoomed so
 * the split doesn't land in hidden panes.
 * @param {string} pane
 * @param {"right" | "down"} direction
 */
function split(pane, direction) {
  const p = panes().find((x) => x.pane === pane);
  if (!p?.zoomed) {
    run("pane.split", { direction, pane });
    run("mod.open", { name: "jm-space-balance" });
    return;
  }
  run("pane.zoom", { pane });
  notify({ title: "Pane unzoomed, not split", body: `Press again to split it ${direction}.`, level: "warning" });
}

// keys.json binds "jm-pane.back" / "jm-pane.forward" (⌘[ / ⌘]); the focused pane's header goes through the panes
// focused, as a browser's history does.
const STEPS = { back: 1, forward: -1 };
/** @type {import("./history.js").Trail | null} where back and forward are, shared by every header */
let trail = null;

/**
 * Focuses the pane before (`by` 1) or after (`by` -1) `pane` in the panes focused, see `step`.
 * @param {string} pane
 * @param {1 | -1} by
 */
function stepFrom(pane, by) {
  const next = step(trail, shared(HISTORY), pane, new Set(panes().map((p) => p.pane)), by);
  if (!next) {
    notify({ title: by === 1 ? "No pane before this one" : "No pane after this one", level: "info" });
    return;
  }
  trail = next.trail;
  run("pane.focus", { pane: next.pane });
}

/** This Mac's short host name, read once by the first header, shown on its panes once other machines are added. */
let localMachine = null;

/** The header's background for a terminal outside the space it is labelled with: a dark, orange-ish black. */
const STRAY_BACKGROUND = "#2a1d14";

/** The color of a pane working on another machine (see `isRemote`): One Dark's orange, which its ANSI colors lack. */
const REMOTE_COLOR = "#d19a66";
/** The alpha of `REMOTE_COLOR` tinting the header of a pane working on another machine. */
const REMOTE_ALPHA = "33";

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `nailgun-core space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec nailgun-core space "$@"';

/**
 * Runs `space <args>` through nailgun (macOS), else nailgun-core, returning its output, null when it fails.
 * @param {string[]} args
 * @returns {Promise<string | null>}
 */
async function spaceCommand(args) {
  try {
    const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", ...args], { timeout: 5000 });
    return r.code === 0 ? r.stdout : null;
  } catch {
    return null;
  }
}

/**
 * Whether a path is a folder or inside it.
 * @param {string} folder
 * @param {string} path
 */
function within(folder, path) {
  return path === folder || path.startsWith(`${folder}/`);
}

/**
 * The machine a pane runs on, from its tab's space: its name, or null for this Mac.
 * @param {{ tab: string }} p
 * @returns {string | null}
 */
function machineOf(p) {
  return spaces().find((s) => s.tabs.some((t) => t.id === p.tab))?.machine ?? null;
}

/**
 * Replaces the clipboard with text. `exec` has no stdin, so sh pipes it in.
 * @param {string} text
 * @returns {Promise<void>}
 */
async function copy(text) {
  await exec("sh", ["-c", 'printf %s "$1" | LANG=en_US.UTF-8 pbcopy', "sh", text]);
}

function folder(cwd) {
  if (!cwd) return "";
  const h = home();
  return cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
}

/**
 * Records in the history that the pane has the focus now, unless it's already the last focused.
 * @param {string} pane
 */
function recordFocusOf(pane) {
  const history = shared(HISTORY);
  if (focused()?.pane !== pane || lastFocused(history) === pane) return;
  setShared(HISTORY, recordFocus(history, pane, Date.now()));
}

/**
 * Records in the history that the pane's shell ran the command, unless it's already its last one.
 * @param {string | undefined} pane
 * @param {string} command
 */
function recordCommandOf(pane, command) {
  if (!pane) return;
  const history = shared(HISTORY) ?? {};
  const next = recordCommand(history, pane, command);
  if (next !== history) setShared(HISTORY, next);
}

/**
 * The space holding each folder read so far (`space which`), null when none or several do, shared by every header.
 * @type {Map<string, { path: string, name: string } | null>}
 */
const HOMES = new Map();

/**
 * The space holding a folder, read once per folder.
 * @param {string} cwd
 * @returns {Promise<{ path: string, name: string } | null>}
 */
async function homeOf(cwd) {
  if (HOMES.has(cwd)) {
    return HOMES.get(cwd) ?? null;
  }
  const out = await spaceCommand(["which", "--json", "--no-home-root", cwd]);
  let home = null;
  try {
    const matches = out ? JSON.parse(out) : [];
    if (matches.length === 1) {
      home = { path: matches[0].space.path, name: matches[0].space.name };
    }
  } catch {
    // No space then.
  }
  HOMES.set(cwd, home);
  return home;
}

export default class Pane extends View {
  init(_props, cx) {
    this.hovered = false;
    this.copied = null;
    if (localMachine === null) {
      localMachine = "";
      cx.spawn(async (cx) => {
        try {
          const r = await exec("hostname", ["-s"]);
          if (r.code === 0) localMachine = r.stdout.trim();
        } catch {
          // No badge for this Mac then.
        }
        cx.notify();
      });
    }
    this.dirty = 0;
    this.checking = false;
    this.exit = null;
    this.lastCommand = "";
    /** @type {string | null} the space the terminal is labelled with */
    this.label = null;
    /** @type {string[]} the real folders of the labelled space: itself and the repositories it links */
    this.labelRoots = [];
    /** @type {string | null} the folder the space summary was read for */
    this.summaryFor = null;
    /** @type {{ ticket: string | null, repositories: string[] } | null} the space whose root the pane is at */
    this.space = null;
    /** @type {{ path: string, name: string } | null} the space holding the pane's folder */
    this.home = null;
    /** @type {string | null} the folder `home` was read for */
    this.homeFor = null;
    this.refreshDirty(cx);
    this.refreshExit(cx);
    cx.timer.every(4000, (cx) => this.refreshDirty(cx));
    cx.timer.every(1500, (cx) => this.refreshExit(cx));
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        const pane = props()?.pane;
        if (pane && c === String(this.number(pane))) run("pane.focus", { pane });
        if (pane && SPLITS[c] && this.me()?.focused) split(pane, SPLITS[c]);
        if (pane && STEPS[c] && this.me()?.focused) stepFrom(pane, STEPS[c]);
        if (pane && c === "note" && this.me()?.focused) {
          openOverlay({ mod: "jm-note", kind: "popup", at: "top", offset: 40, width: 640, height: 0.7 });
        }
        cx.notify();
      }
    });
  }

  me() {
    return panes().find((p) => p.pane === props()?.pane);
  }

  /**
   * Counts the uncommitted changes of the pane's repository, submodules ignored, redrawing when the count changes.
   * @param {any} cx
   */
  refreshDirty(cx) {
    const p = this.me();
    if (this.checking || !p?.cwd) return;
    this.refreshHome(cx, p);
    if (!p.branch) {
      this.refreshSpace(cx, p.cwd);
      return;
    }
    if (this.space) {
      this.space = null;
      this.summaryFor = null;
    }
    this.checking = true;
    cx.spawn(async (cx) => {
      let dirty = 0;
      try {
        const r = await exec("git", ["--no-optional-locks", "status", "--porcelain", "--ignore-submodules=all"], {
          cwd: p.cwd,
          timeout: 3000,
        });
        if (r.code === 0) dirty = r.stdout.split("\n").filter(Boolean).length;
      } catch {
        // Not a repository plain git can read, e.g. the dotfiles' bare repository: no warning.
      }
      this.checking = false;
      if (dirty !== this.dirty) {
        this.dirty = dirty;
        cx.notify();
      }
    });
  }

  /**
   * At a space root, reads the space (once per folder) and counts the uncommitted changes across its repositories, redrawing
   * when they change.
   * @param {any} cx
   * @param {string} cwd
   */
  refreshSpace(cx, cwd) {
    this.checking = true;
    cx.spawn(async (cx) => {
      if (this.summaryFor !== cwd) {
        this.summaryFor = cwd;
        const out = await spaceCommand(["which", "--json", "--no-home-root", cwd]);
        let space = null;
        try {
          const match = out && JSON.parse(out).find((m) => m.space.path === cwd);
          if (match) {
            space = {
              ticket: match.space.ticket ?? null,
              repositories: (match.space.config.repositories ?? []).map((r) => `${cwd}/${r.path}`),
            };
          }
        } catch {
          // Not a space then.
        }
        this.space = space;
        cx.notify();
      }
      let dirty = 0;
      for (const repository of this.space?.repositories ?? []) {
        try {
          const r = await exec("git", ["--no-optional-locks", "status", "--porcelain", "--ignore-submodules=all"], {
            cwd: repository,
            timeout: 3000,
          });
          if (r.code === 0) dirty += r.stdout.split("\n").filter(Boolean).length;
        } catch {
          // A repository it cannot read counts for nothing.
        }
      }
      this.checking = false;
      if (dirty !== this.dirty) {
        this.dirty = dirty;
        cx.notify();
      }
    });
  }

  /**
   * Reads the space holding the pane's folder when the folder changed, redrawing once read. Only this machine's panes.
   * @param {any} cx
   * @param {any} p the pane
   */
  refreshHome(cx, p) {
    if (this.homeFor === p.cwd || machineOf(p)) return;
    this.homeFor = p.cwd;
    cx.spawn(async (cx) => {
      const home = await homeOf(p.cwd);
      if (this.homeFor === p.cwd) {
        this.home = home;
        cx.notify();
      }
    });
  }

  /**
   * The space holding the pane's folder when the pane's Herdr space is not that space's (its folder outside it), else
   * null.
   * @param {any} p the pane
   * @returns {{ path: string, name: string } | null}
   */
  wrongSpace(p) {
    if (!this.home || this.homeFor !== p.cwd) return null;
    const space = spaces().find((s) => s.tabs.some((t) => t.id === p.tab));
    if (!space || space.machine || (space.folder && within(this.home.path, space.folder))) return null;
    return this.home;
  }

  /**
   * The pill of a pane in the wrong Herdr space, naming the space holding its folder; a click asks where it moves in
   * that space: a new tab or one of its tabs (jm-space).
   * @param {any} t theme
   * @param {any} p the pane
   * @param {{ path: string, name: string }} home
   */
  wrongSpaceBadge(t, p, home) {
    const color = REMOTE_COLOR;
    return h_flex()
      .id(`ph-wrong-${p.pane}`)
      .flex_none()
      .gap(4)
      .px(6)
      .h(18)
      .items_center()
      .rounded(5)
      .bg(color + "26")
      .border_1()
      .border_color(color + "66")
      .text_size(TEXT_SIZE)
      .font_semibold()
      .text_color(color)
      .cursor_pointer()
      .hover((s) => s.bg(color + "40"))
      .tooltip(`This pane's folder is in the space "${home.name}".\nClick to move it to a tab there.`)
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run("pane.focus", { pane: p.pane });
        openOverlay({
          mod: "jm-space",
          props: { movePane: p.terminal, toHome: true },
          kind: "popup",
          at: "top",
          offset: 40,
          width: 760,
          height: 0.6,
        });
      })
      .child(`⇄ ${home.name}`);
  }

  /**
   * Reads the real folders of the space the terminal is labelled with: the space and the repositories it links.
   * @param {any} cx
   * @param {string} label
   */
  readLabelRoots(cx, label) {
    cx.spawn(async (cx) => {
      try {
        const r = await exec(
          "sh",
          [
            "-c",
            'cd "$1" && pwd -P && for f in ./*; do [ -L "$f" ] && (cd "$f" 2>/dev/null && pwd -P); done; true',
            "sh",
            label,
          ],
          { timeout: 3000 },
        );
        this.labelRoots = [label, ...r.stdout.split("\n").filter(Boolean)];
      } catch {
        this.labelRoots = [label];
      }
      cx.notify();
    });
  }

  /**
   * Whether the terminal is outside the space it is labelled with.
   * @param {any} p the pane
   */
  stray(p) {
    return Boolean(this.label && p.cwd && this.labelRoots.length && !this.labelRoots.some((r) => within(r, p.cwd)));
  }

  /**
   * Reads the shell's last command and its exit code from the terminal's `jm.last-command` and `jm.exit` labels,
   * redrawing when they change.
   * @param {any} cx
   */
  refreshExit(cx) {
    const terminal = this.me()?.terminal;
    if (!terminal) {
      return;
    }
    const labels = terminals().find((t) => t.address === terminal)?.labels;
    const exit = labels?.["jm.exit"] || null;
    const command = labels?.["jm.last-command"] ?? "";
    if (labels) {
      const label = labels["jm.space"] || null;
      if (label !== this.label) {
        this.label = label;
        this.labelRoots = [];
        if (label) {
          this.readLabelRoots(cx, label);
        }
        cx.notify();
      }
    }
    if (command && command !== this.lastCommand) {
      recordCommandOf(this.me()?.pane, command);
    }
    if (exit !== this.exit || command !== this.lastCommand) {
      this.exit = exit;
      this.lastCommand = command;
      cx.notify();
    }
  }

  /**
   * The program's name; a click shows the process tree of the pane's terminal (`jm-process-tree`).
   * @param {any} t theme
   * @param {any} p the pane
   * @param {string} name
   */
  programName(t, p, name) {
    return div()
      .id(`ph-name-${p.pane}`)
      .flex_none()
      .truncate()
      .max_w(260)
      .px(4)
      .rounded(5)
      .font_medium()
      .text_color(isRemote(p.program, machineOf(p)) ? REMOTE_COLOR : t.foreground)
      .when(Boolean(p.terminal), (el) =>
        el
          .cursor_pointer()
          .hover((s) => s.bg(t.hover))
          .tooltip("Click to show the process tree")
          .on_click((_e, cx) => {
            cx.stop_propagation();
            openOverlay({
              mod: "jm-process-tree",
              kind: "popup",
              at: "pointer",
              width: 600,
              height: 320,
              props: { terminal: p.terminal, name },
            });
          }),
      )
      .child(name);
  }

  /**
   * The pill of the exit code of the shell's last command, green when 0, else red; a click copies that command and says
   * so for a moment.
   * @param {any} t theme
   * @param {string} exit
   */
  exitBadge(t, exit) {
    const copied = this.copied === "command";
    const color = exit === "0" ? t.done : (t.ansi1 ?? "#ef4444");
    const command = this.lastCommand;
    return div()
      .id(`ph-exit-${props()?.pane}`)
      .flex_none()
      .px(6)
      .h(18)
      .text_size(TEXT_SIZE)
      .flex()
      .items_center()
      .rounded(5)
      .bg(color + "26")
      .font_semibold()
      .text_color(color)
      .when(Boolean(command), (el) =>
        el
          .cursor_pointer()
          .hover((s) => s.bg(color + "40"))
          .tooltip(`Exit code of: ${command}\nClick to copy the command`)
          .on_click((_e, cx) => {
            cx.stop_propagation();
            this.copyFor(cx, "command", command);
          }),
      )
      .when(!command, (el) => el.tooltip("Exit code of the last command"))
      .child(copied ? "Copied" : exit === "0" ? "✓ 0" : `✗ ${exit}`);
  }

  /**
   * A small warning pill, e.g. the uncommitted changes or a failed exit code.
   * @param {string} color
   * @param {string} text
   * @param {string} tooltip
   */
  warning(color, text, tooltip) {
    return div()
      .id(`ph-warn-${props()?.pane}-${tooltip}`)
      .flex_none()
      .px(6)
      .h(18)
      .text_size(TEXT_SIZE)
      .flex()
      .items_center()
      .rounded(5)
      .bg(color + "26")
      .font_semibold()
      .text_color(color)
      .tooltip(tooltip)
      .child(text);
  }

  /**
   * The space summary at its root, e.g. `PLT-1234 · 3 repositories · 5 changed`.
   * @param {any} t
   */
  spaceSummary(t) {
    const space = /** @type {{ ticket: string | null, repositories: string[] }} */ (this.space);
    const repositories = `${space.repositories.length} repository${space.repositories.length === 1 ? "" : "s"}`;
    const text = [space.ticket, repositories, ...(this.dirty ? [`${this.dirty} changed`] : [])]
      .filter(Boolean)
      .join(" · ");
    return this.warning(this.dirty ? t.blocked : t.accent, text, "The space at this folder");
  }

  // 1-based position of the pane among its tab's panes.
  number(pane) {
    const all = panes();
    const tab = all.find((p) => p.pane === pane)?.tab;
    return all.filter((p) => p.tab === tab).findIndex((p) => p.pane === pane) + 1;
  }

  button(t, id, icon, onClick) {
    return div()
      .id(id)
      .p(3)
      .rounded(4)
      .text_color(t.dim)
      .hover((s) => s.bg(t.hover).text_color(t.foreground))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        onClick();
      })
      .child(svg(`mods/pane/${icon}.svg`).size(14));
  }

  // Pill shown on a zoomed pane that hides others in its tab; clicking it unzooms.
  zoomedBadge(t, pane, hidden) {
    const urgent = zoomColor(t);
    return h_flex()
      .id(`ph-zoomed-${pane}`)
      .flex_none()
      .gap(4)
      .px(6)
      .h(18)
      .items_center()
      .rounded(5)
      .bg(urgent + "26")
      .border_1()
      .border_color(urgent + "66")
      .text_size(TEXT_SIZE)
      .font_semibold()
      .text_color(urgent)
      .cursor_pointer()
      .hover((s) => s.bg(urgent + "40"))
      .tooltip("Zoomed: other panes in this tab are hidden. Click to unzoom.")
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run("pane.zoom", { pane });
      })
      .child(svg("mods/pane/zoom.svg").size(11).flex_none())
      .child(`ZOOMED · ${hidden.length} hidden`);
  }

  /**
   * The badge naming the pane's machine: always for another machine, for this Mac only once others are added.
   * @param {any} t theme
   * @param {{ tab: string }} p
   */
  machineBadge(t, p) {
    const remote = machineOf(p);
    const name = remote ?? (machines().length > 1 ? localMachine : "");
    if (!name) return null;
    const color = remote ? REMOTE_COLOR : t.dim;
    return div()
      .flex_none()
      .px(6)
      .h(18)
      .flex()
      .items_center()
      .rounded(5)
      .bg(color + "1f")
      .text_size(TEXT_SIZE)
      .font_semibold()
      .text_color(color)
      .child(name);
  }

  /**
   * Copies text, and names what was copied for a moment so its pill can say so.
   * @param {any} cx
   * @param {string} what
   * @param {string} text
   */
  copyFor(cx, what, text) {
    cx.spawn(async (cx) => {
      await copy(text);
      this.copied = what;
      cx.notify();
      await cx.sleep(1200);
      if (this.copied === what) {
        this.copied = null;
      }
      cx.notify();
    });
  }

  /**
   * The pill naming the pane's folder, before the summary: when space runs out it is cut from the start, keeping the end of
   * the path, after the summary gave up most of its own; a click copies its full path and says so for a moment.
   * @param {any} t theme
   * @param {string} pane
   * @param {string} cwd
   */
  folderLabel(t, pane, cwd) {
    const copied = this.copied === "cwd";
    return h_flex()
      .id(`ph-cwd-${pane}`)
      .flex_shrink(1)
      .min_w(0)
      .gap(4)
      .px(6)
      .h(18)
      .text_size(TEXT_SIZE)
      .items_center()
      .rounded(5)
      .bg(t.foreground + "14")
      .font_medium()
      .text_color(copied ? t.done : t.foreground)
      .cursor_pointer()
      .hover((s) => s.bg(t.hover))
      .tooltip("Click to copy the folder path")
      .on_click((_e, cx) => {
        cx.stop_propagation();
        this.copyFor(cx, "cwd", cwd);
      })
      .child(
        svg(`mods/workspace-chrome/${copied ? "check" : "folder"}.svg`)
          .size(11)
          .flex_none(),
      )
      .child(
        div()
          .min_w(0)
          .overflow_hidden()
          .whitespace_nowrap()
          .text_ellipsis_start()
          .child(copied ? "Copied" : folder(cwd)),
      );
  }

  /**
   * The pill naming the pane's git branch, in the accent color and kept whole (never truncated) before the summary; a click copies it and
   * says so for a moment.
   * @param {any} t theme
   * @param {string} pane
   * @param {string} branch
   */
  branchBadge(t, pane, branch) {
    const copied = this.copied === "branch";
    return h_flex()
      .id(`ph-branch-${pane}`)
      .flex_none()
      .gap(4)
      .px(6)
      .h(18)
      .text_size(TEXT_SIZE)
      .items_center()
      .rounded(5)
      .bg(t.accent + "26")
      .font_medium()
      .text_color(copied ? t.done : t.accent)
      .cursor_pointer()
      .hover((s) => s.bg(t.accent + "40"))
      .tooltip("Click to copy the branch name")
      .on_click((_e, cx) => {
        cx.stop_propagation();
        this.copyFor(cx, "branch", branch);
      })
      .child(
        svg(`mods/workspace-chrome/${copied ? "check" : "git-branch"}.svg`)
          .size(11)
          .flex_none(),
      )
      .child(copied ? "Copied" : branch);
  }

  render(cx) {
    const t = theme();
    const p = this.me();
    if (!p) return div();
    const badge = this.machineBadge(t, p);
    const name = ((p.program?.agent || p.program?.shell) && p.program.name) || p.title || p.program?.name || "shell";
    const about = summary(p, name);
    publishSummaries();
    recordFocusOf(p.pane);
    const pic = icon(p.program, 16, t.dim);
    const st = p.status;
    const pane = p.pane;
    const exit = this.exit;
    const bottom = paneFrame(layout())?.header?.position === "bottom";
    const hidden = p.zoomed ? panes().filter((o) => o.tab === p.tab && o.pane !== pane) : [];
    const zoomed = hidden.length > 0;
    const allNotes = notesOf(terminals(), panes(), spaces());
    const note = allNotes.pane.get(pane);
    const wrong = p.terminal ? this.wrongSpace(p) : null;
    return h_flex()
      .id(`pane-head-${pane}`)
      .size_full()
      .px(10)
      .gap(8)
      .items_center()
      .bg(
        zoomed
          ? zoomColor(t) + "0d"
          : this.stray(p)
            ? STRAY_BACKGROUND
            : isRemote(p.program, machineOf(p))
              ? REMOTE_COLOR + REMOTE_ALPHA
              : t.background,
      )
      .when(bottom, (el) => el.border_t(1))
      .when(!bottom, (el) => el.border_b(1))
      .border_color(zoomed ? zoomColor(t) + ZOOM_ALPHA : t.border)
      .text_size(TEXT_SIZE)
      .on_hover((hovered, cx) => {
        this.hovered = hovered;
        cx.notify();
      })
      .on_click(() => run("pane.focus", { pane }))
      .child(
        div()
          .flex_none()
          .text_color(p.focused ? t.accent : t.dim)
          .font_semibold()
          .child(`⌥${this.number(pane)}`),
      )
      .when(Boolean(badge), (el) => el.child(badge))
      .when(Boolean(pic), (el) => el.child(pic))
      .child(this.programName(t, p, name))
      .when(Boolean(about), (el) =>
        el.child(div().flex_shrink(4).min_w(0).truncate().text_color(t.foreground).child(about)),
      )
      .when(Boolean(p.cwd), (el) => el.child(this.folderLabel(t, pane, p.cwd)))
      .when(Boolean(p.branch), (el) => el.child(this.branchBadge(t, pane, p.branch)))
      .when(!p.branch && Boolean(this.space), (el) => el.child(this.spaceSummary(t)))
      .when(Boolean(p.branch) && this.dirty > 0, (el) =>
        el.child(
          this.warning(t.blocked, `± ${this.dirty}`, `${this.dirty} uncommitted change${this.dirty === 1 ? "" : "s"}`),
        ),
      )
      .when(Boolean(exit), (el) => el.child(this.exitBadge(t, exit)))
      .when(Boolean(wrong), (el) => el.child(this.wrongSpaceBadge(t, p, wrong)))
      .child(div().flex_1())
      .when(zoomed, (el) => el.child(this.zoomedBadge(t, pane, hidden)))
      .when(st === "working", (el) =>
        el.child(svg("mods/workspace-chrome/spinner.svg").size(12).flex_none().text_color(t.working).spin(900)),
      )
      .when(note !== undefined, (el) =>
        el.child(
          div()
            .id(`ph-note-${pane}`)
            .on_mouse_down("left", (_e, cx) => {
              cx.stop_propagation();
              openOverlay({
                mod: "jm-note",
                props: { scope: "pane", pane },
                kind: "popup",
                at: "top",
                offset: 40,
                width: 640,
                height: 0.7,
              });
            })
            .on_mouse_down("right", (_e, cx) => {
              cx.stop_propagation();
              openOverlay({
                mod: "jm-menu",
                kind: "popup",
                width: 200,
                props: { tab: "note", target: { scope: "pane", pane } },
              });
            })
            .flex_shrink(2)
            .min_w(0)
            .max_w(320)
            .px(6)
            .h(18)
            .flex()
            .items_center()
            .rounded(5)
            .bg(NOTE_BLUE + "26")
            .text_size(TEXT_SIZE)
            .font_semibold()
            .text_color(NOTE_BLUE)
            .tooltip(blocksText(noteBlocks(allNotes, "pane", pane, panes(), spaces())))
            .child(div().min_w(0).truncate().child(shortNote(note))),
        ),
      )
      .when(st === "blocked", (el) =>
        el.child(
          div()
            .flex_none()
            .px(6)
            .h(18)
            .flex()
            .items_center()
            .rounded(5)
            .bg(t.blocked + "26")
            .text_size(TEXT_SIZE)
            .font_semibold()
            .text_color(t.blocked)
            .child("Needs you"),
        ),
      )
      .when(st === "done", (el) => el.child(div().size(7).flex_none().rounded(4).bg(t.done)))
      .when(this.hovered, (el) =>
        el
          .child(this.button(t, `ph-r-${pane}`, "split-right", () => split(pane, "right")))
          .child(this.button(t, `ph-d-${pane}`, "split-down", () => split(pane, "down")))
          .child(this.button(t, `ph-z-${pane}`, p.zoomed ? "unzoom" : "zoom", () => run("pane.zoom", { pane })))
          .child(this.button(t, `ph-x-${pane}`, "close", () => run("pane.close", { pane }))),
      );
  }
}
