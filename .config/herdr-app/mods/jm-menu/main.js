// Herdr's shipped `menu` plus "Open file" (jm-open-file) on a terminal with a selection, "Open output log" on a
// terminal the shell logs (its `jm.log` label) in a new tab, and, on a space standing for
// a space of ~/src/spaces (`space which`), its commands (msa, msg), each run in a new tab of it, and "Delete space":
// confirmed in Herdr's `confirm` dialog, then `space rm --force` (asking nothing more) in a new tab of it, archiving
// it and closing its Herdr space.
// A repo of jm-spaces' space tree (props { tab: "repo", target: { space, name, folder, prs, tickets, pane } }) gets its
// pull requests and tickets (from space.yaml, with their titles), going to its pane, a new tab in it, copying its path
// and revealing it in Finder. A space of ~/src/spaces gets its tickets too.
// A pane in a tab, a tab and a space get "Note on this pane…", "… tab…" (also on a pane) and "… space…", each opening
// jm-note on that note (`space note --scope <scope>`), "Edit the note on …" once it has one.
// A note itself (props { tab: "note", target: { scope, pane | tab | space } }, a right-click on one where it shows) gets
// "Edit the note…" and "Delete the note", both through jm-note, and "Delete notes…" (jm-notes, several at once).
// Context menus (Herdr's items). Opened as a popup with
// props { tab: "pane" | "tab" | "space" | "repo" | "global", target }.
// ↑/↓ move, Enter runs, Esc closes. An item is [label, command, args];
// a command "space-command" runs a `ms*` alias in a new tab of the space.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { run, props, openOverlay, closeOverlay, theme, keys, terminals, spaces, panes, exec } from "herdr";

