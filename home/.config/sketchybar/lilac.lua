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
  low = "#2a283e",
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

-- What sits between two parts of one line ("Mine · 37% of 5h", "Bluetooth · on").
M.sep = " · "

-- Maple Mono's advance is 0.6 em: n characters of the popup's row font, in whole points (a glyph
-- from a fallback font runs wider: pass its share as `cells`. Maple Mono NF has ⌃ ⌥ ⇧ ⌘ itself).
M.ADVANCE = 0.6
function M.text_width(n, cells, size)
  return math.ceil(n * (cells or 1) * (size or 12.5) * M.ADVANCE)
end

-- Nerd Font glyphs (Material Design), all in Maple Mono NF.
M.glyph = {
  moon = "\u{F0F65}", -- crescent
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

-- MARK: Motion
-- Calm, moonlit, precise: things arrive quickly and leave a little slower, ease out by default,
-- never bounce. Durations are SketchyBar's frames (1/60 s each, by the clock, so the same on the
-- 100 Hz screen); curves are SketchyBar's own (src/misc/helpers.h):
--   sin        sin(πx/2): eases out, the default for anything that arrives or answers the pointer
--   tanh       eases in and out: a thing that changes in place (a width, a color swap)
--   circ       a sharp ease out: lands fast and settles, for what opens
--   quadratic  eases in: for what leaves on purpose (rarely: leaving is usually instant)
--   linear     only for what tracks a value continuously
-- (bounce and overshoot are named in 2.23 but fall back to linear: never use them.)
-- The design page ("Lilac Moon design language.html") draws each with CSS linear() sampled
-- from these same functions, so what it shows is what the bar does.
M.motion = {
  -- As macOS's menu bar: what the pointer touches lights in the very frame it arrives (a fade in
  -- trails the pointer, and reads as lag), and lets go quickly, a little softer than it came.
  hover_in = { curve = "sin", frames = 0 }, -- a cut: the pointer arrives on a pill or chip
  hover_out = { curve = "sin", frames = 4 }, -- 67 ms: it leaves
  press = { curve = "sin", frames = 0 }, -- a cut: a click lands
  release = { curve = "sin", frames = 4 }, -- 67 ms: and lets go
  open = { curve = "circ", frames = 0 }, -- a cut: a popup appears at once, as a menu does
  close = { curve = "linear", frames = 0 }, -- a cut: and leaves at once
  change = { curve = "tanh", frames = 15 }, -- 250 ms: an item's color or size changes in place
  tick = { curve = "sin", frames = 18 }, -- 300 ms: a value moves (a slider, the volume)
  -- A popup doesn't travel as it opens. Measured on the bar (2.23 with the popup-flash patch): a
  -- popup moved while it opens shows its empty ground for about 60 ms before its rows, as each
  -- row's window is reshaped off screen and revealed 50 ms later. A cut is cleaner and quicker.
  -- circ stays the curve for anything that lands, should one ever.
  -- The hover intent and the hand-offs, in seconds (menus.lua's state machine):
  --   intent   the pointer rests this long on a pill before its popup opens (a sweep opens none)
  --   leave    after leaving a hovered pill, before its popup closes (time to reach the popup)
  --   neutral  on a pill of no popup, before the open one closes
  --   away     off the bar and every popup, before the open one closes
  --   swap     a handoff hides the last popup this long after the next one draws: 0, as the
  --            patched SketchyBar shows the next in the very frame the last one leaves
  -- intent: 50 ms, the shortest that still lets a sweep across the bar open nothing (measured
  -- end to end at 50 to 60 ms more, two frames of SketchyBar's own).
  delay = { intent = 0.05, leave = 0.3, neutral = 0.15, away = 0.25, swap = 0 },
}

-- Whether macOS asks for less motion (Accessibility, Display, Reduce motion): then every
-- animation is a cut, as macOS's own are.
do
  local ok, h = pcall(io.popen, "/usr/bin/defaults read com.apple.universalaccess reduceMotion 2>/dev/null")
  local out = ok and h and h:read("a") or ""
  if ok and h then h:close() end
  M.reduce_motion = out:match("^%s*1") ~= nil
end

-- The duration of a motion token in seconds.
function M.seconds(name)
  return M.motion[name].frames / 60
end

-- Runs fn (sets) as the motion `name` animates them: M.animate("hover_in", function() ... end).
-- A cut (fn alone) with no frames, with reduce motion, or where sbar has no animate.
-- SbarLua sends an animation at once, with every set the handler made before it, and leaves the
-- rest of the handler outside its transaction: each later set went alone, waiting on SketchyBar,
-- so a handoff showed the next popup a frame or more before the last one hid. The transaction
-- opens again after it, so the rest still goes as one message when the handler returns.
function M.animate(name, fn)
  local m = M.motion[name]
  assert(m, "no motion named " .. tostring(name))
  if m.frames <= 0 or M.reduce_motion or not (sbar and sbar.animate) then return fn() end
  sbar.animate(m.curve, m.frames, fn)
  if sbar.begin_config then sbar.begin_config() end
end

-- MARK: States
-- A pill's surface in each state. Text keeps its own color in every state but disabled; only the
-- pill's ground and edge move, so a hover never shifts a glyph or a baseline.
--   rest      the raised surface with its hairline
--   hover     the pointer on it: a step lighter, the edge a step clearer
--   open      its popup shows: overlay with a faint iris edge, the moon's light on it
--   pressed   a click landing: the lilac selection, the iris edge clearer
--   disabled  can't act: the surface sinks toward the band, its text muted
--   private   private mode is on (only the now pill, which says so): an iris edge
M.state = {
  rest = { color = M.c("surface", 0.9), border_color = M.c("high", 0.55) },
  hover = { color = M.c("overlay", 0.9), border_color = M.c("high", 0.9) },
  open = { color = M.c("overlay", 1), border_color = M.c("iris", 0.45) },
  pressed = { color = M.c("selection", 1), border_color = M.c("iris", 0.7) },
  disabled = { color = M.c("surface", 0.5), border_color = M.c("high", 0.3) },
  private = { color = M.c("surface", 0.9), border_color = M.c("iris", 0.45) },
}

-- Text and icon colors by role (contrast above): what I read, what qualifies it, what can't act.
M.ink = {
  read = M.c("text"),
  strong = M.c("bright"),
  quiet = M.c("subtle"),
  off = M.c("muted"),
  accent = M.c("iris"),
}

-- The rest of the shapes. Radii are concentric: an inner shape's radius is its outer one's less
-- the space between them, so a chip in a pill and a row in a popup follow their frame's curve.
--   pill  30 high, 11 round, on the 40 pt band (5 above and below)
--   chip  22 high, 4 in from the pill's edge, so 7 round (the Spaces, the app's menu titles)
--   row   26 high in a 12 round popup, 4 in from its edge, so 8 round
M.chip = { height = 22, corner_radius = 7 }
M.row = {
  height = 26, -- a row of text; a header 28, a note 22, a divider 9 (its line 1)
  cell = 9, -- a popup's cell, set as its popup.height where every row holds its own height
  corner_radius = 8,
  inset = 14, -- from the popup's edge to a row's first glyph
  icon = 22, -- the glyph column, after a row's inset: its text lines up after it
  trail = 16, -- after a row's last glyph
}

