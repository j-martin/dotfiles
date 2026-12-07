// Herdr's shipped `menu` plus "Open file" (jm-open-file) on a terminal with a selection, and, on a space standing for
// a space of ~/src/spaces (`space which`), its commands (msa, mss, msg, msr), each run in a new tab of it.
// A repo of jm-spaces' space tree (props { tab: "repo", target: { space, name, folder, prs, pane } }) gets its pull
// requests (those of space.yaml, else its branch's through `gh pr view`), going to its pane, a new tab in it, copying
// its path and revealing it in Finder.
// Context menus (Herdr's items). Opened as a popup with
// props { tab: "pane" | "tab" | "space" | "repo" | "global", target }.
// ↑/↓ move, Enter runs, Esc closes. An item is [label, command, args];
// a command "space-command" runs a `ms*` alias in a new tab of the space.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, closeOverlay, theme, keys, terminals, spaces, panes, exec } from "herdr";

// Where a space is now: its first terminal's live folder, else where it was made.
function place(s) {
  const tabs = new Set((s.tabs ?? []).map((c) => c.id));
  return panes().find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder;
}

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `minigun space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec minigun space "$@"';

// The space of ~/src/spaces a folder is, through nailgun (macOS) else minigun, null when it is none.
async function spaceAt(folder, on) {
  try {
    const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", "which", "--json", "--no-home-root", folder], { on });
    return r.code === 0 ? (JSON.parse(r.stdout).find((m) => m.space.path === folder)?.space.path ?? null) : null;
  } catch {
    return null;
  }
}

// Herdr runs programs without the mise shims on PATH, where `gh` is.
const GH_PR_URL =
  'PATH="$HOME/.local/share/mise/shims:/opt/homebrew/bin:$HOME/bin:$PATH"; exec gh pr view --json url --jq .url';

// The pull request of a folder's branch, null when it has none or gh fails.
async function branchPr(folder) {
  try {
    const r = await exec("sh", ["-c", GH_PR_URL], { cwd: folder, timeout: 15000 });
    return r.code === 0 ? r.stdout.trim() || null : null;
  } catch {
    return null;
  }
}

// A space command: the alias run in a new tab of the space, from its folder.
function spaceCommand(label, alias, space, folder) {
  return [label, "space-command", { space, folder, argv: ["/bin/zsh", "-ic", `${alias}; exec zsh -i`] }];
}

function items(p, home, branch) {
  p = p ?? {};
  const tg = p.target ?? {};
  switch (p.tab) {
    case "pane": {
      // A kept sub-agent can go back under its parent, still running.
      const all = terminals();
      const term = all.find((t) => t.address === tg.terminal);
      const parent = term?.parent && all.find((t) => t.address === term.parent);
      // Once they go to the program, Shift+right-click still opens this menu.
      const toProgram = term?.labels?.["herdr.right-click"] === "program";
      // A terminal shown outside a tab (a layout terminal block, a window) has
      // no pane to split, zoom or close: its pane is the block's id.
      const inTab = panes().some((pane) => pane.pane === tg.pane);
      return [
        ...(inTab
          ? [
              ["Split right", "pane.split", { direction: "right", pane: tg.pane }],
              ["Split down", "pane.split", { direction: "down", pane: tg.pane }],
              ["Zoom", "pane.zoom", { pane: tg.pane }],
            ]
          : []),
        ...(term?.selection ? [["Open file", "jm-open-file", { terminal: term.address }]] : []),
        ...(term
          ? [
              toProgram
                ? ["Use Herdr right-click menu", "terminal.right_click", { terminal: term.address, to: "menu" }]
                : ["Send right-clicks to pane", "terminal.right_click", { terminal: term.address, to: "program" }],
            ]
          : []),
        ...(parent
          ? [[`Send back to ${parent.name || parent.address}`, "terminal.park", { terminal: term.address }]]
          : []),
        ...(inTab ? [["Close pane", "pane.close", { pane: tg.pane }]] : []),
      ];
    }
    case "tab":
      return [
        ["Rename", "tab.rename", { id: tg.id }],
        ["New tab", "tab.new", { space: tg.space }],
        ["Close", "tab.close", { id: tg.id }],
      ];
    case "repo": {
      const prs = tg.prs?.length ? tg.prs : branch ? [branch] : [];
      return [
        ...prs.map((url) => [`Open pull request #${url.split("/").pop()}`, "open-url", { url }]),
        ...(!tg.prs?.length && branch === undefined ? [["Looking up its pull request…", "none", {}]] : []),
        ...(!tg.prs?.length && branch === null ? [["No pull request", "none", {}]] : []),
        ...(tg.pane ? [["Go to its pane", "focus-pane", tg.pane]] : []),
        ["New tab here", "tab.new", { space: tg.space, folder: tg.folder }],
        ["Copy path", "copy-path", { path: tg.folder }],
        ["Reveal in Finder", "reveal", { path: tg.folder }],
      ];
    }
    case "space":
      return [
        ["Rename", "space.rename", { id: tg.id }],
        ...(home
          ? [
              spaceCommand("Add repo", "msa", tg.id, home),
              spaceCommand("Swap worktree/symlink", "mss", tg.id, home),
              spaceCommand("Start agent", "msg", tg.id, home),
            ]
          : []),
        ["Close", "space.close", { id: tg.id }],
        ...(home ? [spaceCommand("Remove space", "msr", tg.id, home)] : []),
      ];
    default:
      return [
        ["New space", "jm-space-create", {}],
        ["Keybinds", "app.help", {}],
        ["Theme: graphite", "app.theme", { name: "graphite" }],
        ["Theme: ink", "app.theme", { name: "ink" }],
        ["Theme: moss", "app.theme", { name: "moss" }],
        ["Theme: atom one dark", "app.theme", { name: "atom-one-dark" }],
      ];
  }
}

