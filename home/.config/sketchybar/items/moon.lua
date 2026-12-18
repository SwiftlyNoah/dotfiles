-- The moon: Noah's Mac computes it (the light bars' color, amber in wind down) and sends
-- `noah_moon`. Its menu opens on hover (a click pins it, menus.lua), drawn
-- here in Lilac Moon from the rows Noah's Mac writes (apps/noahs-mac, MenuExport.swift) and sends
-- `noah_menu` about: the room and its scenes, the portal and the wallpaper. Opening it
-- also asks Noah's Mac to check the room, the portal and the scene colors again (noahsmac://menu);
-- what changes arrives as `noah_menu`. Every row that does something carries the noahsmac:// link
-- that does it; groups (More scenes, Keyboard, Wake-up time, the wallpaper's times) open in place,
-- one at a time at each level, as submenus do, so the popup stays shorter than the screen.
--
-- The rows are drawn into slots made once and kept (moon.row.1, .2, …, more added only when a
-- menu is longer than any before): a change sets new text on the slots in place, with none removed
-- and made again, so an open menu never flickers and the row under the pointer stays hovered.
local L = require("lilac")
local U = require("util")
local M = require("menus")

-- The popup's cell: a divider's height (props). A row's background is clear but under the pointer.
local CELL, CLEAR = L.row.cell, L.clear
local MENU = U.home .. "/Library/Application Support/Noah's Mac/menu.json"

sbar.add("event", "noah_moon")
sbar.add("event", "noah_menu")

local moon = sbar.add("item", "moon", L.pill_item({
  position = "left",
  icon = { string = L.glyph.moon, font = L.text(17.0), color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "left", height = CELL },
}))

moon:subscribe("noah_moon", function(env)
  local state, color = env.STATE, env.COLOR
  if state == "wind_down" then
    moon:set({ icon = { string = L.glyph.moon, color = L.c("gold") } })
  elseif state == "tinted" and color and color:match("^#%x%x%x%x%x%x$") then
    moon:set({ icon = { string = L.glyph.moon, color = L.hex(color) } })
  else
    moon:set({ icon = { string = L.glyph.moon, color = L.c("iris") } })
  end
end)

-- The menu.
local G = { check = "\u{F012C}", dot = "\u{F09DE}", closed = "\u{F0142}", open = "\u{F0140}" }
local rows, opened, parents = {}, {}, {}
local slots, shown, hovered = {}, {}, nil
local last_read

local function visible(row)
  local g = row.group
  while g do
    if not opened[g] then return false end
    g = parents[g]
  end
  return true
end

local function depth(row)
  local d, g = 0, row.group
  while g do d, g = d + 1, parents[g] end
  return d
end

local function clickable(row)
  return row and (row.kind == "group" or (row.kind == "item" and row.enabled ~= false and row.link ~= nil))
end

-- A row's name part: its text, subtitle and (a checked scene's) check, before its hotkey.
local function name_of(row)
  local text = row.text or ""
  if row.subtitle and row.subtitle ~= "" then text = text .. L.sep .. row.subtitle end
  if row.kind == "item" and row.dots and row.checked then text = text .. "  " .. G.check end
  return text
end

-- The icon column of a row: it grows with the indent, so indented rows line up under their
-- group's title.
local function icon_width(row) return 8 + depth(row) * 16 + 12 end

-- The menu's layout: every row as wide as the widest, so each hover highlight spans the popup as
-- a menu's does, and the hotkeys in one column after the longest name.
-- The icon's right padding, the label's left, and room after the text. That room is in the
-- label's width, not its right padding: a background ends at the label's text area, so a right
-- padding would leave the highlight short of the popup's edge.
local ICON_GAP = 6 + L.join + 18
-- A note (an info row) never sets the width: the rows that act do, so the hotkeys sit near
-- short names; a note longer than that wraps onto more rows (wrap, below). Only a menu of notes
-- alone is as wide as they are.
local MIN_CHARS = 24
local function layout(list)
  local name_chars, hotkeys = MIN_CHARS, 0
  local acts = false
  for _, row in ipairs(list) do
    if row.kind ~= "separator" and row.kind ~= "info" then acts = true end
  end
  for _, row in ipairs(list) do
    if row.kind ~= "separator" and (row.kind ~= "info" or not acts) then
      name_chars = math.max(name_chars, utf8.len(name_of(row)) or 0)
      if row.hotkey then hotkeys = math.max(hotkeys, utf8.len(row.hotkey) or 0) end
    end
  end
  name_chars = math.min(name_chars, 70)
  local label = L.text_width(name_chars) + (hotkeys > 0 and L.text_width(4 + hotkeys) or 0)
  local total = 0
  for _, row in ipairs(list) do
    if row.kind ~= "separator" then total = math.max(total, icon_width(row) + ICON_GAP + label) end
  end
  return { chars = name_chars, total = total }