-- MARK: Interaction
-- Every pill with a popup or a click wears its state through these. One record per pill (the
-- item, or the bracket that is the pill), so a pill of several items hovers as one.
local pills = {}

local function pill_of(name)
  local p = pills[name]
  if not p then
    p = { hovered = 0, inside = {}, open = false, pressed = false, disabled = false, private = false,
      shown = "rest" }
    pills[name] = p
  end
  return p
end

-- The state a pill shows: pressed over open over hover over private over disabled over rest.
function M.state_of(p)
  if p.pressed then return "pressed" end
  if p.open then return "open" end
  if p.hovered > 0 and not p.disabled then return "hover" end
  if p.private then return "private" end
  if p.disabled then return "disabled" end
  return "rest"
end

-- Moves the pill named `name` to the state its record says, with the motion `how` (else: hover_in
-- to a livelier state, hover_out back to rest).
local LIVELY = { hover = true, open = true, pressed = true }
local function show(name, how)
  local p = pill_of(name)
  local want = M.state_of(p)
  if want == p.shown then return end
  how = how or (LIVELY[want] and "hover_in" or "hover_out")
  p.shown = want
  local s = M.state[want]
  M.animate(how, function()
    sbar.set(name, { background = { color = s.color, border_color = s.border_color } })
  end)
end

-- Makes a pill answer the pointer: items (the pill's members) hover it, and the pill (the name
-- of the item or bracket whose background is the pill) shows hover, open and pressed. Returns
-- the pill's record with open(on), press(), disable(on) and private(on).
-- The pointer is in one place: on reaching a pill or a popup's row, every other pill lets go of
-- its hover. SketchyBar can skip an item's exit (from a pill straight into its popup, or on a
-- fast flick), and a pill would stay lit.
local function settle(except)
  for name, p in pairs(pills) do
    if name ~= except and p.hovered > 0 then
      p.hovered, p.inside = 0, {}
      show(name)
    end
  end
end

