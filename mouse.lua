-- mouse.lua · hold a key, drag with a mouse button: the nearest border follows. Needs no compositor patch:
-- stock 0.56 never tells a Lua layout about resizes, so this reads the cursor while the button is down and sends
-- "resize @<window> <dx> <dy> <corner>" to the layout. Floating windows are resized directly.
-- → bind(mod, button): colonnade.mouse("SUPER", "mouse:273")
return function(here)
  local STEP = 16 -- ms
  local d -- the running drag: { w, x, y, corner }
  local sel = function(w) return "address:" .. w.address end

  local under = function(p) -- topmost window at p: the focused one, else floating before tiled
    local hit = function(w) return w and w.at and p.x >= w.at.x and p.x < w.at.x + w.size.x and p.y >= w.at.y and p.y < w.at.y + w.size.y end
    local a = hl.get_active_window()
    if hit(a) then return a end
    local ws, tiled = hl.get_active_workspace(), nil
    for _, w in ipairs(ws and hl.get_workspace_windows(ws.id) or {}) do
      if hit(w) and not w.hidden then if w.floating then return w end; tiled = tiled or w end
    end
    return tiled
  end

  local function step()
    if not d then return end
    local p, w = hl.get_cursor_pos(), hl.get_window(sel(d.w))
    if not (p and w) then d = nil return end
    local dx, dy = p.x - d.x, p.y - d.y
    if dx ~= 0 or dy ~= 0 then
      d.x, d.y = p.x, p.y
      if w.floating then
        local left, top = d.corner & 4 ~= 0, d.corner & 1 ~= 0
        local nw, nh = math.max(80, w.size.x + (left and -dx or dx)), math.max(60, w.size.y + (top and -dy or dy))
        local x, y = left and w.at.x + w.size.x - nw or w.at.x, top and w.at.y + w.size.y - nh or w.at.y
        hl.dispatch(hl.dsp.window.resize({ x = nw, y = nh, window = sel(w) }))
        hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = sel(w) }))
      else
        hl.dispatch(hl.dsp.layout(("resize @%d %.2f %.2f %d"):format(d.id, dx, dy, d.corner)))
      end
    end
    hl.timer(step, { timeout = STEP, type = "oneshot" })
  end

  local start = function()
    local p = hl.get_cursor_pos()
    local w = p and under(p)
    if not w or (w.fullscreen or 0) ~= 0 or not (w.floating or here(w.workspace)) then return end
    -- layout messages go to the focused workspace. Focusing moves the cursor to the window's middle (unless
    -- cursor.no_warps), and the border would jump along: put it back
    local active = hl.get_active_window()
    if not active or active.address ~= w.address then
      hl.dispatch(hl.dsp.focus({ window = sel(w) }))
      hl.dispatch(hl.dsp.cursor.move({ x = p.x, y = p.y }))
    end
    local right, bottom = p.x > w.at.x + w.size.x / 2, p.y > w.at.y + w.size.y / 2
    -- a tab group is slotted under one of its members: any of them finds it (layout.lua looks the id up)
    d = { w = w, id = w.stable_id, x = p.x, y = p.y, corner = (right and 8 or 4) + (bottom and 2 or 1) }
    step()
  end
  local stop = function() d = nil end

  return function(mod, button)
    pcall(hl.unbind, mod .. " + " .. button)
    hl.bind(mod .. " + " .. button, start, { description = "drag a border" })
    hl.bind(button, stop, { release = true, ignore_mods = true, non_consuming = true }) -- also when mod was let go first
  end
end
