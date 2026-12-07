# git's clean filter of jm-main.json (see `_home_git_filters`): drops the zoom look jm-pane saves in the pane frame
# while a tab is zoomed, width 2 in a color with 80 alpha, putting back the normal look, so zooming changes nothing.
walk(
  if type == "object" and (.border | type) == "object" and (.focus | type) == "object"
    and .focus.width == 2 and ((.focus.color // "") | test("^#[0-9a-fA-F]{6}80$"))
  then .border = {width: 1, color: "background"} | .focus = {width: 1, color: "accent"}
  else . end
)
