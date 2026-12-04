local wezterm = require("wezterm")
local config = wezterm.config_builder()

-- Moon: my own take on Rosé Pine Moon. A deeper purple-grey ground, softer text that
-- sits back in the glass, a quiet grey cursor, and a selection tinted with iris (lavender).
local moon = wezterm.color.get_builtin_schemes()["rose-pine-moon"]
moon.background = "#1f1d30"
moon.foreground = "#cfcce0" -- a step down from Rosé Pine's #e0def4
moon.cursor_bg = "#908caa" -- subtle
moon.cursor_border = "#908caa"
moon.cursor_fg = "#1f1d30"
moon.selection_bg = "#4a3f66" -- iris mixed into the ground
moon.selection_fg = "#e0def4"
-- The sixteen terminal colors, written out though they're the built-in scheme's own, so that
-- another theme's recolor (palette.py --recolor) reaches them too: overlay, love, foam, gold,
-- pine, iris, rose, bright; muted in place of overlay for the bright black.
moon.ansi = { "#393552", "#eb6f92", "#9ccfd8", "#f6c177", "#3e8fb0", "#c4a7e7", "#ea9a97", "#e0def4" }
moon.brights = { "#6e6a86", "#eb6f92", "#9ccfd8", "#f6c177", "#3e8fb0", "#c4a7e7", "#ea9a97", "#e0def4" }
config.color_schemes = { Moon = moon }
config.color_scheme = "Moon"

config.font = wezterm.font("Maple Mono NF")
config.font_size = 14.5
config.window_background_opacity = 0.82
config.macos_window_background_blur = 60
config.hide_tab_bar_if_only_one_tab = true
config.window_decorations = "RESIZE"

-- Which editor a clicked file opens in. Both `code` and `cursor` take
-- `--goto file:line:col`, so switching is a one-word change.
local EDITOR = "/opt/homebrew/bin/code"

config.hyperlink_rules = wezterm.default_hyperlink_rules()

-- Absolute paths: /Users/me/thing.ts, optionally :line or :line:col
table.insert(config.hyperlink_rules, {
  -- [==[ ]==] not [[ ]], because the character class below contains ]] and a
  -- plain long bracket would end the string right there.
  regex = [==[(?:^|[\s"'`(\[])(/[^\s"'`)\]]+\.[A-Za-z0-9_]+(?::\d+)?(?::\d+)?)]==],
  format = "openfile:$1",
  highlight = 1,
})

-- Repo-relative paths: lib/api/requestAPI.ts:142
table.insert(config.hyperlink_rules, {
  regex = [==[(?:^|[\s"'`(\[])([\w.\-]+(?:/[\w.\-]+)+\.[A-Za-z0-9_]+(?::\d+)?(?::\d+)?)]==],
  format = "openfile:$1",
  highlight = 1,
})

-- Opening a link, and the multiplexer problem.
--
-- These rules only ever fire if WEZTERM sees the click. Inside Herdr they
-- normally do not: Herdr defaults to mouse_capture = true and owns the mouse,
-- and it has no plain-text link scanner of its own: it makes OSC 8
-- hyperlinks clickable and nothing else. So a bare path printed by a program
-- is not a link to Herdr, and the click never reaches WezTerm either.
--
-- SHIFT is the terminal-native bypass: holding it makes WezTerm handle the
-- mouse itself instead of forwarding to the application. So inside Herdr the
-- working gesture is Shift-click (or Shift-Cmd-click), and both are bound
-- below. Outside Herdr, plain Cmd-click works too.
--
-- The Down bindings are Nops so these gestures do not also start a text
-- selection. Plain click is left alone: it still selects, and WezTerm's
-- default already opens links with it when nothing is captured.
config.mouse_bindings = {
  {
    event = { Down = { streak = 1, button = "Left" } },
    mods = "SUPER",
    action = wezterm.action.Nop,
  },
  {
    event = { Up = { streak = 1, button = "Left" } },
    mods = "SUPER",
    action = wezterm.action.OpenLinkAtMouseCursor,
  },
  {
    event = { Down = { streak = 1, button = "Left" } },
    mods = "SHIFT|SUPER",
    action = wezterm.action.Nop,
  },
  {
    event = { Up = { streak = 1, button = "Left" } },
    mods = "SHIFT|SUPER",
    action = wezterm.action.OpenLinkAtMouseCursor,
  },
}

wezterm.on("open-uri", function(window, pane, uri)
  local target = uri:match("^openfile:(.+)$")
  if not target then return true end

  local path, line = target:match("^(.-):(%d+)")
  path = path or target

  if not path:match("^/") then
    local cwd = pane:get_current_working_dir()
    if cwd then
      local dir = type(cwd) == "userdata" and cwd.file_path
        or (tostring(cwd):gsub("^file://[^/]*", ""))
      if dir then path = dir:gsub("/$", "") .. "/" .. path end
    end
  end

  wezterm.background_child_process({
    EDITOR, "--goto", line and (path .. ":" .. line) or path,
  })
  return false
end)

return config
