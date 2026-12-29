-- The volume, only while it changes: the menu bar that showed it stays hidden, so the bar shows
-- the new level for two seconds, then lets it go. It hangs below the bar's right end, under the
-- clock, as macOS's own volume indicator does: a small popup with the speaker, a level bar and the
-- figure, drawn over whatever is below and taking no room on the bar. (It once kept an empty slot
-- on the band, 80 points a 1920 point bar couldn't spare.)
-- Its anchor is an item of no width at the very right end (items/init.lua loads it just after the
-- edges), so the popup's right edge lines up with the clock pill's. It isn't a menu: it opens by
-- itself, never closes another popup, and the pointer passes through it.
local L = require("lilac")

local BAR = 120 -- the level bar's length, in points

local volume = sbar.add("item", "volume", {
  position = "right",
  drawing = true,
  updates = true,
  width = 0,
  icon = { drawing = false },
  label = { drawing = false },
  background = { drawing = false },
  popup = { align = "right", y_offset = 6 },
})

local level = sbar.add("slider", "volume.level", BAR, {
  position = "popup." .. volume.name,
  slider = {
    highlight_color = L.c("iris"),
    background = { height = 6, corner_radius = 3, color = L.c("overlay") },
    knob = { drawing = false },
  },
  icon = { string = L.glyph.volume_mid, color = L.c("iris"), padding_left = L.row.inset, padding_right = L.inset },
  -- Room for "100%", so the popup never changes width as the level does.
  label = { string = "", color = L.c("text"), font = L.fonts.head, width = L.inset + L.text_width(4, 1, L.fonts.head.size) + L.row.inset,
            align = "right", padding_left = 0, padding_right = L.row.inset },
  background = { height = 30, color = 0x00000000 },
})

local shown, open = 0, false

local function reveal(on)
  if on == open then return end
  open = on
  volume:set({ popup = { drawing = on } })
end

volume:subscribe("volume_change", function(env)
  local v = tonumber(env.INFO) or 0
  local g = v == 0 and L.glyph.volume_off or v < 34 and L.glyph.volume_low
    or v < 67 and L.glyph.volume_mid or L.glyph.volume_high
  shown = shown + 1
  local mine = shown
  L.animate("tick", function()
    level:set({ slider = { percentage = v } })
  end)
  level:set({ icon = { string = g, color = v == 0 and L.c("muted") or L.c("iris") }, label = { string = v .. "%" } })
  reveal(true)
  sbar.delay(2, function()
    if mine == shown then reveal(false) end
  end)
end)
