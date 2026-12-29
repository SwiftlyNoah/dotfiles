-- The clock: "Sun Dec 6  2:25:57 AM", the time bright and the date and seconds quieter beside
-- it; on a snug bar (room.lua) "Sun Dec 6  2:25 AM", the seconds' room given to the now pill. A
-- click opens the portal's Today.
local L = require("lilac")
local R = require("room")
local U = require("util")

-- Right items are added from the screen's edge inward: the seconds first, then the time. They
-- touch, so the time reads as one: the time's label ends where the seconds' begins.
local seconds = sbar.add("item", "clock.seconds", {
  position = "right",
  icon = { drawing = false },
  label = { color = L.c("subtle"), padding_left = 0 },
  click_script = U.open("noahsmac://portal"),
})

local time = sbar.add("item", "clock", {
  position = "right",
  update_freq = 1,
  -- Two spaces' room between the date and the time, so each reads on its own.
  icon = { font = L.fonts.label, color = L.c("subtle"), padding_right = L.inset },
  label = { font = L.fonts.strong, color = L.c("bright"), padding_right = 0 },
  click_script = U.open("noahsmac://portal"),
})

L.bracket("clock.pill", { time.name, seconds.name }, "right")
L.interactive("clock.pill", { time, seconds })

local function tick()
  time:set({
    icon = { string = os.date("%a %b ") .. tonumber(os.date("%d")) },
    label = { string = tonumber(os.date("%I")) .. os.date(":%M") },
  })
  seconds:set({ label = { string = os.date(R.snug and " %p" or ":%S %p") } })
end

time:subscribe({ "routine", "forced", "system_woke" }, tick)
tick()
