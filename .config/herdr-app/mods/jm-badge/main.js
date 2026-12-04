// A floating badge over the tab, like iTerm2's: the folder and git branch of the focused pane, in big text.
//   { "id": "main", "type": "block", "content": { "tab": "active", ... },
//     "floating": [ { "id": "badge", "content": { "mod": "jm-badge" }, "edge": "top", "align": "end" } ] }
// It draws nothing when no pane of the shown tab has the keyboard.

import { View, div, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { home, panes, placement, theme } from "herdr";

/**
 * The folder with the home folder as `~`.
 * @param {string} cwd
 */
function folder(cwd) {
  const h = home();
  return cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
}

export default class Badge extends View {
  /**
   * A line of the badge: its icon then its text.
   * @param {string} icon
   * @param {string} text
   * @param {string} color
   * @param {number} size
   */
  line(icon, text, color, size) {
    return h_flex()
      .gap(8)
      .items_center()
      .text_color(color)
      .child(svg(`mods/workspace-chrome/${icon}.svg`).size(size * 0.8).flex_none())
      .child(div().truncate().max_w(560).text_size(size).font_semibold().child(text));
  }

  render() {
    const t = theme();
    const p = panes().find((o) => o.focused);
    if (!p || (!p.cwd && !p.branch)) return div();
    return v_flex()
      .px(12)
      .py(6)
      .gap(2)
      .when(placement()?.edge !== "left", (el) => el.items_end())
      .when(Boolean(p.cwd), (el) => el.child(this.line("folder", folder(p.cwd), t.foreground, 18)))
      .when(Boolean(p.branch), (el) => el.child(this.line("git-branch", p.branch, t.accent, 18)));
  }
}
