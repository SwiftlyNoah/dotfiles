-- macOS Spaces as chips, Andrew's idea in Lilac Moon: each Space keeps an accent of its own, and
-- the one in front wears it. SketchyBar draws a chip only for Spaces that exist, and the pill
-- draws only while there are two or more: a lone chip says nothing.
local L = require("lilac")

-- macOS's key codes for 1 to 9 and 0: a click presses ⌃ and the number ("Switch to Desktop N"
-- in Keyboard Shortcuts, Mission Control).
local keycodes = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29 }
local accents = { "iris", "foam", "gold", "rose", "love" }
-- SketchyBar's display mask for a Space it can't place on any display: one that doesn't exist.
local NOWHERE = 1 << 30

local chips, names = {}, {}
for i = 1, 10 do
  local accent = accents[(i - 1) % #accents + 1]
  local space = sbar.add("space", "space." .. i, {
    position = "left",
    space = i,
    -- The chips and spaces.end hear events while hidden, so the pill comes back with a second
    -- Space and its chip already lit.
    updates = true,
    icon = { drawing = false },
    label = {
      string = tostring(i),
      font = L.fonts.strong,
      color = L.c("subtle"),
      padding_left = 0,
      padding_right = 0,
      align = "center",
      width = 26,
    },
    background = { color = L.c(accent, 0), height = L.chip.height, corner_radius = L.chip.corner_radius },
    -- The chips sit L.join apart and L.join in from the pill's ends (spaces.end makes the last).
    padding_left = i == 1 and L.join or L.join / 2,
    padding_right = L.join / 2,
    click_script = "osascript -e 'tell application \"System Events\" to key code " .. keycodes[i] .. " using control down' 2>/dev/null",
  })
  -- The Space in front wears its accent; the highlight moves by crossfading, the last chip
  -- letting go as the next lights (L.motion.change). Under the pointer, a chip not in front
  -- shows a breath of its accent (hover in and out).
  local on, hovered = false, false
  local function paint(how)
    local alpha = on and 0.9 or hovered and 0.22 or 0
    L.animate(how, function()
      space:set({
        label = { color = on and L.c("base") or hovered and L.c("text") or L.c("subtle") },
        background = { color = L.c(accent, alpha) },
      })
    end)
  end
  space:subscribe("space_change", function(env)
    local now = env.SELECTED == "true"
    if now == on then return end
    on = now
    paint("change")
  end)
  space:subscribe("mouse.entered", function()
    hovered = true
    if not on then paint("hover_in") end
  end)
  space:subscribe("mouse.exited", function()
    hovered = false
    if not on then paint("hover_out") end
  end)
  chips[i], names[i] = space, space.name
end

local last = sbar.add("item", "spaces.end", { position = "left", width = L.join / 2, updates = true,
  icon = { drawing = false }, label = { drawing = false } })
names[#names + 1] = last.name
local pill, gap = L.bracket("spaces", names, "left")

-- Whether to draw the pill: SketchyBar has placed two or more Spaces on a display. It learns of a
-- new Space when it's switched to.
local function count()
  local n = 0
  for _, space in ipairs(chips) do
    local mask = ((space:query() or {}).geometry or {}).associated_display_mask
    if mask and mask > 0 and mask < NOWHERE then n = n + 1 end
  end
  local on = n > 1
  for _, item in ipairs({ pill, last, gap, table.unpack(chips) }) do item:set({ drawing = on }) end
end

-- At load SketchyBar hasn't placed any Space yet, so the pill starts hidden; the forced update
-- that follows the config counts them.
last:subscribe({ "space_change", "display_change", "system_woke", "forced" }, count)
count()
