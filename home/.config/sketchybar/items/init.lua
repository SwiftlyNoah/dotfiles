-- Left: the moon, the Spaces and the app in front. Center: what's now and next. Right, from the
-- edge in: the clock, Controls, the user switcher, Amphetamine (awake), Maccy (clipboard), the
-- Studio, the pool, alerts, and the volume while it changes.
-- Every item on the bar (popups aside) joins one layer, edge.band, made at the end: a bracket
-- spanning the whole band, drawn all but invisible, so a click anywhere on the band is the bar's
-- and never reaches macOS's menu bar under it (an app's menus, or its clock, which opens
-- Notification Center, which SketchyBar's windows don't survive). SketchyBar passes hover only
-- to a bracket's own members, so every item must be one, or its hover stops working.
-- Every popup's rows and every other pill also tell menus.lua where the pointer is, so the popups
-- open, hand off and close as one menu bar.
local L = require("lilac")
local menus = require("menus")

local members, pills = {}, {}
local add = sbar.add
sbar.add = function(kind, name, ...)
  local item = add(kind, name, ...)
  local count = select("#", ...)
  local opts = count > 0 and select(count, ...) or nil
  local position = type(opts) == "table" and opts.position and tostring(opts.position) or nil
  if kind ~= "bracket" and kind ~= "event" and position then
    local owner = position:match("^popup%.(.+)$")
    if owner then
      menus.row(owner, item)
    else
      members[#members + 1] = item.name
      pills[#pills + 1] = item
    end
  end
  return item
end

-- Each item loads on its own: one that fails leaves its traceback in SketchyBar's error log and
-- a small pill saying so, and every other item still draws.
local failed = {}
for _, name in ipairs({
  "edges", -- first of all: the outermost item on each side
  "privacy", -- the others ask it whether to show private text
  "moon", "focus", "spaces", "front_app", "app_menus", "now", "clock", "controls", "users", "awake", "clipboard", "studio", "pool", "alerts", "tray", "volume",
}) do
  local ok, err = xpcall(require, debug.traceback, "items." .. name)
  if not ok then
    failed[#failed + 1] = name
    io.stderr:write("bar: items/" .. name .. ".lua failed: " .. tostring(err) .. "\n")
  end
end
if #failed > 0 then
  sbar.add("item", "bar.error", L.pill_item({
    position = "left",
    icon = { string = L.glyph.alert, color = L.c("love") },
    label = { string = "bar: " .. table.concat(failed, ", ") .. " failed", font = L.fonts.strong, color = L.c("love") },
  }))
end

-- Last of all, so that the band being there also says the whole config ran.
sbar.add = add
menus.neutral(pills)
sbar.add("bracket", "edge.band", members, {
  background = { drawing = true, color = 0x01000000, height = 40, corner_radius = 0 },
})

-- Every popup opens once off screen, so its first real open is quick (menus.lua, Rehearsal):
-- after the items' first reads have filled their rows, and again once the slower reads (Studio's,
-- the alerts') have, as a row hidden in the first shows only in the second. (BAR_REHEARSE=0: not
-- at all, for the tests.)
if os.getenv("BAR_REHEARSE") ~= "0" then
  sbar.delay(2, menus.rehearse_bar)
  sbar.delay(12, menus.rehearse_bar)
end
