-- The app in front: its glyph from sketchybar-app-font (one calm color, not the app's own) and
-- its name.
local L = require("lilac")

local ok, icon_map = pcall(require, "icon_map")

local front = sbar.add("item", "front_app", L.pill_item({
  position = "left",
  icon = { font = { family = L.apps, style = "Regular", size = 15.0 }, color = L.c("iris") },
  updates = true,
}))

front:subscribe("front_app_switched", function(env)
  front:set({ icon = { string = ok and icon_map[env.INFO] or ":default:" }, label = { string = env.INFO } })
end)
