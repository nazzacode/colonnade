-- lua tests/layout_test.lua <repo dir> · the layout against the mock Hyprland in mock.lua
local m = dofile((arg[1] or ".") .. "/tests/mock.lua")(arg[1] or ".")
local open, drag, resize, cont, move, msg, show, activate, recalc = m.open, m.drag, m.resize, m.cont, m.move, m.msg, m.show, m.activate, m.recalc
local target_of, mk_target, wins = m.target_of, m.mk_target, m.wins
local targets = setmetatable({}, { __index = function(_, k) return m.targets()[k] end, __len = function() return #m.targets() end })

local fails = 0
local function check(label, want)
  local got = show()
  if not want then print("info " .. label .. "\n       " .. got) return end
  local ok = got == want
  if not ok then fails = fails + 1 end
  print((ok and "ok   " or "FAIL ") .. label .. (ok and "" or ("\n       want " .. want .. "\n       got  " .. got)))
end

local a, b, c = open("A"), open("B"), open("C")
check("2nd window → 2/3 | 1/3, 3rd halves the active column", "800:A(600) | 200:B(600) | 200:C(600)")
msg("equalize")
check("equalize → 3 equal columns", "400:A(600) | 400:B(600) | 400:C(600)")
move(a, "right")
check("A right → tabs with B", "600:B+A(600) | 600:C(600)")
move(a, "down")
check("A down → split under B", "600:B(300)/A(300) | 600:C(600)")
move(a, "left")
check("A left from stack → own column left", "400:A(600) | 400:B(600) | 400:C(600)")
resize(a, 100, 0, 0)
check("keyboard A wider 100", "500:A(600) | 300:B(600) | 400:C(600)")
resize(c, 100, 0, 0)
check("keyboard last col C wider 100 (B gives)", "500:A(600) | 200:B(600) | 500:C(600)")
resize(c, -400, 0, 4)
check("mouse: C left edge dragged far left → B clamped at MIN 160", "500:A(600) | 160:B(600) | 540:C(600)")
msg("equalize")
check("equalize", "400:A(600) | 400:B(600) | 400:C(600)")
resize(b, 50, 0, 8)
check("mouse: B right edge +50", "400:A(600) | 450:B(600) | 350:C(600)")
resize(b, 50, 0, 4)
check("mouse: B left edge +50 (A grows)", "450:A(600) | 400:B(600) | 350:C(600)")
-- outer edges → gaps, columns untouched. 3 cols: side margin = budget / 4 → out.h moves 2 per px
local function outer_is(label, want, layout)
  local got = table.concat(m.outer, ",")
  for i = #m.outer, 1, -1 do m.outer[i] = nil end
  check(label .. " (layout)", layout)
  if got ~= want then print("FAIL " .. label .. ": on_outer " .. got .. " ≠ " .. want); os.exit(1) end
end
resize(a, -10, 0, 4, { x = 2, y = 300 })
outer_is("mouse: A left (outer) edge out 10 → out.h −20", "1 0 -20", "450:A(600) | 400:B(600) | 350:C(600)")
cont(a, 0, 30, 6)
outer_is("…same drag, mouse goes down → nothing (side grab: x only)", "", "450:A(600) | 400:B(600) | 350:C(600)")
resize(c, -10, 0, 8, { x = 1198, y = 300 })
outer_is("mouse: C right (outer) edge in 10 → out.h +20", "1 0 20", "450:A(600) | 400:B(600) | 350:C(600)")
resize(b, 0, -5, 1, { x = 650, y = 2 })
outer_is("mouse: B top (outer) edge up 5 → out.v −5", "1 -5 0", "450:A(600) | 400:B(600) | 350:C(600)")
cont(b, 20, 0, 5)
outer_is("…same drag, mouse goes right → nothing, columns stay", "", "450:A(600) | 400:B(600) | 350:C(600)")
resize(a, -10, 7, 6, { x = 5, y = 595 })
outer_is("mouse: A bottom-left corner → both margins −8.5 (mean)", "1 -8.5 -17", "450:A(600) | 400:B(600) | 350:C(600)")
cont(a, -10, 0, 6)
outer_is("…same corner drag, sideways only → still both, equal", "1 -5 -10", "450:A(600) | 400:B(600) | 350:C(600)")
resize(a, 50, 0, 8, { x = 448, y = 300 })
outer_is("mouse: A right edge (inner) → columns, no gaps", "", "500:A(600) | 350:B(600) | 350:C(600)")
msg("equalize")
drag(a, 1000, 450) -- during drag: B | C at 600 each; (1000,450) = C's column, middle, lower half
check("drag A → lower middle of C: stacks under C", "600:B(600) | 600:C(300)/A(300)")
drag(a, 300, 100)
check("drag A → upper middle of B: stacks above B", "600:A(300)/B(300) | 600:C(600)")
drag(a, 1150, 300)
check("drag A → right quarter of C: new column right", "400:B(600) | 400:C(600) | 400:A(600)")
drag(a, 20, 300)
check("drag A → left quarter of B: new column left", "400:A(600) | 400:B(600) | 400:C(600)")
drag(b, 900, 590)
check("drag B → lower middle of C (B's column gone during drag)", "600:A(600) | 600:C(300)/B(300)")
move(b, "up")
check("B up → reorder within column", "600:A(600) | 600:B(300)/C(300)")
resize(b, 0, 100, 2)
check("mouse: B bottom edge +100", "600:A(600) | 600:B(400)/C(200)")
-- sideways: into the neighbour's tabs, never a column in between; out only where there is no neighbour
msg("equalize")
m.cursor(900, 590) -- a pop-out must not read as a mouse drop here
move(c, "left")
check("C (stacked) left → straight into A's tabs, far end", "600:C+A(600) | 600:B(600)")
move(c, "right")
check("C right → reorder", "600:A+C(600) | 600:B(600)")
move(c, "right")
check("C edge tab right → straight into B's tabs", "600:A(600) | 600:B+C(600)")
move(c, "right")
check("C right again, no neighbour → own column", "400:A(600) | 400:B(600) | 400:C(600)")
move(c, "left")
check("C left → into B", "600:A(600) | 600:C+B(600)")
move(c, "left")
check("C left → into A", "600:C+A(600) | 600:B(600)")
move(c, "left")
check("C left, no neighbour → own column", "400:C(600) | 400:A(600) | 400:B(600)")
move(b, "left")
check("B left → into A", "600:C(600) | 600:B+A(600)")
move(b, "left")
check("B left → into C", "600:B+C(600) | 600:A(600)")
move(b, "right"); move(b, "right"); move(b, "right"); move(c, "left"); move(c, "right")
check("C, B walked back", "600:A+C(600) | 600:B(600)")
move(c, "down")
check("C tab, down → split under its tabs", "600:A(300)/C(300) | 600:B(600)")
-- drag a lone window onto the tab bar: native group->add on drop; it must not take over the group's slot
drag(b, 900, 300)
check("B drag → only column, upper half of C → stacks above C", "1200:A(200)/B(200)/C(200)")
move(c, "up"); move(c, "up")
move(b, "right")
check("B (stacked) right → own column", "600:C(300)/A(300) | 600:B(600)")
-- tab-bar drop (drag_into_group = 2): target leaves, then group->add → B rides in A's group target, no own target
do
  local _, i = target_of(b)
  table.remove(m.targets(), i); recalc()
  b.floating = true; b.floating = false
  a.group = a.group or { members = { a }, size = 1 }
  table.insert(a.group.members, b); a.group.size = #a.group.members; b.group = a.group
  target_of(a).window = b
  recalc()
end
check("B dropped on A's tab bar → A+B tabs keep A's slot", "1200:C(300)/A+B(300)")
-- reload: fresh Lua state, targets re-arrive one by one, layout must hold
resize(c, 0, 120, 2)
local before = show()
m.reload()
check("reload: same layout, sizes kept", before)
-- ws move: D seen on ws 2, then lands on ws 1 (listed there before its target arrives) → placed once, not twice
do
  local d = { name = "D", stable_id = 99, address = "0x99", workspace = { id = 2 }, floating = false }
  wins.D = d
  local here = m.targets()
  m.set_targets({ mk_target(d) }); recalc()
  m.set_targets(here)
  d.workspace.id = 1
  activate(b) -- the A+B target's window
  recalc()
  table.insert(m.targets(), mk_target(d)); recalc()
  check("D moved in from ws 2 → one new column, not a duplicate", "800:C(420)/A+B(180) | 400:D(600)")
end
-- floated window keeps its key in state (drag detection); B alone on screen → right tabs into C, never stacks
do
  for _, n in ipairs({ "A", "B", "C", "D" }) do wins[n] = nil end
  m.set_targets({})
  local e, f, g = open("E"), open("F"), open("G")
  msg("equalize")
  local _, i = target_of(e); table.remove(m.targets(), i); e.floating = true; recalc() -- M-v: target leaves, key stays
  check("E floated → F | G", "600:F(600) | 600:G(600)")
  move(f, "right")
  check("F right (ghost E in its column) → tabs into G, no stack", "1200:G+F(600)")
  move(f, "right")
  check("F edge tab right → own column right", "600:G(600) | 600:F(600)")
  move(f, "right")
  check("F alone at right edge, right → stays", "600:G(600) | 600:F(600)")
  -- M-arrows: border moves the arrow's way
  activate(g); msg("nudge r 100")
  check("G (left col) → : its right border right", "700:G(600) | 500:F(600)")
  activate(f); msg("nudge r 100")
  check("F (last col) → : its left border right", "800:G(600) | 400:F(600)")
  msg("nudge l 200")
  check("F ← : its left border left", "600:G(600) | 600:F(600)")
  move(f, "left"); move(f, "down")
  check("F into G, down → stacked", "1200:G(300)/F(300)")
  activate(g); msg("nudge d 60")
  check("G (top) ↓ : its bottom border down", "1200:G(360)/F(240)")
  activate(f); msg("nudge d 60")
  check("F (bottom) ↓ : its top border down", "1200:G(420)/F(180)")
  -- send a tab off-ws: popped out, marked leaving → takes no column on the way
  move(f, "up"); move(f, "right"); move(f, "left")
  check("F tabbed back into G", "1200:F+G(600)")
  activate(f); m.leaving(f)
  hl.dsp.window.move({ out_of_group = true })()
  check("leaving F popped out → G keeps the screen (F unplaced, off to ws 3)", "1200:G(600)/F(0)")
  -- arrival on an unfocused weighted ws: one column of average width
  local _, fi = target_of(f); table.remove(m.targets(), fi); f.workspace = { id = 3 }
  local h = open("H"); activate(g); msg("nudge r 400") -- G 1000 | H 200 (weights 5:1 → avg 3)
  check("G | H weighted", "1000:G(600) | 200:H(600)")
  local nid = m.id()
  local i2 = { name = "I", stable_id = nid, address = "0x" .. nid, workspace = { id = 1 }, floating = false }
  wins.I = i2
  activate(f) -- focus is on the sending ws (follow = false)
  table.insert(m.targets(), mk_target(i2)); recalc()
  check("I arrives unfocused → avg-width column (weight 3 of 9), G:H ratio kept", "667:G(600) | 133:H(600) | 400:I(600)")
end
-- presets, swap, mirror, transpose, centre
do
  for _, n in pairs({ "E", "F", "G", "H", "I" }) do wins[n] = nil end
  m.set_targets({})
  local p, q, r = open("P"), open("Q"), open("R")
  msg("equalize")
  activate(q); msg("preset w")
  check("Q preset → ½, P:R ratio kept", "300:P(600) | 600:Q(600) | 300:R(600)")
  msg("preset w")
  check("Q preset → ⅔", "200:P(600) | 800:Q(600) | 200:R(600)")
  msg("preset w")
  check("Q preset wraps → ⅓", "400:P(600) | 400:Q(600) | 400:R(600)")
  activate(p); msg("nudge r 200")
  check("P wider", "600:P(600) | 200:Q(600) | 400:R(600)")
  activate(q); msg("centre")
  check("Q centre → P and R share the rest", "500:P(600) | 200:Q(600) | 500:R(600)")
  activate(p); msg("swap r")
  check("P swap → trades with Q, slots keep sizes", "500:Q(600) | 200:P(600) | 500:R(600)")
  msg("mirror")
  check("mirror", "500:R(600) | 200:P(600) | 500:Q(600)")
  msg("transpose")
  check("transpose → one column of rows", "1200:R(200)/P(200)/Q(200)")
  activate(q); msg("preset h")
  check("Q height preset → ½", "1200:R(150)/P(150)/Q(300)")
  msg("swap u")
  check("Q swap up → trades with P, row sizes stay", "1200:R(150)/Q(150)/P(300)")
  msg("transpose")
  check("transpose back → columns", "400:R(600) | 400:Q(600) | 400:P(600)")
end
-- setup{} sends resizes by window id, not index
do
  for _, n in ipairs({ "P", "Q", "R" }) do wins[n] = nil end
  m.set_targets({})
  local s, u = open("S"), open("U")
  msg("equalize"); msg(("resize @%d 100 0 8"):format(s.stable_id))
  check("resize by window id", "700:S(600) | 500:U(600)")
end
-- a maximised tab closes: the columns beside it come back; alone on the workspace, the next tab stays maximised
do
  local fresh = function() for n in pairs(wins) do wins[n] = nil end; m.set_targets({}); return m.tab_open("T1"), m.tab_open("T2") end
  local is = function(label, got, want)
    if got ~= want then fails = fails + 1 end
    print((got == want and "ok   " or "FAIL ") .. label .. (got == want and "" or (" · want " .. want .. " got " .. tostring(got))))
  end
  local _, t2 = fresh()
  t2.fullscreen = 1
  is("maximised tab closes, nothing beside it → next tab maximised", m.close_tab(t2).fullscreen, 1)
  _, t2 = fresh()
  local t3 = m.tab_open("T3")
  move(t3, "right"); activate(t2); t2.fullscreen = 1
  is("maximised tab closes beside a column → column back", m.close_tab(t2).fullscreen, 0)
end
os.execute("rm -rf '" .. m.state .. "'")
os.exit(fails == 0 and 0 or 1)
