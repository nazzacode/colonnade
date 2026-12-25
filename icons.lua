-- icons.lua · which logo and title a tab gets. Read by the patched glass-tabs plugin on every config load.
-- For each tab: 1. the first rule whose class / title is contained in the window's (class lowercased) names a logo.
-- 2. No rule → names guessed from the class: a web app's host (chrome-web.whatsapp.com__-Default → whatsapp), the whole
-- class, then its dotted parts from the end (com.mitchellh.ghostty → ghostty). 3. The first <dir>/<name>.svg found is
-- drawn as a mask in the title's colour, so any SVG comes out monochrome. 4. Nothing found → glyph (Nerd Font).
-- rule = { class?, title?, icon? (name or /path.svg), glyph?, strip? = title suffix(es) to drop }
return function(here, o)
  local dirs = {}
  for _, d in ipairs(o.icon_dirs or {}) do dirs[#dirs + 1] = d end
  dirs[#dirs + 1] = here .. "/icons"
  dirs[#dirs + 1] = here .. "/icons/simple-icons" -- tools/fetch-icons.sh
  local rules = {}
  for _, r in ipairs(o.icons or {}) do rules[#rules + 1] = r end -- yours first
  for _, r in ipairs({
    -- sites as apps
    { class = "mail.google.com", icon = "gmail", strip = " - Gmail" },
    { class = "calendar.google.com", icon = "googlecalendar", strip = " - Google Calendar" },
    { class = "google.com__maps", icon = "googlemaps", strip = " - Google Maps" },
    { class = "translate.google.com", icon = "googletranslate", strip = " - Google Translate" },
    { class = "gemini.google.com", icon = "googlegemini" },
    { class = "chatgpt.com", icon = "openai" },
    { class = "grok.com", icon = "grok" },
    -- apps
    { class = "zen", icon = "zenbrowser", strip = " — Zen Browser" },
    { class = "vivaldi-stable", icon = "vivaldi", strip = " - Vivaldi" },
    { class = "firefox", strip = " — Mozilla Firefox" },
    { class = "chromium", icon = "googlechrome", strip = " - Chromium" },
    { class = "chrome", icon = "googlechrome", strip = " - Google Chrome" },
    { class = "brave", icon = "brave", strip = " - Brave" },
    { class = "code", icon = "vscode", strip = " - Visual Studio Code" },
    { class = "obsidian", strip = " - Obsidian" },
    { class = "slack", glyph = "\u{F04B1}" }, -- not in Simple Icons
    { class = "kitty", glyph = "\u{F018D}" },
    { class = "foot", glyph = "\u{F018D}" },
    { class = "nautilus", glyph = "\u{F024B}" },
  }) do rules[#rules + 1] = r end
  return { dirs = dirs, size = 0.9, gap = 0.45, rules = rules } -- size, gap × title font px
end
