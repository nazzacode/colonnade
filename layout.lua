-- layout.lua · the Colonnade tiling layout for Hyprland's Lua layout API ("lua:colonnade").
--   local col = require("colonnade.layout")(state_dir, ws_gaps, on_outer)
--   → registers the layout, returns { move = fn(window, dir), leaving = fn(window), ncols = fn(ws_id) }.
-- Usually loaded through init.lua. tests/layout_test.lua runs it against a mock Hyprland.
return function(state_dir, ws_gaps, on_outer) -- ws_gaps(id) → { out, gin } per-ws gaps; nil → general.gaps_*
-- on_outer(id, dv, dh): mouse drag on an outer edge → grow / shrink that ws's outer gaps (px per side) instead
-- i3-ish columns that always fit the screen (no scrolling). Per-ws state: cols = { { key, ..., w = weight }, ... },
-- key = window stable_id (a tab group = one key); rowh[key] = row weight inside its column. Weights default 1.
-- layoutmsg "move l|r": shared column → pop out to a new column that side; alone → nothing (col_move tabs in).
-- "move u|d": reorder within column. "swap l|r|u|d": trade places with the neighbour. "nudge <dir> <px>": move a border.
-- "preset w|h": active column / row → next of ⅓ ½ ⅔. "mirror": columns reversed. "transpose": columns ↔ rows.
-- "centre": side columns share the room evenly. "equalize": weights back to 1. New window → own column right of the active one,
-- taking 1/3 of it when it was alone (2/3 | 1/3), else half of it; other columns keep their widths.
-- Gaps: the single-window side margins are a fixed budget shared by every horizontal gap (n cols → n+1 equal gaps),
-- so gaps tighten as columns are added and the windows keep the same total width.
-- "resize <i|@stable_id> <dx> <dy> <corner>": moves the border on the grabbed side of one tile. Sent by init.lua (mod +
-- right-drag), or by Hyprland itself with patches/hyprland-lua-layout-resize.patch (border drags, resizeactive).
-- Survives reloads: state saved to state_dir/colonnade, and a key is only forgotten once its window has left the
-- workspace (on reload targets re-arrive one by one; pruning on absence used to reshuffle every column).
local colstate, rowh = {}, {} -- ws id → { cols } · key → row weight
local cols_path = state_dir .. "/colonnade" -- one line per ws: "<id> k,k~rowweight|k@colweight"

