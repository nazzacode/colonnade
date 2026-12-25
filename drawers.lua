-- drawers.lua · a floating layer over the workspace with 5 slots that fit together, and a drop-down terminal.
--   require("colonnade.drawers")({ terminal = "foot" }) → { toggle, in_out, term, scratch_term, move, to, grow, reset, … }
-- Optional: turned on with setup({ drawers = true }). The geometry part is pure (tests/drawers_test.lua).
--
--   ┌───┬─────────┬───┐   l / r  SIDE wide, full height (cheat sheets, side panels)
--   │   │    t    │   │   t / b  between them, EDGE tall
--   │ l ├─────────┤ r │   c      the hole in the middle (default for new scratch windows)
--   │   │    c    │   │   fractions of the monitor minus bar → same look on every host
--   │   ├─────────┤   │
--   │   │    b    │   │   moving: c → any edge; edge → c (towards centre) or round the edge (sideways); outward again → hug the screen edge (gap 0)
--   └───┴─────────┴───┘
--
-- Layers: special:scratch (show/hide · window in/out) and special:term (drop-down terminal, slot t).
-- Show/hide = each window glides in/out its own way: t from above, b from below, l/r from the sides, c grows out of /
-- shrinks into its centre (the layer itself only fades). Hidden windows wait in that "away" pose; `home` keeps their box.
-- Slot per window lives in `slot_of`; a reload wipes Lua state, so nearest() re-derives it from geometry.
-- c remembers each window's own shape (cshape): resized in c, out to an edge / out of scratch, back → same size.
-- Tabs: a slot holds one native group. Window sent to a taken slot (or all 5 full) → joins its tabs.
-- A floating group's bar sits above its box → grouped boxes drop by bar(); a 1-tab group dissolves. Next / previous tab switches.
local S = {}

S.SIDE, S.EDGE, S.PAD, S.GAP = 0.2, 0.25, 24, 12
S.ORDER = { "c", "l", "r", "b", "t" } -- new scratch window → first free slot
-- resize anchor per slot (0 = left/top edge stays put, .5 = centre, 1 = right/bottom)
S.ANCHOR = { c = { .5, .5 }, l = { 0, .5 }, r = { 1, .5 }, t = { .5, 0 }, b = { .5, 1 } }
S.TERM, S.SCRATCH = "colonnade.term", "colonnade.scratch" -- classes of our spawned terminals
S.SOLO = {} -- classes that go to the workspace, not a slot, when opened while the layer has focus: { firefox = true }
S.SOLO_PAT = {} -- same, as Lua patterns
S.solo = function(class)
  if S.SOLO[class] then return true end
  for _, p in ipairs(S.SOLO_PAT) do if (class or ""):match(p) then return true end end
  return false
end
S.MIN = 160 -- smallest side, px
S.OUT_MS, S.OFF = 80, 20 -- hide: edge glide head start before the layer fades (windows speed 1.2), off-screen margin

---------------- pure geometry (tests/scratch_test.lua) ----------------
-- monitor → usable box (logical px): pixel size / scale, minus reserved (bar), minus pad (default PAD; 0 = flush)
S.area = function(m, pad)
  local r, p = m.reserved or {}, pad or S.PAD
  local x, y = m.x + (r.left or 0) + p, m.y + (r.top or 0) + p
  local w = m.width / m.scale - (r.left or 0) - (r.right or 0) - 2 * p
  local h = m.height / m.scale - (r.top or 0) - (r.bottom or 0) - 2 * p
  return { x = x, y = y, w = w, h = h }
end

-- box → the 5 slot boxes; all 5 at once tile with GAP between, no overlap
S.slots = function(a)
  local fl = math.floor
  local sw, eh = fl(a.w * S.SIDE), fl(a.h * S.EDGE)
  local mx, mw = a.x + sw + S.GAP, a.w - 2 * (sw + S.GAP)
  return {
    l = { x = a.x, y = a.y, w = sw, h = a.h },
    r = { x = a.x + a.w - sw, y = a.y, w = sw, h = a.h },
    t = { x = mx, y = a.y, w = mw, h = eh },
    b = { x = mx, y = a.y + a.h - eh, w = mw, h = eh },
    c = { x = mx, y = a.y + eh + S.GAP, w = mw, h = a.h - 2 * (eh + S.GAP) },
  }
end

-- whole monitor, logical px
S.monbox = function(m) return { x = m.x, y = m.y, w = m.width / m.scale, h = m.height / m.scale } end