// Where a space is now: its first terminal's live folder, else where it was made.
function place(s) {
  const tabs = new Set((s.tabs ?? []).map((c) => c.id));
  return panes().find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder;
}

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `minigun space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec minigun space "$@"';

// The space of ~/src/spaces holding a folder (its root, or a repo in it, as a space opened in its only repo is),
// through nailgun (macOS) else minigun, null when none or several do: its path and tasks.
async function spaceAt(folder, on) {
  try {
    const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", "which", "--json", "--no-home-root", folder], { on });
    const found = r.code === 0 ? JSON.parse(r.stdout) : [];
    const space = (found.length === 1 ? found[0] : found.find((m) => m.space.path === folder))?.space;
    return space ? { path: space.path, tasks: space.config.tasks ?? [] } : null;
  } catch {
    return null;
  }
}

// The note item of the pane, tab or space `scope` names with `id`, whose terminals are `addresses` (see
// `space note`): it opens jm-note on that note.
function noteItem(scope, id, addresses) {
  if (!addresses.length) return [];
  const noted = terminals().some((t) => addresses.includes(t.address) && t.labels?.[`jm.note.${scope}`]);
  return [[noted ? `Edit the note on this ${scope}…` : `Note on this ${scope}…`, "note", { scope, [scope]: id }]];
}

// The terminals of the panes of the tabs `tabs`.
function tabTerminals(tabs) {
  return panes()
    .filter((pane) => tabs.includes(pane.tab) && pane.terminal)
    .map((pane) => pane.terminal);
}

// A space command: the alias run in a new tab of the space, from its folder.
function spaceCommand(label, alias, space, folder) {
  return [label, "space-command", { space, folder, argv: ["/bin/zsh", "-ic", `${alias}; exec zsh -i`] }];
}

// Quotes a word for the shell.
function quote(word) {
  return `'${word.replaceAll("'", "'\\''")}'`;
}

// Asks in Herdr's dialog before deleting the space at `folder`, then runs `space rm --force` in a new tab of it:
// that tab goes with the space, or stays with the error.
function confirmDelete({ space, folder }) {
  const name = folder.split("/").pop();
  openOverlay({
    mod: "confirm",
    kind: "dialog",
    width: 460,
    height: 210,
    props: {
      title: `Delete ${name}?`,
      detail:
        "Ends its terminals, busy agents too, removes its worktrees, losing uncommitted changes (branches are kept), " +
        "archives it to .archive/ and closes this Herdr space. Its tickets are left as they are.",
      command: {
        name: "tab.new",
        args: {
          space,
          folder,
          name: "delete",
          argv: ["/bin/zsh", "-ic", `nailgun space rm --force --space ${quote(folder)}; exec zsh -i`],
        },
      },
    },
  });
}

// "Open …" items for tickets with a link, their title after the key.
function ticketItems(tickets) {
  return tickets
    .filter((t) => t.url)
    .map((t) => [`${t.key}  ${t.title ?? ""}`.trim(), "open-url", { url: t.url }, "ticket"]);
}

function items(p, home) {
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
      const tab = panes().find((pane) => pane.pane === tg.pane)?.tab;
      const inTab = Boolean(tab);
      return [
        ...(inTab
          ? [
              ["Split right", "pane.split", { direction: "right", pane: tg.pane }],
              ["Split down", "pane.split", { direction: "down", pane: tg.pane }],
              ["Zoom", "pane.zoom", { pane: tg.pane }],
            ]
          : []),
        ...(term?.selection ? [["Open file", "jm-open-file", { terminal: term.address }]] : []),
        // The shell logs a terminal's output to the file of its `jm.log` label (`_herdr_log`).
        ...(term?.labels?.["jm.log"]
          ? [
              [
                "Open output log",
                "tab.new",
                { name: `log ${term.name || term.address}`, argv: ["less", "-i", "+G", term.labels["jm.log"]] },
              ],
            ]
          : []),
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
        ...(inTab && term
          ? [...noteItem("pane", tg.pane, [term.address]), ...noteItem("tab", tab, tabTerminals([tab]))]
          : []),
        ...(inTab ? [["Close pane", "pane.close", { pane: tg.pane }]] : []),
      ];
    }
    case "tab":
      return [
        ["Rename", "tab.rename", { id: tg.id }],
        ["New tab", "tab.new", { space: tg.space }],
        ...noteItem("tab", tg.id, tabTerminals([tg.id])),
        ["Close", "tab.close", { id: tg.id }],
      ];
    case "repo": {
      return [
        ...(tg.prs ?? []).map((pr) => [`#${pr.number}  ${pr.title}`.trim(), "open-url", { url: pr.url }, pr.state]),
        ...ticketItems(tg.tickets ?? []),
        ...(!tg.prs?.length && !tg.tickets?.length ? [["No pull request or ticket", "none", {}]] : []),
        ...(tg.pane ? [["Go to its pane", "focus-pane", tg.pane]] : []),
        ["New tab here", "tab.new", { space: tg.space, folder: tg.folder, name: tg.tabName }],
        ["Copy path", "copy-path", { path: tg.folder }],
        ["Reveal in Finder", "reveal", { path: tg.folder }],
      ];
    }
    case "note":
      return [
        ["Edit the note…", "note", tg],
        ["Delete the note", "note-delete", tg],
        ["Delete notes…", "notes-delete", {}],
      ];
    case "space":
      return [
        ["Rename", "space.rename", { id: tg.id }],
        ...(home
          ? [spaceCommand("Add repo", "msa", tg.id, home.path), spaceCommand("Start agent", "msg", tg.id, home.path)]
          : []),
        ...noteItem("space", tg.id, tabTerminals((spaces().find((s) => s.id === tg.id)?.tabs ?? []).map((t) => t.id))),
        ["Close", "space.close", { id: tg.id }],
        ...(home ? [["Delete space (space rm)", "space-delete", { space: tg.id, folder: home.path }]] : []),
        ...(home ? ticketItems(home.tasks) : []),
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
  const name =
    command.endsWith(".close") || command === "space-delete"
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

    this.handle = cx.focus_handle();
    this.handle.focus();
    const p = props();
    const space = p?.tab === "space" && spaces().find((s) => s.id === p.target?.id);
    const folder = space && place(space);
    if (folder)
      cx.spawn(async (cx) => {
        this.home = await spaceAt(space.folder ?? folder, space.machine).catch(() => null);
        cx.notify();
      });
  }

  choose(i, cx) {
    const it = items(props(), this.home)[i];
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
    } else if (it[1] === "note-delete") {
      openOverlay({
        mod: "jm-note",
        props: { ...it[2], delete: true },
        kind: "popup",
        at: "top",
        offset: 40,
        width: 640,
        height: 0.7,
      });
    } else if (it[1] === "notes-delete") {
      openOverlay({ mod: "jm-notes", kind: "popup", at: "top", offset: 40, width: 760, height: 0.7 });
    } else if (it[1] === "note") {
      openOverlay({ mod: "jm-note", props: it[2], kind: "popup", at: "top", offset: 40, width: 640, height: 0.7 });
    } else if (it[1] === "jm-space-create") run("mod.open", { name: "jm-space-create" });
    else if (it[1] === "space-command") run("tab.new", it[2]);
    else if (it[1] === "space-delete") confirmDelete(it[2]);
    else run(it[1], it[2]);
  }

  render(cx) {
    const t = theme();
    const list = items(props(), this.home);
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
                  (it[3] === "ticket" && list[i - 1][3] !== "ticket") ||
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
                .child(
                  svg(it[3] === "ticket" ? "mods/workspace-chrome/file-text.svg" : menuIcon(it[1]))
                    .size(14)
                    .flex_none()
                    .text_color(t.muted),
                )
                .child(div().flex_1().min_w(0).truncate().child(it[0]))
                .child(
                  div()
                    .flex_none()
                    .text_size(11)
                    .text_color(t.dim)
                    .child(it[3] ?? shortcut(it[1], it[2])),
                ),
            ),
        ),
      );
  }
}
