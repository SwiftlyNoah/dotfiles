-- macOS Spaces as chips, Andrew's idea in Lilac Moon: each Space keeps an accent of its own, and
-- the one in front wears it. SketchyBar draws a chip only for Spaces that exist.
local L = require("lilac")

-- macOS's key codes for 1 to 9 and 0: a click presses ⌃ and the number ("Switch to Desktop N"
-- in Keyboard Shortcuts, Mission Control).
local keycodes = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 }
local accents = { "iris", "foam", "gold", "rose", "love", "pine", "iris", "foam", "gold", "rose" }
local names = {}

for i = 1, 10 do
  local accent = accents[i]
  local space = sbar.add("space", "space." .. i, {
    position = "left",
    space = i,
    icon = { drawing = false },
    label = {
      string = tostring(i),
      font = L.text(12.5, "SemiBold"),
      color = L.c("subtle"),
      padding_left = 9,
      padding_right = 9,
      align = "center",
      width = 26,
    },
    background = { color = L.c(accent, 0), height = 22, corner_radius = 7 },
    padding_left = i == 1 and (L.gap + 4) or 2,
    padding_right = 2,
    click_script = "osascript -e 'tell application \"System Events\" to key code " .. keycodes[i] .. " using control down' 2>/dev/null",
  })
  space:subscribe("space_change", function(env)
    local on = env.SELECTED == "true"
    space:set({
      label = { color = on and L.c("base") or L.c("subtle") },
      background = { color = L.c(accent, on and 0.9 or 0) },
    })
  end)
  names[#names + 1] = space.name
end

-- The last chip's right side closes the pill with room to spare, as the first chip's left does.
sbar.add("item", "spaces.end", { position = "left", width = 4 + L.gap, icon = { drawing = false },
  label = { drawing = false } })
sbar.add("bracket", "spaces", names, {
  background = L.pill,
})