-- the pose a window in slot k with box b hides into: off its screen edge; c stays put and just fades with the layer
-- (shrinking c = a client resize every frame → apps re-render, crawls)
S.away = function(mb, k, b)
  if k == "t" then return { x = b.x, y = mb.y - b.h - S.OFF, w = b.w, h = b.h } end
  if k == "b" then return { x = b.x, y = mb.y + mb.h + S.OFF, w = b.w, h = b.h } end
  if k == "l" then return { x = mb.x - b.w - S.OFF, y = b.y, w = b.w, h = b.h } end
  if k == "r" then return { x = mb.x + mb.w + S.OFF, y = b.y, w = b.w, h = b.h } end
  return b
end

-- slot the box (x, y, w, h) sits in = nearest slot centre
S.nearest = function(slots, b)
  local cx, cy = b.x + b.w / 2, b.y + b.h / 2
  local best, bd
  for _, k in ipairs(S.ORDER) do
    local s = slots[k]
    local d = (s.x + s.w / 2 - cx) ^ 2 + (s.y + s.h / 2 - cy) ^ 2
    if not bd or d < bd then best, bd = k, d end
  end
  return best
end

-- arrow from slot s: c → that edge; towards the centre → c; sideways → slide round the edge; outward → stay (A.nudge: hug, S.hug)
local OPP = { l = "r", r = "l", t = "b", b = "t" }
S.DIR = { left = "l", right = "r", up = "t", down = "b" }
S.step = function(s, d)
  if s == "c" then return d end
  if d == OPP[s] then return "c" end
  if d == s then return nil end
  return d
end

-- outward again at edge slot k: box b hugs that edge of a (= S.area(m, 0)), no gap; top keeps room for a tab bar
-- of height h. Already flush or pushed past it (dragged over the edge, e.g. to hide browser chrome) → nil, stays put
S.hug = function(a, k, b, h)
  local n = { x = b.x, y = b.y, w = b.w, h = b.h }
  if k == "t" then n.y = a.y + (h or 0); if b.y <= n.y then return nil end
  elseif k == "b" then n.y = a.y + a.h - b.h; if b.y >= n.y then return nil end
  elseif k == "l" then n.x = a.x; if b.x <= n.x then return nil end
  elseif k == "r" then n.x = a.x + a.w - b.w; if b.x >= n.x then return nil end
  else return nil end
  return n
end

-- first slot in ORDER not in `taken` (set); all full → nil (caller tabs into c)
S.first_free = function(taken)
  for _, k in ipairs(S.ORDER) do if not taken[k] then return k end end
end

-- height the groupbar reserves above a floating group of n tabs (= CHyprGroupBarDecoration::getPositioningInfo, unstacked)
-- g = group.groupbar config: enabled height gaps_out keep_upper_gap indicator_height indicator_gap gradients render_titles disable_when_only
S.bar = function(g, n)
  local num = function(k) return tonumber(g[k]) or (g[k] == true and 1) or 0 end
  if num("enabled") == 0 or (num("disable_when_only") ~= 0 and n < 2) then return 0 end
  local label = (num("gradients") ~= 0 or num("render_titles") ~= 0) and num("height") or 0
  return num("gaps_out") * (1 + (num("keep_upper_gap") ~= 0 and 1 or 0)) + num("indicator_height") + num("indicator_gap") + label
end

-- box of size sz = { w, h } centred on box b (saved c shape back in the c hole)
S.centred = function(b, sz)
  return { x = b.x + math.floor((b.w - sz.w) / 2), y = b.y + math.floor((b.h - sz.h) / 2), w = sz.w, h = sz.h }
end

-- box b's size back in slot box s, at the slot's anchor (no remembered home, e.g. after a reload: keep the size)
S.rehome = function(s, k, b)
  local a = S.ANCHOR[k]
  return { x = s.x + math.floor((s.w - b.w) * a[1]), y = s.y + math.floor((s.h - b.h) * a[2]), w = b.w, h = b.h }
end

-- slot box → window box when a bar of height h sits on top
S.under = function(b, h) return { x = b.x, y = b.y + h, w = b.w, h = b.h - h } end

-- terminal command + window class. Unknown terminal: --class, which most accept
local CLASS = { foot = "--app-id=%s", ghostty = "--gtk-single-instance=false --class=%s", wezterm = "start --class %s" }
S.term_cmd = function(term, class)
  local bin = term:match("^%S+"):match("[^/]+$")
  return term .. " " .. (CLASS[bin] or "--class=%s"):format(class)
end

