-- ~/.config/wezterm/wezterm.lua
local wezterm = require("wezterm")
local config = wezterm.config_builder()

config.color_scheme = "Dracula"
config.font_size = 17.0
config.window_background_opacity = 0.9
config.macos_window_background_blur = 30
config.window_padding = { left = 12, right = 12, top = 10, bottom = 10 }
config.hide_tab_bar_if_only_one_tab = true
config.window_decorations = "RESIZE | MACOS_FORCE_DISABLE_SHADOW"
config.initial_rows = 40
config.initial_cols = 120

-- macOS-style line and word movement in the shell.
-- Cmd+Left/Right: beginning/end of line (Ctrl-A / Ctrl-E)
-- Option+Left/Right: backward/forward word (Esc-b / Esc-f)
config.keys = {
  { key = "LeftArrow", mods = "CMD", action = wezterm.action.SendString("\x01") },
  { key = "RightArrow", mods = "CMD", action = wezterm.action.SendString("\x05") },
  { key = "LeftArrow", mods = "OPT", action = wezterm.action.SendString("\x1bb") },
  { key = "RightArrow", mods = "OPT", action = wezterm.action.SendString("\x1bf") },
}

return config
