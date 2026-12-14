-- The moon: Noah's Mac computes it (the light bars' color, amber in wind down, radio waves while
-- AirDrop is on) and sends `noah_moon`. Its menu opens on hover (a click pins it, menus.lua), drawn
-- here in Lilac Moon from the rows Noah's Mac writes (apps/noahs-mac, MenuExport.swift) and sends
-- `noah_menu` about: the room and its scenes, the portal, AirDrop and the wallpaper. Opening it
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

local MENU = U.home .. "/Library/Application Support/Noah's Mac/menu.json"

sbar.add("event", "noah_moon")
sbar.add("event", "noah_menu")

local moon = sbar.add("item", "moon", L.pill_item({
  position = "left",
  icon = { string = L.glyph.moon, font = L.text(17.0), color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "left" },
}))

moon:subscribe("noah_moon", function(env)
  local state, color = env.STATE, env.COLOR
  if state == "airdrop" then
    moon:set({ icon = { string = L.glyph.airdrop, color = L.c("foam") } })
  elseif state == "wind_down" then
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

-- Every property a row sets, so a slot that showed another kind of row before keeps none of it.
local function props(row, k)
  local indent = 12 + depth(row) * 16
  local text = row.text or ""
  if row.subtitle and row.subtitle ~= "" then text = text .. "  ·  " .. row.subtitle end
  if row.hotkey then text = text .. "    " .. row.hotkey end
  local opts = {
    drawing = true,
    -- The icon (a check, a scene's color, a group's chevron) right-aligned in a column that
    -- grows with the indent, so indented rows line up under their group's title.
    icon = { drawing = true, string = "", width = indent + 12, align = "right", padding_left = 0, padding_right = 6,
             font = L.text(13.0), color = L.c("text"), shadow = { drawing = false } },
    label = { string = text, font = L.fonts.row, color = L.c("text"), padding_left = L.join, padding_right = 18,
              max_chars = 70, width = "dynamic" },
    background = { height = 26, drawing = k == hovered and clickable(row), color = L.c("overlay"), y_offset = 0 },
  }
  if row.kind == "section" then
    opts.icon.drawing = false
    opts.label.font, opts.label.color, opts.label.padding_left = L.fonts.head, L.c("subtle"), 14
    opts.background.height = 28
  elseif row.kind == "info" then
    opts.label.color = L.c("subtle")
    opts.background.height = 22
  elseif row.kind == "separator" then
    opts.icon.drawing = false
    opts.label.string, opts.label.width, opts.label.padding_left = " ", 320, indent
    opts.background = { drawing = true, height = 1, color = L.c("overlay"), y_offset = 0 }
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
      if row.checked then opts.label.string = opts.label.string .. "  " .. G.check end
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
    hovered = k
    if clickable(shown[k]) then item:set({ background = { drawing = true, color = L.c("overlay") } }) end
  end)
  item:subscribe("mouse.exited", function()
    if hovered == k then hovered = nil end
    if shown[k] and shown[k].kind ~= "separator" then item:set({ background = { drawing = false } }) end
  end)
  slots[k] = item
  return item
end

render = function()
  local list = {}
  for _, row in ipairs(rows) do
    if visible(row) then list[#list + 1] = row end
  end
  shown = list
  for k, row in ipairs(list) do slot(k):set(props(row, k)) end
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
U.hover(moon, { moon }, {
  pin = true,
  -- A popup can close under the pointer with no mouse.exited, so closing takes the highlight off.
  on_close = function()
    local k = hovered
    hovered = nil
    if k and slots[k] and not (shown[k] and shown[k].kind == "separator") then
      slots[k]:set({ background = { drawing = false } })
    end
  end,
  on_open = function()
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
