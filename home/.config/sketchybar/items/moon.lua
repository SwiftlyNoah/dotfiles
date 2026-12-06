-- The moon: Noah's Mac computes it (the light bars' color, amber in wind down, radio waves while
-- AirDrop is on) and sends `noah_moon`. A click opens its menu, drawn here in Lilac Moon from the
-- rows Noah's Mac writes (apps/noahs-mac, MenuExport.swift) and sends `noah_menu` about: the room
-- and its scenes, the portal, AirDrop and the wallpaper. Opening it also asks Noah's Mac to check
-- the room, the portal and the scene colors again (noahsmac://menu); what changes arrives as
-- `noah_menu` while it's open. Every row that does something carries the noahsmac:// link that
-- does it; groups (More scenes, Keyboard, Wake-up time, the wallpaper's times) open in place, one
-- at a time at each level, as submenus do, so the popup stays shorter than the screen.
local L = require("lilac")
local U = require("util")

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
local rows, shown, opened, parents = {}, {}, {}, {}
local open = false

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

local function clear()
  for _, name in ipairs(shown) do sbar.remove(name) end
  shown = {}
end

local render

local function add(i, row)
  local name = "moon.row." .. i
  local indent = 12 + depth(row) * 16
  local text = row.text or ""
  if row.subtitle and row.subtitle ~= "" then text = text .. "  ·  " .. row.subtitle end
  if row.hotkey then text = text .. "    " .. row.hotkey end
  local opts = {
    position = "popup." .. moon.name,
    -- The icon (a check, a scene's color, a group's chevron) right-aligned in a column that
    -- grows with the indent, so indented rows line up under their group's title.
    icon = { string = "", width = indent + 12, align = "right", padding_left = 0, padding_right = 6,
             font = L.text(13.0) },
    label = { string = text, font = L.fonts.row, color = L.c("text"), padding_right = 18, max_chars = 70 },
    background = { height = 26, drawing = false },
  }
  if row.kind == "section" then
    opts.icon = { drawing = false }
    opts.label = { string = text, font = L.fonts.head, color = L.c("subtle"), padding_left = 14, padding_right = 18 }
    opts.background = { height = 28 }
  elseif row.kind == "info" then
    opts.label.color = L.c("subtle")
    opts.background.height = 22
  elseif row.kind == "separator" then
    opts.icon = { drawing = false }
    opts.label = { string = " ", width = 320, padding_left = indent }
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
  local item = sbar.add("item", name, opts)
  shown[#shown + 1] = name
  if row.kind == "group" then
    item:subscribe("mouse.clicked", function()
      local was = opened[row.id]
      for _, other in ipairs(rows) do
        if other.kind == "group" and other.group == row.group then opened[other.id] = nil end
      end
      opened[row.id] = not was or nil
      render()
    end)
  elseif row.kind == "item" and row.enabled ~= false and row.link then
    item:subscribe("mouse.clicked", function()
      sbar.exec(U.open(row.link))
      open = false
      moon:set({ popup = { drawing = false } })
    end)
    item:subscribe("mouse.entered", function() item:set({ background = { drawing = true, color = L.c("overlay") } }) end)
    item:subscribe("mouse.exited", function() item:set({ background = { drawing = false } }) end)
  end
end

render = function()
  clear()
  for i, row in ipairs(rows) do
    if visible(row) then add(i, row) end
  end
end

local FIELDS = [[.rows[] | [.kind, .text, (.subtitle // ""), (.checked | tostring), (.enabled | tostring),
  (.link // ""), ((.dots // [])[0] // ""), ((.dots // [])[1] // ""), (.hotkey // ""), (.id // ""),
  (.group // "")] | @tsv]]

local function blank(s) return s ~= "" and s or nil end

local function load(then_)
  local file = U.quote(MENU)
  -- A menu.json that's there but doesn't read says so (X); with none, Noah's Mac hasn't run yet,
  -- and the noahsmac://menu sent on opening starts it.
  sbar.exec("jq -r " .. U.quote(FIELDS) .. " " .. file .. " 2>/dev/null || { [ -e " .. file .. " ] && echo X; }",
    function(out)
      local list = {}
      for _, f in ipairs(U.rows(out)) do
        if f[1] == "X" then
          list = { { kind = "info", text = "Can't read Noah's Mac's menu" } }
          break
        end
        local first, second = blank(f[7] or ""), blank(f[8] or "")
        list[#list + 1] = {
          kind = f[1], text = f[2] or "", subtitle = blank(f[3] or ""), checked = f[4] == "true",
          enabled = f[5] ~= "false", link = blank(f[6] or ""), dots = first and { first, second } or nil,
          hotkey = blank(f[9] or ""), id = blank(f[10] or ""), group = blank(f[11] or ""),
        }
      end
      if #list == 0 then list = { { kind = "info", text = "Noah's Mac hasn't written its menu" } } end
      rows, parents = list, {}
      for _, row in ipairs(rows) do
        if row.kind == "group" and row.id then parents[row.id] = row.group end
      end
      if then_ then then_() end
    end)
end

moon:subscribe("mouse.clicked", function()
  open = not open
  if open then
    sbar.exec(U.open("noahsmac://menu"))
    load(function()
      local ok, err = pcall(render)
      if not ok then io.stderr:write("moon: " .. tostring(err) .. "\n") end
      moon:set({ popup = { drawing = true } })
    end)
  else
    moon:set({ popup = { drawing = false } })
  end
end)

moon:subscribe("noah_menu", function()
  if open then load(render) end
end)

moon:subscribe("mouse.exited.global", function()
  open = false
  moon:set({ popup = { drawing = false } })
end)

-- Ask Noah's Mac for the moon and the menu now; it sends both again on every change.
sbar.exec(U.open("noahsmac://moon"))
