-- Left: the moon, the Spaces and the app in front. Center: what's now and next. Right, from the
-- edge in: the clock, the Studio, the pool, alerts, and the volume while it changes.
-- Every item on the bar (popups aside) joins one layer, edge.band, made at the end: a bracket
-- spanning the whole band, drawn all but invisible, so a click anywhere on the band is the bar's
-- and never reaches macOS's menu bar under it (an app's menus, or its clock, which opens
-- Notification Center, which SketchyBar's windows don't survive). SketchyBar passes hover only
-- to a bracket's own members, so every item must be one, or its hover stops working.
local L = require("lilac")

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

-- Each item loads on its own: one that fails leaves its traceback in SketchyBar's error log and
-- a small pill saying so, and every other item still draws.
local failed = {}
for _, name in ipairs({
  "edges", -- first of all: the outermost item on each side
  "privacy", -- the others ask it whether to show private text
  "moon", "focus", "spaces", "front_app", "now", "clock", "controls", "studio", "pool", "alerts", "tray", "volume",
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
    label = { string = "bar: " .. table.concat(failed, ", ") .. " failed", font = L.text(12.5, "SemiBold"),
              color = L.c("love") },
  }))
end

-- Last of all, so that the band being there also says the whole config ran.
sbar.add = add
sbar.add("bracket", "edge.band", members, {
  background = { drawing = true, color = 0x01000000, height = 40, corner_radius = 0 },
})
