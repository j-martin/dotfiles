// Workspace spaces: stable colored avatars, grouped by machine when more than one is known. After a space's name, for
// one standing for a space of ~/src/spaces (`space which` on its folder), its ticket and repo count. Agent state lives
// in the agents list, not here. Click to switch, right-click for its menu (jm-menu, with the space commands), drag to
// reorder. jm: shows each space's ctrl+N number after its name. Under the shown space, a tree of its repos (space.yaml,
// see ./repos.js), each with how many of the space's panes are in it: a click focuses the first, or, for a repo without
// a pane, opens a new tab of the space in it (named repo/branch/#PR); a right-click opens its menu (jm-menu: its pull requests, its pane, a new
// tab, its path), its pull requests and tickets from space.yaml (see ./repos.js). Its cmd+shift+N number (keys.json's
// `jm-spaces.N` goes to the Nth repo as a click does), then its first pull request's number, follow its name. Under
// each repo (and first, directly under the space, for the panes in it but in none of its repos, e.g. at its root, with
// their folder under the space), the tabs of the shown Herdr space with a pane in it and their pane count there (a click shows the tab and
// its first pane in the repo), each followed by those panes, named (its name, else its program's; a shell's last
// command, its `jm.last-command` label, in parentheses) with their folder
// under the repo (a click shows the pane). Last, "Elsewhere": the tabs and panes of the Herdr space whose folder is
// outside the space (its root counting as in it), each pane with its folder: a click on one in another space (`space
// which`, one match) moves its terminal there (`space adopt`, a new tab) and shows it, else shows the pane.
// A space with a note (a terminal's `jm.note.space` label, else a note of one of its tabs or panes, see ./notes.js)
// shows its first words in blue after its name, every note on hover, and a repo row the note of a pane in it (its pane note, else its tab note); a click on a
// note shows it (jm-note) and a right-click offers to edit or delete it (jm-menu).

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, ScrollHandle } from "gpui-base";
import {
  spaces,
  machines,
  panes,
  run,
  openOverlay,
  exec,
  hc,
  theme,
  shared,
  setShared,
  window,
  layout,
  nextCommand,
  terminals,
  notify,
  home as homeFolder,
} from "herdr";
import {
  LAST_COMMAND,
  elsewhere,
  outsideRepos,
  paneLabel,
  panesIn,
  relativeFolder,
  shortPath,
  spaceRepos,
  tabName,
  tabsIn,
  withFolders,
} from "./repos.js";
import { NOTE_BLUE, blocksShort, blocksText, noteBlocks, notesOf, shortNote } from "./notes.js";

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

// The sidebar's rail goes by its width, not a flag: dragging its edge narrows it too.
const narrow = () => (find(layout(), "sidebar")?.size?.px ?? Infinity) < 160;

const ROW_HEIGHT = 30;
const RAIL_CELL = 32;
// A space's name and its tail never shrink below this, so a short one ("api")
// stays readable instead of turning into an ellipsis next to a long tail.
const SIDE_MIN = 48;
// What a space's note keeps of the row when its name is long.
const NOTE_MIN = 44;
const railCell = (el) => h_flex().flex_none().justify_center().child(el);
// How often a space's ticket and repos are read again.
const FALLBACK = 60000;
// What a stored color name looks like on an avatar (the same in every mod
// that draws space avatars): one strong color per hue, light and dark alike.
const MARK = {
  ansi6: "#22a99a",
  ansi3: "#e3814f",
  ansi4: "#5b8def",
  ansi5: "#8b7cf6",
  ansi2: "#3fae6a",
  ansi1: "#d9649a",
};

// A space speaks up only when something in it needs you.
export function glyph(status) {
  return status === "blocked" || status === "done" ? "●" : "·";
}

export function tone(t, status) {
  return t[status] ?? t.unknown;
}

// Herdr runs programs without ~/bin on PATH: a shell adds it, then runs `nailgun space` (macOS), else `minigun space`.
const SPACE_SCRIPT =
  'PATH="$HOME/bin:$PATH"; if command -v nailgun > /dev/null 2>&1; then exec nailgun space "$@"; fi; exec minigun space "$@"';

// Runs `space <args>` on this machine; returns its output, throws its error.
const spaceCommand = async (args) => {
  const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", ...args], { timeout: 10000 });
  if (r.code !== 0) throw new Error(`space ${args.join(" ")}: ${r.stderr.trim()}`);
  return r.stdout;
};

