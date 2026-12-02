-- The app in front: its glyph from sketchybar-app-font (one calm color, not the app's own) and
-- its name.
local L = require("lilac")

local ok, icon_map = pcall(require, "icon_map")
local function glyph(app)
  if ok and icon_map then
    local g = icon_map[app] or icon_map["Default"]
    if g then return g end
  end
  return ":default:"
end

local front = sbar.add("item", "front_app", {
  position = "left",
  icon = {
    font = { family = L.apps, style = "Regular", size = 15.0 },
    color = L.c("iris"),
    padding_left = 11,
    padding_right = 6,
  },
  label = { font = L.text(13.0, "Medium"), color = L.c("text"), padding_right = 12 },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
  updates = true,
})

front:subscribe("front_app_switched", function(env)
  front:set({ icon = { string = glyph(env.INFO) }, label = { string = env.INFO } })
end)
