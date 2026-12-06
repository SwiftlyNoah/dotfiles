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
  return { family = M.font, style = style or "Regular", size = size }
end

-- One text size on the pills and one in the popups. A pill's text is Medium, and SemiBold for
-- what should stand out (the time, a count); a popup's is Regular, its keys Medium.
M.fonts = {
  label = M.text(13.0, "Medium"),
  strong = M.text(13.0, "SemiBold"),
  row = M.text(12.5),
  key = M.text(12.5, "Medium"),
  head = M.text(12.5, "SemiBold"),
}

-- Text colors by contrast over a pill (test/render.swift measures them): bright and text, 9:1
-- and up, for what I read; subtle, 4.47:1, only for what qualifies it (a date, the seconds, how
-- soon, old data). Muted is 2.8:1 on a pill, too faint for anything there; a popup's darker
-- ground gives subtle 5.0:1 and muted 3.1:1, enough for a key, a hint or a notice. Pine is
-- 3.9:1, so text never uses it.

-- Nerd Font glyphs (Material Design), all in Maple Mono NF.
M.glyph = {
  moon = "\u{F0F65}", -- crescent
  airdrop = "\u{F0003}", -- access point (radio waves)
  next = "\u{F00F0}", -- calendar with a clock
  class = "\u{F0474}", -- school cap
  deadline = "\u{F023B}", -- flag
  event = "\u{F00ED}", -- calendar
  alert = "\u{F0028}",
  star = "\u{F0AE2}", -- four-pointed star: Claude's sparkle
  chip = "\u{F061A}",
  gauge = "\u{F029A}",
  disk = "\u{F02CA}", -- hard disk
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
  shadow = { drawing = true, color = M.c("base", 0.6), distance = 8, angle = 90 },
}

-- The rhythm every pill keeps (bar.lua makes the insets every item's default):
--   inset  from a pill's left end to its icon, and from its label to its right end
--   join   either side of the space between an icon and its label
--   gap    from one pill to the next
--   edge   from the screen's edge to the first and last pill: where the windows' edges are
--          (Hammerspoon's frame: 10 pt side and 6 pt gap), so the pills line up with them and
--          the corners are filled (items/edges.lua)
M.inset = 12
M.join = 4
M.gap = 8
M.edge = 16

-- A copy of base with over laid on top, nested tables merged.
local function merge(base, over)
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(over or {}) do
    out[k] = type(v) == "table" and type(out[k]) == "table" and merge(out[k], v) or v
  end
  return out
end

-- A pill keeps its gap on the side away from the screen's edge: the right on the left, the left
-- on the right, none in the middle, where the now pill is alone.
local function gap(position)
  return { padding_left = position == "right" and M.gap or 0, padding_right = position == "left" and M.gap or 0 }
end

-- A pill of one item: the shape and the gap, then props (which name the position).
function M.pill_item(props)
  return merge(merge({ background = M.pill }, gap(props.position)), props)
end

-- A pill of several items, added after them. A bracket can't keep a gap (its background takes in
-- its members' padding), so a spacer of the gap's width follows it, on the side away from the
-- edge on either side of the bar. Returns both.
function M.bracket(name, members, position)
  return sbar.add("bracket", name, members, { background = M.pill }),
    sbar.add("item", name .. ".gap", { position = position, width = M.gap,
      icon = { drawing = false }, label = { drawing = false } })
end

-- Severity, as the portal colors it: love acts now, gold soon, foam is a heads up.
M.severity = { high = "love", medium = "gold", low = "foam" }

return M
