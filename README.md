# Colonnade

Columns and tabs for Hyprland: a new window opens as a tab, and the columns always fit the screen.

![Three windows open as tabs; one moves out into a column, is resized, goes back into the tabs; a drawer with a music player slides in](docs/demo.webp)

Opening a window never resizes the others. You move a tab out when you want two things side by side.

![Four windows opened in a row, splitting against tabs](docs/img/idea.svg)

How it works, with diagrams: [docs/index.html](docs/index.html).

## Install

Needs Hyprland 0.56 or later with a Lua config (`~/.config/hypr/hyprland.lua`). Nothing to compile.

```sh
git clone https://github.com/nazzacode/colonnade ~/.config/hypr/colonnade
echo 'require("colonnade").setup({ keys = "SUPER" })' >> ~/.config/hypr/hyprland.lua
```

It starts working when Hyprland reloads the config, which is on save. To remove it, delete the line and the folder.

`keys = "SUPER"` replaces whatever you had on the keys below. Leave it out to bind your own:

```lua
local c = require("colonnade").setup({})
hl.bind("SUPER + SHIFT + l", c.move("right"))
hl.bind("SUPER + backslash", c.msg("preset w"))
```

## Keys

| Super + | |
|---|---|
| `h j k l`, arrows | focus; sideways walks the tabs first |
| `Shift` + the same | move: along the tabs, out into a column, into the next tabs; up and down stack |
| `Ctrl` + the same | swap with the neighbour |
| `Tab`, `Shift Tab` | next, previous window, every tab counted |
| `t` | all windows into one set of tabs, or apart again |
| `-` `=`, with `Shift` for height | move a border |
| `\`, `Shift \` | width, height: a third, a half, two thirds |
| `Backspace` | even columns and rows |
| `Ctrl m`, `Ctrl t` | mirror the columns, turn columns into rows |
| `Shift 1` … `0` | send this tab, not the whole stack, to a workspace |
| right-drag | move the nearest border |

## Options

| | default | |
|---|---|---|
| `keys` | none | modifier for the keys above |
| `tabs` | `true` | `false`: new windows get their own column |
| `default` | `true` | `false`: register the layout without selecting it |
| `drawers` | off | five floating slots: `'` show or hide, `Shift '` in or out, `Shift Return` drop-down terminal |
| `terminal` | `"foot"` | for the drop-down terminal |
| `style` | `true` | `false`: leave the look of Hyprland's tab bar alone |
| `no_tab` | password prompts | classes that never become tabs, `{ ["name"] = true }` |
| `glass_tabs` | off | see below |
| `icons`, `icon_dirs` | | your logo rules and folders, tried first |

## Tab bar with logos

![Tab bar with app logos](docs/img/tabs.png)

This is a compiled plugin, a patched [hypr-glass-tabs](https://github.com/EwhenJoo/hypr-glass-tabs). It loads only into the exact Hyprland build it was made for, and works on 0.56 only for now: it does not build against 0.57. Without it everything else works, with Hyprland's own tab bar.

With Home Manager, built against your own Hyprland, logos included:

```nix
inputs.colonnade.url = "github:nazzacode/colonnade";
# in your home configuration
imports = [ inputs.colonnade.homeModules.default ];
colonnade = { enable = true; glassTabs = true; };
```

Then set `glass_tabs = true` in `setup`. Without Nix, get the logos with `tools/fetch-icons.sh`, apply `glass-tabs/hypr-glass-tabs.patch` to hypr-glass-tabs at `93a842d`, run its `make`, and copy `build/glass-tabs.so` into `glass-tabs/`.

Add a logo: `icons = { { class = "myapp", icon = "/path/to/logo.svg", strip = " - My App" } }`.

## Limits

- Dragging a window border directly needs `patches/hyprland-lua-layout-resize.patch` in Hyprland itself. Use Super + right-drag instead.
- Hyprland's Lua layouts are new. This is tested on 0.56.2; on 0.57.2 only the config check has been run.

## Tests

`lua tests/layout_test.lua . && lua tests/drawers_test.lua .`, or `nix flake check`, which also has Hyprland check the config. `lua tools/diagrams.lua .` redraws the diagrams.

## Credits

i3 for tabbed containers, PaperWM for windows that do not resize each other, niri for columns and preset widths, [hypr-glass-tabs](https://github.com/EwhenJoo/hypr-glass-tabs) (MIT) for the tab bar. Logos: [Simple Icons](https://simpleicons.org) (CC0), [Lobe Icons](https://github.com/lobehub/lobe-icons) (MIT) for OpenAI and Grok, [Codicons](https://github.com/microsoft/vscode-codicons) (CC BY 4.0) for VS Code. Logos are trademarks of their owners.

MIT licence. The Hyprland patch is BSD-3-Clause, like Hyprland.
