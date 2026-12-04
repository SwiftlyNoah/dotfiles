-- The Focus that's on, beside the moon, in the nearest Lilac Moon color to the mode's own tint.
-- Hammerspoon reads macOS's Focus records and sends `noah_focus`; nothing draws without a Focus.
-- A click opens Focus settings.
local L = require("lilac")

sbar.add("event", "noah_focus")

local glyphs = {
  ["com.apple.donotdisturb.mode.default"] = "\u{F0376}", -- minus in a circle (do not disturb)
  ["com.apple.focus.reduce-interruptions"] = "\u{F0376}",
  ["com.apple.sleep.sleep-mode"] = "\u{F02E3}", -- bed
  ["com.apple.focus.work"] = "\u{F00D6}", -- briefcase
  ["com.apple.focus.personal-time"] = "\u{F0004}", -- person
}

-- macOS's system colors to the palette.
local tints = {
  systemIndigoColor = "iris", systemPurpleColor = "iris", systemPinkColor = "love", systemRedColor = "love",
  systemOrangeColor = "gold", systemYellowColor = "gold", systemMintColor = "foam", systemTealColor = "foam",
  systemCyanColor = "foam", systemBlueColor = "pine", systemGreenColor = "pine", systemBrownColor = "rose",
}

local focus = sbar.add("item", "focus", {
  position = "left",
  drawing = false,
  updates = true,
  icon = { padding_left = 11, padding_right = 4 },
  label = { font = L.text(12.5, "Medium"), padding_right = 11 },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
  click_script = "open 'x-apple.systempreferences:com.apple.Focus-Settings.extension'",
})

focus:subscribe("noah_focus", function(env)
  if (env.ID or "") == "" then
    focus:set({ drawing = false })
    return
  end
  local color = L.c(tints[env.TINT] or "iris")
  focus:set({
    drawing = true,
    icon = { string = glyphs[env.ID] or "\u{F0376}", color = color },
    label = { string = env.MODE, color = color },
  })
end)

sbar.exec("/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs -q -c 'BarFocus()' 2>/dev/null")
