-- mock.lua · just enough of Hyprland to run layout.lua without a compositor. Replays 0.56's call order (read from source):
--   drag start: tiled removeTarget (window not yet floating) → floating; drop: re-tile = newTarget (no focal point).
--   resize: layout_msg "resize …" (+ recalculate). out_of_group / group:add: targets change, recalc.
-- dofile(".../tests/mock.lua")(repo_dir, area?, gaps?) → the operations below. Used by the tests and tools/diagrams.lua
return function(dir, area, gaps)
package.path = dir .. "/?.lua;" .. package.path
local A = area or { x = 0, y = 0, w = 1200, h = 600 }
local wins, targets, cursor, provider, timers, handlers = {}, {}, { x = 0, y = 0 }, nil, {}, {}
local function recalc()
  for i, t in ipairs(targets) do t.index = i end
  provider.recalculate({ area = A, targets = targets })
end
local function msg(m) local r = provider.layout_msg({ area = A, targets = targets }, m); recalc(); return r end
local function target_of(w)
  for i, t in ipairs(targets) do
    if t.window == w or (w.group and t.window.group == w.group) then return t, i end
  end
end
local function mk_target(w)
  return { window = w, box = { x = 0, y = 0, w = 0, h = 0 }, place = function(self, b)
    self.box = b
    for _, m in ipairs(self.window.group and self.window.group.members or { self.window }) do
      m.at, m.size = { x = b.x, y = b.y }, { x = b.w, y = b.h }
    end
  end }
end
local function activate(w) for _, o in pairs(wins) do o.active = (o == w) end end