local function col_sig(cols)
  local parts = {}
  for _, col in ipairs(cols) do
    local ks = {}
    for _, k in ipairs(col) do ks[#ks + 1] = k .. ((rowh[k] or 1) ~= 1 and string.format("~%.3f", rowh[k]) or "") end
    parts[#parts + 1] = table.concat(ks, ",") .. ((col.w or 1) ~= 1 and string.format("@%.3f", col.w) or "")
  end
  return table.concat(parts, "|")
end

local function col_load()
  local f = io.open(cols_path, "r")
  if not f then return end
  for line in f:lines() do
    local id, rest = line:match("^(%d+) (.*)$")
    if id then
      local cols = {}
      for c in rest:gmatch("[^|]+") do
        local body, w = c:match("^(.-)@([%d%.]+)$")
        local col = { w = tonumber(w) }
        for e in (body or c):gmatch("[^,]+") do
          local k, h = e:match("^([^~]+)~?([%d%.]*)$")
          table.insert(col, k)
          rowh[k] = tonumber(h)
        end
        table.insert(cols, col)
      end
      colstate[tonumber(id)] = cols
    end
  end
  f:close()
end
col_load()

local colsaved = {} -- ws id → last saved sig
local function col_save(id)
  local sig = col_sig(colstate[id] or {})
  if colsaved[id] == sig then return end
  colsaved[id] = sig
  pcall(os.execute, "mkdir -p '" .. state_dir .. "'")
  local f = io.open(cols_path, "w")
  if not f then return end
  for i, cols in pairs(colstate) do if i > 0 then f:write(i, " ", col_sig(cols), "\n") end end
  f:close()
end

-- copy of col keeping its weight; keep(k) filters keys
local function col_copy(col, keep)
  local c = { w = col.w }
  for _, k in ipairs(col) do if not keep or keep(k) then table.insert(c, k) end end
  return c
end

local colseen, colaway = {}, {} -- this Lua instance: keys seen as targets / taken off their slot (mouse drag)
local lastact = {} -- ws id → last active key already slotted (a new window may be focused before it's placed)
local leaving = {} -- key → ws id it's being sent away from: a tab popped out on its way off must not take a slot there

local function col_key(t, known) -- tab group = one target whose window changes with the tab → key by any known member
  local w = t.window
  if not w then return "i" .. t.index end
  local g, pick = w.group, nil
  for _, m in ipairs(g and g.members or {}) do -- prefer a member that kept its slot: a tab dragged onto the bar is still away
    local k = tostring(m.stable_id)
    if known[k] and (not pick or colaway[pick]) then pick = k end
  end
  return pick or tostring(w.stable_id)
end

local function col_find(cols, k)
  for i, col in ipairs(cols) do
    for j, v in ipairs(col) do if v == k then return i, j end end
  end
end

-- weighted spans: sizes[i] ∝ weight(i), summing to len
local function spans(n, weight, len)
  local tot = 0
  for i = 1, n do tot = tot + weight(i) end
  local out, pos = {}, 0
  for i = 1, n do
    local s = len * weight(i) / tot
    out[i] = { pos, s }
    pos = pos + s
  end
  return out
end

-- mouse drop: re-slot k by the cursor, over the layout shown during the drag (k absent, keys with targets only).
-- Column under the cursor: outer quarters → new column that side; middle → stack above/below the row hit.
-- Tabbing in = drop on the tab bar (group.drag_into_group = 2).
local function col_drop(cols, k, by, a)
  local p = hl.get_cursor_pos()
  local rest = {}
  for _, col in ipairs(cols) do
    local c = col_copy(col, function(v) return v ~= k end)
    if #c > 0 then table.insert(rest, c) end
  end
  local vis = {}
  for i, col in ipairs(rest) do
    local rows = {}
    for j, v in ipairs(col) do if by[v] then table.insert(rows, j) end end
    if #rows > 0 then table.insert(vis, { i = i, rows = rows, w = col.w or 1 }) end
  end
  if not p or #vis == 0 then table.insert(rest, { k }) return rest end
  local xs = spans(#vis, function(i) return vis[i].w end, a.w)
  local vi = #vis
  for i, s in ipairs(xs) do if p.x < a.x + s[1] + s[2] then vi = i break end end
  local v, fx = vis[vi], (p.x - a.x - xs[vi][1]) / xs[vi][2]
  if fx < 0.25 or fx > 0.75 then
    table.insert(rest, fx < 0.25 and v.i or v.i + 1, { k })
  else
    local col = rest[v.i]
    local ys = spans(#v.rows, function(r) return rowh[col[v.rows[r]]] or 1 end, a.h)
    local r = #v.rows
    for i, s in ipairs(ys) do if p.y < a.y + s[1] + s[2] then r = i break end end
    local below = (p.y - a.y - ys[r][1]) / ys[r][2] >= 0.5
    table.insert(col, v.rows[r] + (below and 1 or 0), k)
  end
  return rest
end

-- reconcile state with live targets → view (cols with live targets only), key→target, active key, ws id
local function col_sync(ctx)
  local t1 = ctx.targets[1]
  local ws = t1 and t1.window and t1.window.workspace
  local id = ws and ws.id or 0
  local cols = colstate[id] or {}
  local known = {}
  for _, col in ipairs(cols) do for _, k in ipairs(col) do known[k] = true end end
  local by, active, fresh, tabbed = {}, nil, {}, {}
  for _, t in ipairs(ctx.targets) do
    local k = col_key(t, known)
    by[k] = t
    if t.window and t.window.active then active = k end
    if leaving[k] and leaving[k] ~= id then leaving[k] = nil end -- arrived elsewhere
    if not known[k] and not leaving[k] then table.insert(fresh, { k = k, box = t.box }) end
    for _, m in ipairs(t.window and t.window.group and t.window.group.members or {}) do
      local s = tostring(m.stable_id)
      if s ~= k then tabbed[s] = true end -- hidden tab: its group is slotted under k
    end
  end
  local here = {} -- every window still on this ws (incl. tabs, and windows not yet re-added as targets)
  for _, w in ipairs(id > 0 and hl.get_workspace_windows(id) or {}) do here[tostring(w.stable_id)] = w end
  -- drag = target leaves (window stays on the ws; it's removed before it's marked floating), returns on drop.
  -- Only keys seen this Lua instance: after a reload targets re-arrive one by one, which must not read as drops.
  -- Tab ops clear colseen first (col_retab), so a tab popping out isn't a drop either.
  local drop
  for k in pairs(by) do
    if colaway[k] and known[k] then drop = k end -- unknown here = arrived from another ws: fresh, not a drop
    colaway[k], colseen[k] = nil, true
  end
  for k in pairs(tabbed) do colaway[k] = nil end
  for k in pairs(here) do
    if colseen[k] and not by[k] and not tabbed[k] then colaway[k] = true end
  end
  local kept, dup = {}, {}
  for _, col in ipairs(cols) do -- dup: a key slotted twice (old ws-move bug) keeps its first slot
    local c = col_copy(col, function(k)
      local keep = not dup[k] and (by[k] or (here[k] and not tabbed[k]))
      dup[k] = true
      return keep
    end)
    if #c > 0 then table.insert(kept, c) end
  end
  cols = kept
  if drop then cols = col_drop(cols, drop, by, ctx.area) end
  local ai = active and col_find(cols, active)
  if not ai and #fresh == 1 and active == fresh[1].k then ai = col_find(cols, lastact[id] or "") end
  if #fresh == 1 and not ai and #cols > 0 then -- arrived from another ws, unfocused: one more column of average width
    local tot = 0
    for _, col in ipairs(cols) do tot = tot + (col.w or 1) end
    table.insert(cols, { fresh[1].k, w = tot / #cols })
  elseif #fresh == 1 and ai then
    local w = cols[ai].w or 1
    local share = #cols == 1 and 1 / 3 or 1 / 2
    cols[ai].w = w * (1 - share)
    table.insert(cols, ai + 1, { fresh[1].k, w = w * share })
  else -- bulk (first sight): same x → same column, left to right
    table.sort(fresh, function(a, b) return a.box.x == b.box.x and a.box.y < b.box.y or a.box.x < b.box.x end)
    local lastx
    for _, f in ipairs(fresh) do
      if lastx and math.abs(f.box.x - lastx) < 20 then table.insert(cols[#cols], f.k)
      else table.insert(cols, { f.k }) end
      lastx = f.box.x
    end
  end
  colstate[id] = cols
  if id > 0 then col_save(id) end
  if active then lastact[id] = active end
  local view = {}
  for _, col in ipairs(cols) do
    local c = col_copy(col, function(k) return by[k] end)
    if #c > 0 then table.insert(view, c) end
  end
  return view, by, active, id
end

-- move the border after item i of a weighted list by px (+ = right/down): i grows, i+1 shrinks.
-- get/set read and write weights; len = pixels the list spans. Each side keeps ≥ MIN px.
local MIN = 160
local function shift(n, get, set, i, px, len)
  if i < 1 or i >= n or px == 0 then return end
  local tot = 0
  for j = 1, n do tot = tot + get(j) end
  local per = len / tot -- px per weight unit
  local a, b = get(i) * per, get(i + 1) * per
  px = math.max(MIN - a, math.min(b - MIN, px))
  if (px > 0 and b <= MIN) or (px < 0 and a <= MIN) then return end
  set(i, (a + px) / per)
  set(i + 1, (b - px) / per)
end

-- corner bits: 1 top, 2 bottom, 4 left, 8 right; 0 = keyboard (grow/shrink the far edge, the near one at the end)
local function bit(c, b) return (c // b) % 2 == 1 end
local function edge(c, lo, hi, n, i, d)
  if bit(c, lo) then return i - 1, d end
  if bit(c, hi) or i < n then return i, d end
  return i - 1, -d -- keyboard, last item: move its near edge, opposite sign
end

-- Hyprland names a quadrant corner even for an edge grab → decide ourselves where the drag started: within
-- CORNER px of a corner = both axes, else only the axis of the nearer edge (no height creep while pulling a side).
-- A drag = resize events on one target with < 250 ms between them.
local CORNER = 60
local grab, grab_gen = nil, 0
local function grab_axes(t, corner)
  if corner == 0 then return "xy" end -- keyboard
  if not (grab and grab.t == t) then
    local w, p = t.window, hl.get_cursor_pos and hl.get_cursor_pos()
    local b = w and w.at and w.size and { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y } or t.box
    local ax = "xy"
    if p and b and b.w > 0 and b.h > 0 then
      local ex = math.min(math.abs(p.x - b.x), math.abs(p.x - b.x - b.w))
      local ey = math.min(math.abs(p.y - b.y), math.abs(p.y - b.y - b.h))
      if ex >= CORNER or ey >= CORNER then ax = ex / b.w <= ey / b.h and "x" or "y" end
    end
    grab = { t = t, ax = ax }
  end
  if hl.timer then
    grab_gen = grab_gen + 1
    local my = grab_gen
    hl.timer(function() if my == grab_gen then grab = nil end end, { timeout = 250, type = "oneshot" })
  end
  return grab.ax
end

-- target holding window id s: its own, or the tab group it sits in
local function col_of(by, s)
  if by[s] then return by[s] end
  for _, t in pairs(by) do
    for _, m in ipairs(t.window and t.window.group and t.window.group.members or {}) do
      if tostring(m.stable_id) == s then return t end
    end
  end
end

-- mouse on an outer edge (screen side of the first / last column or row) → the ws's outer gaps follow the cursor.
-- Visible side margin = horizontal budget / (n + 1) (col_place) → out.h moves (n + 1) / 2 per px; top/bottom 1:1.
-- Outer corner: both margins move by the same amount (mean of the two pulls).
local function col_resize(cols, by, a, t, dx, dy, corner, id)
  local ax = grab_axes(t, corner)
  if ax == "x" then dy = 0 elseif ax == "y" then dx = 0 end
  local k
  for key, tt in pairs(by) do if tt == t then k = key end end
  local ci, rj = col_find(cols, k or "")
  if not ci then return end
  local col = cols[ci]
  local l, r = bit(corner, 4) and ci == 1, bit(corner, 8) and ci == #cols
  local u, d0 = bit(corner, 1) and rj == 1, bit(corner, 2) and rj == #col
  local ox = ax ~= "y" and (l or r) -- this drag moves an outer side / top-bottom margin
  local oy = ax ~= "x" and (u or d0)
  local mx = ox and (l and dx or -dx) or 0 -- margin change, px (+ = gap grows)
  local my = oy and (u and dy or -dy) or 0
  if ox and oy then mx = (mx + my) / 2; my = mx end
  if not ox and dx ~= 0 then
    local b, d = edge(corner, 4, 8, #cols, ci, dx)
    shift(#cols, function(j) return cols[j].w or 1 end, function(j, v) cols[j].w = v end, b, d, a.w)
  end
  if not oy and dy ~= 0 then
    local b, d = edge(corner, 1, 2, #col, rj, dy)
    shift(#col, function(j) return rowh[col[j]] or 1 end, function(j, v) rowh[col[j]] = v end, b, d, a.h)
  end
  if (mx ~= 0 or my ~= 0) and on_outer and id then on_outer(id, my, mx * (#cols + 1) / 2) end
end

-- gaps per side { top, right, bottom, left }; mock/test hl has no get_config → 0
local function gapcfg(name)
  local g = hl.get_config and hl.get_config(name)
  if type(g) == "number" then return { top = g, right = g, bottom = g, left = g } end
  return type(g) == "table" and g or { top = 0, right = 0, bottom = 0, left = 0 }
end

-- Hyprland insets every tiled box by gaps_in on each side that doesn't touch the work area (= screen minus
-- gaps_out); a work area edge gets no inner gap. lo/hi = wanted visible edges → box edges that land there.
local function unpad(lo, hi, a0, a1, gin0, gin1)
  local s0, s1 = math.abs(lo - a0) < 2, math.abs(hi - a1) < 2
  local b0 = s0 and lo or lo - gin0
  local b1 = s1 and hi or hi + gin1
  if not s0 and math.abs(b0 - a0) < 2 then b0 = a0 - 2 end -- landed on the edge by accident: step off it
  if not s1 and math.abs(b1 - a1) < 2 then b1 = a1 + 2 end
  return b0, b1 - b0
end

local function col_place(cols, by, a, id)
  local wg = ws_gaps and id and ws_gaps(id)
  local out, gin = wg and wg.out or gapcfg("general.gaps_out"), wg and wg.gin or gapcfg("general.gaps_in")
  local n = #cols
  local g = (out.left + out.right) / (n + 1) -- horizontal gap: fixed budget over n+1 gaps
  local rg = math.min(gin.top + gin.bottom, g) -- between rows: never looser than between columns
  local xs = spans(n, function(i) return cols[i].w or 1 end, a.w) -- n+1 gaps of g = the budget → widths sum to a.w
  for i, col in ipairs(cols) do
    local x0 = a.x - out.left + g * i + xs[i][1]
    local bx, bw = unpad(x0, x0 + xs[i][2], a.x, a.x + a.w, gin.left, gin.right)
    local m = #col
    local ys = spans(m, function(j) return rowh[col[j]] or 1 end, a.h - rg * (m - 1))
    for j, k in ipairs(col) do
      local y0 = a.y + ys[j][1] + rg * (j - 1)
      local by0, bh = unpad(y0, y0 + ys[j][2], a.y, a.y + a.h, gin.top, gin.bottom)
      by[k]:place({ x = bx, y = by0, w = bw, h = bh })
    end
  end
end

-- give item i of a weighted list the next preset share of the whole (⅓ → ½ → ⅔ → ⅓); others keep their ratios
local PRESETS = { 1 / 3, 1 / 2, 2 / 3 }
local function preset(n, get, set, i)
  if n < 2 then return end
  local o = 0
  for j = 1, n do if j ~= i then o = o + get(j) end end
  local cur, f = get(i) / (get(i) + o), PRESETS[1]
  for _, p in ipairs(PRESETS) do if p > cur + 0.01 then f = p break end end
  set(i, f * o / (1 - f))
end

-- transpose: column i row j → column j row i (ragged ok); sizes back to even
local function transpose(cols)
  local out = {}
  for _, col in ipairs(cols) do
    for j, k in ipairs(col) do
      out[j] = out[j] or {}
      table.insert(out[j], k)
      rowh[k] = nil
    end
  end
  return out
end

-- centre: column i in the middle of the screen = columns left and right of it take equal room (ratios kept per side)
local function centre(cols, i)
  local l, r = 0, 0
  for j, col in ipairs(cols) do
    if j < i then l = l + (col.w or 1) elseif j > i then r = r + (col.w or 1) end
  end
  if l == 0 or r == 0 then return end -- edge column: can't centre without empty space
  local t = (l + r) / 2
  for j, col in ipairs(cols) do
    if j < i then col.w = (col.w or 1) * t / l elseif j > i then col.w = (col.w or 1) * t / r end
  end
end

hl.layout.register("colonnade", {
  recalculate = function(ctx)
    local cols, by, _, id = col_sync(ctx)
    col_place(cols, by, ctx.area, id)
  end,
  layout_msg = function(ctx, msg)
    local cols, by, active, id = col_sync(ctx) -- act on what's visible; that becomes the state
    local ri, dx, dy, corner = msg:match("^resize%s+(@?%d+)%s+(%S+)%s+(%S+)%s+(%d+)")
    local dir = msg:match("^move%s+(%a)")
    local ndir, npx = msg:match("^nudge%s+(%a)%s+(%d+)")
    local sdir = msg:match("^swap%s+(%a)")
    local pax = msg:match("^preset%s+(%a)")
    local i, j = col_find(cols, active or "")
    if (ndir or sdir or pax or msg:match("^centre")) and not i then return true end
    if ri then
      col_resize(cols, by, ctx.area, ri:sub(1, 1) == "@" and col_of(by, ri:sub(2)) or ctx.targets[tonumber(ri)], tonumber(dx) or 0, tonumber(dy) or 0, tonumber(corner), id)
    elseif ndir then -- keyboard: move the active window's border on the arrow side (the other side at the edge) that way
      local px, col = tonumber(npx), cols[i]
      if ndir == "l" or ndir == "r" then
        local b = ndir == "r" and (i < #cols and i or i - 1) or (i > 1 and i - 1 or i)
        shift(#cols, function(x) return cols[x].w or 1 end, function(x, v) cols[x].w = v end, b, ndir == "r" and px or -px, ctx.area.w)
      else
        local b = ndir == "d" and (j < #col and j or j - 1) or (j > 1 and j - 1 or j)
        shift(#col, function(x) return rowh[col[x]] or 1 end, function(x, v) rowh[col[x]] = v end, b, ndir == "d" and px or -px, ctx.area.h)
      end
    elseif pax == "w" then
      preset(#cols, function(x) return cols[x].w or 1 end, function(x, v) cols[x].w = v end, i)
    elseif pax == "h" then
      local col = cols[i]
      preset(#col, function(x) return rowh[col[x]] or 1 end, function(x, v) rowh[col[x]] = v end, j)
    elseif sdir then -- trade places with the neighbour that way (same row, clamped); slots keep their sizes
      local col = cols[i]
      if sdir == "u" or sdir == "d" then
        local o = j + (sdir == "u" and -1 or 1)
        if col[o] then
          col[j], col[o] = col[o], col[j]
          rowh[col[j]], rowh[col[o]] = rowh[col[o]], rowh[col[j]]
        end
      else
        local nb = cols[i + (sdir == "l" and -1 or 1)]
        if nb then
          local o = math.min(j, #nb)
          col[j], nb[o] = nb[o], col[j]
          rowh[col[j]], rowh[nb[o]] = rowh[nb[o]], rowh[col[j]]
        end
      end
    elseif msg:match("^mirror") then
      for x = 1, #cols // 2 do cols[x], cols[#cols + 1 - x] = cols[#cols + 1 - x], cols[x] end
    elseif msg:match("^transpose") then
      cols = transpose(cols)
    elseif msg:match("^centre") then
      centre(cols, i)
    elseif msg:match("^equalize") then
      for _, col in ipairs(cols) do
        col.w = nil
        for _, k in ipairs(col) do rowh[k] = nil end
      end
    elseif dir then
      if not i then return true end
      local col = cols[i]
      if dir == "u" or dir == "d" then
        local o = j + (dir == "u" and -1 or 1)
        if col[o] then col[j], col[o] = col[o], col[j] end
      elseif dir == "l" or dir == "r" then
        local side = dir == "l" and -1 or 1
        if #col > 1 then -- pop out: new column
          table.remove(col, j)
          table.insert(cols, side < 0 and i or i + 1, { active })
        end -- alone: nothing (col_move tabs into the neighbour; stacking is j/k's job)
      end
    else
      return "colonnade: expected move|swap l|r|u|d, nudge l|r|u|d <px>, preset w|h, mirror, transpose, centre, equalize, resize"
    end
    colstate[id] = cols
    if id > 0 then col_save(id) end
    return true
  end,
})

-- tab ops on a colonnade ws, run by move() before the native dispatch (which recalculates straight away):
-- slot the group under a member that stays, place k (place(cols, i, j, k), nil = k leaves the state) → k lands there.
local function col_retab(w, place)
  local id, k = w.workspace.id, tostring(w.stable_id)
  local ids, rest = { [k] = true }, nil
  for _, m in ipairs(w.group and w.group.members or {}) do
    local s = tostring(m.stable_id)
    ids[s] = true
    if s ~= k then rest = rest or s end
  end
  local cols, si, sj = {}, nil, nil
  for _, col in ipairs(colstate[id] or {}) do
    local c = { w = col.w }
    for _, v in ipairs(col) do
      if not ids[v] then table.insert(c, v)
      elseif not si and rest then table.insert(c, rest); si, sj = #cols + 1, #c end
    end
    if #c > 0 then table.insert(cols, c) end
  end
  if si and place then place(cols, si, sj, k) end
  colseen[k], colaway[k] = nil, nil -- k's return as its own target is a placement, not a drop
  colstate[id] = cols
  col_save(id)
end

-- nearest tiled window left/right of w, sharing height with it (tie: the most). Hidden tabs share w's box → skipped.
local function beside(w, dir)
  local best, bd, bo
  for _, o in ipairs(hl.get_workspace_windows(w.workspace.id)) do
    if o.address ~= w.address and not o.floating and o.at and o.size then
      local d = dir == "left" and w.at.x - o.at.x or dir == "right" and o.at.x - w.at.x or 0
      local over = math.min(w.at.y + w.size.y, o.at.y + o.size.y) - math.max(w.at.y, o.at.y)
      if d > 0 and over > 0 and (not best or d < bd or (d == bd and over > bo)) then best, bd, bo = o, d, over end
    end
  end
  return best
end

local function tab_index(w)
  for n, m in ipairs(w.group and w.group.members or {}) do if m.address == w.address then return n end end
end

-- tab w (loose or a lone tab) into near's tabs, at the far end → the next press that way leaves again.
-- Not into_group = dir: it only sees windows ≤ 2 px apart, and colonnade's gaps can be wider.
local function tab_into(w, near, dir)
  local at = function(o) return "address:" .. o.address end
  col_retab(w)
  if not near.group then hl.dispatch(hl.dsp.group.toggle({ window = at(near) })) end
  near = hl.get_window(at(near))
  if not (near and near.group) then return end
  near.group:add(w)
  col_retab(w) -- no layout pass follows a join: forget w's old slot and its "away" mark now, or popping it out reads as a drop
  hl.dispatch(hl.dsp.focus({ window = at(w) }))
  w = hl.get_window(at(w))
  local i = w and tab_index(w)
  if not i then return end
  local fwd = dir == "right"
  for _ = 1, fwd and w.group.size - i or i - 1 do hl.dispatch(hl.dsp.group.move_window({ forward = fwd })) end
end

-- move on colonnade: sideways = tabs, down/up = split.
--   h/l  tab: reorder; edge tab or untabbed → straight into the neighbour's tabs · no neighbour that side → own column
--   j/k  tab: leave the group, land below/above it in the column · untabbed: reorder within the column
local function col_move(w, dir)
  local k, g = tostring(w.stable_id), w.group
  local tabbed = g and (g.size or 0) > 1
  local fwd = dir == "right" or dir == "down"
  local out = hl.dsp.window.move({ out_of_group = true })
  if dir == "left" or dir == "right" then
    local near = beside(w, dir)
    if tabbed then
      local i = tab_index(w)
      if i and i ~= (fwd and g.size or 1) then return hl.dispatch(hl.dsp.group.move_window({ forward = fwd })) end
      -- group:add takes a whole group along: pop out first, then join in the same key press
      col_retab(w, function(cs, ci) table.insert(cs, fwd and ci + 1 or ci, { k }) end)
      hl.dispatch(out)
      w = near and hl.get_window("address:" .. w.address)
      if w then tab_into(w, near, dir) end
      return
    end
    if near then return tab_into(w, near, dir) end
  elseif tabbed then
    col_retab(w, function(cs, ci, cj) table.insert(cs[ci], fwd and cj + 1 or cj, k) end)
    return hl.dispatch(out)
  end
  hl.dispatch(hl.dsp.layout("move " .. dir:sub(1, 1)))
end

-- send: w is about to leave ws id; if it pops out of a tab group first, it must not be slotted here on the way
local function col_leaving(w) leaving[tostring(w.stable_id)] = w.workspace.id end

-- columns on ws id (0 if none tracked) → zoom scales its horizontal step so each gap moves at the outer rate
local function col_count(id) return #(colstate[id] or {}) end

-- a maximised (or fullscreen) tab closes → Hyprland maximises the next tab of its group, so the columns beside it stay
-- hidden, and focus cannot reach them. Give the columns back. Nothing beside it → leave it maximised
hl.on("window.close", function(w)
  local g = w and w.group
  if not g or not w.workspace or (w.fullscreen or 0) == 0 then return end
  local tabs, beside_it = {}, false
  for _, m in ipairs(g.members or {}) do tabs[m.address] = true end
  for _, o in ipairs(hl.get_workspace_windows(w.workspace.id)) do beside_it = beside_it or not (tabs[o.address] or o.floating) end
  if not beside_it then return end
  tabs[w.address] = nil
  hl.timer(function() -- Hyprland hands it on after this event
    for a in pairs(tabs) do
      local o = hl.get_window("address:" .. a)
      if o and (o.fullscreen or 0) ~= 0 then
        hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, action = "set", window = "address:" .. a }))
      end
    end
  end, { timeout = 1, type = "oneshot" })
end)

return { move = col_move, leaving = col_leaving, ncols = col_count }
end
