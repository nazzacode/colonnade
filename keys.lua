-- keys.lua · the suggested binds, on setup({ keys = "SUPER" }). Whatever sat on these keys before is unbound first.
return function(A, mod)
  local dsp = hl.dsp
  local bind = function(key, f, desc, opts)
    key = mod .. " + " .. key
    pcall(hl.unbind, key)
    opts = opts or {}
    opts.description = desc
    hl.bind(key, f, opts)
  end
  local held = function() return { repeating = true } end

  for dir, keys in pairs({ left = { "h", "left" }, down = { "j", "down" }, up = { "k", "up" }, right = { "l", "right" } }) do
    for _, k in ipairs(keys) do
      bind(k, dsp.focus({ direction = dir }), "focus " .. dir .. ", tabs first")
      bind("SHIFT + " .. k, A.move(dir), "move " .. dir)
      bind("CTRL + " .. k, A.msg("swap " .. dir:sub(1, 1), dsp.window.swap({ direction = dir })), "swap " .. dir)
    end
  end
  for i = 1, 10 do bind("SHIFT + " .. i % 10, A.send({ workspace = i, follow = true }), "send this tab to workspace " .. i) end
  bind("Tab", A.cycle(1), "next window, every tab")
  bind("SHIFT + Tab", A.cycle(-1), "previous window")
  bind("t", A.tab_all, "tab everything / untab")
  bind("equal", A.msg("nudge r 40", dsp.window.resize({ x = 40, y = 0, relative = true })), "border right", held())
  bind("minus", A.msg("nudge l 40", dsp.window.resize({ x = -40, y = 0, relative = true })), "border left", held())
  bind("SHIFT + equal", A.msg("nudge d 40", dsp.window.resize({ x = 0, y = 40, relative = true })), "border down", held())
  bind("SHIFT + minus", A.msg("nudge u 40", dsp.window.resize({ x = 0, y = -40, relative = true })), "border up", held())
  bind("backslash", A.msg("preset w"), "width ⅓ ½ ⅔")
  bind("SHIFT + backslash", A.msg("preset h"), "height ⅓ ½ ⅔")
  bind("BackSpace", A.msg("equalize"), "even columns and rows")
  bind("CTRL + m", A.msg("mirror"), "mirror columns")
  bind("CTRL + t", A.msg("transpose"), "columns ↔ rows")
  A.mouse(mod, "mouse:273")
  if A.drawers then
    bind("apostrophe", A.drawers.toggle, "drawers: show / hide")
    bind("SHIFT + apostrophe", A.drawers.in_out, "window into / out of the drawers")
    bind("SHIFT + Return", A.drawers.term, "drop-down terminal")
  end
end
