-- Something broken: noah-os's open alerts (a job failing, the scheduler stopped, a source gone
-- stale), from freshness.json, which every tick rewrites. Nothing draws while all is well.
-- Hover for what and how to fix it; click for the portal.
local L = require("lilac")
local U = require("util")

local FRESHNESS = U.home .. "/me/_system/freshness.json"
local QUERY = [[(.alerts.open // [])[] | [(.title // .what // "alert"), (.fix // "")] | @tsv]]

local alerts = sbar.add("item", "alerts", {
  position = "right",
  drawing = false,
  update_freq = 120,
  updates = true,
  icon = { string = L.glyph.alert, color = L.c("love"), padding_left = 11, padding_right = 4 },
  label = { font = L.text(12.5, "SemiBold"), color = L.c("love"), padding_right = 11 },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
  click_script = "open -g 'noahsmac://portal'",
  popup = { align = "right" },
})

local ROWS = 6
local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "alerts.row." .. i, {
    position = "popup." .. alerts.name,
    drawing = false,
    icon = { drawing = false },
    label = { font = L.text(12.5, "Regular"), color = L.c("text"), padding_left = 14, padding_right = 14, max_chars = 80 },
    background = { height = 24 },
  })
end

local function update()
  sbar.exec("jq -r " .. U.quote(QUERY) .. " " .. U.quote(FRESHNESS) .. " 2>/dev/null", function(out)
    local list = U.rows(out)
    alerts:set({ drawing = #list > 0, label = { string = tostring(#list) } })
    for i = 1, ROWS do
      local a = list[i]
      rows[i]:set(a and { drawing = true, label = { string = a[1] } } or { drawing = false })
    end
  end)
end

alerts:subscribe({ "routine", "forced", "system_woke", "noah_today" }, update)
alerts:subscribe("mouse.entered", function() alerts:set({ popup = { drawing = true } }) end)
alerts:subscribe({ "mouse.exited", "mouse.exited.global" }, function() alerts:set({ popup = { drawing = false } }) end)
update()
