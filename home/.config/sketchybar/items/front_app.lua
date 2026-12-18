-- The app in front: its glyph from sketchybar-app-font (one calm color, not the app's own) and
-- its name. Hammerspoon sends the name together with the app's menu titles (items/app_menus.lua
-- sets both at once, so a switch never shows one app's name over another's menus); SketchyBar's
-- own front_app_switched shows an app seen before at once, with its titles as they last were, and
-- sets the name alone only when Hammerspoon hasn't spoken for it by then.
local L = require("lilac")

local ok, icon_map = pcall(require, "icon_map")

local front = sbar.add("item", "front_app", L.pill_item({
  position = "left",
  icon = { font = { family = L.apps, style = "Regular", size = 15.0 }, color = L.c("iris") },
  popup = { align = "left" },
  updates = true,
}))

local F = { item = front, name = nil, on_alone = nil, on_switch = nil }

-- Shows name (no-op when it shows already).
function F.show(name)
  if not name or name == "" or name == F.name then return end
  F.name = name
  front:set({ icon = { string = ok and icon_map[name] or ":default:" }, label = { string = name } })
end

-- How long Hammerspoon has to send the switch with its menus.
F.WAIT = 0.25

front:subscribe("front_app_switched", function(env)
  local name = env.INFO
  F.latest = name
  if name == F.name then return end
  -- An app seen before shows at once (items/app_menus.lua).
  if F.on_switch and F.on_switch(name) then return end
  sbar.delay(F.WAIT, function()
    -- Only the last switch counts: a quick there and back is already right.
    if F.latest ~= name or name == F.name then return end
    if F.on_alone then F.on_alone(name) end
    F.show(name)
  end)
end)

return F
