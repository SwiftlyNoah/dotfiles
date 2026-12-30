-- Lilac Moon's design tokens and helpers (lilac.lua): the motion uses only curves SketchyBar has,
-- in whole frames; the shapes are concentric and on whole points; a pill moves between its
-- states as the pointer and its popup say, with the motion each change names.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local W = S.load()
local L = require("lilac")

test("every motion is a SketchyBar curve in whole frames, quick enough to feel instant", function()
  local curves = { linear = true, quadratic = true, sin = true, tanh = true, circ = true, exp = true }
  for name, m in pairs(L.motion) do
    if type(m) == "table" and m.curve then
      assert(curves[m.curve], name .. ": no curve " .. tostring(m.curve))
      assert(math.type(m.frames) == "integer" and m.frames >= 0, name .. ": frames " .. tostring(m.frames))
      assert(m.frames <= 18, name .. ": " .. m.frames .. " frames is slower than the bar should feel")
    end
  end
  -- As macOS's menu bar: arriving and pressing light in the very frame (a fade in trails the
  -- pointer); only letting go animates, quickly.
  eq(L.motion.hover_in.frames, 0, "hover in is a cut")
  eq(L.motion.press.frames, 0, "a press is a cut")
  assert(L.motion.hover_out.frames > 0 and L.motion.hover_out.frames <= 6, "hover out is short")
  eq(L.seconds("hover_out"), 4 / 60, "hover out, in seconds")
  for _, k in ipairs({ "intent", "leave", "neutral", "away", "swap" }) do
    assert(type(L.motion.delay[k]) == "number" and L.motion.delay[k] >= 0, "delay " .. k)
  end
end)

