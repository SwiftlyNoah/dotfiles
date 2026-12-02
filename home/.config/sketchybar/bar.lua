-- The bar itself is invisible: only its pills draw, floating a few points below the top edge,
-- over the menu bar macOS keeps hidden until the pointer touches the top.
local L = require("lilac")

sbar.bar({
  position = "top",
  height = 38,
  y_offset = 4,
  margin = 10,
  padding_left = 0,
  padding_right = 0,
  color = 0x00000000,
  border_width = 0,
  shadow = false,
  sticky = true,
  topmost = "window",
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
  },
  padding_left = 0,
  padding_right = 0,
  scroll_texts = false,
})
