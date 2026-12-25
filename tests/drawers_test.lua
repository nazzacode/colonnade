-- lua tests/drawers_test.lua <repo dir> · slot geometry
local S = dofile((arg[1] or ".") .. "/drawers.lua")()
local n = 0
local eq = function(a, b, msg) n = n + 1; assert(a == b, ("%s: %s ~= %s"):format(msg, tostring(a), tostring(b))) end
local overlap = function(a, b) return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h end

for _, m in ipairs({
  { name = "4K@1.25", x = 0, y = 0, width = 3840, height = 2160, scale = 1.25, reserved = { top = 48, right = 0, bottom = 0, left = 0 } },
  { name = "laptop 4K@2", x = 3072, y = 0, width = 3840, height = 2400, scale = 2, reserved = { top = 48, right = 0, bottom = 0, left = 0 } },
}) do
  local a = S.area(m)
  local s = S.slots(a)
  local ks = { "c", "l", "r", "t", "b" }
  for i = 1, #ks do
    local b = s[ks[i]]
    assert(b.w > 0 and b.h > 0, m.name .. " empty " .. ks[i])
    assert(b.x >= a.x and b.y >= a.y and b.x + b.w <= a.x + a.w + 0.5 and b.y + b.h <= a.y + a.h + 0.5, m.name .. " outside " .. ks[i])
    for j = i + 1, #ks do eq(overlap(b, s[ks[j]]), false, m.name .. " overlap " .. ks[i] .. ks[j]) end
    eq(S.nearest(s, b), ks[i], m.name .. " nearest " .. ks[i])
  end
  print(("%-12s c %dx%d  l/r %dx%d  t/b %dx%d"):format(m.name, s.c.w, s.c.h, s.l.w, s.l.h, s.t.w, s.t.h))
end

-- away poses: edges fully off screen on their own side, c stays put
for _, m in ipairs({ { x = 0, y = 0, width = 3840, height = 2160, scale = 1.25, reserved = { top = 46 } } }) do
  local mb, s = S.monbox(m), S.slots(S.area(m))
  local a = function(k) return S.away(mb, k, s[k]) end
  eq(a("t").y + a("t").h <= mb.y, true, "t above screen"); eq(a("t").x, s.t.x, "t same x")
  eq(a("b").y >= mb.y + mb.h, true, "b below screen")
  eq(a("l").x + a("l").w <= mb.x, true, "l off left"); eq(a("r").x >= mb.x + mb.w, true, "r off right")
  eq(a("c").x == s.c.x and a("c").y == s.c.y and a("c").w == s.c.w and a("c").h == s.c.h, true, "c stays put")
  for _, k in ipairs({ "c", "l", "r", "t", "b" }) do eq(S.nearest(s, a(k)), k, "away " .. k .. " still nearest " .. k) end
end

-- arrow graph
eq(S.step("c", "l"), "l", "c→l"); eq(S.step("l", "r"), "c", "l→c"); eq(S.step("t", "b"), "c", "t→c")
eq(S.step("l", "t"), "t", "l slides to t"); eq(S.step("l", "l"), nil, "l outward stays")
local a0, hb = { x = 0, y = 30, w = 3072, h = 1698 }, { x = 650, y = 54, w = 1787, h = 475 }
eq(S.hug(a0, "t", hb).y, 30, "hug t: flush under the bar"); eq(S.hug(a0, "t", hb).x, 650, "hug t keeps x")
eq(S.hug(a0, "t", { x = 0, y = 100, w = 9, h = 9 }, 36).y, 66, "hug t: room for the tab bar")
eq(S.hug(a0, "t", { x = 650, y = -91, w = 1787, h = 475 }), nil, "pushed over the top edge → stays")
eq(S.hug(a0, "t", { x = 650, y = 30, w = 1787, h = 475 }), nil, "already flush → stays")
eq(S.hug(a0, "b", hb).y, 30 + 1698 - 475, "hug b"); eq(S.hug(a0, "l", hb).x, 0, "hug l"); eq(S.hug(a0, "r", hb).x, 3072 - 1787, "hug r")
eq(S.hug(a0, "c", hb), nil, "c never hugs")
local m0 = { x = 0, y = 0, width = 3840, height = 2160, scale = 1.25, reserved = { top = 30 } }
eq(S.area(m0, 0).y, 30, "area pad 0"); eq(S.area(m0).y, 30 + S.PAD, "area default pad")
eq(S.first_free({}), "c", "empty → c"); eq(S.first_free({ c = true }), "l", "c taken → l")
eq(S.first_free({ c = true, l = true, r = true, t = true, b = true }), nil, "all full → nil (tab into c)")

-- tab bar inset: glass-tabs style = 2·2 + 1 + 0 + 31; bools may come back as numbers
local gt = { enabled = true, height = 31, gaps_out = 2, keep_upper_gap = true, indicator_height = 1, indicator_gap = 0, gradients = true, render_titles = false, disable_when_only = false }
eq(S.bar(gt, 2), 36, "glass-tabs bar"); eq(S.bar(gt, 1), 36, "1 tab still shows bar")
gt.disable_when_only = 1; eq(S.bar(gt, 1), 0, "disable_when_only, 1 tab"); eq(S.bar(gt, 3), 36, "disable_when_only, 3 tabs")
gt.gradients = 0; eq(S.bar(gt, 2), 5, "no label: gaps + indicator only")
eq(S.bar({ enabled = false, height = 31 }, 2), 0, "bar off")
local u = S.under({ x = 10, y = 20, w = 100, h = 200 }, 36)
eq(u.y, 56, "under y"); eq(u.h, 164, "under h"); eq(u.x, 10, "under x")
local ce = S.centred({ x = 100, y = 100, w = 1000, h = 600 }, { w = 600, h = 400 })
eq(ce.x, 300, "centred x"); eq(ce.y, 200, "centred y"); eq(ce.w, 600, "centred keeps w")
eq(S.centred({ x = 0, y = 0, w = 100, h = 100 }, { w = 200, h = 100 }).x, -50, "bigger than c: spills evenly")
local rh = S.rehome({ x = 100, y = 100, w = 1000, h = 600 }, "c", { x = 0, y = 0, w = 600, h = 800 })
eq(rh.x, 300, "rehome c x"); eq(rh.y, 0, "rehome c y"); eq(rh.h, 800, "rehome keeps h")
local rl = S.rehome({ x = 10, y = 50, w = 300, h = 900 }, "l", { x = -999, y = 0, w = 400, h = 900 })
eq(rl.x, 10, "rehome l x (anchor left)"); eq(rl.w, 400, "rehome keeps w")
eq(S.term_cmd("foot", "x"), "foot --app-id=x", "foot class"); eq(S.term_cmd("/bin/kitty -1", "x"), "/bin/kitty -1 --class=x", "kitty class")
print(n .. " checks ok")
