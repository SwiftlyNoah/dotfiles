-- The moon: Noah's Mac computes it (the light bars' color, amber in wind down, radio waves while
-- AirDrop is on) and sends `noah_moon`. A click opens Noah's Mac's own menu at the pointer:
-- scenes, Focus and Watch, the portal, AirDrop and the wallpaper.
local L = require("lilac")

sbar.add("event", "noah_moon")

local moon = sbar.add("item", "moon", {
  position = "left",
  icon = {
    string = L.glyph.moon,
    font = L.text(17.0),
    color = L.c("iris"),
    padding_left = 11,
    padding_right = 11,
  },
  label = { drawing = false },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
  click_script = "open -g 'noahsmac://menu'",
})

moon:subscribe("noah_moon", function(env)
  local state, color = env.STATE, env.COLOR
  if state == "airdrop" then
    moon:set({ icon = { string = L.glyph.airdrop, color = L.c("foam") } })
  elseif state == "wind_down" then
    moon:set({ icon = { string = L.glyph.moon, color = L.c("gold") } })
  elseif state == "tinted" and color and color:match("^#%x%x%x%x%x%x$") then
    moon:set({ icon = { string = L.glyph.moon, color = L.hex(color) } })
  else
    moon:set({ icon = { string = L.glyph.moon, color = L.c("iris") } })
  end
end)

-- Ask Noah's Mac for the moon now; it sends it again on every change.
sbar.exec("open -g 'noahsmac://moon'")
