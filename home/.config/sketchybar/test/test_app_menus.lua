-- The app in front's menus (items/app_menus.lua), from invented events the way Hammerspoon sends
-- them (home/.hammerspoon/app-menus.lua): the titles after the app's name, a popup per title on
-- hover handed from title to title, rows lent from pools that never show two menus at once, a
-- click that presses the item, submenus read when opened, titles folding behind ⋯ on a narrow
-- screen, and in private mode popups only on a click.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local F, R = "\31", "\30"
local function rows(list)
  local out = {}
  for i, r in ipairs(list) do out[i] = table.concat(r, F) end
  return table.concat(out, R)
end
-- kind, text, enabled, mark, shortcut, path, group
local FILE = rows({
  { "item", "New Window", "1", "", "⌘N", "3.1", "" },
  { "separator", "", "0", "", "", "3.2", "" },
  { "item", "Close Window", "0", "", "⇧⌘W", "3.3", "" },
  { "group", "Share", "1", "", "", "3.4", "" },
})
local EDIT = rows({
  { "item", "Undo", "1", "", "⌘Z", "4.1", "" },
  { "item", "Redo", "1", "", "⇧⌘Z", "4.2", "" },
  { "separator", "", "0", "", "", "4.3", "" },
  { "item", "Copy", "1", "", "⌘C", "4.4", "" },
  { "item", "Smart Quotes", "1", "check", "", "4.5", "" },
  { "separator", "", "0", "", "", "4.6", "" },
  { "item", "Select All", "1", "", "⌘A", "4.7", "" },
})
local APP = rows({ { "item", "About Notes", "1", "", "", "2.1", "" }, { "item", "Quit Notes", "1", "", "⌘Q", "2.3", "" } })

local LOG = S.home .. "/app-menus.log"
local function load()
  local W = S.load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG } })
  W.fire("noah_privacy", { ON = "0" })
  return W
end

local function titles(W, screen)
  W.fire("noah_app_menus", { APP = "Notes", PID = "500", SCREEN = screen or "3440",
    TITLES = "2=Notes\t3=File\t4=Edit\t5=Format\t6=View\t7=Window\t8=Help", MENU_2 = APP, MENU_3 = FILE,
    MENU_4 = EDIT })
end

local function hover(W, name)
  W.fire("mouse.entered", nil, name)
  W.advance(0.2)
end

