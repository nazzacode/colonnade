-- load.lua · the patched hypr-glass-tabs plugin (glass-tabs.so in `dir`): frosted tab bar with app logos.
-- The plugin paints; Hyprland's own tab bar still owns the space and the clicks, so it is styled to draw nothing.
-- Built for one exact Hyprland version: it checks the ABI and refuses to load on any other.
return function(dir, icons, o)
  local so = dir .. "/glass-tabs.so"
  local f = io.open(so, "r")
  if not f then return end -- not built: the plain tab bar stays
  f:close()
  hl.plugin.load(so) -- on every parse: Hyprland unloads what the last parse did not ask for
  local g = hl.plugin.glass_tabs
  if not g then return end -- loads after this parse, then Hyprland parses again
  local clear = "rgba(00000000)"
  hl.config({ group = { merge_groups_on_drag = false, merge_groups_on_groupbar = false, merge_floated_into_tiled_on_groupbar = true, groupbar = {
    enabled = true, height = o.tab_height or 31, indicator_height = 1, indicator_gap = 0, gaps_in = 0, gaps_out = 2,
    keep_upper_gap = true, stacked = false, gradients = true, render_titles = false, blur = false, rounding = 0, gradient_rounding = 0,
    col = { active = clear, inactive = clear, locked_active = clear, locked_inactive = clear },
  } } })
  local light = o.light
  if type(light) == "function" then light = light() end
  g.theme(light == true)
  g.icons(icons)
end
