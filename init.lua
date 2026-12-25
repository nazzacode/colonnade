-- colonnade · columns and tabs for Hyprland ≥ 0.56 (Lua config). One call in hyprland.lua, after your own binds:
--
--   require("colonnade").setup({ keys = "SUPER" })
--
-- Pieces, each usable alone: layout.lua (the tiling) · tabs.lua (new windows open as tabs) · mouse.lua (drag borders) ·
-- drawers.lua (floating slots) · icons.lua + glass-tabs/ (tab bar with app logos, needs a plugin). Options: README.
local HERE = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
local part = function(name) return dofile(HERE .. "/" .. name .. ".lua") end
local state_home = (function()
  local x = os.getenv("XDG_STATE_HOME")
  return (x and x ~= "") and x or (os.getenv("HOME") .. "/.local/state")
end)()

local M = {}

M.setup = function(o)
  o = o or {}
  local layout = part("layout")(o.state_dir or (state_home .. "/colonnade"), o.gaps, o.on_outer)
  if o.default ~= false then hl.config({ general = { layout = "lua:colonnade" } }) end

  -- hl.workspace's tiled_layout misreports Lua layouts in 0.56 → ask the config (o.layout_of(ws id) if you mix layouts)
  local here = function(ws)
    return ws ~= nil and ((o.layout_of and o.layout_of(ws.id)) or hl.get_config("general.layout")) == "lua:colonnade"
  end
  local tabs = part("tabs")(layout, here, o)
  local A = {
    layout = layout, focus = tabs.focus, move = tabs.move, send = tabs.send, cycle = tabs.cycle, tab_all = tabs.tab_all,
    mouse = part("mouse")(here),
  }
  -- layout message ("swap l", "preset w", "nudge r 40", "mirror" …); `alt` runs on other layouts and floating windows
  A.msg = function(m, alt)
    return function()
      local w = hl.get_active_window()
      if here(w and w.workspace or hl.get_active_workspace()) and not (w and w.floating) then hl.dispatch(hl.dsp.layout(m))
      elseif alt then hl.dispatch(alt) end
    end
  end

  if o.drawers then
    A.drawers = part("drawers")({ terminal = o.terminal or "foot", tab_move = tabs.move })
    A.move = A.drawers.move -- floating window → next slot, tiled → tabs.move
  end
  if o.glass_tabs then part("glass-tabs/load")(o.glass_tabs == true and (HERE .. "/glass-tabs") or o.glass_tabs, part("icons")(HERE, o), o) end
  if o.keys then part("keys")(A, o.keys) end

  colonnade = A -- global, for your own binds: hl.bind("SUPER + x", colonnade.msg("mirror"))
  return A
end

return M
