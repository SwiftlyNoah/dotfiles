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
-- Each pill and bracket then gets its display (room.lua: the main display carries the whole bar,
-- the others a quiet one), and the main bar's side pills are listed for the middle to measure.
local L = require("lilac")
local menus = require("menus")
local room = require("room")

local members, pills, placed = {}, {}, {}
local add = sbar.add
sbar.add = function(kind, name, ...)
  local item = add(kind, name, ...)
  local count = select("#", ...)
  local opts = count > 0 and select(count, ...) or nil
  local position = type(opts) == "table" and opts.position and tostring(opts.position) or nil
  if kind == "bracket" then
    placed[#placed + 1] = item.name
  elseif kind ~= "event" and position then
    local owner = position:match("^popup%.(.+)$")
    -- The volume's popup is no menu (items/volume.lua): the pointer over it changes nothing.
    if owner == "volume" then
      -- nothing
    elseif owner then
      menus.row(owner, item)
    else
      members[#members + 1] = item.name
      pills[#pills + 1] = item
      placed[#placed + 1] = item.name
      local word = item.name:match("^[^.]+")
      if word ~= "edge" and word ~= "now" then
        if position == "left" then room.left[#room.left + 1] = item.name end
        if position == "right" then room.right[#room.right + 1] = item.name end
      end
    end
  end
  return item
end

-- Each item loads on its own: one that fails leaves its traceback in SketchyBar's error log and
-- a small pill saying so, and every other item still draws.
local failed = {}
-- On a snug bar the now pill joins the right side as its innermost pill (items/now.lua), so it
-- loads after the right side's other pills there.
local order = {
  "edges", -- first of all: the outermost item on each side
  "volume", -- then the volume's anchor, at the right end, so it hangs under the clock
  "privacy", -- the others ask it whether to show private text
  "moon", "focus", "spaces", "front_app", "app_menus", "now", "clock", "controls", "users", "awake", "clipboard", "studio", "pool", "alerts", "tray",
}
if room.snug then
  for i, name in ipairs(order) do
    if name == "now" then table.remove(order, i) break end
  end
  order[#order + 1] = "now"
end
for _, name in ipairs(order) do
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
-- Every item on its display, now and whenever the displays change (one plugged in or out, or
-- focus moving to another), heard by a hidden item of its own. It also looks every 30 seconds:
-- SketchyBar lists no displays while the screen is locked, so a bar started then puts every
-- role on the main display, and nothing else says when the list comes back.
room.assign(placed)
local roles = sbar.add("item", "room.roles", { position = "left", drawing = false, updates = true, update_freq = 30 })
-- The now pill's side is chosen as the bar loads (items/now.lua): when the displays change which
-- side it needs, the bar starts again, through launchd as Hammerspoon's watchdog does (a
-- --reload runs the config again over the items still there).
local loaded_snug = room.snug
local U = require("util")
local function look(force)
  local changed = room.read()
  if room.known and room.snug ~= loaded_snug and U.bar == "sketchybar" and not U.test then
    loaded_snug = room.snug
    sbar.exec("/bin/launchctl kickstart -k gui/$(id -u)/org.nix-community.home.sketchybar")
    return
  end
  if changed or force then
    room.assign(placed)
    room.changed()
  end
end
roles:subscribe({ "display_change", "system_woke" }, function() look(true) end)
roles:subscribe("routine", function() look(false) end)
members[#members + 1] = roles.name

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