function M.interactive(pill, items, opts)
  opts = opts or {}
  local name = type(pill) == "table" and pill.name or pill
  local p = pill_of(name)
  for _, item in ipairs(items) do
    local member = item.name
    item:subscribe("mouse.entered", function()
      settle(name)
      if p.inside[member] then return end
      p.inside[member] = true
      p.hovered = p.hovered + 1
      show(name)
    end)
    local function out()
      if not p.inside[member] then return end
      p.inside[member] = nil
      p.hovered = math.max(0, p.hovered - 1)
      show(name)
    end
    item:subscribe("mouse.exited", out)
    -- Leaving the bar altogether can skip an item's own exit.
    item:subscribe("mouse.exited.global", out)
    if opts.press ~= false then
      item:subscribe("mouse.clicked", function() M.press(name) end)
    end
  end
  return {
    open = function(on) M.open(name, on) end,
    press = function() M.press(name) end,
    disable = function(on)
      p.disabled = on and true or false
      show(name, "change")
    end,
    private = function(on)
      p.private = on and true or false
      show(name, "change")
    end,
  }
end

-- The pill named `name` shows its popup open (on) or not.
function M.open(name, on)
  local p = pill_of(name)
  p.open = on and true or false
  show(name, on and "hover_in" or "hover_out")
end

-- A click lands on the pill: pressed for the press, then back to what it was.
function M.press(name)
  local p = pill_of(name)
  p.pressed = true
  show(name, "press")
  local function release()
    p.pressed = false
    show(name, "release")
  end
  if sbar and sbar.delay then sbar.delay(M.seconds("press") + 0.03, release) else release() end
end

-- For the tests: a pill's record.
M.pills = pills

-- MARK: Popup parts
-- One look for every popup's rows, so the moon's menu, Controls, the Studio and the app menus
-- read as one family. Each returns SketchyBar props to merge into a row's own.