-- The rows on screen in name's popup, from every pool lent to it.
local function shown(W, name)
  local out = {}
  for p = 1, 3 do
    for k = 1, 36 do
      local item = W.items["app_menus.row." .. p .. "." .. k]
      if item and item.props.position == "popup." .. name and W.drawing(item.name) then
        local label = W.label(item.name)
        out[#out + 1] = label == " " and "--" or label:gsub("%s%s+", " ")
      end
    end
  end
  return table.concat(out, " | ")
end

local function highlighted(W)
  local n = 0
  for p = 1, 3 do
    for k = 1, 36 do
      local item = W.items["app_menus.row." .. p .. "." .. k]
      local bg = item.props.background or {}
      -- A row's background is always drawn, clear (0) but under the pointer.
      if W.drawing(item.name) and bg.drawing and bg.height ~= 1 and bg.color ~= 0 then n = n + 1 end
    end
  end
  return n
end

local function commands(W, pattern)
  local out = {}
  for _, c in ipairs(W.commands) do
    if c.cmd:match(pattern) then out[#out + 1] = c.cmd end
  end
  return out
end

test("the titles follow the app's name, and the name changes with them", function()
  local W = load()
  titles(W)
  eq(W.label("front_app"), "Notes", "name")
  local t = {}
  for i = 1, 16 do
    if W.drawing("app_menus.title." .. i) then t[#t + 1] = W.label("app_menus.title." .. i) end
  end
  eq(table.concat(t, " "), "File Edit Format View Window Help", "titles")
  assert(W.drawing("app_menus"), "the pill")
  W.fire("noah_app_menus", { APP = "Finder", PID = "501", TITLES = "" })
  eq(W.label("front_app"), "Finder", "name")
  assert(not W.drawing("app_menus") and not W.drawing("app_menus.title.1"), "no titles, no pill")
end)

test("hover opens a title's menu; the next title takes over at once with rows of another pool", function()
  local W = load()
  titles(W)
  hover(W, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.drawing, true, "File's popup")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "File's rows")
  eq(W.items["app_menus.title.1"].props.background.drawing, true, "File's chip lit")
  assert(#commands(W, "AppMenus%.want%(500,3,") > 0, "asks Hammerspoon to read File again")
  W.fire("mouse.exited", nil, "app_menus.title.1")
  W.fire("mouse.entered", nil, "app_menus.title.2")
  eq(W.items["app_menus.title.2"].props.popup.drawing, true, "Edit's popup at once")
  eq(shown(W, "app_menus.title.2"), "Undo ⌘Z | Redo ⇧⌘Z | -- | Copy ⌘C | Smart Quotes | -- | Select All ⌘A", "Edit's rows")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "File keeps its rows while it hides")
  W.advance(0.2)
  eq(W.items["app_menus.title.1"].props.popup.drawing, false, "File's popup hidden")
  eq(W.items["app_menus.title.1"].props.background.drawing, false, "File's chip dark")
  -- Back and forth: never two menus in one popup, and no row left lit.
  for _ = 1, 3 do
    for _, n in ipairs({ 1, 2, 3, 2 }) do
      W.fire("mouse.entered", nil, "app_menus.title." .. n)
      W.advance(0.2)
    end
  end
  eq(shown(W, "app_menus.title.2"), "Undo ⌘Z | Redo ⇧⌘Z | -- | Copy ⌘C | Smart Quotes | -- | Select All ⌘A", "Edit again")
  eq(highlighted(W), 0, "rows lit")
end)

test("from the app's own menu to a title: the title's menu opens (every pool was the name's)", function()
  local W = load()
  titles(W)
  hover(W, "front_app")
  eq(W.items["front_app"].props.popup.drawing, true, "the app's menu")
  eq(shown(W, "front_app"), "About Notes | Quit Notes ⌘Q", "its rows")
  W.fire("mouse.exited", nil, "front_app")
  W.fire("mouse.entered", nil, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.drawing, true, "File's popup at once")
  eq(W.items["front_app"].props.popup.drawing, false, "the app's menu hidden with it")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "File's rows")
end)

test("a menu not read yet says so, and fills in when Hammerspoon sends it", function()
  local W = load()
  titles(W)
  hover(W, "app_menus.title.3")
  eq(shown(W, "app_menus.title.3"), "Reading the menu…", "Format")
  W.fire("noah_app_menu", { PID = "500", INDEX = "5", ROWS = rows({ { "item", "Bold", "1", "", "⌘B", "5.1", "" } }) })
  eq(shown(W, "app_menus.title.3"), "Bold ⌘B", "Format")
  W.fire("noah_app_menu", { PID = "999", INDEX = "5", ROWS = rows({ { "item", "Other", "1", "", "", "5.1", "" } }) })
  eq(shown(W, "app_menus.title.3"), "Bold ⌘B", "another app's menu is ignored")
end)

test("a click presses the item and closes; a disabled one does nothing; a submenu opens in place", function()
  local W = load()
  titles(W)
  hover(W, "app_menus.title.1")
  local function row(label)
    for p = 1, 3 do
      for k = 1, 36 do
        local name = "app_menus.row." .. p .. "." .. k
        if W.items[name].props.position == "popup.app_menus.title.1" and W.drawing(name)
          and W.label(name):match("^" .. label) then return name end
      end
    end
  end
  W.fire("mouse.clicked", nil, row("Close Window"))
  eq(#commands(W, "AppMenus%.press"), 0, "disabled")
  W.fire("mouse.clicked", nil, row("Share"))
  assert(#commands(W, 'AppMenus%.want%(500,3,"3%.4",false%)') == 1, "asks for the submenu")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share | Reading…", "reading")
  W.fire("noah_app_menu", { PID = "500", INDEX = "3", ROWS = FILE .. R .. table.concat({ "item", "Mail", "1", "", "", "3.4.1", "3.4" }, F) })
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share | Mail", "the submenu's rows")
  W.fire("mouse.clicked", nil, row("Mail"))
  assert(#commands(W, 'AppMenus%.press%(500,"3%.4%.1","Mail"%)') == 1, "pressed by path and title")
  eq(W.items["app_menus.title.1"].props.popup.drawing, false, "closed")
end)

test("a submenu read with its menu opens at once", function()
  local W = load()
  titles(W)
  W.fire("noah_app_menu", { PID = "500", INDEX = "3",
    ROWS = FILE .. R .. table.concat({ "item", "Send a Copy by Mail Message", "1", "", "", "3.4.1", "3.4" }, F) })
  hover(W, "app_menus.title.1")
  local function row(label)
    for p = 1, 3 do
      for k = 1, 36 do
        local name = "app_menus.row." .. p .. "." .. k
        if W.items[name].props.position == "popup.app_menus.title.1" and W.drawing(name)
          and W.label(name):match("^" .. label) then return name end
      end
    end
  end
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "the submenu's rows wait")
  W.fire("mouse.clicked", nil, row("Share"))
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share | Send a Copy by Mail Message",
    "shown at once")
end)

test("the app's name opens the app's own menu", function()
  local W = load()
  titles(W)
  hover(W, "front_app")
  eq(W.items.front_app.props.popup.drawing, true, "popup")
  eq(shown(W, "front_app"), "About Notes | Quit Notes ⌘Q", "rows")
end)

test("on a narrow screen the titles that don't fit fold behind ⋯, which holds their menus", function()
  local W = load()
  titles(W, "1100")
  local t = {}
  for i = 1, 16 do
    if W.drawing("app_menus.title." .. i) then t[#t + 1] = W.label("app_menus.title." .. i) end
  end
  local last = #t
  eq(t[last], "⋯", "the last chip")
  assert(last < 7, "some fold: " .. table.concat(t, " "))
  hover(W, "app_menus.title." .. last)
  assert(shown(W, "app_menus.title." .. last):match("Help$"), shown(W, "app_menus.title." .. last))
end)

test("while private a popup opens only on a click", function()
  local W = load()
  titles(W)
  W.fire("noah_privacy", { ON = "1" })
  hover(W, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.drawing, nil, "no popup on hover")
  W.fire("mouse.clicked", nil, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.drawing, true, "a click opens it")
  W.fire("mouse.entered", nil, "app_menus.title.2")
  eq(W.items["app_menus.title.2"].props.popup.drawing, true, "and hands on, as the menu bar does")
end)

test("without Hammerspoon SketchyBar's own switch shows the name alone", function()
  local W = load()
  titles(W)
  W.fire("front_app_switched", { INFO = "Safari" })
  eq(W.label("front_app"), "Notes", "waits for Hammerspoon")
  W.advance(0.3)
  eq(W.label("front_app"), "Safari", "then the name")
  assert(not W.drawing("app_menus.title.1"), "and no titles")
  W.fire("front_app_switched", { INFO = "Mail" })
  W.fire("noah_app_menus", { APP = "Mail", PID = "7", TITLES = "2=Mail\t3=File" })
  W.advance(0.3)
  eq(W.label("app_menus.title.1"), "File", "Hammerspoon in time: its titles stay")
end)

test("an app seen before shows at once on SketchyBar's switch, with its titles as they were", function()
  local W = load()
  titles(W)
  W.fire("noah_app_menus", { APP = "Mail", PID = "7", TITLES = "2=Mail\t3=Mailbox" })
  eq(W.label("app_menus.title.1"), "Mailbox", "Mail in front")
  W.fire("front_app_switched", { INFO = "Notes" })
  eq(W.label("front_app"), "Notes", "the name at once")
  eq(W.label("app_menus.title.1"), "File", "with its titles")
  hover(W, "app_menus.title.1")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "and its menus as read before")
  W.fire("front_app_switched", { INFO = "Safari" })
  W.advance(0.3)
  eq(W.label("front_app"), "Safari", "an app never seen waits for Hammerspoon, then its name")
end)

test("another app coming to the front closes the open menu, even one with a title at the same place", function()
  local W = load()
  titles(W)
  W.fire("noah_app_menus", { APP = "Mail", PID = "7", TITLES = "2=Mail\t3=Mailbox\t4=Edit" })
  titles(W)
  hover(W, "app_menus.title.2")
  eq(W.items["app_menus.title.2"].props.popup.drawing, true, "Edit open")
  W.fire("noah_app_menus", { APP = "Mail", PID = "7", TITLES = "2=Mail\t3=Mailbox\t4=Edit" })
  eq(W.items["app_menus.title.2"].props.popup.drawing, false, "closed as Mail came to the front")
  titles(W)
  hover(W, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.drawing, true, "File open")
  W.fire("front_app_switched", { INFO = "Mail" })
  eq(W.items["app_menus.title.1"].props.popup.drawing, false, "closed on SketchyBar's own switch too")
end)

test("a row under the pointer lights in the lilac selection, as every popup's rows do", function()
  local W = load()
  local L = require("lilac")
  titles(W)
  hover(W, "app_menus.title.1")
  local row
  for p = 1, 3 do
    local item = W.items["app_menus.row." .. p .. ".1"]
    if item.props.position == "popup.app_menus.title.1" and W.drawing(item.name) then row = item end
  end
  assert(row, "File's first row")
  W.fire("mouse.entered", nil, row.name)
  local bg = row.props.background
  eq(bg.drawing, true, "lit")
  eq(bg.color, L.highlight_color, "the lilac selection")
  eq(bg.corner_radius, L.row.corner_radius, "the row radius")
  eq(bg.height, L.row.height, "the row height")
  eq(row.props.padding_left, L.join, "L.join in from the popup's side")
end)

test("a divider is a divider's height, not a row's: the cell is 9 and each row holds its 26", function()
  local W = load()
  local L = require("lilac")
  titles(W)
  hover(W, "app_menus.title.1")
  eq(W.items["app_menus.title.1"].props.popup.height, 9, "the popup's cell")
  local divider, row
  for p = 1, 3 do
    for k = 1, 36 do
      local item = W.items["app_menus.row." .. p .. "." .. k]
      if item.props.position == "popup.app_menus.title.1" and W.drawing(item.name) then
        if item.props.background.height == 1 then divider = divider or item else row = row or item end
      end
    end
  end
  assert(divider and row, "File has both")
  eq(divider.props.label.drawing, false, "no text to make the divider taller")
  assert(type(divider.props.width) == "number" and divider.props.width > 0, "the divider spans the rows")
  eq(row.props.background.drawing, true, "a row's background holds its height")
  eq(row.props.background.height, L.row.height, "a row's height")
  eq(row.props.background.color, 0, "clear while the pointer is elsewhere")
  eq(row.props.width, "dynamic", "a row is as wide as its text")
end)

test("the rehearsal draws every pool's rows in the app name's popup off screen, then hides them", function()
  local W = S.load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG, BAR_REHEARSE = "1" } })
  W.fire("noah_privacy", { ON = "0" })
  titles(W)
  W.advance(2.1)
  local drawn = 0
  for p = 1, 3 do
    for k = 1, 36 do
      local item = W.items["app_menus.row." .. p .. "." .. k]
      if item.props.position == "popup.front_app" and W.drawing(item.name) then drawn = drawn + 1 end
    end
  end
  eq(drawn, 108, "every row in the app name's popup")
  eq(W.items.front_app.props.popup.drawing, true, "drawn")
  eq(W.items["app_menus.title.1"].props.popup.drawing, nil, "a title's popup isn't rehearsed")
  W.advance(0.5)
  eq(W.items.front_app.props.popup.drawing, false, "closed again")
  eq(shown(W, "front_app"), "", "its rows hidden")
  hover(W, "app_menus.title.1")
  eq(shown(W, "app_menus.title.1"), "New Window ⌘N | -- | Close Window ⇧⌘W | Share", "and a menu opens as ever")
end)

S.done()