export default class Spaces extends View {
  init(_props, cx) {
    this.homes = {}; // folder -> { ticket, repos } of the space it stands for, null: none
    this.homesAt = {}; // folder -> when it was last read
    // Spaces made while this runs wait (at most a moment) for their space, so their tail shows at once.
    this.shown = new Set(spaces().map((s) => s.id));
    this.born = {};
    this.pressed = null;
    this.over = null;
    this.scroll = ScrollHandle.new(); // the list's position: the active space is brought into view through it
    this.activeAt = -1; // the active space's place among the list's children (headers and rows), -1 when not drawn
    this.machines = [];
    try {
      this.reconnecting = JSON.parse(localStorage.getItem("machines.reconnecting") ?? "{}");
      if (!this.reconnecting || typeof this.reconnecting !== "object" || Array.isArray(this.reconnecting))
        this.reconnecting = {};
      for (const state of Object.values(this.reconnecting)) state.busy = false;
    } catch {
      this.reconnecting = {};
    }
    try {
      this.folded = new Set(JSON.parse(localStorage.getItem("machines.folded") ?? "[]"));
    } catch {
      this.folded = new Set();
    }
    this.refreshMachines(cx);
    cx.timer.every(15000, (cx) => this.refreshMachines(cx));
    cx.timer.every(250, (cx) => this.checkNew(cx));
    cx.spawn(async (cx) => {
      for (;;) {
        this.openNthRepo(await nextCommand());
        cx.notify();
      }
    });
  }

  checkNew(cx) {
    const now = Date.now();
    const sp = spaces();
    for (const s of sp) if (!this.shown.has(s.id)) this.born[s.id] ??= now;
    for (const s of sp) {
      if (!s.machine && s.folder && now - (this.homesAt[s.folder] ?? 0) > FALLBACK) this.readHome(s.folder, cx);
    }
    if (sp.some((s) => !this.shown.has(s.id)) || this.orderingDue(now)) cx.notify();
  }

  refreshMachines(cx) {
    cx.spawn(async (cx) => {
      try {
        const r = await hc(["machine", "ls", "--json"]);
        if (r.code === 0) this.machines = (JSON.parse(r.stdout).machines ?? []).filter((m) => !m.temporary);
      } catch {}
      cx.notify();
    });
  }

  rebuilt(machine) {
    return machine?.state === "unreachable" && /^a different core answers there \("[^"]+"\)$/.test(machine.why ?? "");
  }