-- A row: text in the row font, its icon in a fixed column, the hover highlight ready (lit by
-- M.hover_row). kind: "row" (default), "head" (a section's title), "note" (a quiet line), "key"
-- (a key and value row: the icon is the key, in a column `key` wide). Made for M.fit or
-- M.fitter, which set the row L.join in from the popup's sides and size its label: a set width
-- counts its paddings inside, so the icon's inset is inside its column.
function M.row_props(kind, opts)
  opts = opts or {}
  local props = {
    padding_left = M.join,
    padding_right = M.join,
    icon = { font = M.text(13.0), color = M.c("subtle"), padding_left = M.row.inset - M.join, padding_right = 0,
             width = M.row.inset - M.join + M.row.icon },
    label = { drawing = true, font = M.fonts.row, color = M.c("text"), padding_left = M.join, padding_right = 0 },
    background = { height = M.row.height, corner_radius = M.row.corner_radius, drawing = true, color = M.clear },
    width = "dynamic",
  }
  if kind == "head" then
    props.icon.drawing = false
    props.label.font, props.label.color, props.label.padding_left = M.fonts.head, M.c("subtle"), M.row.inset - M.join
    props.background.height = 28
  elseif kind == "note" then
    props.label.color = M.c("subtle")
    props.background.height = 22
  elseif kind == "key" then
    props.icon.font, props.icon.width = M.fonts.key, opts.key or 124
    props.label.padding_left = 0
  end
  return props
end

-- A row's hover highlight: the lilac selection, as text selected in the terminal, so the row
-- under the pointer reads as Lilac Moon's "this one". Instant on, as a menu's is.
M.highlight_color = M.c("selection", 0.85)
-- A row's background away from the pointer: drawn, but clear. Drawn always, it holds the row at
-- its height (M.row: a row 26, a header 28, a note 22) in a popup whose cell is a divider's
-- (M.row.cell), so dividers take 9 pt, not a whole row.
M.clear = 0x00000000

-- A divider: a 1 pt hairline in overlay, the row `width` wide, M.row.inset in from either side.
function M.divider_props(width)
  return {
    icon = { drawing = false },
    label = { string = " ", width = width, padding_left = M.row.inset, padding_right = M.row.inset },
    background = { drawing = true, height = 1, color = M.c("overlay"), corner_radius = 0 },
  }
end

-- Makes a popup's rows one width, as a menu's are, so each hover highlight spans the popup
-- L.join in from its sides. rows: the props of each row on show (as they'll be set), a divider
-- marked divider = true (the mark is taken out). A row is as long as its icon's width and its
-- label's: SketchyBar counts a set width as the whole of the text's room, its paddings inside,
-- and a row's background spans just that. So the label's width takes the room after the text
-- too, and its right padding is 0. Each row's need is read from its props and its text measured
-- in the mono font. min: the least width (a slider's, say). Returns the rows' width.
function M.fit(rows, min)
  local function lead(o)
    local icon = o.icon or {}
    if icon.drawing == false then return 0 end
    return icon.width or ((icon.padding_left or 0) + (icon.padding_right or 0))
  end
  local total = min or 0
  for _, o in ipairs(rows) do
    if not o.divider then
      local label = o.label or {}
      local size = type(label.font) == "table" and label.font.size or M.fonts.row.size
      total = math.max(total, lead(o) + (label.padding_left or 0)
        + M.text_width(utf8.len(label.string or "") or 0, 1, size) + M.row.trail)
    end
  end
  for _, o in ipairs(rows) do
    o.padding_left, o.padding_right = M.join, M.join
    o.label = o.label or {}
    if o.divider then
      o.divider = nil
      local side = M.row.inset - M.join
      o.icon = o.icon or {}
      o.icon.drawing = false
      o.padding_left = M.join + side
      -- No text, so the line alone sets its height: the item's width is the line's.
      o.label.drawing, o.label.string, o.label.padding_left, o.label.padding_right = false, " ", 0, 0
      o.width = total - 2 * side
      o.background = o.background or {}
      o.background.drawing, o.background.height, o.background.corner_radius = true, 1, 0
      o.background.color = o.background.color or M.c("overlay")
    else
      o.label.width, o.label.padding_right = total - lead(o), 0
      if o.label.drawing == nil then o.label.drawing = true end
      o.width = o.width or "dynamic"
    end
  end
  return total
end

-- Keeps a popup's rows one width as their text changes, for a popup whose rows are set one by
-- one (Controls, the Studio). Each row added has an icon column `lead` wide (its icon's width:
-- the paddings inside it); every set that changes a row's text or whether it draws sizes them all
-- again. min: the least row width; on_width(total), if given, hears each new width (to size a
-- slider to it). Rows sit L.join in from the popup's sides.
function M.fitter(opts)
  opts = opts or {}
  local f = { rows = {}, width = nil }
  function f.fit()
    local total = opts.min or 0
    for _, e in ipairs(f.rows) do
      if e.drawing then
        total = math.max(total, e.lead + e.pad + M.text_width(utf8.len(e.text) or 0, 1, e.size) + M.row.trail)
      end
    end
    if total == f.width then return total end
    f.width = total
    for _, e in ipairs(f.rows) do e.set(e.item, { label = { width = total - e.lead } }) end
    if opts.on_width then opts.on_width(total) end
    return total
  end
  -- props: the row's props as added (its label's font, string and left padding, its drawing).
  function f.add(item, lead, props)
    local label = props.label or {}
    local font = type(label.font) == "table" and label.font or M.fonts.row
    local e = { item = item, lead = lead, pad = label.padding_left or M.join, size = font.size,
                text = label.string or "", drawing = props.drawing ~= false, set = item.set }
    f.rows[#f.rows + 1] = e
    item:set({ padding_left = M.join, padding_right = M.join, label = { padding_right = 0 } })
    function item.set(self, p)
      local result = e.set(self, p)
      local refit = false
      if p.label and p.label.font then e.size = (type(p.label.font) == "table" and p.label.font or font).size end
      if p.label and p.label.string and p.label.string ~= e.text then e.text, refit = p.label.string, true end
      if p.drawing ~= nil and (p.drawing ~= false) ~= e.drawing then e.drawing, refit = p.drawing ~= false, true end
      if refit then f.fit() end
      return result
    end
    return item
  end
  return f
end

-- A row that does something shows the highlight while the pointer is on it (at once, as a menu's
-- row does), if can() says it acts now. Returns clear(), for when its popup closes under the
-- pointer with no mouse.exited.
-- The pointer reached a popup's row: no pill is under it.
function M.in_popup() settle() end

local lit_row
function M.hover_row(item, can)
  local on = false
  local function show(v)
    if on == v then return end
    on = v
    item:set({ background = { drawing = true, color = v and M.highlight_color or M.clear } })
  end
  item:subscribe("mouse.entered", function()
    -- In a popup, so on no pill; and one row is lit at a time, even if a row's exit was skipped.
    settle()
    if lit_row and lit_row ~= show then lit_row(false) end
    lit_row = show
    if not can or can() then show(true) end
  end)
  item:subscribe("mouse.exited", function() show(false) end)
  return function() show(false) end
end

-- A chip (a Space, an app's menu title) on or off: on wears its accent (iris unless given) with
-- base text, off is clear with quiet text.
function M.chip_props(on, accent, alpha)
  return {
    label = { color = on and M.c("base") or M.c("subtle") },
    background = { color = M.c(accent or "iris", on and (alpha or 0.9) or 0) },
  }
end

return M
