-- The bar is a Lilac Moon band across the whole top edge, drawn above everything, macOS's menu
-- bar included: that menu bar never hides (home.nix), so it never slides down, and the band
-- covers it, so it is never seen or clicked. The pills sit on the band, and the band runs on
-- around the screen as a frame (Hammerspoon).
local L = require("lilac")

sbar.bar({
  position = "top",
  height = 40,
  y_offset = 0,
  margin = 0,
  corner_radius = 0,
  -- No padding of the bar's own: a click in it would fall through the band to macOS's menu bar
  -- (its clock opens Notification Center, which SketchyBar's windows don't survive). The outer
  -- corners hold invisible strips (items/edges.lua) and the pills start where the windows' do.
  padding_left = 0,
  padding_right = 0,
  -- Translucent and blurred, like WezTerm: the wallpaper's lilac glows through, and the blur
  -- leaves nothing of the menu bar under it to read. Hammerspoon carries the same color down the
  -- screen's sides and bottom as a frame (drawFrames in home/.hammerspoon/init.lua).
  color = L.c("base", 0.66),
  blur_radius = 60,
  border_width = 0,
  shadow = false,
  sticky = true,
  topmost = "on",
  font_smoothing = true,
  notch_width = 200, -- a 14" or 16" MacBook Pro's notch, with room either side
})

sbar.default({
  updates = "when_shown",
  icon = {
    font = L.text(14.0, "Regular"),
    color = L.c("text"),
    padding_left = 10,
    padding_right = 4,
  },
  label = {
    font = L.text(13.0, "Medium"),
    color = L.c("text"),
    padding_left = 4,
    padding_right = 10,
  },
  background = { height = 26, corner_radius = 8 },
  popup = {
    background = L.popup,
    blur_radius = 40,
    y_offset = 6,
    height = 28, -- each row's height; without it a row is as tall as the bar
  },
  padding_left = 0,
  padding_right = 0,
  scroll_texts = false,
})