hl = {
  layout = { register = function(_, p) provider = p end },
  get_cursor_pos = function() return cursor end,
  get_workspace_windows = function(id)
    local out = {}
    for _, w in pairs(wins) do if w.workspace.id == id then out[#out + 1] = w end end
    table.sort(out, function(a, b) return a.stable_id < b.stable_id end)
    return out
  end,
  get_active_window = function() for _, w in pairs(wins) do if w.active then return w end end end,
  get_window = function(q) for _, w in pairs(wins) do if "address:" .. w.address == q then return w end end end,
  dispatch = function(f) return f() end,
  timer = function(f) timers[#timers + 1] = f end,
  on = function(event, f) handlers[event] = f end,
}
local function ungroup(w) -- group->remove(w), or a lone window's target goes
  local t, i = target_of(w)
  local g = w.group
  if not g then table.remove(targets, i) return end
  for k, m in ipairs(g.members) do if m == w then table.remove(g.members, k) break end end
  g.size, w.group = #g.members, nil
  if g.size == 0 then table.remove(targets, i) elseif t.window == w then t.window = g.members[1] end
end
-- real 0.56: w's old target leaves (layout pass), then it joins; no layout pass after that
local function group_add(g, w)
  ungroup(w); recalc()
  table.insert(g.members, w); g.size = #g.members
  w.group = g
  local t = target_of(w)
  t.window = w; t:place(t.box)
end
local function mk_group(w) w.group = { members = { w }, size = 1, add = group_add } end
hl.dsp = {
  layout = function(m) return function() return msg(m) end end,
  window = {
    fullscreen_state = function(o) return function() hl.get_window(o.window).fullscreen = o.internal end end,
    move = function(o)
      return function()
        local w = hl.get_active_window()
        if o.out_of_group then
          if not w.group then return end
          ungroup(w)
          table.insert(targets, mk_target(w)); recalc()
        end
      end
    end,
  },
  focus = function(o) return function() activate(hl.get_window(o.window)) end end,
  group = { toggle = function(o) return function() mk_group(hl.get_window(o.window)) end end, move_window = function(o)
    return function()
      local w = hl.get_active_window()
      local m, i = w.group.members, nil
      for n, x in ipairs(m) do if x == w then i = n end end
      local j = (i - 1 + (o.forward and 1 or -1)) % #m + 1 -- wraps, like the native one
      m[i], m[j] = m[j], m[i]
    end
  end },
}

local STATE = os.tmpname(); os.remove(STATE); STATE = STATE .. "-state"
local outer = {} -- on_outer calls: "id dv dh"
local colonnade = require("layout")(STATE, gaps and function() return gaps end, function(id, dv, dh) outer[#outer + 1] = string.format("%d %g %g", id, dv, dh) end)

local nid = 0
local function open(name)
  nid = nid + 1
  local w = { name = name, stable_id = nid, address = "0x" .. nid, workspace = { id = 1 }, floating = false }
  wins[name] = w
  activate(w)
  table.insert(targets, mk_target(w)); recalc()
  return w
end
local function drag(w, x, y) -- tiled → float (removed first, then floating) → drop at cursor → re-tile
  local _, i = target_of(w)
  table.remove(targets, i); recalc()
  w.floating = true
  cursor = { x = x, y = y }
  w.floating = false
  table.insert(targets, mk_target(w)); recalc()
end
-- resize = a new mouse drag (earlier one timed out); at = cursor where it was grabbed (nil → no axis lock)
-- cont = more motion in the same drag
local function cont(w, dx, dy, corner)
  local _, i = target_of(w)
  msg(string.format("resize %d %s %s %d", i, dx, dy, corner))
end
local function resize(w, dx, dy, corner, at)
  local ts = timers
  timers = {}
  for _, f in ipairs(ts) do f() end
  cursor = at
  cont(w, dx, dy, corner)
end
local function move(w, dir) activate(w); colonnade.move(w, dir) end

-- layout as text: columns left→right, rows top→bottom, tabs joined with "+", widths in px
local function show()
  local cols = {}
  for _, t in ipairs(targets) do
    local b = t.box
    local key = math.floor(b.x + 0.5)
    cols[key] = cols[key] or { x = key, w = math.floor(b.w + 0.5), rows = {} }
    local names = {}
    for _, m in ipairs(t.window.group and t.window.group.members or { t.window }) do names[#names + 1] = m.name end
    table.insert(cols[key].rows, { y = b.y, s = table.concat(names, "+") .. "(" .. math.floor(b.h + 0.5) .. ")" })
  end
  local out = {}
  for _, c in pairs(cols) do out[#out + 1] = c end
  table.sort(out, function(a, b) return a.x < b.x end)
  local parts = {}
  for _, c in ipairs(out) do
    table.sort(c.rows, function(a, b) return a.y < b.y end)
    local rs = {}
    for _, r in ipairs(c.rows) do rs[#rs + 1] = r.s end
    parts[#parts + 1] = c.w .. ":" .. table.concat(rs, "/")
  end
  return table.concat(parts, " | ")
end

local function tab_open(name) -- tabs first: the new window joins the focused window's group (auto_group)
  local on = hl.get_active_window()
  if not on then local w = open(name); mk_group(w); return w end
  if not on.group then mk_group(on) end
  nid = nid + 1
  local w = { name = name, stable_id = nid, address = "0x" .. nid, workspace = { id = 1 }, floating = false, group = on.group }
  wins[name] = w
  local ms, at = on.group.members, #on.group.members
  for i, m in ipairs(ms) do if m == on then at = i end end
  local t = target_of(on)
  table.insert(ms, at + 1, w); on.group.size = #ms
  t.window = w
  activate(w); recalc()
  return w
end
local function reload() -- fresh Lua state, targets re-arrive one by one
  package.loaded.layout = nil
  colonnade = require("layout")(STATE, gaps and function() return gaps end)
  local all = targets
  targets = {}
  for _, t in ipairs(all) do table.insert(targets, t); recalc() end
end
return {
  tab_open = tab_open, group = mk_group, wins = wins, outer = outer, open = open, drag = drag, resize = resize, cont = cont, move = move, msg = msg, show = show,
  activate = activate, recalc = recalc, reload = reload, target_of = target_of, mk_target = mk_target,
  targets = function() return targets end, set_targets = function(t) targets = t end,
  cursor = function(x, y) cursor = { x = x, y = y } end,
  leaving = function(w) colonnade.leaving(w) end,
  close = function(w) local _, i = target_of(w); wins[w.name] = nil; if i then table.remove(targets, i) end; recalc() end,
  close_tab = function(w) -- real 0.56: the event, then the next tab takes over focus and "maximised", then timers
    local g, fs = w.group, w.fullscreen
    handlers["window.close"](w)
    ungroup(w); wins[w.name] = nil; recalc()
    local n = g.members[1]
    if n then activate(n); n.fullscreen = fs end
    local ts = timers; timers = {}
    for _, f in ipairs(ts) do f() end
    return n
  end,
  id = function() nid = nid + 1; return nid end, state = STATE,
}
end
