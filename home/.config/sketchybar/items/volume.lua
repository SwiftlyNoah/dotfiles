-- The volume, only while it changes: the menu bar that showed it stays hidden, so the bar shows
-- the new level for two seconds, then lets it go. It never pops and never moves a neighbor: its
-- slot is kept, a fixed width with room for "100%", at the inner end of the right side (where an
-- empty slot shows nothing), and the pill fades in and out there (L.motion.change). Growing it
-- from nothing was tried on the bar: its glyphs stood outside its ground while it grew.
local L = require("lilac")

-- The pill's two parts at fixed widths (a set width holds its paddings): the glyph's column and
-- room for "100%" in the label font.
local ICON = L.inset + 16 + L.join
local LABEL = L.join + L.text_width(4, 1, L.fonts.label.size) + L.inset
local WIDTH = ICON + LABEL
-- Shut, the ground keeps 1/255 of its color: a window with nothing to draw is taken off screen,
-- and brought back for the fade it flickered, a frame with its text and a frame without.
local FAINT = 1 / 255

local volume = sbar.add("item", "volume", L.pill_item({
  position = "right",
  drawing = true,
  updates = true,
  width = WIDTH,
  icon = { color = L.c("iris", 0), width = ICON },
  label = { color = L.c("text", 0), width = LABEL, align = "left" },
  background = { color = L.c("surface", FAINT), border_color = L.c("high", 0) },
}))

local shown, open = 0, false

-- Shows (on) or hides the pill.
local function reveal(on)
  if on == open then return end
  open = on
  local a = on and 1 or 0
  L.animate("change", function()
    volume:set({
      icon = { color = L.c("iris", a) },
      label = { color = L.c("text", a) },
      background = { color = L.c("surface", on and 0.9 or FAINT), border_color = L.c("high", 0.55 * a) },
    })
  end)
end

volume:subscribe("volume_change", function(env)
  local v = tonumber(env.INFO) or 0
  local g = v == 0 and L.glyph.volume_off or v < 34 and L.glyph.volume_low
    or v < 67 and L.glyph.volume_mid or L.glyph.volume_high
  shown = shown + 1
  local mine = shown
  volume:set({ icon = { string = g }, label = { string = v .. "%" } })
  reveal(true)
  sbar.delay(2, function()
    if mine == shown then reveal(false) end
  end)
end)