---------------- hyprland side ----------------
return function(ctx)
  if not hl then return S end -- tests: geometry only
  local dsp = hl.dsp
  local slot_of = {} -- address → slot
  local sel = function(w) return "address:" .. w.address end
  local fresh = function(w) return hl.get_window(sel(w)) or w end
  local box = function(w) return { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y } end
  local mon = function(w) return w.monitor or hl.get_active_monitor() end
  local slots_for = function(w) return S.slots(S.area(mon(w))) end
  local is_scratch = function(ws) return ws and ws.name == "special:scratch" end

  -- tabs: a group moves as one (all members share its box) → act on its shown tab, record per member
  local tabs = function(w) return w.group and w.group.members or { w } end
  local head = function(w) return w.group and w.group.current or w end
  local slot = function(w)
    for _, m in ipairs(tabs(w)) do if slot_of[m.address] then return slot_of[m.address] end end
    return S.nearest(slots_for(w), box(w))
  end
  local GB = { "enabled", "height", "gaps_out", "keep_upper_gap", "indicator_height", "indicator_gap", "gradients", "render_titles", "disable_when_only" }
  local bar = function(w)
    if not w.group then return 0 end
    local g = {}
    for _, k in ipairs(GB) do
      local ok, v = pcall(hl.get_config, "group.groupbar." .. k)
      g[k] = ok and v or 0
    end
    return S.bar(g, w.group.size)
  end

  local home = {} -- address → box it had when its layer hid (keeps sizes across hide/show)
  local cshape = {} -- address → { w, h incl. bar } it had in c: leaving c saves it, coming back restores it
  local put = function(w, b)
    hl.dispatch(dsp.window.resize({ x = b.w, y = b.h, window = sel(w) }))
    hl.dispatch(dsp.window.move({ x = b.x, y = b.y, window = sel(w) }))
  end
  local keep_c = function(w)
    if not (is_scratch(w.workspace) and slot(w) == "c") then return end
    local b, h = box(w), bar(w)
    for _, m in ipairs(tabs(w)) do cshape[m.address] = { w = b.w, h = b.h + h } end
  end
  local target = function(w, k)
    local s, h = slots_for(w)[k], bar(w)
    local cs
    if k == "c" then for _, m in ipairs(tabs(w)) do cs = cs or cshape[m.address] end end
    if cs then s = S.centred(s, cs) end
    return S.under(s, h)
  end
  local place = function(w, k)
    if k ~= "c" then keep_c(w) end
    put(w, target(w, k))
    for _, m in ipairs(tabs(w)) do slot_of[m.address], home[m.address] = k, nil end
  end
  local away = function(w)
    local k, b = slot(w), box(w)
    for _, m in ipairs(tabs(w)) do slot_of[m.address], home[m.address] = k, b end
    put(w, S.away(S.monbox(mon(w)), k, b))
  end

  local float = function(w)
    if w.group then hl.dispatch(dsp.window.move({ out_of_group = true, window = sel(w) })) end
    if not w.floating then hl.dispatch(dsp.window.float({ action = "enable", window = sel(w) })) end
    return fresh(w)
  end

  local members = function(name)
    local ok, ws = pcall(hl.get_windows, { workspace = "special:" .. name }) -- errors while the layer doesn't exist yet
    return ok and ws or {}
  end
  local heads = function(name) -- one window per group
    local seen, out = {}, {}
    for _, w in ipairs(members(name)) do
      local h = head(w)
      if not seen[h.address] then seen[h.address] = true; table.insert(out, h) end
    end
    return out
  end
  local mine = function(o, w) return head(o).address == head(w).address end
  local taken = function(w)
    local t = {}
    for _, o in ipairs(heads("scratch")) do
      if not (w and mine(o, w)) then t[slot(o)] = true end
    end
    return t
  end
  local occupant = function(k, w)
    for _, o in ipairs(heads("scratch")) do
      if slot(o) == k and not mine(o, w) then return o end
    end
  end

  -- group of one → plain window again, refit to the full slot (its bar is gone)
  local tidy = function(o)
    if not (o and o.group and o.group.size == 1) then return end
    local k = slot(o)
    hl.dispatch(dsp.group.toggle({ window = sel(o) }))
    place(fresh(o), k)
  end
  -- w out of its tabs (Lua remove: no focus jump, unlike out_of_group); the tabs left behind stay in their slot
  local pop = function(w)
    local g = w.group
    if not g then return w end
    if g.size < 2 then hl.dispatch(dsp.group.toggle({ window = sel(w) })); return fresh(w) end
    local k = slot(w)
    g:remove(w)
    slot_of[w.address] = nil
    local rest = g.current
    if rest then
      if rest.group.size == 1 then tidy(rest) else place(rest, k) end -- one tab fewer, bar may change
    end
    return fresh(w)
  end
  -- w (floating) → slot k: free → takes it; taken (w on scratch) → becomes the shown tab there
  local send = function(w, k)
    local o = is_scratch(w.workspace) and occupant(k, w)
    if not o then return place(w, k) end
    if not o.group then hl.dispatch(dsp.group.toggle({ window = sel(o) })); o = fresh(o) end
    o.group:add(w)
    place(fresh(w), k) -- refit: the group now has a bar
  end
  -- inside event hooks Hyprland positions the window after we return → act a tick later, on a fresh handle
  local later = function(w, f)
    local a = sel(w)
    hl.timer(function() local x = hl.get_window(a); if x then f(x) end end, { timeout = 1, type = "oneshot" })
  end

  local shown = function(name)
    local s = hl.get_active_special_workspace()
    return s and s.name == "special:" .. name
  end
  -- away pose → home box; reload while hidden wiped home → keep its own size, not the slot default
  local restore = function(w)
    local h, k = home[w.address], slot(w)
    if h then return put(w, h) end
    if w.group then return place(w, k) end
    put(w, S.rehome(slots_for(w)[k], k, box(w)))
    for _, m in ipairs(tabs(w)) do slot_of[m.address] = k end
  end
  -- show: layer on (fades), windows glide from their away pose back home / to their slot
  local enter = function(name)
    hl.dispatch(dsp.workspace.toggle_special(name))
    for _, w in ipairs(heads(name)) do restore(w) end
  end
  -- hide: edge windows glide away, layer off once they're mostly gone
  local hiding = {}
  local leave = function(name)
    if hiding[name] then return end
    hiding[name] = true
    local glides = false
    for _, w in ipairs(heads(name)) do away(w); glides = glides or slot(w) ~= "c" end
    local off = function()
      hiding[name] = nil
      if shown(name) then hl.dispatch(dsp.workspace.toggle_special(name)) end
    end
    if glides then hl.timer(off, { timeout = S.OUT_MS, type = "oneshot" }) else off() end -- c only: fade now
  end
  local layer = function(name) return function() if shown(name) then leave(name) else enter(name) end end end
  local find = function(class)
    for _, o in ipairs(hl.get_windows() or {}) do if o.class == class then return o end end
  end
  local spawn = function(class) hl.exec_cmd(S.term_cmd(ctx.terminal or "foot", class)) end

  -- float + first free slot (all full → tab into c); layer hidden → straight to the away pose (glides in on show)
  -- already a tab here (auto_group: opened while a scratch tab had focus) → stays a tab, group refits
  local settle = function(w)
    if w.group and w.group.size > 1 and w.floating then
      local o
      for _, m in ipairs(w.group.members) do if m.address ~= w.address then o = m end end
      place(w, slot(o))
    else
      w = float(w)
      send(w, S.first_free(taken(w)) or "c")
    end
    if not shown("scratch") then away(head(fresh(w))) end
  end

  local A = {}

  -- move: floating → next slot (a tab leaves its group; taken slot → tabs in); tiled → plain move
  -- outward again at an edge slot → hug that screen edge, gap 0 (drop-down look); reset → padded slot again
  A.nudge = function(w, dir)
    local s, d = slot(w), S.DIR[dir]
    local n = S.step(s, d)
    if not n then
      local b = S.hug(S.area(mon(w), 0), d, box(w), bar(w))
      if b then put(w, b) end
      return
    end
    if w.group and w.group.size > 1 then w = pop(w) end
    send(w, n)
  end
  A.move = function(dir)
    return function()
      local w = hl.get_active_window()
      if not w then return end
      if not w.floating then return ctx.tab_move(dir)() end
      A.nudge(w, dir)
    end
  end

  -- grow: grow (+) / shrink (−) around its slot's anchor
  A.grow = function(w, dx, dy)
    local a, b = S.ANCHOR[slot(w)], box(w) -- snapshot: w is live, reads after a dispatch see the new geometry
    if b.w + dx < S.MIN then dx = 0 end
    if b.h + dy < S.MIN then dy = 0 end
    if dx == 0 and dy == 0 then return end
    -- absolute target: relative resize grows floating windows about their centre, not the anchor
    hl.dispatch(dsp.window.resize({ x = b.w + dx, y = b.h + dy, window = sel(w) }))
    hl.dispatch(dsp.window.move({ x = b.x - dx * a[1], y = b.y - dy * a[2], window = sel(w) }))
  end

  -- reset: forget its c shape, back to its slot's default box
  A.reset = function(w)
    for _, m in ipairs(tabs(w)) do cshape[m.address], home[m.address] = nil, nil end
    place(w, slot(w))
  end

  -- in_out: window into scratch (floats, first free slot, layer shown, focused) / back out to the ws (tiles)
  A.in_out = function()
    local w = hl.get_active_window()
    if not w then return end
    if is_scratch(w.workspace) then
      local ws = hl.get_active_workspace()
      keep_c(w) -- back in later → its c shape again
      w = pop(w) -- just this tab leaves
      slot_of[w.address] = nil
      hl.dispatch(dsp.window.move({ workspace = ws.id, window = sel(w) }))
      hl.dispatch(dsp.window.float({ action = "disable", window = sel(w) }))
      return hl.dispatch(dsp.focus({ window = sel(w) }))
    end
    w = float(w)
    local k = S.first_free(taken(w)) or "c"
    hl.dispatch(dsp.window.move({ workspace = "special:scratch", follow = false, window = sel(w) }))
    send(fresh(w), k)
    if not shown("scratch") then enter("scratch") end -- show it where it went (others glide in with it)
    hl.dispatch(dsp.focus({ window = sel(w) }))
  end

  A.toggle = layer("scratch")

  -- drop-down terminal (own layer, slot t): spawn once, then show/hide
  A.term = function()
    if find(S.TERM) then return A.toggle_term() end
    spawn(S.TERM)
  end
  A.toggle_term = layer("term")

  -- fresh terminal straight into scratch (first free slot)
  A.scratch_term = function() spawn(S.SCRATCH) end

  -- a = the active window to a given slot 
  A.to = function(k)
    return function()
      local w = hl.get_active_window()
      if not w then return end
      if is_scratch(w.workspace) then
        if w.group and w.group.size > 1 then w = pop(w) end
        send(fresh(w), k)
      else
        place(float(w), k)
      end
    end
  end

  -- rules + hooks (re-registered each parse; Hyprland clears old ones on reload)
  hl.window_rule({ name = "scratch-term", match = { class = "^" .. S.TERM:gsub("%.", "\\.") .. "$" }, float = true, workspace = "special:term silent" }) -- silent: we show it ourselves
  hl.window_rule({ name = "scratch-new", match = { class = "^" .. S.SCRATCH:gsub("%.", "\\.") .. "$" }, float = true, workspace = "special:scratch silent" })
  hl.on("window.open", function(w)
    if not w then return end
    if w.class == S.TERM then -- first spawn: park above the screen, then drop down like every later show
      -- hidden while it glides from Hyprland's centred spawn to above the screen; drop in once it's there
      later(w, function(x)
        place(x, "t"); away(fresh(x))
        hl.timer(function() if not shown("term") then enter("term") end end, { timeout = S.OUT_MS, type = "oneshot" })
      end)
    elseif S.solo(w.class) and is_scratch(w.workspace) then -- out to the ws under the layer, layer off, keep its own size
      later(w, function(x)
        hl.dispatch(dsp.window.move({ workspace = hl.get_active_workspace().id, follow = false, window = sel(x) }))
        if shown("scratch") then leave("scratch") end
        hl.dispatch(dsp.focus({ window = sel(x) }))
      end)
    elseif is_scratch(w.workspace) then
      later(w, function(x) settle(x); if not shown("scratch") then enter("scratch") end end)
    end
  end)
  -- arrived some other way (overview drag, old send binds): float + slot it
  hl.on("window.move_to_workspace", function(w, ws)
    if w and is_scratch(ws) and not w.floating and not S.solo(w.class) then later(w, settle) end
  end)
  hl.on("window.destroy", function(w) -- dead handle: address may already be nil
    local a = w and w.address
    if a then slot_of[a], home[a], cshape[a] = nil, nil, nil end
    hl.timer(function() for _, o in ipairs(heads("scratch")) do tidy(o) end end, { timeout = 1, type = "oneshot" }) -- last-but-one tab closed
  end)
  -- the layer itself only fades: the windows do the moving
  hl.curve("colonnade", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
  hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 0.8, bezier = "colonnade", style = "fade" })

  A.is_scratch = function(w) return is_scratch(w.workspace) end
  A.debug = { cshape = cshape, away = away, put = put, home = home, place = place, send = send, pop = pop, bar = bar, slot = slot, restore = restore }
    return A
end
