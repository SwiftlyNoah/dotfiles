-- Left: the moon, the Spaces and the app in front. Center: what's now and next. Right, from the
-- edge in: the clock, the Studio, the pool, alerts, and the volume while it changes.
-- Every item on the bar (popups aside) joins one layer, edge.band, made at the end: a bracket
-- spanning the whole band, drawn all but invisible, so a click anywhere on the band is the bar's
-- and never reaches macOS's menu bar under it (an app's menus, or its clock, which opens
-- Notification Center, which SketchyBar's windows don't survive). SketchyBar passes hover only
-- to a bracket's own members, so every item must be one, or its hover stops working.
local members = {}
local add = sbar.add
sbar.add = function(kind, name, ...)
  local item = add(kind, name, ...)
  local count = select("#", ...)
  local opts = count > 0 and select(count, ...) or nil
  if kind ~= "bracket" and kind ~= "event" and type(opts) == "table" and opts.position
    and not tostring(opts.position):match("^popup") then
    members[#members + 1] = item.name
  end
  return item
end

require("items.edges") -- first of all: the outermost item on each side
require("items.privacy") -- the others ask it whether to show private text
require("items.moon")
require("items.focus")
require("items.spaces")
require("items.front_app")
require("items.now")
require("items.clock")
require("items.controls")
require("items.studio")
require("items.pool")
require("items.alerts")
require("items.tray")
require("items.volume")

sbar.add = add
sbar.add("bracket", "edge.band", members, {
  background = { drawing = true, color = 0x01000000, height = 40, corner_radius = 0 },
})
