-- The volume, only while it changes: the menu bar that showed it stays hidden, so the bar shows
-- the new level for two seconds, then lets it go.
local L = require("lilac")

local volume = sbar.add("item", "volume", {
  position = "right",
  drawing = false,
  updates = true,
  icon = { color = L.c("iris"), padding_left = 11, padding_right = 4 },
  label = { font = L.text(12.5, "Medium"), padding_right = 11 },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
})

local shown = 0

volume:subscribe("volume_change", function(env)
  local v = tonumber(env.INFO) or 0
  local g = v == 0 and L.glyph.volume_off or v < 34 and L.glyph.volume_low
    or v < 67 and L.glyph.volume_mid or L.glyph.volume_high
  shown = shown + 1
  local mine = shown
  volume:set({ drawing = true, icon = { string = g }, label = { string = v .. "%" } })
  sbar.delay(2, function()
    if mine == shown then volume:set({ drawing = false }) end
  end)
end)