test("animate runs its sets in the named motion, and cuts with no frames or reduce motion", function()
  local before = #W.animations
  local ran = 0
  L.animate("hover_out", function() ran = ran + 1 end)
  eq(#W.animations, before + 1, "animations")
  eq(W.animations[#W.animations].curve, "sin", "curve")
  eq(W.animations[#W.animations].frames, 4, "frames")
  L.animate("close", function() ran = ran + 1 end)
  eq(#W.animations, before + 1, "a zero frame motion animates nothing")
  L.reduce_motion = true
  L.animate("open", function() ran = ran + 1 end)
  L.reduce_motion = false
  eq(#W.animations, before + 1, "reduce motion animates nothing")
  eq(ran, 3, "every set still ran")
  assert(not pcall(L.animate, "wobble", function() end), "an unknown motion passes silently")
end)

test("shapes: concentric radii and whole points", function()
  local inset = (L.pill.height - L.chip.height) / 2
  eq(L.chip.corner_radius, L.pill.corner_radius - inset, "a chip's radius follows its pill's")
  eq(L.row.corner_radius, L.popup.corner_radius - 4, "a row's radius follows its popup's")
  for _, v in ipairs({ L.pill.height, L.pill.corner_radius, L.chip.height, L.chip.corner_radius, L.row.height,
    L.row.corner_radius, L.row.inset, L.row.icon, L.row.trail, L.inset, L.join, L.gap, L.edge }) do
    eq(math.type(v), "integer", "a geometry token " .. tostring(v))
  end
  -- The pill sits centered on the 40 pt band with whole points above and below.
  eq((40 - L.pill.height) % 2, 0, "the pill's margin on the band")
end)

test("every state has a ground and an edge, rest is the pill's own", function()
  for _, name in ipairs({ "rest", "hover", "open", "pressed", "disabled", "private" }) do
    local s = L.state[name]
    assert(s and s.color and s.border_color, "state " .. name)
  end
  eq(L.state.rest.color, L.pill.color, "rest color")
  eq(L.state.rest.border_color, L.pill.border_color, "rest edge")
end)

test("state_of: pressed over open over hover over private over disabled over rest", function()
  local function st(p)
    return L.state_of({ hovered = p.h or 0, open = p.o, pressed = p.p, disabled = p.d, private = p.v })
  end
  eq(st({}), "rest", "nothing")
  eq(st({ h = 1 }), "hover", "hovered")
  eq(st({ h = 1, o = true }), "open", "hovered and open")
  eq(st({ h = 1, o = true, p = true }), "pressed", "pressed")
  eq(st({ h = 1, d = true }), "disabled", "a disabled pill doesn't hover")
  eq(st({ v = true, d = true }), "private", "private over disabled")
end)

test("a pill hovers as one across its members, opens, presses and rests again", function()
  local a = sbar.add("item", "t.a", { position = "right" })
  local b = sbar.add("item", "t.b", { position = "right" })
  sbar.add("bracket", "t.pill", { "t.a", "t.b" }, { background = L.pill })
  local pill = L.interactive("t.pill", { a, b })
  local function bg() return W.items["t.pill"].props.background end
  local n = #W.animations
  W.fire("mouse.entered", nil, "t.a")
  eq(bg().color, L.state.hover.color, "hovered")
  eq(#W.animations, n, "hover in is a cut: nothing animates")
  -- From one member to the other: the exit and the entry don't flicker it back to rest.
  W.fire("mouse.entered", nil, "t.b")
  W.fire("mouse.exited", nil, "t.a")
  eq(bg().color, L.state.hover.color, "still hovered across members")
  pill.open(true)
  eq(bg().border_color, L.state.open.border_color, "open")
  W.fire("mouse.clicked", nil, "t.b")
  eq(bg().color, L.state.pressed.color, "pressed")
  W.advance(1)
  eq(bg().color, L.state.open.color, "released back to open")
  pill.open(false)
  eq(bg().color, L.state.hover.color, "closed, still under the pointer")
  W.fire("mouse.exited", nil, "t.b")
  eq(bg().color, L.state.rest.color, "rest")
  eq(W.animations[#W.animations].frames, L.motion.hover_out.frames, "hover out's frames")
  -- Leaving the bar from a member that never got its own exit still lets the pill go.
  W.fire("mouse.entered", nil, "t.a")
  W.fire("mouse.exited.global", nil, "t.a")
  eq(bg().color, L.state.rest.color, "rest after leaving the bar")
  -- A change to the same state sends nothing.
  local m = #W.animations
  pill.open(false)
  eq(#W.animations, m, "no animation for no change")
  assert(#W.animations > n, "nothing animated")
end)

test("a skipped exit can't leave a pill lit: the next pill or a popup row takes the hover", function()
  local u = sbar.add("item", "s.u", {})
  local c = sbar.add("item", "s.c", {})
  local row = sbar.add("item", "s.row", {})
  L.interactive("s.u", { u })
  L.interactive("s.c", { c })
  local clear = L.hover_row(row)
  local function color(name) return W.items[name].props.background.color end
  -- Straight from one pill to the next, with no exit from the first.
  W.fire("mouse.entered", nil, "s.u")
  W.fire("mouse.entered", nil, "s.c")
  eq(color("s.u"), L.state.rest.color, "the first pill let go")
  eq(color("s.c"), L.state.hover.color, "the second is hovered")
  -- From the pill into its popup, with no exit from the pill.
  W.fire("mouse.entered", nil, "s.row")
  eq(color("s.c"), L.state.rest.color, "in the popup, no pill is hovered")
  eq(W.items["s.row"].props.background.drawing, true, "the row is lit")
  -- The pill's own exit, late, changes nothing and counts nothing below zero.
  W.fire("mouse.exited", nil, "s.c")
  W.fire("mouse.entered", nil, "s.c")
  eq(color("s.c"), L.state.hover.color, "hovered again")
  W.fire("mouse.exited", nil, "s.c")
  eq(color("s.c"), L.state.rest.color, "and rests on its exit")
  clear()
end)

test("popup parts: rows, headers, notes, dividers and chips", function()
  local r = L.row_props()
  eq(r.background.corner_radius, L.row.corner_radius, "row radius")
  eq(r.background.color, L.clear, "a row is clear away from the pointer")
  eq(r.background.drawing, true, "and drawn, so it holds the row's height")
  eq(r.padding_left + r.icon.padding_left, L.row.inset, "row inset")
  assert(r.icon.width > r.icon.padding_left + 13, "the icon column has room for a glyph past its inset")
  local h = L.row_props("head")
  eq(h.icon.drawing, false, "a header has no icon")
  eq(h.label.font, L.fonts.head, "header font")
  eq(L.row_props("note").label.color, L.c("subtle"), "a note is quiet")
  eq(L.row_props("key", { key = 140 }).icon.width, 140, "key column")
  local d = L.divider_props(200)
  eq(d.background.height, 1, "a hairline")
  eq(d.label.width, 200, "divider width")
  eq(L.chip_props(true, "foam").background.color, L.c("foam", 0.9), "a chip on")
  eq(L.chip_props(false).background.color, L.c("iris", 0), "a chip off is clear")
  eq(L.chip_props(false).label.color, L.c("subtle"), "a chip off's text")
end)

test("fit makes every row one width, dividers inset, the room after the text in the label", function()
  local rows = {
    { icon = { width = 30, padding_left = 10, padding_right = 0 }, label = { string = "Short", padding_left = 4, font = L.fonts.row } },
    { icon = { drawing = false }, label = { string = "A much longer heading", padding_left = 10, font = L.fonts.head } },
    { divider = true },
    { icon = { width = 30, padding_left = 10 }, label = { string = "Mid length row", padding_left = 4 } },
  }
  local total = L.fit(rows)
  eq(total, 10 + L.text_width(21) + L.row.trail, "the widest row sets the width")
  for i, o in ipairs(rows) do
    eq(o.padding_left ~= nil, true, "row " .. i .. " is inset")
    if i ~= 3 then
      eq((o.icon.drawing == false and 0 or o.icon.width) + o.label.width, total, "row " .. i .. "'s width")
      eq(o.label.padding_right, 0, "row " .. i .. " keeps no right padding")
    end
  end
  eq(L.fit({ { icon = { width = 30 }, label = { string = "x", padding_left = 4 } } }, 300), 300, "the least width")
  eq(rows[3].divider, nil, "the mark is taken out")
  eq(rows[3].background.height, 1, "a divider is a hairline")
  eq(rows[3].width, total - 2 * (L.row.inset - L.join), "a divider is inset")
  eq(rows[3].label.drawing, false, "a divider has no text to make it taller than its line")
  eq(rows[1].width, "dynamic", "a row is as wide as its text")
end)

S.done()
