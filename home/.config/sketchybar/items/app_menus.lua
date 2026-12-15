-- The app in front's menus: macOS's menu bar is under the bar (bar.lua), so its titles (File, Edit,
-- View, …) sit here after the app's name, as chips in a pill like the Spaces, and each opens its
-- menu as a popup in Lilac Moon, on hover and handed on from title to title as the menu bar does
-- (menus.lua). The app's name opens the app's own menu (About, Settings, Hide, Quit). A row does
-- what the menu item does: Hammerspoon presses that very item (AXPress), as choosing it would.
--
-- Hammerspoon reads the menus (home/.hammerspoon/app-menus.lua says how and what a row holds):
--   noah_app_menus  APP, PID, TITLES ("3=File<tab>4=Edit…", the menu bar's index of each) and
--                   MENU_<index> for each menu it has read already; on every switch and change.
--   noah_app_menu   PID, INDEX, ROWS: one menu, read again.
-- The bar asks for a menu (AppMenus.want) as the pointer reaches a title, so the rows are there
-- when the popup opens, and again each time it opens; a submenu is read when it's opened here.
--
-- Titles that don't fit before the middle of the bar (the now pill, or a notch) fold into a last
-- chip, ⋯, whose popup holds their menus as groups. The rows of every popup are slots in three
-- pools, made once and lent to the popup that opens (the pool shown longest ago), so a handoff
-- never takes rows from the popup still on screen, and nothing is made or removed while open.
-- While the screen is shared or recorded (privacy.lua) a popup opens only on a click: a pointer
-- passing over the titles shows no window or page names.
local L = require("lilac")
local U = require("util")
local M = require("menus")
local P = require("items.privacy")
local F = require("items.front_app")

local SLOTS = 16 -- titles, the ⋯ chip among them
local POOLS, POOL = 3, 36 -- pools of popup rows, and rows in each
local FIELD, ROW = "\31", "\30"
local ADVANCE = 0.6 -- Maple Mono's advance, in ems
local G = { check = "\u{F012C}", dot = "\u{F09DE}", mixed = "\u{F0374}", closed = "\u{F0142}", open = "\u{F0140}",
  more = "\u{F01D8}" }
local MORE_TITLE = "⋯"
-- A popup's cell: a divider's height (props). A row's clear background, under the pointer lit.
local ROW_CELL, CLEAR = L.row.cell, L.clear

sbar.add("event", "noah_app_menus")
sbar.add("event", "noah_app_menu")

local A = {
  pid = nil, -- the app the titles are of
  titles = {}, -- { index, title } in the menu bar's order
  menus = {}, -- index -> rows
  opened = {}, -- group path -> true
  shown = {}, -- slot -> index it shows (0 for ⋯), nil when hidden
  folded = {}, -- the titles behind ⋯
  screen = nil, -- the main screen's width, from Hammerspoon
  asked = {}, -- index -> when it was last asked for
  seen = {}, -- app name -> { pid, titles, menus } as Hammerspoon last sent them
}

-- MARK: Rows

-- ROWS as Hammerspoon writes them: a list of { kind, text, enabled, mark, shortcut, path, group }.
local function parse(text)
  local rows = {}
  for line in (tostring(text or "") .. ROW):gmatch("(.-)" .. ROW) do
    if line ~= "" then
      local f = {}
      for field in (line .. FIELD):gmatch("(.-)" .. FIELD) do f[#f + 1] = field end
      rows[#rows + 1] = { kind = f[1], text = f[2] or "", enabled = f[3] == "1", mark = f[4] or "",
        shortcut = f[5] or "", path = f[6] or "", group = f[7] or "" }
    end
  end
  return rows
end
A.parse = parse

-- The menu index a path belongs to ("5.7.2" and "m5" are menu 5's).
local function index_of(path) return tonumber(tostring(path):match("^m?(%d+)")) end

-- The rows menu `index` shows: its own, or for ⋯ each folded menu as a group of its rows.
local function rows_of(index)
  if index ~= 0 then return A.menus[index] end
  local out = {}
  for _, t in ipairs(A.folded) do
    local id = "m" .. t.index
    out[#out + 1] = { kind = "group", text = t.title, enabled = true, mark = "", shortcut = "", path = id, group = "" }
    for _, r in ipairs(A.menus[t.index] or {}) do
      local copy = {}
      for k, v in pairs(r) do copy[k] = v end
      if copy.group == "" then copy.group = id end
      out[#out + 1] = copy
    end
  end
  return out
end

-- The rows on screen: those whose groups are all open, each with its depth, at most POOL (the
-- last then says how many more the app's own menu has).
local function visible(index)
  local rows = rows_of(index)
  if not rows then return { { kind = "info", text = "Reading the menu…", depth = 0 } } end
  local parent, out = {}, {}
  for _, r in ipairs(rows) do
    if r.kind == "group" then parent[r.path] = r.group end
  end
  local loading = {}
  for _, r in ipairs(rows) do
    local depth, g, open = 0, r.group, true
    while g and g ~= "" do
      if not A.opened[g] then open = false break end
      depth, g = depth + 1, parent[g]
    end
    if open then
      local copy = { depth = depth }
      for k, v in pairs(r) do copy[k] = v end
      out[#out + 1] = copy
      if r.kind == "group" and A.opened[r.path] then loading[r.path] = #out end
    end
    if r.group ~= "" then loading[r.group] = nil end
  end
  -- An open submenu Hammerspoon hasn't read yet.
  for path, at in pairs(loading) do
    if not path:match("^m") then
      table.insert(out, at + 1, { kind = "info", text = "Reading…", depth = out[at].depth + 1 })
    end
  end
  if #out > POOL then
    local more = #out - POOL + 1
    while #out >= POOL do out[#out] = nil end
    out[#out + 1] = { kind = "more", text = more .. " more in the app's own menu", enabled = true, depth = 0,
      path = tostring(index ~= 0 and index or "") }
  end
  return out
end
A.visible = visible

-- Runs fn, reporting an error instead of stopping the handler. Every set it makes already goes to
-- SketchyBar in one message with the rest of the handler's: SbarLua sends a handler's (an event's,
-- a delay's) sets together as it returns. An end_config here would send them early, splitting a
-- handoff into the next popup's rows, then its showing, then the last one's hiding a message
-- (and up to a few hundred milliseconds) later.
local function batch(fn)
  local ok, err = pcall(fn)
  if not ok then io.stderr:write("app_menus: " .. tostring(err) .. "\n") end
end

-- MARK: Pools

-- Pool p's rows, made once while the config loads, each first in the front app's popup.
local pools, owner_pool, render_pool = {}, {}, nil
local clicked

local function clickable(r)
  return r and (r.kind == "group" or r.kind == "more" or (r.kind == "item" and r.enabled)) and true or false
end

-- The app's own menu (its name) holds rows too.
F.item:set({ popup = { height = ROW_CELL } })

for p = 1, POOLS do
  local pool = { slots = {}, rows = {}, owner = F.item.name, index = nil, used = 0, hovered = nil }
  pools[p] = pool
  for k = 1, POOL do
    local item = sbar.add("item", "app_menus.row." .. p .. "." .. k, {
      position = "popup." .. F.item.name,
      drawing = false,
    })
    M.row(F.item.name, item)
    item:subscribe("mouse.clicked", function() clicked(pool, k) end)
    item:subscribe("mouse.entered", function()
      pool.hovered = k
      if clickable(pool.rows[k]) then item:set({ background = { color = L.highlight_color } }) end
    end)
    item:subscribe("mouse.exited", function()
      if pool.hovered == k then pool.hovered = nil end
      if not (pool.rows[k] and pool.rows[k].kind == "separator") then item:set({ background = { color = CLEAR } }) end
    end)
    pool.slots[k] = item
  end
end

-- Every property a row sets, so a slot that showed another kind of row keeps none of it. All rows
-- of a popup share one width, `chars` wide, the shortcuts in a column after the longest title.
-- Each row is as tall as Lilac Moon's tokens say (L.row: a row 26, a divider 9, its line 1), as a
-- menu's are: the popups' cell is only the divider's (ROW_CELL), and a row's background, drawn
-- always and clear but under the pointer, holds it at a row's height. (A cell of a whole row made
-- every divider a blank row: Finder's View menu ran 120 pt taller than the system's.)
local function props(r, k, pool, width, name_chars)
  local indent = 10 + (r.depth or 0) * 14
  local text = r.text or ""
  if r.shortcut and r.shortcut ~= "" then
    text = text .. string.rep(" ", name_chars - utf8.len(text) + 4) .. r.shortcut
  end
  local o = {
    drawing = true,
    -- L.join in from the popup's sides, so the highlight sits inside the popup as in every other.
    padding_left = L.join,
    padding_right = L.join,
    icon = { drawing = true, string = "", width = indent + 16, align = "right", padding_left = 0, padding_right = 6,
      font = L.text(13.0), color = L.c("text") },
    label = { drawing = true, string = text, font = L.fonts.row, color = L.c("text"), padding_left = L.join,
      padding_right = 18, width = width },
    -- The lilac selection under the pointer, as in every other popup (L.row_props).
    background = { drawing = true, height = L.row.height, corner_radius = L.row.corner_radius,
      color = k == pool.hovered and clickable(r) and L.highlight_color or CLEAR },
    width = "dynamic",
  }
  if r.kind == "separator" then
    -- No text, so nothing but the line sets its height: the item's width is the row's.
    o.icon.drawing = false
    o.label.drawing, o.label.string = false, " "
    o.width = width + 16 + 6 + L.join - indent + 10
    o.background = { drawing = true, height = 1, corner_radius = 0, color = L.c("overlay") }
  elseif r.kind == "info" then
    o.label.color = L.c("subtle")
  elseif r.kind == "more" then
    o.icon.string, o.icon.color, o.label.color = G.more, L.c("subtle"), L.c("subtle")
  elseif r.kind == "group" then
    o.icon.string, o.icon.color = A.opened[r.path] and G.open or G.closed, L.c("subtle")
    if not r.enabled then o.label.color = L.c("muted") end
  else
    if r.mark ~= "" then o.icon.string, o.icon.color = G[r.mark] or G.check, L.c("foam") end
    if not r.enabled then o.label.color = L.c("muted") end
  end
  return o
end

-- Draws menu `index` into pool's slots.
render_pool = function(pool)
  if not pool.index then return end
  local list = visible(pool.index)
  local name_chars, short_chars = 8, 0
  for _, r in ipairs(list) do
    if r.kind ~= "separator" then
      local n = utf8.len(r.text or "") or #r.text
      name_chars = math.max(name_chars, n + (r.depth or 0) * 2)
      if r.shortcut and r.shortcut ~= "" then short_chars = math.max(short_chars, utf8.len(r.shortcut) or 0) end
    end
  end
  name_chars = math.min(name_chars, 60)
  -- The modifier glyphs (⌘, ⇧, the globe) come from a fallback font and run wider than a cell.
  local cell = L.fonts.row.size * ADVANCE
  local width = math.ceil(name_chars * cell + (short_chars > 0 and (4 + short_chars * 1.7) * cell or 0)) + 4
  pool.rows = list
  for k = 1, POOL do
    local r = list[k]
    if r then pool.slots[k]:set(props(r, k, pool, width, name_chars)) else pool.slots[k]:set({ drawing = false }) end
  end
end

-- MARK: Talking to Hammerspoon

local function ask(index, path, closed)
  if not A.pid then return end
  local lua = string.format("AppMenus.want(%d,%s,%s,%s)", A.pid, index and tostring(index) or "nil",
    path and string.format("%q", path) or "nil", closed and "true" or "false")
  sbar.exec(U.hs(lua))
end

-- As the pointer reaches a title: its menu now, unless asked for in the last second.
local function want(index)
  if not index or index == 0 then return end
  local now = os.time()
  if A.asked[index] and now - A.asked[index] < 1 then return end
  A.asked[index] = now
  ask(index)
end

clicked = function(pool, k)
  local r = pool.rows[k]
  if not clickable(r) then return end
  if r.kind == "group" then
    local was = A.opened[r.path]
    -- One open group at each level, as submenus do.
    for _, other in ipairs(pool.rows) do
      if other.kind == "group" and other.group == r.group then A.opened[other.path] = nil end
    end
    A.opened[r.path] = not was or nil
    if not r.path:match("^m") then ask(index_of(r.path), r.path, was) end
    batch(function() render_pool(pool) end)
  elseif r.kind == "more" then
    local index = tonumber(r.path)
    if index then sbar.exec(U.hs(string.format("AppMenus.native(%d,%d)", A.pid, index))) end
    M.close()
  else
    sbar.exec(U.hs(string.format("AppMenus.press(%d,%q,%q)", A.pid, r.path, r.text)))
    M.close()
  end
end

-- MARK: The titles

local slots = {}
local close_any
local pill_members = {}
for i = 1, SLOTS do
  local slot = sbar.add("item", "app_menus.title." .. i, {
    position = "left",
    drawing = false,
    updates = true,
    icon = { drawing = false },
    label = { string = "", font = L.fonts.label, color = L.c("text"), padding_left = L.gap, padding_right = L.gap },
    background = { drawing = false, color = L.c("overlay"), height = 22, corner_radius = 7 },
    padding_left = i == 1 and L.join or 0,
    padding_right = 0,
    popup = { align = "left", height = ROW_CELL },
  })
  slots[i] = slot
  pill_members[#pill_members + 1] = slot.name
end
local last = sbar.add("item", "app_menus.end", { position = "left", width = L.join, drawing = false,
  icon = { drawing = false }, label = { drawing = false } })
pill_members[#pill_members + 1] = last.name
local pill, gap = L.bracket("app_menus", pill_members, "left")
pill:set({ drawing = false })
gap:set({ drawing = false })

-- The width a title takes, in points.
local function title_width(title)
  return math.ceil((utf8.len(title) or #title) * L.fonts.label.size * ADVANCE) + 2 * L.gap
end

-- Room for the titles: from after the app's name to the middle of the bar, less the now pill
-- (half of its widest) or a notch. Unknown screen: as on a laptop.
local function room()
  local half = (A.screen or 1512) / 2
  local middle = U.notch and 110 or 340
  local name = F.name or ""
  local before = L.edge + 34 + L.gap + 12 + 22 + 2 * L.join + math.ceil((utf8.len(name) or #name) * 13 * ADVANCE) + 12
    + L.gap
  return half - middle - before - L.gap
end

local function highlight(name, on)
  for _, slot in ipairs(slots) do
    if slot.name == name then slot:set({ background = { drawing = on } }) end
  end
end

-- The menu index each pill shows (the front app's: its own menu, the menu bar's second).
local function index_for(name)
  if name == F.item.name then return A.titles[1] and A.titles[1].index or nil end
  for i, slot in ipairs(slots) do
    if slot.name == name then return A.shown[i] end
  end
end

-- Opening: a pool draws its menu in this popup: the one there already, else the one shown longest
-- ago that isn't the popup just closed (still on screen for a moment of the handoff), moved here.
local function lend(name)
  local index = index_for(name)
  if not index then return end
  local pool
  for _, p in ipairs(pools) do
    if p.owner == name then pool = p end
  end
  if not pool then
    for _, p in ipairs(pools) do
      if p.owner ~= A.last and (not pool or p.used < pool.used) then pool = p end
    end
  end
  -- Every pool is the last popup's (at first they all sit in the app name's): take the one
  -- shown longest ago anyway, as the last popup hides in the same message.
  if not pool then
    for _, p in ipairs(pools) do
      if not pool or p.used < pool.used then pool = p end
    end
  end
  A.last = name
  A.tick = (A.tick or 0) + 1
  pool.used = A.tick
  pool.index, pool.hovered = index, nil
  owner_pool[name] = pool
  batch(function()
    if pool.owner ~= name then
      pool.owner = name
      for _, item in ipairs(pool.slots) do
        M.move(item, name)
        item:set({ position = "popup." .. name })
      end
    end
    render_pool(pool)
  end)
  want(index)
end

local function closed(name)
  local pool = owner_pool[name]
  if pool and pool.hovered then
    local k = pool.hovered
    pool.hovered = nil
    if pool.rows[k] and pool.rows[k].kind ~= "separator" then pool.slots[k]:set({ background = { drawing = false } }) end
  end
  highlight(name, false)
end

local function private() return P.private() end

for _, slot in ipairs(slots) do
  U.hover(slot, { slot }, {
    pin = true,
    quiet = private,
    rehearse = false,
    on_open = function()
      highlight(slot.name, true)
      lend(slot.name)
    end,
    on_close = function() closed(slot.name) end,
  })
  slot:subscribe("mouse.entered", function()
    for i, s in ipairs(slots) do
      if s == slot then want(A.shown[i]) end
    end
  end)
end
-- The rehearsal (menus.lua): every pool's rows at once in the app name's popup, off screen, so
-- each row's window takes its shape before any menu opens (SketchyBar keeps a popup row's window
-- wide once shaped, and narrows only what shows). Then hidden again, but for a pool the pointer
-- opened meanwhile.
local rehearsal = {}
rehearsal.before = function()
  rehearsal.used = {}
  for p, pool in ipairs(pools) do
    rehearsal.used[p] = pool.used
    for k, item in ipairs(pool.slots) do
      if pool.owner ~= F.item.name then
        M.move(item, F.item.name)
        item:set({ position = "popup." .. F.item.name })
      end
      item:set(props({ kind = "item", text = "", enabled = false, mark = "", shortcut = "" }, k, pool, 120, 8))
    end
    pool.owner, pool.index, pool.rows = F.item.name, nil, {}
  end
end
rehearsal.after = function()
  for p, pool in ipairs(pools) do
    if pool.used == rehearsal.used[p] then
      for _, item in ipairs(pool.slots) do item:set({ drawing = false }) end
    end
  end
end

U.hover(F.item, { F.item }, {
  pin = true,
  quiet = private,
  rehearse = rehearsal,
  on_open = function() lend(F.item.name) end,
  on_close = function() closed(F.item.name) end,
})
F.item:subscribe("mouse.entered", function() want(A.titles[1] and A.titles[1].index) end)

-- Lays the titles out: as many as fit, the rest behind ⋯.
local function layout()
  local menus = {}
  for i = 2, #A.titles do menus[#menus + 1] = A.titles[i] end
  local budget, used = room(), 0
  local fit = #menus
  for i, t in ipairs(menus) do
    used = used + title_width(t.title)
    if used > budget then
      fit = i - 1
      break
    end
  end
  if fit < #menus then
    -- Room for the ⋯ chip too.
    while fit > 0 do
      local w = 0
      for i = 1, fit do w = w + title_width(menus[i].title) end
      if w + title_width(MORE_TITLE) <= budget then break end
      fit = fit - 1
    end
  end
  fit = math.min(fit, SLOTS - 1)
  A.folded = {}
  for i = fit + 1, #menus do A.folded[#A.folded + 1] = menus[i] end
  local shown = {}
  for i = 1, SLOTS do
    local t = menus[i]
    if i <= fit and t then
      shown[i] = t.index
      slots[i]:set({ drawing = true, label = { string = t.title } })
    elseif i == fit + 1 and #A.folded > 0 then
      shown[i] = 0
      slots[i]:set({ drawing = true, label = { string = MORE_TITLE } })
    else
      slots[i]:set({ drawing = false })
    end
  end
  -- A popup whose title went (or now shows another menu) closes.
  for i = 1, SLOTS do
    if A.shown[i] ~= shown[i] and M.is_open(slots[i].name) then M.close() end
  end
  A.shown = shown
  local any = next(shown) ~= nil
  for _, item in ipairs({ pill, last, gap }) do item:set({ drawing = any }) end
end

-- Another app came to the front: whichever of its menus is open closes, as the system menu bar's
-- does. A title's popup stayed open through a switch when the next app had a title at the same
-- index, showing that app's menu ("Reading the menu…") under a pointer that was elsewhere.
close_any = function()
  if M.is_open(F.item.name) then return M.close() end
  for _, slot in ipairs(slots) do
    if M.is_open(slot.name) then return M.close() end
  end
end

-- Redraws whichever popup is open (its menu changed).
local function refresh_open(index)
  for name, pool in pairs(owner_pool) do
    if M.is_open(name) and pool.owner == name and (index == nil or pool.index == index or pool.index == 0) then
      render_pool(pool)
    end
  end
end

local function hear_titles(env)
  local pid = tonumber(env.PID)
  if not pid then return end
  if pid ~= A.pid then
    A.menus, A.opened, A.asked = {}, {}, {}
    close_any()
  end
  A.pid = pid
  A.screen = tonumber(env.SCREEN) or A.screen
  local titles = {}
  for part in tostring(env.TITLES or ""):gmatch("[^\t]+") do
    local index, title = part:match("^(%d+)=(.*)$")
    if index then titles[#titles + 1] = { index = tonumber(index), title = title } end
  end
  A.titles = titles
  for _, t in ipairs(titles) do
    local rows = env["MENU_" .. t.index]
    if rows then A.menus[t.index] = parse(rows) end
  end
  if env.APP and env.APP ~= "" then A.seen[env.APP] = { pid = pid, titles = titles, menus = A.menus } end
  -- The name and the titles change together, in one message.
  batch(function()
    F.show(env.APP)
    layout()
    refresh_open(nil)
  end)
end

-- An app switch SketchyBar saw before Hammerspoon spoke: an app seen before shows at once, with
-- its titles as they last were (Hammerspoon sends them again, read afresh, a moment later).
F.on_switch = function(name)
  local seen = A.seen[name]
  if not seen or seen.pid == A.pid then return false end
  close_any()
  A.pid, A.titles, A.menus, A.opened, A.asked = seen.pid, seen.titles, seen.menus, {}, {}
  batch(function()
    F.show(name)
    layout()
  end)
  return true
end

-- An invisible item hears the events: the pill is hidden while there are no titles, and an item
-- hidden hears nothing (updates "when_shown").
local listener = sbar.add("item", "app_menus.listener", { drawing = false, updates = true })
listener:subscribe("noah_app_menus", hear_titles)
listener:subscribe("noah_app_menu", function(env)
  if tonumber(env.PID) ~= A.pid then return end
  local index = tonumber(env.INDEX)
  if not index then return end
  A.menus[index] = parse(env.ROWS)
  batch(function() refresh_open(index) end)
end)

-- Hammerspoon hasn't spoken for an app SketchyBar says is in front (not running, or the app
-- won't answer): its name shows, with no titles.
F.on_alone = function()
  A.pid, A.titles, A.menus = nil, {}, {}
  batch(layout)
end

-- Ask Hammerspoon for the app in front now; it sends every change after that.
sbar.exec(U.hs("if AppMenus then AppMenus.look(true) end"))

return A
