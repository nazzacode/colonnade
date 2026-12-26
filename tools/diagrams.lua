-- lua tools/diagrams.lua <repo dir> · docs/img/*.svg, drawn by running layout.lua and drawers.lua themselves (on tests/mock.lua).
-- Only idea.svg's top row is not ours: it is a plain halving tiler, for comparison.
local dir = arg[1] or "."
local SW, SH, OUT, IN = 1600, 900, 48, 10 -- screen and gaps, px (roomy, so they read at this size)
local side = function(v) return { top = v, right = v, bottom = v, left = v } end
local gaps = { out = side(OUT), gin = side(IN) }
local AREA = { x = OUT, y = OUT, w = SW - 2 * OUT, h = SH - 2 * OUT }
local BAR = 74 -- tab bar height in the drawing

local CSS = [[<style>
.s{fill:#e9ecf2}.t{fill:#fff;stroke:#b9c0cf}.f{fill:#fff;stroke:#3b6fd4;stroke-width:7}.b{fill:#d5dbe7}.on{fill:#3b6fd4}
.l{fill:#5b6478;font:600 58px Inter,system-ui,sans-serif}.lo{fill:#fff;font:600 58px Inter,system-ui,sans-serif}
.big{fill:#8a93a8;font:600 110px Inter,system-ui,sans-serif}.c{fill:#39415a;font:500 60px Inter,system-ui,sans-serif}
.k{fill:#3b6fd4;font:600 58px ui-monospace,JetBrains Mono,monospace}.m{fill:#6b7489;font:500 48px Inter,system-ui,sans-serif}
.z1{fill:#7fa7ee}.z2{fill:#8fd0b0}.z3{fill:#f0c987}.z4{fill:#d9a4dc}.ln{stroke:#3b6fd4;stroke-width:6;fill:none}
@media (prefers-color-scheme:dark){.s{fill:#1c2029}.t{fill:#2a303d;stroke:#454d60}.f{fill:#2a303d;stroke:#7ea6f5}.b{fill:#3a4254}
.on{fill:#7ea6f5}.l{fill:#aab3c7}.lo{fill:#121620}.big{fill:#7c869c}.c{fill:#d5dbe9}.k{fill:#8db1f7}.m{fill:#98a2b8}
.z1{fill:#3f649f}.z2{fill:#3c7a60}.z3{fill:#8a6a33}.z4{fill:#7c4f80}.ln{stroke:#7ea6f5}}
</style>]]
local esc = function(s) return (s:gsub("[&<>]", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;" })) end
local rect = function(cls, x, y, w, h, r) return ('<rect class="%s" x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%d"/>'):format(cls, x, y, w, h, r or 14) end
local text = function(cls, x, y, s, anchor) return ('<text class="%s" x="%.1f" y="%.1f" text-anchor="%s">%s</text>'):format(cls, x, y, anchor or "middle", esc(s)) end

-- Hyprland insets a tile by gaps_in on every side that is not on the work area's edge (the reverse of layout.lua's unpad)
local function visible(b)
  local l = math.abs(b.x - AREA.x) < 1 and 0 or IN
  local r = math.abs(b.x + b.w - AREA.x - AREA.w) < 1 and 0 or IN
  local t = math.abs(b.y - AREA.y) < 1 and 0 or IN
  local d = math.abs(b.y + b.h - AREA.y - AREA.h) < 1 and 0 or IN
  return { x = b.x + l, y = b.y + t, w = b.w - l - r, h = b.h - t - d }
end

local function tile(b, names, current, focused, label)
  local out = { rect(focused and "f" or "t", b.x, b.y, b.w, b.h, 20) }
  local y0 = b.y
  if #names > 1 then
    local w = (b.w - 24) / #names
    for i, n in ipairs(names) do
      local on = n == current
      out[#out + 1] = rect(on and focused and "on" or "b", b.x + 12 + (i - 1) * w + 4, b.y + 12, w - 8, BAR - 6, 12)
      out[#out + 1] = text(on and focused and "lo" or "l", b.x + 12 + (i - 0.5) * w, b.y + 12 + BAR * 0.66, n)
    end
    y0 = b.y + BAR
  end
  label = label or current
  out[#out + 1] = text(b.w < 62 * #label and "c" or "big", b.x + b.w / 2, y0 + (b.y + b.h - y0) / 2 + 38, label)
  return table.concat(out)
end

local function screen(m, label) -- what the layout placed right now; label(box) replaces the letter
  local act = hl.get_active_window()
  local out = { rect("s", 0, 0, SW, SH, 34) }
  for _, t in ipairs(m.targets()) do
    local names = {}
    for _, w in ipairs(t.window.group and t.window.group.members or { t.window }) do names[#names + 1] = w.name end
    local b = visible(t.box)
    out[#out + 1] = tile(b, names, t.window.name, t.window == act, label and label(b, t))
  end
  return table.concat(out)
end

-- frames = { { svg, caption, key? }, … } in one row (or `cols` per row)
local GX = 130
local function save(name, title, frames, cols)
  cols = cols or #frames
  local rows = math.ceil(#frames / cols)
  local z = ({ 0.8, 1, 1.25, 1.75 })[cols] -- caption size: the more screens across, the smaller they are shown
  local has = function(i) for _, f in ipairs(frames) do if f[i] and f[i] ~= "" then return true end end end
  local CAP = (has(2) and 110 or 0) * z + (has(3) and 80 or 0) * z
  local cap = function(cls, y, s) return ('<g transform="translate(0 %.0f) scale(%.2f)">%s</g>'):format(SH + y * z, z, text(cls, 0, 0, s, "start")) end
  local W, H = cols * SW + (cols - 1) * GX, rows * (SH + CAP) + (rows - 1) * 60
  local out = { ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %.0f" role="img"><title>%s</title>%s'):format(W, H, esc(title), CSS) }
  for i, f in ipairs(frames) do
    local c, r = (i - 1) % cols, (i - 1) // cols
    out[#out + 1] = ('<g transform="translate(%d %.0f)">%s%s%s</g>'):format(c * (SW + GX), r * (SH + CAP + 60), f[1],
      f[2] ~= "" and cap("c", 84, f[2]) or "", f[3] and f[3] ~= "" and cap("k", 160, f[3]) or "")
  end
  out[#out + 1] = "</svg>\n"
  local h = assert(io.open(dir .. "/docs/img/" .. name .. ".svg", "w"))
  h:write(table.concat(out, "\n")); h:close()
end

local function new()
  local m = dofile(dir .. "/tests/mock.lua")(dir, AREA, gaps)
  m.shift = function(w, d) m.activate(w); m.move(w, d); if not w.group then m.group(w) end; m.recalc() end -- tabs.lua: popped out → own group
  return m
end
local pct = function(m) -- share of the summed tile widths
  local tot, seen = 0, {}
  for _, t in ipairs(m.targets()) do local b = visible(t.box); if not seen[b.x] then seen[b.x] = true; tot = tot + b.w end end
  return function(b) return ("%.0f %%"):format(100 * b.w / tot) end
end

---------------- 1 the idea: four windows opened in a row ----------------
do
  local halves = function(n) -- plain dwindle: every new window halves the last one, along its longer side
    local b, out = { x = AREA.x, y = AREA.y, w = AREA.w, h = AREA.h }, { rect("s", 0, 0, SW, SH, 34) }
    for i = 1, n do
      local cur = { x = b.x, y = b.y, w = b.w, h = b.h }
      if i < n then
        if b.w > b.h then cur.w = b.w / 2; b = { x = b.x + b.w / 2, y = b.y, w = b.w / 2, h = b.h }
        else cur.h = b.h / 2; b = { x = b.x, y = b.y + b.h / 2, w = b.w, h = b.h / 2 } end
      end
      out[#out + 1] = tile(visible(cur), { string.char(64 + i) }, string.char(64 + i), i == n)
    end
    return table.concat(out)
  end
  local f, m = {}, new()
  for i = 1, 4 do f[i] = { halves(i), i == 1 and "Splitting: every window resizes the others" or "" } end
  for i = 1, 4 do m.tab_open(string.char(64 + i)); f[4 + i] = { screen(m), i == 1 and "Tab Stack: a new window is a new tab" or "" } end
  save("idea", "Opening four windows: a splitting tiler against Tab Stack", f, 4)
end

---------------- 2 moving a tab out and back ----------------
do
  local m = new()
  local a, b, c = m.tab_open("A"), m.tab_open("B"), m.tab_open("C")
  local f = { { screen(m), "Three tabs, C focused" } }
  local step = function(cap, key) f[#f + 1] = { screen(m), cap, key } end
  m.shift(c, "right"); step("Past the last tab: C gets a column", "Super Shift L")
  m.activate(b); m.shift(b, "right"); step("B is next to C now: it joins C's tabs", "Super H, then Super Shift L")
  m.shift(b, "down"); step("Down: B leaves the tabs, below", "Super Shift J")
  m.shift(b, "left"); step("Left: straight into A's tabs", "Super Shift H")
  m.tab_open("D"); step("A new window still opens as a tab", "")
  save("move", "Moving a tab out into a column, into other tabs, and down", f, 3)
end

---------------- 3 weights ----------------
do
  local m = new()
  local a, b, c = m.open("A"), m.open("B"), m.open("C")
  m.msg("equalize")
  local f = { { screen(m, pct(m)), "Weights 1 : 1 : 1" } }
  m.activate(b); m.msg("preset w"); f[2] = { screen(m, pct(m)), "Middle column set to ½: the rest share the other half", "Super \\" }
  m.msg("nudge r 200"); f[3] = { screen(m, pct(m)), "One border moved: only its two neighbours change", "Super = five times, or drag" }
  m.close(c); m.activate(b); f[4] = { screen(m, pct(m)), "Third column closed: the others fill, keeping their ratio" }
  save("weights", "Column widths are weights, so they always add up to the screen", f, 2)
end

---------------- 4 the gap budget ----------------
do
  local m, f = new(), {}
  for i = 1, 4 do
    m.open(string.char(64 + i)); m.msg("equalize")
    local xs = {}
    for _, t in ipairs(m.targets()) do local b = visible(t.box); xs[#xs + 1] = b end
    table.sort(xs, function(p, q) return p.x < q.x end)
    local tot = 0
    for _, b in ipairs(xs) do tot = tot + b.w end
    f[i] = { screen(m), ("%d gaps of %.0f px"):format(i + 1, xs[1].x), ("windows: %.0f px"):format(tot) }
  end
  save("gaps", "The side margins are a fixed budget, shared by every gap", f, 4)
end

---------------- 5 where a dragged window lands: every cell = one real drop ----------------
do
  local NX, NY = 64, 36
  local cls, order, labels = {}, {}, {}
  local start = function()
    local m = new()
    local a, b, x = m.open("A"), m.open("B"), m.open("X")
    m.msg("equalize"); m.move(x, "right")
    return m, a, b, x
  end
  local out = { rect("s", 0, 0, SW, SH, 34) }
  local where = function(px, py)
    local m, a, b, x = start()
    m.drag(x, px, py)
    os.execute("rm -rf '" .. m.state .. "'")
    local bx, r = {}, nil
    for _, t in ipairs(m.targets()) do bx[t.window.name] = t.box end
    if math.abs(bx.X.x - bx.A.x) < 1 then r = bx.X.y < bx.A.y and "above A" or "below A"
    elseif math.abs(bx.X.x - bx.B.x) < 1 then r = bx.X.y < bx.B.y and "above B" or "below B"
    else r = "new column" end
    return r
  end
  local color = { ["new column"] = "z1", ["above A"] = "z2", ["above B"] = "z2", ["below A"] = "z3", ["below B"] = "z3" }
  local cw, ch, box = AREA.w / NX, AREA.h / NY, {}
  local grid = {}
  for i = 1, NX do grid[i] = {}; for j = 1, NY do grid[i][j] = where(AREA.x + (i - 0.5) * cw, AREA.y + (j - 0.5) * ch) end end
  local runs, last = {}, {}
  for i = 1, NX do -- neighbouring cells with one answer → one rect
    local j = 1
    while j <= NY do
      local k = j
      while k < NY and grid[i][k + 1] == grid[i][j] do k = k + 1 end
      local r = last[j .. ":" .. k .. grid[i][j]]
      if r and r.x1 == i - 1 then r.x1 = i else r = { x0 = i - 1, x1 = i, y0 = j - 1, y1 = k, c = color[grid[i][j]] }; runs[#runs + 1] = r end
      last[j .. ":" .. k .. grid[i][j]] = r
      local id = grid[i][j] .. (grid[i][j] == "new column" and (i <= NX / 4 and "1" or i <= NX * 3 / 4 and "2" or "3") or "")
      local q = box[id] or { x0 = 1e9, x1 = 0, y0 = 1e9, y1 = 0, s = grid[i][j] }
      q.x0, q.x1 = math.min(q.x0, i - 1), math.max(q.x1, i); q.y0, q.y1 = math.min(q.y0, j - 1), math.max(q.y1, k)
      box[id] = q
      j = k + 1
    end
  end
  for _, r in ipairs(runs) do out[#out + 1] = rect(r.c, AREA.x + r.x0 * cw, AREA.y + r.y0 * ch, (r.x1 - r.x0) * cw, (r.y1 - r.y0) * ch, 0) end
  local ids = {}
  for id in pairs(box) do ids[#ids + 1] = id end
  table.sort(ids) -- same file every run
  for _, id in ipairs(ids) do
    local q = box[id]
    local cx, cy = AREA.x + (q.x0 + q.x1) / 2 * cw, AREA.y + (q.y0 + q.y1) / 2 * ch
    if q.s == "new column" then out[#out + 1] = text("m", cx, cy - 10, "new") .. text("m", cx, cy + 50, "column")
    else out[#out + 1] = text("c", cx, cy + 20, q.s) end
  end
  save("drop", "Where a window dropped with the mouse lands, over two columns A and B", { { table.concat(out), "" } })
end

---------------- 6 drawers ----------------
do
  hl = nil
  local S = dofile(dir .. "/drawers.lua")()
  local s = S.slots(S.area({ x = 0, y = 0, width = SW, height = SH, scale = 1 }))
  local out = { rect("s", 0, 0, SW, SH, 34) }
  for _, k in ipairs(S.ORDER) do out[#out + 1] = tile(s[k], { k }, k, k == "c", ({ c = "centre", l = "left", r = "right", t = "top", b = "bottom" })[k]) end
  save("drawers", "The five drawer slots", { { table.concat(out), "" } })
end

