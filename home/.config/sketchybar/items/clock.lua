-- The clock: the day in a quiet color, the time bright, its seconds dimmer beside it. A click
-- opens the portal's Today.
local L = require("lilac")
local U = require("util")

-- Right items are added from the screen's edge inward: the seconds first, then the time.
local seconds = sbar.add("item", "clock.seconds", {
  position = "right",
  icon = { drawing = false },
  label = { font = L.text(13.0, "Regular"), color = L.c("muted"), padding_left = 0, padding_right = 12 },
  padding_right = 0, -- the corner strip (items/edges.lua) runs right up to it
  click_script = U.open("noahsmac://portal"),
})

local time = sbar.add("item", "clock", {
  position = "right",
  update_freq = 1,
  icon = {
    font = L.text(13.0, "Regular"),
    color = L.c("subtle"),
    padding_left = 12,
    padding_right = 6,
  },
  label = { font = L.text(13.0, "SemiBold"), color = L.c("bright"), padding_right = 0 },
  padding_left = L.gap,
  click_script = U.open("noahsmac://portal"),
})

sbar.add("bracket", "clock.pill", { time.name, seconds.name }, { background = L.pill })

local function tick()
  local h = tonumber(os.date("%I"))
  time:set({
    icon = { string = os.date("%a ") .. tonumber(os.date("%d")) .. os.date(" %b") },
    label = { string = string.format("%d:%s", h, os.date("%M")) },
  })
  seconds:set({ label = { string = os.date(":%S %p") } })
end

time:subscribe({ "routine", "forced", "system_woke" }, tick)
tick()
