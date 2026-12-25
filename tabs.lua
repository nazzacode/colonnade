-- tabs.lua · tabs first: a new window opens as a tab on the focused one, so nothing on screen moves.
-- Every tiled window is a native Hyprland group (one tab = no bar), which gives auto_group something to join.
-- → { focus(dir), move(dir), send(to), cycle(step), tab_all } · each returns a function to bind
return function(layout, here, o)
  local dsp = hl.dsp
  local sel = function(w) return "address:" .. w.address end
  local live = function(w) return hl.get_window(sel(w)) end
  local size = function(w) return w and w.group and w.group.size or 0 end
  local no_tab = o.no_tab or { ["gcr-prompter"] = true, ["Gcr-prompter"] = true } -- classes that never tab (password prompts)
  local tabs_on = o.tabs ~= false

  hl.config({ group = { auto_group = tabs_on, drag_into_group = 2, groupbar = { disable_when_only = true } } }) -- 2: drop on the tab bar
  if o.style ~= false and not o.glass_tabs then
    hl.config({ group = { groupbar = {
      height = 26, font_size = 13, gradients = true, render_titles = true, indicator_height = 0, gaps_in = 2, gaps_out = 2,
      rounding = 8, gradient_rounding = 8, round_only_edges = false, gradient_round_only_edges = false, keep_upper_gap = false,
      text_color = "rgba(f2f3f7ff)", text_color_inactive = "rgba(f2f3f7a6)",
      col = { active = "rgba(505667e6)", inactive = "rgba(262a35cc)" },
    } } })
  end

  for class in pairs(no_tab) do hl.window_rule({ match = { class = "^" .. class:gsub("%p", "%%%0"):gsub("%%", "\\") .. "$" }, group = "barred" }) end -- auto_group too

  local function tabify(w) -- plain tiled window → group of one
    local ws = w and w.workspace
    if not tabs_on or not ws or ws.id < 1 or w.floating or w.pinned or w.group or no_tab[w.class] then return end
    pcall(hl.dispatch, dsp.group.toggle({ window = w }))
  end
  local sweep = function(id) for _, w in ipairs(hl.get_workspace_windows(id) or {}) do tabify(w) end end
  if tabs_on then -- the sweep also catches windows split out earlier, so the next one opened there tabs onto them too
    hl.on("window.open", function(w) tabify(w); if w and w.workspace then sweep(w.workspace.id) end end)
    hl.on("config.reloaded", function() for _, ws in ipairs(hl.get_workspaces() or {}) do sweep(ws.id) end end)
  end

  local A = {}

  -- tile next to w in a direction, sharing an edge range with it: nearest, then the most overlap. Tabs of one stack share a box
  local AXIS = { left = { "x", "y", -1 }, right = { "x", "y", 1 }, up = { "y", "x", -1 }, down = { "y", "x", 1 } }
  local function beside(w, dir)
    local a, b, sign = table.unpack(AXIS[dir])
    local best, bd, bo
    for _, x in ipairs(hl.get_workspace_windows(w.workspace.id)) do
      if x.address ~= w.address and not x.floating and not x.hidden then
        local d = (x.at[a] - w.at[a]) * sign
        local over = math.min(w.at[b] + w.size[b], x.at[b] + x.size[b]) - math.max(w.at[b], x.at[b])
        if d > 0 and over > 0 and (not best or d < bd or (d == bd and over > bo)) then best, bd, bo = x, d, over end
      end
    end
    return best and best.group and best.group.current or best -- a stack → the tab it is showing
  end
  local index = function(w) for n, m in ipairs(w.group and w.group.members or {}) do if m.address == w.address then return n end end end

  -- left / right walk the tabs first, then the next column; nothing there → Hyprland's own (next monitor). Not the native
  -- focus throughout: it only sees tiles ≤ 2 px apart, and the gaps here can be wider
  A.focus = function(dir)
    local plain = dsp.focus({ direction = dir })
    return function()
      local w = hl.get_active_window()
      if not w or w.floating or (w.fullscreen or 0) ~= 0 or not here(w.workspace) then return hl.dispatch(plain) end
      local i = (dir == "left" or dir == "right") and size(w) > 1 and index(w)
      if i and i ~= (dir == "left" and 1 or size(w)) then return hl.dispatch(dir == "left" and dsp.group.prev() or dsp.group.next()) end
      local to = beside(w, dir)
      hl.dispatch(to and dsp.focus({ window = sel(to) }) or plain)
    end
  end

  -- colonnade: layout.move (sideways = tabs, up / down = split). Other layouts: reorder the tab, leave from the edge tab
  A.move = function(dir)
    local plain = dsp.window.move({ direction = dir, group_aware = true })
    return function()
      local w = hl.get_active_window()
      if not w then return end
      if here(w.workspace) and not w.floating then
        layout.move(w, dir)
        return tabify(live(w)) -- popped out: a group of its own, so the next window opens as its tab
      end
      if size(w) < 2 or dir == "up" or dir == "down" then return hl.dispatch(plain) end
      local i = index(w)
      if not i or i == (dir == "left" and 1 or size(w)) then return hl.dispatch(plain) end
      hl.dispatch(dsp.group.move_window({ forward = dir == "right" }))
    end
  end

  -- arrival joins the destination's tabs (its last-focused tile, else any); floating or empty destination → false
  local function join(w)
    local ws = tabs_on and w and not w.floating and w.workspace
    if not ws or ws.id < 1 then return false end
    local ok = function(x) return x and x.address ~= w.address and not x.floating and not no_tab[x.class] and x.workspace and x.workspace.id == ws.id end
    local t = (hl.get_workspace(ws.id) or {}).last_window
    if not ok(t) then
      t = nil
      for _, x in ipairs(hl.get_workspace_windows(ws.id) or {}) do if ok(x) then t = x break end end
    end
    if not t then return false end
    if w.group then hl.dispatch(dsp.group.toggle({ window = sel(w) })); w = live(w) end
    if not t.group then hl.dispatch(dsp.group.toggle({ window = sel(t) })) end
    t = live(t)
    if not (t and t.group and w) then return false end
    t.group:add(w)
    return true
  end

  -- one tab to another workspace or monitor (native move takes the whole stack). to = { workspace = n } | { monitor = m }, follow?
  A.send = function(to)
    return function()
      local w = hl.get_active_window()
      if not w then return end
      local pop = size(w) > 1
      if pop then
        layout.leaving(w) -- else it takes a column here on its way out
        hl.dispatch(dsp.window.move({ out_of_group = true, window = sel(w) }))
      end
      hl.dispatch(dsp.window.move({ workspace = to.workspace, monitor = to.monitor, follow = false, window = sel(w) }))
      if not join(live(w)) then tabify(live(w)) end
      if to.follow then hl.dispatch(dsp.focus({ window = sel(w) })) end
    end
  end

  -- next / previous window on this workspace, every tab counted: left → right, top → bottom, tabs in bar order, floating last
  A.cycle = function(step)
    return function()
      local ws = hl.get_active_workspace()
      if not ws then return end
      local seen, units = {}, {}
      for _, x in ipairs(hl.get_workspace_windows(ws.id)) do
        if not seen[x.address] then
          local tabs = x.group and #x.group.members > 0 and x.group.members or { x }
          for _, m in ipairs(tabs) do seen[m.address] = true end
          units[#units + 1] = { key = { x.floating and 1 or 0, x.at.x, x.at.y }, id = x.address, tabs = tabs }
        end
      end
      table.sort(units, function(a, b)
        for i = 1, 3 do if a.key[i] ~= b.key[i] then return a.key[i] < b.key[i] end end
        return a.id < b.id
      end)
      local list, cur, i = {}, (hl.get_active_window() or {}).address, nil
      for _, u in ipairs(units) do for _, m in ipairs(u.tabs) do list[#list + 1] = m; if m.address == cur then i = #list end end end
      if #list > 0 then hl.dispatch(dsp.focus({ window = sel(list[i and (i - 1 + step) % #list + 1 or 1]) })) end
    end
  end

  -- a stack → separate tiles · a single tile → every other tile on the workspace into its tabs
  A.tab_all = function()
    local w = hl.get_active_window()
    if not w or w.floating then return end
    if size(w) > 1 then return hl.dispatch(dsp.group.toggle({ window = sel(w) })) end
    tabify(w)
    for _, x in ipairs(hl.get_workspace_windows(w.workspace.id)) do
      w = live(w)
      local ours = {}
      for _, m in ipairs(w.group and w.group.members or {}) do ours[m.address] = true end
      if not x.floating and not ours[x.address] and w.group then
        if size(x) > 0 then hl.dispatch(dsp.group.toggle({ window = sel(x) })); x = live(x) end
        w.group:add(x)
      end
    end
    hl.dispatch(dsp.focus({ window = sel(w) }))
  end
  return A
end
