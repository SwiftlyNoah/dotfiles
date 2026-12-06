-- Lilac Moon for the bar: the palette (moon in palette.json, held to it by palette.py --check),
-- the font, the glyphs, and the shapes every pill shares.
local M = {}

M.moon = {
  base = "#1f1d30",
  surface = "#2a273f",
  overlay = "#393552",
  muted = "#6e6a86",
  subtle = "#908caa",
  text = "#cfcce0",
  bright = "#e0def4",
  love = "#eb6f92",
  gold = "#f6c177",
  rose = "#ea9a97",
  pine = "#3e8fb0",
  foam = "#9ccfd8",
  iris = "#c4a7e7",
  high = "#56526e",
  selection = "#4a3f66",
}

-- "#rrggbb" (and an opacity from 0 to 1) as SketchyBar's 0xAARRGGBB.
function M.hex(h, alpha)
  return (math.floor((alpha or 1) * 255 + 0.5) << 24) | tonumber(h:sub(2), 16)
end

-- A palette color by name: M.c("iris"), M.c("base", 0.7).
function M.c(name, alpha)
  return M.hex(M.moon[name], alpha)
end

M.font = "Maple Mono NF"
M.apps = "sketchybar-app-font"

function M.text(size, style)
  return { family = M.font, style = style or "Regular", size = size or 13.0 }
end

-- Nerd Font glyphs (Material Design), all in Maple Mono NF.
M.glyph = {
  moon = "\u{F0F65}", -- crescent
  airdrop = "\u{F0003}", -- access point (radio waves)
  next = "\u{F00F0}", -- calendar with a clock
  class = "\u{F0474}", -- school cap
  deadline = "\u{F023B}", -- flag
  event = "\u{F00ED}", -- calendar
  alert = "\u{F0028}",
  ask = "\u{F02D7}",
  star = "\u{F0AE2}", -- four-pointed star: Claude's sparkle
  chip = "\u{F061A}",
  gauge = "\u{F029A}",
  bolt = "\u{F140B}",
  thermo = "\u{F050F}",
  volume_off = "\u{F0581}",
  volume_low = "\u{F057F}",
  volume_mid = "\u{F0580}",
  volume_high = "\u{F057E}",
  hidden = "\u{F0209}", -- eye off
}

-- The shapes: every pill is a raised surface with a hairline edge, on the bar's base band.
M.pill = {
  color = M.c("surface", 0.9),
  border_color = M.c("high", 0.55),
  border_width = 1,
  corner_radius = 11,
  height = 30,
}

M.popup = {
  color = M.c("base", 0.94),
  border_color = M.c("overlay", 1),
  border_width = 1,
  corner_radius = 12,
  shadow = { drawing = true, color = M.hex("#1f1d30", 0.6), distance = 8, angle = 90 },
}

-- The gap between two pills, split across their sides.
M.gap = 4
-- The outer side of the first and last pill: from the screen's edge to where the windows'
-- edges are (Hammerspoon's frame: 10 pt side and 6 pt gap), so the pills line up with them and
-- the corners are filled (items/edges.lua).
M.edge = 16

-- How far a pill's icon sits in from its left end, and its label from its right.
M.inset = 11

-- A copy of base with over laid on top, nested tables merged.
local function merge(base, over)
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(over or {}) do
    out[k] = type(v) == "table" and type(out[k]) == "table" and merge(out[k], v) or v
  end
  return out
end

-- A pill item's properties: the shape, the gap to its neighbors, the insets, then props.
function M.pill_item(props)
  return merge({
    background = M.pill,
    padding_left = M.gap,
    padding_right = M.gap,
    icon = { padding_left = M.inset, padding_right = 4 },
    label = { padding_right = M.inset },
  }, props)
end

-- Severity, as the portal colors it: love acts now, gold soon, foam is a heads up.
M.severity = { high = "love", medium = "gold", low = "foam" }

return M