end

-- Every property a row sets, so a slot that showed another kind of row before keeps none of it.
local function props(row, k, lay)
  local indent = icon_width(row)
  local text = name_of(row)
  if row.hotkey then
    text = text .. string.rep(" ", math.max(0, lay.chars - (utf8.len(text) or 0)) + 4) .. row.hotkey
  end
  local opts = {
    drawing = true,
    -- Rows sit L.join in from the popup's sides, so the highlight keeps the popup's curve.
    padding_left = L.join,
    padding_right = L.join,
    icon = { drawing = true, string = "", width = indent, align = "right", padding_left = 0, padding_right = 6,
             font = L.text(13.0), color = L.c("text"), shadow = { drawing = false } },
    label = { drawing = true, string = text, font = L.fonts.row, color = L.c("text"), padding_left = L.join,
              padding_right = 0, max_chars = 90, width = lay.total - indent - 6 - L.join },
    -- Drawn always, clear but under the pointer: it holds the row at its height (L.row: a row 26,
    -- a section 28, a note 22), as the popup's cell is only a divider's (CELL).
    background = { drawing = true, height = L.row.height, corner_radius = L.row.corner_radius,
                   color = k == hovered and clickable(row) and L.highlight_color or CLEAR, y_offset = 0 },
    width = "dynamic",
  }
  if row.kind == "section" then
    opts.icon.drawing = false
    opts.label.font, opts.label.color, opts.label.padding_left = L.fonts.head, L.c("subtle"), L.row.inset - L.join
    opts.label.width = lay.total - opts.label.padding_left
    opts.background.height = 28
  elseif row.kind == "info" then
    opts.label.color = L.c("subtle")
    opts.background.height = 22
  elseif row.kind == "separator" then
    -- A hairline from the row's text column to the popup's inset, under its group.
    -- No text, so the line alone sets its height (9, the popup's cell): the item's width is the line's.
    opts.icon.drawing = false
    opts.padding_left = indent + 6
    opts.label.drawing, opts.label.string, opts.label.padding_left, opts.label.padding_right = false, " ", 0, 0
    opts.width = lay.total + L.join - indent - 6 - (L.row.inset - L.join)
    opts.background = { drawing = true, height = 1, color = L.c("overlay"), corner_radius = 0, y_offset = 0 }
  elseif row.kind == "group" then
    opts.icon.string, opts.icon.color = opened[row.id] and G.open or G.closed, L.c("subtle")
  else
    if row.dots then
      -- A scene keeps its dot when checked (the check goes after its name); a second color peeks
      -- out from behind the first as the dot's shadow. The dot's ink is about 4.3 pt wide at 13 pt,
      -- so 3 pt to the left shows a sliver of the second: 7 set them side by side, apart.
      opts.icon.string, opts.icon.color = G.dot, L.hex(row.dots[1])
      if row.dots[2] then
        opts.icon.shadow = { drawing = true, color = L.hex(row.dots[2]), angle = 180, distance = 3 }
      end
    elseif row.checked then
      opts.icon.string, opts.icon.color = G.check, L.c("foam")
    end
    if row.enabled == false then opts.label.color = L.c("muted") end
    if row.checked then opts.label.color = L.c("bright") end
  end
  return opts
end

local render

local function clicked(k)
  local row = shown[k]
  if not row then return end
  if row.kind == "group" then
    local was = opened[row.id]
    for _, other in ipairs(rows) do
      if other.kind == "group" and other.group == row.group then opened[other.id] = nil end
    end
    opened[row.id] = not was or nil
    render()
  elseif clickable(row) then
    sbar.exec(U.open(row.link))
    M.close()
  end
end

local function slot(k)
  if slots[k] then return slots[k] end
  local item = sbar.add("item", "moon.row." .. k, { position = "popup." .. moon.name, drawing = false })
  M.row(moon.name, item)
  item:subscribe("mouse.clicked", function() clicked(k) end)
  item:subscribe("mouse.entered", function()
    L.in_popup()
    -- One row lit at a time, even when the last row's exit was skipped.
    local last = hovered and hovered ~= k and shown[hovered]
    if last and last.kind ~= "separator" then slots[hovered]:set({ background = { color = CLEAR } }) end
    hovered = k
    if clickable(shown[k]) then item:set({ background = { color = L.highlight_color } }) end
  end)
  item:subscribe("mouse.exited", function()
    if hovered == k then hovered = nil end
    if shown[k] and shown[k].kind ~= "separator" then item:set({ background = { color = CLEAR } }) end
  end)
  slots[k] = item
  return item
end

-- How many characters of a row's label fit the layout's width.
local function fits(row, lay)
  return math.max(8, math.floor((lay.total - icon_width(row) - ICON_GAP) / (L.fonts.row.size * L.ADVANCE)))
end

-- text in lines of at most n characters, broken at spaces (a word longer than a line is cut).
local function wrap(text, n)
  local lines, line = {}, ""
  for w in text:gmatch("%S+") do
    local word = w
    while (utf8.len(word) or #word) > n do
      if line ~= "" then lines[#lines + 1], line = line, "" end
      lines[#lines + 1] = word:sub(1, utf8.offset(word, n + 1) - 1)
      word = word:sub(utf8.offset(word, n + 1))
    end
    local joined = line == "" and word or (line .. " " .. word)
    if (utf8.len(joined) or #joined) > n then
      lines[#lines + 1], line = line, word
    else
      line = joined
    end
  end
  if line ~= "" then lines[#lines + 1] = line end
  return lines
end

render = function()
  local visible_rows = {}
  for _, row in ipairs(rows) do
    if visible(row) then visible_rows[#visible_rows + 1] = row end
  end
  local lay = layout(visible_rows)
  -- A note longer than the width goes on as many rows as it needs.
  local list = {}
  for _, row in ipairs(visible_rows) do
    local n = row.kind == "info" and fits(row, lay)
    if n and (utf8.len(name_of(row)) or 0) > n then
      for _, line in ipairs(wrap(name_of(row), n)) do
        local copy = {}
        for key, v in pairs(row) do copy[key] = v end
        copy.text, copy.subtitle = line, nil
        list[#list + 1] = copy
      end
    else
      list[#list + 1] = row
    end
  end
  shown = list
  for k, row in ipairs(list) do slot(k):set(props(row, k, lay)) end
  for k = #list + 1, #slots do slots[k]:set({ drawing = false }) end
end

-- Reads menu.json and draws it, unless it says what it said last time.
local function load()
  U.read_rows(MENU, function(list, why)
    -- A menu.json that's there but doesn't read says so; with none, Noah's Mac hasn't run yet,
    -- and the noahsmac://menu sent on opening starts it.
    list = list or { { kind = "info", text = why == "X" and "Can't read Noah's Mac's menu"
      or "Noah's Mac hasn't written its menu" } }
    local key = {}
    for i, r in ipairs(list) do
      key[i] = table.concat({ r.kind, r.text, r.subtitle or "", tostring(r.checked), tostring(r.enabled), r.link or "",
        r.dots and table.concat(r.dots, ",") or "", r.hotkey or "", r.id or "", r.group or "" }, "\t")
    end
    key = table.concat(key, "\n")
    if key == last_read then return end
    last_read = key
    rows, parents = list, {}
    for _, row in ipairs(rows) do
      if row.kind == "group" and row.id then parents[row.id] = row.group end
    end
    local ok, err = pcall(render)
    if not ok then io.stderr:write("moon: " .. tostring(err) .. "\n") end
  end)
end

-- Enough slots for the menu with its longest group open, made while the config loads; a longer
-- menu adds more at the end.
for k = 1, 32 do slot(k) end

-- Opening asks Noah's Mac to check again, at most every 10 seconds: hovering opens it often.
local asked
local lit = L.interactive(moon, { moon })
U.hover(moon, { moon }, {
  pin = true,
  -- A popup can close under the pointer with no mouse.exited, so closing takes the highlight off.
  on_close = function()
    lit.open(false)
    local k = hovered
    hovered = nil
    if k and slots[k] and not (shown[k] and shown[k].kind == "separator") then
      slots[k]:set({ background = { color = CLEAR } })
    end
  end,
  on_open = function()
    lit.open(true)
    if asked and os.time() - asked < 10 then return end
    asked = os.time()
    sbar.exec(U.open("noahsmac://menu"))
  end,
})

-- Kept drawn while shut too, so it opens on what's true already, and a change shows while open.
moon:subscribe("noah_menu", load)
load()

-- Ask Noah's Mac for the moon and the menu now; it sends both again on every change.
sbar.exec(U.open("noahsmac://moon"))