  reconnect(machine, cx) {
    const name = machine.name;
    if (this.reconnecting[name]?.busy) return;
    const state = (this.reconnecting[name] ??= { machine, removed: false });
    state.busy = true;
    state.error = null;
    localStorage.setItem("machines.reconnecting", JSON.stringify(this.reconnecting));
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        const ask = async (args) => {
          const r = await hc([...args, "--json"]);
          if (r.code !== 0) {
            let error;
            try {
              error = JSON.parse(r.stdout || r.stderr).error?.message;
            } catch {}
            throw new Error(error || r.stderr || r.stdout || "Couldn't connect.");
          }
        };
        if (!state.removed) {
          await ask(["machine", "rm", name]);
          state.removed = true;
          localStorage.setItem("machines.reconnecting", JSON.stringify(this.reconnecting));
        }
        const args = ["machine", "add"];
        if (machine.via) args.push("--via", machine.target);
        else args.push(machine.target);
        args.push("--name", name);
        if (machine.session) args.push("--session", machine.session);
        if (machine.temporary) args.push("--temp");
        await ask(args);
        this.folded.delete(name);
        localStorage.setItem("machines.folded", JSON.stringify([...this.folded]));
        delete this.reconnecting[name];
      } catch (e) {
        state.error = String(e.message ?? e);
        state.busy = false;
      }
      localStorage.setItem("machines.reconnecting", JSON.stringify(this.reconnecting));
      this.refreshMachines(cx);
      cx.notify();
    });
  }

  // The space of ~/src/spaces holding a folder (nailgun on macOS, else minigun): its ticket, repo count and repos.
  readHome(folder, cx) {
    this.homesAt[folder] = Date.now();
    cx.spawn(async (cx) => {
      let home = null;
      try {
        const r = await exec("sh", ["-c", SPACE_SCRIPT, "space", "which", "--json", "--no-home-root", folder], {
          timeout: 5000,
        });
        if (r.code === 0) {
          const found = JSON.parse(r.stdout);
          const match = found.length === 1 ? found[0] : null;
          const repos = match?.space.config.repos ?? [];
          home = match
            ? {
                ticket: match.space.ticket ?? null,
                repos: repos.length,
                path: match.space.path,
                list: spaceRepos(match.space.path, repos, match.space.config.prs ?? [], match.space.config.tasks ?? []),
              }
            : null;
        }
      } catch {
        // no space command: no space shown
      }
      if (JSON.stringify(home) !== JSON.stringify(this.homes[folder])) {
        this.homes[folder] = home;
        cx.notify();
      }
    });
  }

  menu(w) {
    // A popup is as tall as its items; height is only the most.
    openOverlay({
      mod: "jm-menu",
      kind: "popup",
      width: 220,
      height: 320,
      props: { tab: "space", target: { id: w.id } },
    });
  }

  orderingDue(now) {
    return (
      this.ordering &&
      now - this.ordering.at >= 1000 &&
      this.ordering.machines.every((name) => machines().some((m) => m.name === name && m.layout === "ready"))
    );
  }

  // Spaces in order, each with the space it stands for.
  ordered() {
    const sp = spaces();
    const ready = (w) =>
      this.shown.has(w.id) ||
      !w.folder ||
      w.folder in this.homes ||
      Date.now() - (this.born[w.id] ??= Date.now()) > 1500;
    for (const w of sp) if (!this.shown.has(w.id) && ready(w)) this.shown.add(w.id);
    const out = sp.map((w, i) => ({ w, i, home: (w.folder && this.homes[w.folder]) || null }));
    // Simulate the batch so later indexes include earlier moves. An attempted
    // write can lose a sync conflict: allow the echo to settle before retrying.
    const order = sp.map((w) => w.id);
    const target = out.map((r) => r.w.id);
    const key = JSON.stringify([order, target, machines()]);
    if (order.every((id, i) => id === target[i])) {
      this.ordering = null;
    } else if (this.ordering?.key !== key || this.orderingDue(Date.now())) {
      const moved = new Set();
      this.ordering = { key, at: Date.now(), machines: [] };
      for (let i = 0; i < out.length; i++) {
        const from = order.indexOf(out[i].w.id);
        if (from === i) continue;
        run("space.move", { id: out[i].w.id, index: i + 1 });
        moved.add(out[i].w.machine ?? null);
        order.splice(i, 0, order.splice(from, 1)[0]);
      }
      this.ordering.machines = [...moved];
    }
    return out.filter((r) => this.shown.has(r.w.id));
  }

  // The rows, under a header per machine once one isn't this computer.
  grouped(t, collapsed) {
    const rows = this.ordered();
    const draw = (r) => (collapsed ? this.compact(r, t) : this.row(r, t));
    this.notes = notesOf(terminals(), panes(), spaces());
    const expand = (r) => [draw(r), ...(collapsed ? [] : this.repoRows(r, t))];
    // How many children the spaces before the active one take, or -1 when none of them is.
    const activeIn = (list) => {
      const at = list.findIndex((r) => r.w.active);
      return at < 0 ? -1 : list.slice(0, at).reduce((n, r) => n + expand(r).length, 0);
    };
    // Where the active space's row lands among the children this returns: the list scrolls by its direct
    // children, and machine headers, login notes and loading rows count too.
    this.activeAt = -1;
    let before = 0;
    const remote = [
      ...new Set([
        ...rows.map((r) => r.w.machine).filter(Boolean),
        ...this.machines.map((m) => m.name),
        ...Object.keys(this.reconnecting),
      ]),
    ].sort();
    const loading = (m) => {
      const layout = machines().find((k) => k.name === m)?.layout;
      return (
        layout === "loading" ||
        (!layout && this.machines.some((k) => k.name === m && k.state === "connected")) ||
        spaces().some((s) => (s.machine ?? null) === m && !this.shown.has(s.id))
      );
    };
    const loadingRow = (m) =>
      h_flex()
        .id(`machine-loading-${m ?? "local"}`)
        .h(28)
        .flex_none()
        .px(collapsed ? 0 : 8)
        .items_center()
        .when(collapsed, (el) => el.justify_center())
        .text_size(12)
        .text_color(t.dim)
        .child(collapsed ? "…" : "Loading…");
    if (!remote.length) {
      if (loading(null) && !rows.length) return [loadingRow(null)];
      this.activeAt = activeIn(rows);
      return rows.flatMap(expand);
    }
    const machineNames = [null, ...remote];
    return machineNames.flatMap((m) => {
      const mine = rows.filter((r) => (r.w.machine ?? null) === m);
      const repair = this.reconnecting[m];
      const machine = this.machines.find((k) => k.name === m) ?? repair?.machine;
      const connected = !m || machine?.state === "connected";
      const rebuilt = this.rebuilt(machine) || !!repair;
      const login = machine?.state === "needs_login" ? `hc machine login ${m}` : null;
      const folded = this.folded.has(m);
      const icon = svg(`mods/workspace-chrome/${m ? "server" : "monitor"}.svg`)
        .size(13)
        .flex_none();
      const badge = div()
        .absolute()
        .right(-3)
        .bottom(-2)
        .size(6)
        .rounded(3)
        .border_1()
        .border_color(t.chrome)
        .bg(connected ? t.ansi2 : t.dim);
      const head = h_flex()
        .id(`machine-${m ?? "local"}`)
        .h(26)
        .flex_none()
        .px(collapsed ? 0 : 8)
        .gap(7)
        .items_center()
        .text_size(11)
        .text_color(t.dim)
        .when(collapsed, (el) =>
          el
            .mt(4)
            .w(RAIL_CELL)
            .justify_center()
            .rounded(6)
            .tooltip(
              login
                ? `${m} needs a login: run ${login}. Click for Copy.`
                : m
                  ? `${m} · ${connected ? "connected" : (machine?.state ?? "asleep").replace(/_/g, " ")}`
                  : "This computer",
            ),
        )
        .cursor_pointer()
        .hover((s) => s.bg(t.hover))
        .on_click((_e, cx) => {
          if (collapsed && login) {
            run("app.settings", { section: "machines" });
            return;
          }
          folded ? this.folded.delete(m) : this.folded.add(m);
          localStorage.setItem("machines.folded", JSON.stringify([...this.folded]));
          cx.notify();
        })
        .when(machine?.keeps_running_after_logout === false, (el) =>
          el.child(
            div()
              .id(`machine-logout-${m}`)
              .flex_none()
              .text_color(t.blocked)
              .tooltip("Agents stop when you disconnect. Click for the fix.")
              .on_click((_e, cx) => {
                cx.stop_propagation();
                openOverlay({ mod: "machine-add", kind: "dialog", width: 560 });
              })
              .child("⚠"),
          ),
        )
        .when(!collapsed, (el) => el.child(icon))
        .when(collapsed, (el) =>
          el.child(
            div()
              .relative()
              .flex_none()
              .child(icon)
              .when(Boolean(m), (el) => el.child(badge)),
          ),
        )
        .when(!collapsed, (el) =>
          el
            .child(
              div()
                .flex_1()
                .truncate()
                .child(m ?? "This computer"),
            )
            .when(!connected && !rebuilt && !login, (el) =>
              el.child(
                div()
                  .flex_none()
                  .child((machine?.state ?? "asleep").replace(/_/g, " ")),
              ),
            )
            .when(rebuilt, (el) =>
              el.child(
                h_flex()
                  .flex_none()
                  .gap(3)
                  .items_center()
                  .child(
                    div()
                      .max_w(140)
                      .truncate()
                      .child(repair?.error || "rebuilt ·"),
                  )
                  .child(
                    div()
                      .id(`machine-connect-${m}`)
                      .text_color(repair?.error ? t.blocked : t.muted)
                      .hover((s) => s.text_color(t.foreground))
                      .tooltip(
                        repair?.error || "This machine was rebuilt or replaced. Click to connect to the new one.",
                      )
                      .on_click((_e, cx) => {
                        cx.stop_propagation();
                        this.reconnect(machine, cx);
                      })
                      .child(repair?.busy ? "Connecting…" : "Connect"),
                  ),
              ),
            )
            .when(connected, (el) =>
              el.child(
                div()
                  .id(`machine-add-${m ?? "local"}`)
                  .flex_none()
                  .px(4)
                  .rounded(4)
                  .hover((s) => s.bg(t.hover).text_color(t.foreground))
                  .on_click((_e, cx) => {
                    cx.stop_propagation();
                    run("space.new", { machine: m ?? "" });
                  })
                  .child("+"),
              ),
            )
            .child(
              div()
                .size(6)
                .rounded(3)
                .flex_none()
                .bg(connected ? t.ansi2 : t.dim),
            )
            .child(
              svg(`mods/workspace-chrome/chevron-${folded ? "right" : "down"}.svg`)
                .size(11)
                .flex_none(),
            ),
        );
      const empty = h_flex()
        .id(`machine-new-${m ?? "local"}`)
        .h(28)
        .flex_none()
        .px(collapsed ? 0 : 8)
        .gap(7)
        .items_center()
        .rounded(7)
        .text_size(12)
        .text_color(t.dim)
        .hover((s) => s.bg(t.hover).text_color(t.foreground))
        .on_click(() => run("space.new", { machine: m ?? "" }))
        .when(collapsed, (el) =>
          el
            .w(RAIL_CELL)
            .rounded(6)
            .justify_center()
            .tooltip(`New space on ${m ?? "this computer"}`)
            .child(
              h_flex()
                .size(18)
                .rounded(5)
                .border_1()
                .border_color(t.dim)
                .items_center()
                .justify_center()
                .child(svg("mods/workspace-chrome/plus.svg").size(10)),
            ),
        )
        .when(!collapsed, (el) => el.child(svg("mods/workspace-chrome/plus.svg").size(12)).child("New space there"));
      if (!collapsed && rebuilt) {
        before += 1;
        return [head];
      }
      const cell = collapsed ? railCell : (el) => el;
      const guidance =
        !collapsed && login
          ? [
              v_flex()
                .px(8)
                .pb(6)
                .gap(3)
                .flex_none()
                .child(div().text_size(11).text_color(t.blocked).child("needs a login: run"))
                .child(
                  h_flex()
                    .gap(5)
                    .items_center()
                    .child(
                      div().flex_1().min_w(0).truncate().tooltip(login).text_size(11).text_color(t.muted).child(login),
                    )
                    .child(
                      div()
                        .id(`machine-login-copy-${m}`)
                        .flex_none()
                        .px(5)
                        .py(2)
                        .rounded(4)
                        .text_size(11)
                        .text_color(t.foreground)
                        .bg(t.raised)
                        .cursor_pointer()
                        .hover((s) => s.bg(t.hover))
                        .on_click((_e, cx) => {
                          cx.stop_propagation();
                          cx.write_to_clipboard(login);
                          this.copiedLogin = login;
                          cx.notify();
                        })
                        .child(this.copiedLogin === login ? "Copied" : "Copy"),
                    ),
                ),
            ]
          : [];
      const items = [
        cell(head),
        ...guidance,
        ...(folded ? [] : mine.length ? mine.flatMap(expand) : [loading(m) ? loadingRow(m) : cell(empty)]),
      ];
      const first = folded ? -1 : activeIn(mine);
      if (first >= 0) this.activeAt = before + 1 + guidance.length + first;
      before += items.length;
      return items;
    });
  }

  // A repo's menu (jm-menu): its pull requests, its pane, a new tab in it, its path.
  repoMenu(w, repo, pane) {
    openOverlay({
      mod: "jm-menu",
      kind: "popup",
      width: 380,
      height: 360,
      props: {
        tab: "repo",
        target: {
          space: w.id,
          name: repo.name,
          folder: repo.folder,
          tabName: tabName(repo),
          prs: repo.prs,
          tickets: repo.tickets,
          pane: pane ? { tab: pane.tab, pane: pane.pane } : null,
        },
      },
    });
  }

  // The panes of a space in a repo of it.
  panesOf(w, home, repo) {
    return panesIn(repo, this.spacePanes(w));
  }

  // The terminal panes of a space, each with its folder (see withFolders).
  spacePanes(w) {
    const tabs = new Set(w.tabs.map((tab) => tab.id));
    return withFolders(
      panes().filter((p) => tabs.has(p.tab) && p.terminal),
      terminals(),
    );
  }

  // Goes to a repo of a space: its first pane, else a new tab of the space in it (named repo/branch/#PR).
  openRepo(w, repo, inside) {
    const first = inside[0];
    if (first) {
      run("tab.select", { id: first.tab });
      run("pane.focus", { pane: first.pane });
    } else {
      run("tab.new", { space: w.id, folder: repo.folder, name: tabName(repo) });
    }
  }

  // keys.json's `jm-spaces.N` (cmd+shift+N): the Nth repo of the shown space's tree, as a click on it.
  openNthRepo(command) {
    const n = Number(command);
    if (!Number.isInteger(n) || n < 1) return;
    const w = spaces().find((s) => s.active);
    const home = w?.folder ? this.homes[w.folder] : null;
    const repo = home?.list?.[n - 1];
    if (repo) this.openRepo(w, repo, this.panesOf(w, home, repo));
  }

  // Under the shown space, a tree: first the tabs and panes in the space but in none of its repos (e.g. at its root),
  // then its repos, each with the count of the space's panes in it, then the tabs holding them, each with its panes
  // there; last, under "Elsewhere", the tabs and panes of the Herdr space outside the space.
  repoRows({ w, home }, t) {
    if (!w.active || !home) return [];
    const away = elsewhere(home.path, this.spacePanes(w), w.tabs);
    const list = home.list ?? [];
    const branches = list.length + (away.length ? 1 : 0);
    const loose = this.tabBranches(
      `space-root-${w.id}`,
      t,
      [],
      tabsIn(outsideRepos(home.path, list, this.spacePanes(w)), w.tabs),
      {
        detail: (p) => relativeFolder(p.cwd, home.path),
        open: (p) => this.focusPane(p),
        more: branches > 0,
      },
    );
    const rows = list.flatMap((repo, n) => {
      const inside = this.panesOf(w, home, repo);
      const last = n === branches - 1;
      const head = this.treeRow(`space-repo-${w.id}-${n}`, t, [last ? "\u2514" : "\u251c"])
        .on_click(() => this.openRepo(w, repo, inside))
        .on_mouse_down("right", () => this.repoMenu(w, repo, inside[0]))
        .child(
          div()
            .flex_1()
            .min_w(0)
            .truncate()
            .text_color(inside.length ? t.foreground : t.muted)
            .child(repo.name),
        )
        .when(Boolean(this.repoNote(inside)), (el) => el.child(this.repoNoteText(this.repoNote(inside))))
        .when(n < 9, (el) =>
          el.child(
            div()
              .flex_none()
              .text_size(11)
              .text_color(t.dim)
              .child(String(n + 1)),
          ),
        )
        .when(repo.prs.length > 0, (el) =>
          el.child(div().flex_none().text_size(11).text_color(t.dim).child(`#${repo.prs[0].number}`)),
        )
        .child(
          div()
            .flex_none()
            .text_size(11)
            .text_color(inside.length ? t.accent : t.dim)
            .child(inside.length ? `\u25cf ${inside.length}` : "+ tab"),
        );
      return [
        head,
        ...this.tabBranches(`space-repo-${w.id}-${n}`, t, [last ? " " : "\u2502"], tabsIn(inside, w.tabs), {
          detail: (p) => relativeFolder(p.cwd, repo.folder),
          open: (p) => this.focusPane(p),
        }),
      ];
    });
    if (!away.length) return [...loose, ...rows];
    const group = this.treeRow(`space-elsewhere-${w.id}`, t, ["\u2514"])
      .text_color(t.dim)
      .tooltip("Panes of this Herdr space outside the space: a click on one moves it to its space, else shows it")
      .child(div().flex_1().min_w(0).truncate().child("Elsewhere"))
      .child(div().flex_none().text_size(11).child(String(away.length)));
    const awayPanes = away.map(({ pane }) => pane);
    return [
      ...loose,
      ...rows,
      group,
      ...this.tabBranches(`space-elsewhere-${w.id}`, t, [" "], tabsIn(awayPanes, w.tabs), {
        detail: (p) => shortPath(p.cwd, homeFolder()),
        open: (p, cx) => this.goElsewhere(p, home.path, cx),
      }),
    ];
  }

  // The tabs `held` under a branch of the tree (after the lines `prefix`), each followed by its panes there: a tab's row
  // shows its pane count and a click shows its first pane; a pane's row shows its name and `detail` (dim, the full
  // folder on hover) and a click runs `open`. `more`: branches follow the last tab, so it does not close the tree.
  tabBranches(id, t, prefix, held, { detail, open, more = false }) {
    const commands = new Map(terminals().map((term) => [term.address, term.labels?.[LAST_COMMAND] ?? ""]));
    return held.flatMap(({ tab, panes: there }, k) => {
      const lastTab = k === held.length - 1 && !more;
      return [
        this.treeRow(`${id}-tab-${tab.id}`, t, [...prefix, lastTab ? "\u2514" : "\u251c"])
          .h(20)
          .text_size(11.5)
          .on_click(() => this.focusPane(there[0]))
          .child(
            div()
              .flex_1()
              .min_w(0)
              .truncate()
              .text_color(tab.active ? t.foreground : t.muted)
              .child(tab.name),
          )
          .child(div().flex_none().text_size(11).text_color(t.dim).child(`\u25cf ${there.length}`)),
        ...there.map((pane, j) =>
          this.treeRow(`${id}-pane-${pane.pane}`, t, [
            ...prefix,
            lastTab ? " " : "\u2502",
            j === there.length - 1 ? "\u2514" : "\u251c",
          ])
            .h(20)
            .text_size(11)
            .tooltip(pane.cwd)
            .on_click((_e, cx) => open(pane, cx))
            .child(
              div()
                .flex_initial()
                .min_w(0)
                .truncate()
                .text_color(pane.focused ? t.foreground : t.muted)
                .child(paneLabel(pane, commands.get(pane.terminal))),
            )
            .child(div().flex_1().min_w(0).truncate().text_color(t.dim).child(detail(pane))),
        ),
      ];
    });
  }

  // A row of the repo tree, after its tree lines `lines` (one per level, the last its own branch).
  treeRow(id, t, lines) {
    return h_flex()
      .id(id)
      .h(24)
      .flex_none()
      .pl(18)
      .pr(8)
      .gap(6)
      .items_center()
      .rounded(6)
      .text_size(12)
      .cursor_pointer()
      .hover((s) => s.bg(t.hover))
      .children(lines.map((line, k) => div().flex_none().w(8).text_color(t.dim).child(line)));
  }

  // Shows a pane: its tab, then the pane.
  focusPane(pane) {
    run("tab.select", { id: pane.tab });
    run("pane.focus", { pane: pane.pane });
  }

  // Goes to where a pane outside the space belongs: in another space (`space which`, exactly one), its terminal moves
  // there with `space adopt` and shows; in none (or the shown one, at `spacePath`), the pane shows.
  goElsewhere(pane, spacePath, cx) {
    cx.spawn(async (cx) => {
      try {
        const found = JSON.parse(await spaceCommand(["which", "--json", "--no-home-root", pane.cwd]));
        const there = found.length === 1 ? found[0].space.path : null;
        if (!there || there === spacePath) {
          this.focusPane(pane);
          return;
        }
        await spaceCommand(["adopt", there, pane.terminal, "--name="]);
        // Herdr shows the terminal's new pane a moment after `space adopt` labels it.
        for (let i = 0; i < 30; i++) {
          const moved = panes().find((p) => p.terminal === pane.terminal && p.tab !== pane.tab);
          const space = moved && spaces().find((s) => s.tabs.some((tab) => tab.id === moved.tab));
          if (space) {
            run("space.select", { id: space.id });
            this.focusPane(moved);
            return;
          }
          await cx.sleep(100);
        }
      } catch (e) {
        notify({ title: "Spaces", body: e instanceof Error ? e.message : String(e), level: "error" });
      }
    });
  }

  // After the name, the space's ticket and repo count: "PLT-1234 \u00b7 3 repos".
  spaceTail(home, t) {
    const repos = `${home.repos} repo${home.repos === 1 ? "" : "s"}`;
    const text = [home.ticket, repos].filter(Boolean).join(" \u00b7 ");
    return h_flex()
      .flex_auto()
      .min_w(SIDE_MIN)
      .justify_end()
      .items_center()
      .text_size(11.5)
      .text_color(t.dim)
      .child(div().min_w(0).truncate().child(text));
  }

  row({ w, i, home }, t) {
    const on = w.active;
    const fromIndex = this.pressed === null ? -1 : spaces().findIndex((s) => s.id === this.pressed);
    const colors = shared("space.colors") ?? {};
    const color = colors[w.id] ?? "ansi6";
    const fill = color.startsWith("#") ? color : (MARK[color] ?? t[color]);
    return v_flex()
      .relative()
      .id(`space-${w.id}`)
      .px(8)
      .h(ROW_HEIGHT)
      .flex_none()
      .justify_center()
      .rounded(8)
      .when(on, (el) => el.bg(t.selected))
      .when(!on, (el) => el.hover((s) => s.bg(t.hover)))
      .when(this.pressed === w.id && this.over !== w.id, (el) => el.opacity(0.5))
      .when(this.pressed !== null && this.over === w.id && this.pressed !== w.id, (el) =>
        el.child(
          div()
            .absolute()
            .left(0)
            .right(0)
            .h(2)
            .bg(t.accent)
            .when(fromIndex < i, (line) => line.bottom(0))
            .when(fromIndex > i, (line) => line.top(0)),
        ),
      )
      .on_mouse_down("left", () => {
        this.pressed = w.id;
        this.over = w.id;
      })
      .on_mouse_move((_e, cx) => {
        const source = spaces().find((s) => s.id === this.pressed);
        const over = source && (source.machine ?? null) === (w.machine ?? null) ? w.id : null;
        if (this.pressed !== null && this.over !== over) {
          this.over = over;
          cx.notify();
        }
      })
      .on_mouse_up("left", (_e, cx) => {
        const from = this.pressed;
        const over = this.over;
        this.pressed = null;
        this.over = null;
        if (from !== null && over === w.id && from !== w.id) {
          const index = spaces().findIndex((s) => s.id === w.id);
          if (index !== -1) run("space.move", { id: from, index: index + 1 });
        } else if (from === w.id) run("space.select", { id: w.id });
        cx.notify();
      })
      .on_mouse_down("right", () => this.menu(w))
      .child(
        h_flex()
          .gap(9)
          .items_center()
          .child(
            h_flex()
              .size(18)
              .flex_none()
              .rounded(5)
              .bg(fill)
              .items_center()
              .justify_center()
              .text_size(10.5)
              .font_bold()
              .text_color("#ffffff")
              .child([...w.name][0]?.toUpperCase() ?? "?"),
          )
          .child(div().flex_initial().min_w(SIDE_MIN).truncate().text_color(t.foreground).child(w.name))
          .when(this.spaceBlocks(w.id).length > 0, (el) => el.child(this.blocksNote(this.spaceBlocks(w.id))))
          // Its ctrl+N shortcut (space.select:N goes by this order).
          .when(i < 9, (el) =>
            el.child(
              div()
                .flex_none()
                .text_size(11)
                .text_color(t.dim)
                .child(String(i + 1)),
            ),
          )
          .child(home ? this.spaceTail(home, t) : div().flex_1()),
      );
  }

  // The note of the panes `inside` a repo: the first pane note, else the first tab note, as [scope, id, note], or null.
  repoNote(inside) {
    for (const scope of ["pane", "tab"]) {
      const pane = inside.find((p) => this.notes?.[scope].has(p[scope]));
      if (pane) {
        return [scope, pane[scope], this.notes[scope].get(pane[scope])];
      }
    }
    return null;
  }

  // The notes of the space `id` (its own, else its tabs' and panes', see ./notes.js), in blocks.
  spaceBlocks(id) {
    return this.notes ? noteBlocks(this.notes, "space", id, panes(), spaces()) : [];
  }

  // The notes `blocks`: the first one's first words in blue, "+N" for the others, every note on hover; a right-click
  // offers to edit or delete the first one (jm-menu).
  blocksNote(blocks) {
    const [first] = blocks;
    return this.noteText(first.scope, first.id, blocksShort(blocks), blocksText(blocks));
  }

  // The repo note `note` on `scope` `id` (see repoNote).
  repoNoteText([scope, id, note]) {
    const own = noteBlocks(this.notes, scope, id, panes(), spaces()).filter((b) => b.scope === scope && b.id === id);
    return this.noteText(scope, id, shortNote(note), blocksText(own));
  }

  // `text` in blue, `tip` on hover; a click shows the note on `scope` `id` (jm-note), a right-click offers to edit or delete the note on `scope` `id` (jm-menu).
  noteText(scope, id, text, tip) {
    return div()
      .id(`${scope}-note-${id}`)
      .flex_initial()
      .min_w(NOTE_MIN)
      .truncate()
      .text_color(NOTE_BLUE)
      .tooltip(tip)
      .child(text)
      .on_mouse_down("left", (_e, cx) => {
        cx.stop_propagation();
        openOverlay({
          mod: "jm-note",
          props: { scope, [scope]: id },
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
          props: { tab: "note", target: { scope, [scope]: id } },
        });
      });
  }

  compact({ w, i }, t) {
    return railCell(
      h_flex()
        .id(`space-${w.id}`)
        .relative()
        .w(RAIL_CELL)
        .h(26)
        .rounded(6)
        .justify_center()
        .items_center()
        .when(w.active, (el) => el.bg(t.selected))
        .when(!w.active, (el) => el.hover((s) => s.bg(t.hover)))
        .on_click(() => run("space.select", { id: w.id }))
        .child(
          div()
            .text_color(w.active ? t.foreground : t.muted)
            .child(String(i + 1)),
        )
        .child(div().absolute().right(5).text_color(tone(t, w.status)).child(glyph(w.status))),
    );
  }

  render() {
    const t = theme();
    const collapsed = narrow();
    const palette = ["ansi6", "ansi3", "ansi4", "ansi5", "ansi2", "ansi1"];
    const sp = spaces();
    const ids = new Set(sp.map((p) => p.id));
    const kept = Object.fromEntries(Object.entries(shared("space.colors") ?? {}).filter(([id]) => ids.has(id)));
    let changed = Object.keys(kept).length !== Object.keys(shared("space.colors") ?? {}).length;
    for (const p of sp) {
      if (kept[p.id] || p.name === "~") continue;
      const uses = (c) => Object.values(kept).filter((v) => v === c).length;
      kept[p.id] = palette.reduce((best, c) => (uses(c) < uses(best) ? c : best));
      changed = true;
    }
    if (changed) setShared("space.colors", kept);
    const list = this.grouped(t, collapsed);
    // Bring the active space into view when it, or its place in the list, changes; a row already in view stays put.
    const active = sp.find((p) => p.active)?.id;
    if (active !== this.revealed || this.activeAt !== this.revealedAt) {
      this.revealed = active;
      this.revealedAt = this.activeAt;
      if (this.activeAt >= 0) this.scroll.scroll_to_item(this.activeAt);
    }
    return v_flex()
      .size_full()
      .min_h(0)
      .bg(t.chrome)
      .text_size(13)
      .child(
        h_flex()
          .h(31)
          .pl(16)
          .pr(10)
          .items_center()
          .justify_between()
          .text_size(11.5)
          .text_color(t.dim)
          .when(collapsed, (el) => el.pl(0).pr(0).justify_center())
          .when(!collapsed, (el) => el.child("Spaces"))
          .child(
            div()
              .id("space-new")
              .size(26)
              .flex_none()
              .flex()
              .items_center()
              .justify_center()
              .rounded(6)
              .hover((s) => s.bg(t.hover).text_color(t.foreground))
              .on_click(() => run("space.new"))
              .child(svg("mods/workspace-chrome/plus.svg").size(14)),
          ),
      )
      .child(
        v_flex()
          .flex_1()
          .min_h(0)
          .px(collapsed ? 0 : 8)
          .pb(14)
          .overflow_y_scrollbar()
          .mode("always")
          .track_scroll(this.scroll)
          // A block above (another mod's) growing, or the window resizing, shrinks this list and can push the active space out.
          .on_size_change((_size, cx) => {
            if (this.activeAt >= 0) {
              this.scroll.scroll_to_item(this.activeAt);
              cx.notify();
            }
          })
          .on_mouse_up("left", (_e, cx) => {
            this.pressed = null;
            cx.notify();
          })
          .children(list),
      );
  }
}
