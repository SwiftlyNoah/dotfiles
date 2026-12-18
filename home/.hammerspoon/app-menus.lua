-- The app in front's menus, for the Lilac Moon bar (home/.config/sketchybar/items/app_menus.lua):
-- macOS's own menu bar sits under the bar, so the bar shows the app's menu titles itself, and each
-- title's menu as a popup in its own style. Read through the Accessibility API, which Hammerspoon
-- holds (Noah's Mac is signed anew by every build, so macOS would forget a grant to it).
--
--   titles  On every app switch (and every few seconds, cheaply) the app's menu bar is read: the
--           titles after the Apple menu go to the bar as `noah_app_menus` (APP, PID, TITLES, the
--           main screen's width as SCREEN, and every menu already read as MENU_<index>), only
--           when they changed.
--   menus   A menu is read when the bar asks (AppMenus.want, as the pointer comes near the
--           titles or a popup opens): first the one asked for, then the rest of the app's, one per
--           run of the event loop, so Hammerspoon never stalls for long. Submenus are read when the
--           bar opens them. Each goes to the bar as `noah_app_menu` (PID, INDEX, ROWS), only when it
--           changed. Every app's last menus are kept, so switching back shows them at once.
--   press   A row's click comes back as AppMenus.press(pid, path, title): the same menu item,
--           found again by its place and checked by its title, is pressed (AXPress), as choosing it
--           in the menu would.
--
-- Each AX call waits at most TIMEOUT for the app, so a hung app can't hang Hammerspoon. An app
-- without a menu bar (or AX turned off) sends no titles, and the bar shows none.
--
-- A row, as the bar reads it: fields joined by FIELD, rows by ROW.
--   kind      item, group (a submenu), separator or more (the menu goes on past what's shown)
--   text      the item's title
--   enabled   1 or 0
--   mark      check, dot, mixed or empty
--   shortcut  "⇧⌘N", empty without one
--   path      where the item is: "4.2.7" is the menu bar's 4th menu, its 2nd item, that submenu's 7th
--   group     the path of the submenu it is in, empty at the top
-- The pure parts (names to rows) are tested in app-menus.test.lua without Hammerspoon.
local M = {}

M.FIELD, M.ROW, M.TITLE = "\31", "\30", "\t"
M.TIMEOUT = 0.25
-- At most this many items of one menu or submenu are read: a bookmarks or history menu can run to
-- hundreds, and the bar shows only a screenful.
M.MAX_ITEMS = 60
-- Seconds an app stays in front before its menus are read ahead.
M.AHEAD = 1.0
-- At most this many items of a menu's submenus are read with it, before the bar opens any, so a
-- submenu opens at once instead of showing "Reading…" for a round trip to Hammerspoon.
M.SUBMENUS_AHEAD = 150

-- The globe key as the bar's font draws it (Maple Mono NF, nf-fa-globe), in the row's color: the
-- emoji 🌐 came in Apple Color Emoji, blue and green among gray glyphs. The glyph runs wider than
-- its cell, so a space keeps it off the key after it.
local GLOBE = " "

-- AXMenuItemCmdModifiers: shift 1, option 2, control 4, and 8 for "no command key" (so 0 is ⌘).
-- Bit 16 is the Fn (globe) key.
function M.mods(bits)
  bits = math.tointeger(bits) or 0
  return {
    shift = bits & 1 ~= 0,
    option = bits & 2 ~= 0,
    control = bits & 4 ~= 0,
    command = bits & 8 == 0,
    fn = bits & 16 ~= 0,
  }
end

-- AXMenuItemCmdGlyph, Carbon's menu glyph codes, for keys that aren't a character.
M.GLYPHS = {
  [2] = "⇥", [3] = "⇤", [4] = "⌤", [9] = "Space", [10] = "⌦", [11] = "↩", [13] = "↩", [23] = "⌫",
  [27] = "⎋", [28] = "⌧", [98] = "⇞", [100] = "←", [101] = "→", [102] = "↖", [104] = "↑", [105] = "↘",
  [106] = "↓", [107] = "⇟", [140] = "⏏",
  [111] = "F1", [112] = "F2", [113] = "F3", [114] = "F4", [115] = "F5", [116] = "F6", [117] = "F7",
  [118] = "F8", [119] = "F9", [120] = "F10", [121] = "F11", [122] = "F12", [135] = "F13", [136] = "F14",
  [137] = "F15", [143] = "F16", [144] = "F17", [145] = "F18", [146] = "F19",
}

-- The shortcut as a menu shows it ("⌃⇧⌘K"), or "" for an item without one.
function M.shortcut(char, bits, glyph)
  local key = M.GLYPHS[math.tointeger(glyph) or -1]
  if not key then
    if type(char) ~= "string" or char == "" or char:match("^%s+$") then return "" end
    -- An app may name the globe key itself (Emoji & Symbols).
    key = char:upper():gsub("🌐", GLOBE)
  end
  local m = M.mods(bits)
  return (m.fn and GLOBE or "") .. (m.control and "⌃" or "") .. (m.option and "⌥" or "") .. (m.shift and "⇧" or "")
    .. (m.command and "⌘" or "") .. key
end

local function modset(item)
  local m = M.mods(item.mods)
  return m, (m.shift and 1 or 0) + (m.option and 2 or 0) + (m.control and 4 or 0) + (m.command and 8 or 0)
end

-- Marks the alternates: items macOS shows only while ⌥ is held, in place of the item before
-- them (Copy, then Copy "Desktop" as Pathname). The Accessibility API lists them as items of their
-- own. An alternate follows its item with the same key (or both with none) and the same modifiers
-- plus ⌥ (and maybe more), or carries the same title (Finder's three Ejects); several can follow
-- one item.
function M.alternates(items)
  local primary
  for _, item in ipairs(items) do
    item.alternate = false
    if item.title ~= "" and primary then
      local key, pkey = item.char or "", primary.char or ""
      local m, bits = modset(item)
      local _, pbits = modset(primary)
      if key == pkey and m.option and bits ~= pbits and bits & pbits == pbits and pbits & 2 == 0 then
        item.alternate = true
      elseif item.title == primary.title then
        item.alternate = true
      end
    end
    if not item.alternate then primary = item.title ~= "" and item or nil end
  end
  return items
end

-- Text safe inside a row: no field or row separators, no line breaks.
function M.clean(s)
  return (tostring(s or ""):gsub("[%c]", " "))
end

local MARKS = { ["✓"] = "check", ["✔"] = "check", ["•"] = "dot", ["●"] = "dot", ["◆"] = "dot", ["-"] = "mixed",
  ["–"] = "mixed", ["—"] = "mixed" }

-- One item (title, enabled, mark, char, mods, glyph, submenu, path) as a row in group.
function M.row(item, group)
  local kind = item.submenu and "group" or "item"
  if item.title == "" and not item.submenu and (item.char or "") == "" then kind = "separator" end
  return {
    kind = kind,
    text = item.title,
    enabled = item.enabled ~= false,
    mark = MARKS[item.mark or ""] or "",
    shortcut = kind == "item" and M.shortcut(item.char, item.mods, item.glyph) or "",
    path = item.path,
    group = group or "",
  }
end

-- A menu's items (already read) as its rows: alternates left out, and items without a title (a
-- custom view, such as Finder's tag colors), and separators at either end or twice in a row, as
-- macOS draws them.
function M.rows(items, group)
  M.alternates(items)
  local out = {}
  for _, item in ipairs(items) do
    local row = M.row(item, group)
    if not item.alternate and (row.text ~= "" or row.kind == "separator") then
      local last = out[#out]
      if row.kind ~= "separator" or (last and last.kind ~= "separator") then out[#out + 1] = row end
    end
  end
  while out[#out] and out[#out].kind == "separator" do out[#out] = nil end
  return out
end

function M.encode(rows)
  local lines = {}
  for i, r in ipairs(rows) do
    lines[i] = table.concat({ r.kind, M.clean(r.text), r.enabled and "1" or "0", r.mark or "", r.shortcut or "",
      r.path or "", r.group or "" }, M.FIELD)
  end
  return table.concat(lines, M.ROW)
end

-- The menu titles after the Apple menu ({ {index, title} }): the app's own menu (its name) first.
function M.titles(names)
  local out = {}
  for i, name in ipairs(names) do
    if i >= 2 and name and name ~= "" then out[#out + 1] = { index = i, title = M.clean(name) } end
  end
  return out
end

-- Paths as lists of numbers: "4.2.7" is { 4, 2, 7 }.
function M.split(path)
  local out = {}
  for n in tostring(path or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
  return out
end

-- MARK: Hammerspoon from here on

-- send(args) runs `sketchybar` with args. Returns the object init.lua keeps as AppMenus.
function M.start(send)
  local ax = hs.axuielement
  local A = { pid = nil, app = "", titles = nil, sent = {}, menus = {}, open = {}, queue = {} }

  local function limited(e)
    if e then pcall(e.setTimeout, e, M.TIMEOUT) end
    return e
  end
  local function get(e, name)
    if not e then return nil end
    local ok, v = pcall(e.attributeValue, limited(e), name)
    return ok and v or nil
  end

  -- The app's top menu bar items, or nil without a menu bar.
  local function topItems(pid)
    local el = limited(ax.applicationElementForPID(pid))
    local bar = get(el, "AXMenuBar")
    return bar and get(bar, "AXChildren") or nil
  end

  -- The menu (AXMenu) under a menu bar item or a submenu's item.
  local function menuOf(item)
    local kids = get(item, "AXChildren")
    return kids and kids[1] or nil
  end

  local function element(pid, path)
    local parts = M.split(path)
    local items = topItems(pid)
    local e = items and items[parts[1]]
    for k = 2, #parts do
      local kids = get(menuOf(e), "AXChildren")
      e = kids and kids[parts[k]]
    end
    return e
  end

  -- The rows of the menu at path, with the submenus the bar has open read too, and the menu's own
  -- submenus while budget.left lasts (the bar shows their rows only once it opens them).
  local function read(pid, menu, path, group, depth, out, open, budget)
    local kids = get(menu, "AXChildren") or {}
    budget.left = budget.left - math.min(#kids, M.MAX_ITEMS)
    local items = {}
    for k = 1, math.min(#kids, M.MAX_ITEMS) do
      local ok, v = pcall(kids[k].allAttributeValues, limited(kids[k]))
      v = ok and v or {}
      items[#items + 1] = {
        title = type(v.AXTitle) == "string" and v.AXTitle or "",
        enabled = v.AXEnabled ~= false,
        mark = v.AXMenuItemMarkChar,
        char = v.AXMenuItemCmdChar,
        mods = v.AXMenuItemCmdModifiers,
        glyph = v.AXMenuItemCmdGlyph,
        submenu = type(v.AXChildren) == "table" and v.AXChildren[1] or nil,
        path = path .. "." .. k,
      }
    end
    for _, row in ipairs(M.rows(items, group)) do
      out[#out + 1] = row
      if row.kind == "group" and depth < 4 and (open[row.path] or (depth == 1 and budget.left > 0)) then
        for _, item in ipairs(items) do
          if item.path == row.path then read(pid, item.submenu, item.path, item.path, depth + 1, out, open, budget) end
        end
      end
    end
    if #kids > M.MAX_ITEMS then
      out[#out + 1] = { kind = "more", text = (#kids - M.MAX_ITEMS) .. " more in the app's own menu", enabled = true,
        mark = "", shortcut = "", path = path, group = group }
    end
  end

  local function key(pid, index) return pid .. ":" .. index end

  -- Reads one menu and sends it when it changed. False when the app didn't answer.
  local function refresh(pid, index)
    local items = topItems(pid)
    local top = items and items[index]
    if not top then return false end
    local out = {}
    read(pid, menuOf(top), tostring(index), "", 1, out, A.open[key(pid, index)] or {},
      { left = M.MAX_ITEMS + M.SUBMENUS_AHEAD })
    local rows = M.encode(out)
    local k = key(pid, index)
    if A.menus[k] ~= rows then
      A.menus[k] = rows
      if pid == A.pid then send({ "--trigger", "noah_app_menu", "PID=" .. pid, "INDEX=" .. index, "ROWS=" .. rows }) end
    end
    return true
  end

  -- Menus waiting to be read, one per run of the event loop.
  local function pump()
    if A.pumping then return end
    A.pumping = true
    local function step()
      local job = table.remove(A.queue, 1)
      if not job then
        A.pumping = false
        return
      end
      if job.pid == A.pid then pcall(refresh, job.pid, job.index) end
      hs.timer.doAfter(0, step)
    end
    hs.timer.doAfter(0, step)
  end

  local function enqueue(pid, index)
    for _, job in ipairs(A.queue) do
      if job.pid == pid and job.index == index then return end
    end
    A.queue[#A.queue + 1] = { pid = pid, index = index }
  end

  -- The titles of the app in front, sent when they changed (always with force), with every menu
  -- of it already read.
  function A.look(force)
    local app = hs.application.frontmostApplication()
    if not app then return end
    local pid = app:pid()
    local items = topItems(pid)
    local names = {}
    for i, item in ipairs(items or {}) do names[i] = get(item, "AXTitle") or "" end
    local titles = M.titles(names)
    local list = {}
    for i, t in ipairs(titles) do list[i] = t.index .. "=" .. t.title end
    local text = table.concat(list, M.TITLE)
    if not force and pid == A.pid and text == A.titles then return end
    A.pid, A.app, A.titles = pid, app:name() or "", text
    -- An app quit: its menus go.
    for k in pairs(A.menus) do
      local p = tonumber(k:match("^(%d+):"))
      if p and p ~= pid and not hs.application.applicationForPID(p) then A.menus[k], A.open[k] = nil, nil end
    end
    local screen = hs.screen.primaryScreen()
    local args = { "--trigger", "noah_app_menus", "APP=" .. M.clean(A.app), "PID=" .. pid, "TITLES=" .. text,
      "SCREEN=" .. (screen and math.floor(screen:fullFrame().w) or "") }
    for _, t in ipairs(titles) do
      local rows = A.menus[key(pid, t.index)]
      if rows then args[#args + 1] = "MENU_" .. t.index .. "=" .. rows end
    end
    send(args)
  end

  -- The bar wants pid's menus: `index` first (read now), then the others. With `path`, the bar
  -- opened (or, with closed, shut) that submenu.
  function A.want(pid, index, path, closed)
    pid, index = tonumber(pid), tonumber(index)
    if pid ~= A.pid then A.look(true) end
    if pid ~= A.pid then return end
    if index and path then
      local k = key(pid, index)
      A.open[k] = A.open[k] or {}
      A.open[k][path] = not closed or nil
    end
    if index then pcall(refresh, pid, index) end
    -- The others only once: each is read again as its popup opens.
    for i = 2, #(topItems(pid) or {}) do
      if i ~= index and not A.menus[key(pid, i)] then enqueue(pid, i, false) end
    end
    pump()
  end

  -- A row was clicked: the item at path, if its title is still `title`, is pressed. Run after this
  -- call returns, so the bar's `hs` call never waits on the app.
  function A.press(pid, path, title)
    pid = tonumber(pid)
    hs.timer.doAfter(0, function()
      local e = element(pid, path)
      if not e then return end
      if title and title ~= "" and get(e, "AXTitle") ~= title then
        print("app menus: " .. path .. " is no longer " .. title .. "; not pressed")
        return
      end
      pcall(e.performAction, limited(e), "AXPress")
      -- What the item did may change the menus (a checked item, a new window).
      hs.timer.doAfter(0.3, function() A.want(pid) end)
    end)
  end

  -- Opens the app's own menu (for a menu longer than the bar shows).
  function A.native(pid, index)
    pid = tonumber(pid)
    hs.timer.doAfter(0, function()
      local items = topItems(pid)
      local e = items and items[tonumber(index)]
      if e then pcall(e.performAction, limited(e), "AXPress") end
    end)
  end

  -- An app that stays in front a moment has every menu read ahead (once: afterwards each is read
  -- again as its popup opens), so the first hover of a title shows its menu, not "Reading the
  -- menu" and then the menu a few hundred milliseconds later. Not on every switch: a run of quick
  -- switches reads nothing.
  local function ahead()
    local pid = A.pid
    if not pid then return end
    for i = 2, #(topItems(pid) or {}) do
      if not A.menus[key(pid, i)] then enqueue(pid, i) end
    end
    pump()
  end
  A.ahead = hs.timer.delayed.new(M.AHEAD, ahead)

  A.watcher = hs.application.watcher.new(function(_, event)
    if event == hs.application.watcher.activated then
      A.look(false)
      A.ahead:start()
    end
  end):start()
  -- Menus change without an app switch (a document window in front, a mode): a cheap look.
  A.timer = hs.timer.doEvery(3, function() A.look(false) end)
  A.look(true)
  A.ahead:start()
  return A
end

return M