function menuIcon(command) {
  const name = command.endsWith(".close")
    ? "x"
    : command.endsWith(".rename")
      ? "square-pen"
      : command.endsWith(".new")
        ? "plus"
        : command === "open-url"
          ? "git-compare"
          : command === "reveal"
            ? "folder"
            : command === "copy-path"
              ? "files"
              : command === "focus-pane"
                ? "square"
                : command === "none"
                  ? "clock"
                  : command === "space-command"
                    ? "git-branch"
                    : command === "jm-open-file"
                      ? "file-text"
                      : command === "app.help"
                        ? "terminal"
                        : command === "app.theme"
                          ? "settings"
                          : command === "pane.split"
                            ? "panel-right"
                            : command === "pane.zoom"
                              ? "square"
                              : "terminal";
  return `mods/workspace-chrome/${name}.svg`;
}

// The key bound to a command, for the hint on the right.
function shortcut(name, args) {
  // `pane.split:right` binds pane.split with { direction: "right" }.
  const value = args && Object.values(args)[0];
  const k = keys().find((b) => b.section === "global" && (b.action === name || b.action === `${name}:${value}`));
  return k ? k.keys : "";
}

export default class Menu extends View {
  init(_props, cx) {
    this.at = 0;
    this.home = null;
    /** @type {string | null | undefined} the PR of a repo's branch: undefined while looked up, null when none */
    this.branch = undefined;
    this.handle = cx.focus_handle();
    this.handle.focus();
    const p = props();
    if (p?.tab === "repo" && !p.target?.prs?.length) {
      cx.spawn(async (cx) => {
        this.branch = await branchPr(p.target.folder);
        cx.notify();
      });
    }
    const space = p?.tab === "space" && spaces().find((s) => s.id === p.target?.id);
    const folder = space && place(space);
    if (folder)
      cx.spawn(async (cx) => {
        this.home = await spaceAt(space.folder ?? folder, space.machine).catch(() => null);
        cx.notify();
      });
  }

  choose(i, cx) {
    const it = items(props(), this.home, this.branch)[i];
    if (!it || it[1] === "none") return;
    // An exec already started keeps running once the menu closes.
    if (it[1] === "open-url") exec("open", [it[2].url]);
    else if (it[1] === "reveal") exec("open", [it[2].path]);
    else if (it[1] === "copy-path") cx.write_to_clipboard(it[2].path);
    closeOverlay(props()?.overlay);
    if (["open-url", "reveal", "copy-path"].includes(it[1])) return;
    if (it[1] === "focus-pane") {
      run("space.select", { id: props().target.space });
      run("tab.select", { id: it[2].tab });
      run("pane.focus", { pane: it[2].pane });
    } else if (it[1] === "jm-open-file") {
      run("pane.focus", { terminal: it[2].terminal });
      run("mod.open", { name: "jm-open-file" });
    } else if (it[1] === "jm-space-create") run("mod.open", { name: "jm-space-create" });
    else if (it[1] === "space-command") run("tab.new", it[2]);
    else run(it[1], it[2]);
  }

  render(cx) {
    const t = theme();
    const list = items(props(), this.home, this.branch);
    return v_flex()
      .id("menu")
      .track_focus(this.handle)
      .w_full()
      .min_h(0)
      .p(5)
      .bg(t.popover)
      .text_size(12.8)
      .on_key_down((e, cx) => {
        if (e.key === "down") this.at = (this.at + 1) % list.length;
        else if (e.key === "up") this.at = (this.at + list.length - 1) % list.length;
        else if (e.key === "enter") this.choose(this.at, cx);
        else if (e.key === "escape") closeOverlay(props().overlay);
        else return;
        cx.notify();
      })
      .children(
        list.map((it, i) =>
          v_flex()
            .when(
              i > 0 &&
                (it[1].endsWith(".close") ||
                  (it[1] === "space-command" && it[0] === "Add repo") ||
                  (["open-url", "none"].includes(list[i - 1][1]) && !["open-url", "none"].includes(it[1])) ||
                  it[1] === "app.help" ||
                  (it[1] === "app.theme" && list[i - 1][1] !== "app.theme")),
              (el) => el.child(div().mx(7).my(4).h(1).bg(t.border)),
            )
            .child(
              h_flex()
                .id(`mi-${i}`)
                .h(31)
                .px(8)
                .gap(9)
                .rounded(7)
                .items_center()
                .justify_between()
                .text_color(t.foreground)
                .when(i === this.at, (el) => el.bg(t.selected))
                .hover((s) => s.bg(t.hover))
                .on_click((_e, cx) => this.choose(i, cx))
                .child(svg(menuIcon(it[1])).size(14).flex_none().text_color(t.muted))
                .child(div().flex_1().child(it[0]))
                .child(div().text_size(11).text_color(t.dim).child(shortcut(it[1], it[2]))),
            ),
        ),
      );
  }
}
