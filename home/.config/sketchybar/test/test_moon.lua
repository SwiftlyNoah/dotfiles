-- The moon's menu, drawn from an invented menu.json the way Noah's Mac writes it: opening it asks
-- Noah's Mac to freshen it, a scene shows both its colors and keeps its dot when checked, one
-- group opens at a time at each level, a missing menu.json is said in words, and with BAR_TEST=1
-- no row's click reaches outside the bar.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local MENU = [[{"rows": [
  {"kind": "section", "text": "Room · Evening · 70.5°F"},
  {"kind": "info", "text": "Automations on · at the desk"},
  {"kind": "item", "text": "Focus", "hotkey": "⌃⌥F", "link": "noahsmac://room?do=scene:focus"},
  {"kind": "group", "text": "More scenes", "id": "room.1"},
  {"kind": "item", "text": "Evening", "checked": true, "dots": ["#f6c177"], "link": "noahsmac://room?do=scene:evening", "group": "room.1"},
  {"kind": "separator", "group": "room.1"},
  {"kind": "item", "text": "Lilac Moon", "dots": ["#c4a7e7", "#ea9a97"], "link": "noahsmac://room?do=scene:lilac-moon", "group": "room.1"},
  {"kind": "item", "text": "Room off", "subtitle": "Automations stay on", "link": "noahsmac://room?do=off"},
  {"kind": "group", "text": "Wake-up time", "subtitle": "8:00 am from the sleep schedule", "id": "room.2"},
  {"kind": "item", "text": "Use sleep schedule", "checked": true, "link": "noahsmac://room?do=wake-time:auto", "group": "room.2"},
  {"kind": "group", "text": "Every morning", "id": "room.3", "group": "room.2"},
  {"kind": "item", "text": "7:45 am", "link": "noahsmac://room?do=wake-time:07:45", "group": "room.3"},
  {"kind": "group", "text": "Tomorrow only", "id": "room.4", "group": "room.2"},
  {"kind": "item", "text": "8:15 am", "link": "noahsmac://room?do=wake-time:08:15:tomorrow", "group": "room.4"},
  {"kind": "item", "text": "Open room page", "enabled": false, "link": "noahsmac://room?do=open-page"},
  {"kind": "section", "text": "Portal"},
  {"kind": "item", "text": "Copy link", "link": "noahsmac://copy-link"},
  {"kind": "section", "text": "Wallpaper"},
  {"kind": "group", "text": "Hold one time of day", "id": "wallpaper"},
  {"kind": "item", "text": "Dawn", "subtitle": "6:00 am", "link": "noahsmac://wallpaper?frame=0", "group": "wallpaper"}
]}]]
-- Every link a click may open: the enabled rows'.
local LINKS = {
  "noahsmac://room?do=scene:focus", "noahsmac://room?do=scene:evening", "noahsmac://room?do=scene:lilac-moon",
  "noahsmac://room?do=off", "noahsmac://room?do=wake-time:auto", "noahsmac://room?do=wake-time:07:45",
  "noahsmac://room?do=wake-time:08:15:tomorrow", "noahsmac://copy-link",
  "noahsmac://wallpaper?frame=0",
}
local CLOSED, OPEN, CHECK, DOT = "\u{F0142}", "\u{F0140}", "\u{F012C}", "\u{F09DE}"

-- Written before S.load stands in for the shell.
local dir = S.home .. "/Library/Application Support/Noah's Mac"
assert(os.execute('mkdir -p "' .. dir .. '"'))
local file = assert(io.open(dir .. "/menu.json", "w"))
file:write(MENU)
file:close()

local LOG = S.home .. "/side-effects.log"
local function load(rules)
  return S.load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG }, rules = rules })
end

-- The menu's rows on show, in order, by label.
local function rows(W)
  local list = {}
  for _, name in ipairs(W.order) do
    if name:match("^moon%.row%.") and W.drawing(name) then list[#list + 1] = { name = name, label = W.label(name), icon = W.icon(name) } end
  end
  table.sort(list, function(a, b) return tonumber(a.name:match("%d+$")) < tonumber(b.name:match("%d+$")) end)
  return list
end

local function row(W, label)
  for _, r in ipairs(rows(W)) do
    if r.label:find(label, 1, true) == 1 then return r.name end
  end
  error("no row " .. label)
end

local function click(W, name) W.fire("mouse.clicked", nil, name) end

local function labels(W)
  local out = {}
  for _, r in ipairs(rows(W)) do out[#out + 1] = r.label end
  return table.concat(out, " | ")
end

local function popup(W) return W.items.moon.props.popup.drawing end

-- What a command written to the side-effect log would have run, or nil for one that wasn't.
local function logged(cmd)
  local inner = cmd:match("^printf '%%s\\n' '(.*)' >> '" .. LOG:gsub("%p", "%%%0") .. "'$")
  return inner and (inner:gsub([['"'"']], "'"))
end

test("a click opens the menu from menu.json and asks Noah's Mac to freshen it", function()
  local W = load()
  click(W, "moon")
  eq(popup(W), true, "popup")
  -- A hotkey sits in a column after the longest name, as a menu's shortcuts do.
  local focus = "Focus" .. string.rep(" ", utf8.len("Wake-up time · 8:00 am from the sleep schedule") - 5 + 4) .. "⌃⌥F"
  eq(labels(W), table.concat({ "Room · Evening · 70.5°F", "Automations on · at the desk", focus, "More scenes",
    "Room off · Automations stay on", "Wake-up time · 8:00 am from the sleep schedule", "Open room page", "Portal",
    "Copy link", "Wallpaper", "Hold one time of day" }, " | "), "rows")
  -- Every row as wide as the widest, so each highlight spans the popup.
  local widths = {}
  for _, name in ipairs(W.order) do
    local item = W.items[name]
    if name:match("^moon%.row%.") and W.drawing(name) and item.props.icon.drawing ~= false then
      widths[item.props.icon.width + item.props.label.width] = true
    end
  end
  eq(select("#", table.unpack((function() local t = {} for w in pairs(widths) do t[#t + 1] = w end return t end)())), 1,
    "one row width")
  local asked = false
  for _, c in ipairs(W.commands) do asked = asked or logged(c.cmd) == "open -g 'noahsmac://menu'" end
  assert(asked, "noahsmac://menu wasn't asked for")
  local reads = #W.commands
  W.fire("noah_menu")
  assert(#W.commands > reads, "noah_menu while open reads the menu again")
  click(W, "moon")
  eq(popup(W), false, "a second click closes it")
end)

test("a divider is a divider's height, not a row's: the cell is 9 and each row holds its own", function()
  local W = load()
  click(W, "moon")
  click(W, row(W, "More scenes"))
  eq(W.items.moon.props.popup.height, 9, "the popup's cell")
  local divider, plain
  for _, name in ipairs(W.order) do
    local item = W.items[name]
    if name:match("^moon%.row%.") and W.drawing(name) then
      if item.props.background.height == 1 then divider = divider or item else plain = plain or item end
    end
  end
  assert(divider and plain, "the menu has both")
  eq(divider.props.label.drawing, false, "no text to make the divider taller")
  assert(type(divider.props.width) == "number" and divider.props.width > 0, "the line spans the rows")
  eq(plain.props.background.drawing, true, "a row's background holds its height")
  eq(plain.props.background.color, 0, "clear while the pointer is elsewhere")
end)

test("a scene keeps its dot when checked, and a two-color scene shows both", function()
  local W = load()
  local L = package.loaded.lilac
  click(W, "moon")
  click(W, row(W, "More scenes"))
  local evening = W.items[row(W, "Evening")].props
  eq(evening.icon.string, DOT, "checked scene's icon")
  eq(evening.icon.color, L.hex("#f6c177"), "its color")
  eq(evening.label.string, "Evening  " .. CHECK, "its check, after the name")
  eq(evening.label.color, L.c("bright"), "checked label")
  local lilac = W.items[row(W, "Lilac Moon")].props
  eq(lilac.icon.color, L.hex("#c4a7e7"), "first color")
  eq(lilac.icon.shadow.color, L.hex("#ea9a97"), "second color")
  eq(lilac.icon.shadow.drawing, true, "second dot drawn")
  eq(lilac.icon.shadow.distance < 4.3, true, "the second dot overlaps the first, peeking out")
  eq(W.icon(row(W, "Room off")), "", "no dot for a row without one")
end)

test("one group opens at a time at each level, as submenus do", function()
  local W = load()
  click(W, "moon")
  click(W, row(W, "More scenes"))
  eq(W.icon(row(W, "More scenes")), OPEN, "More scenes open")
  click(W, row(W, "Wake-up time"))
  assert(not labels(W):find("Lilac Moon", 1, true), "More scenes closed when Wake-up time opened: " .. labels(W))
  eq(W.icon(row(W, "More scenes")), CLOSED, "More scenes closed")
  click(W, row(W, "Every morning"))
  assert(labels(W):find("7:45 am", 1, true), "Every morning open: " .. labels(W))
  click(W, row(W, "Tomorrow only"))
  assert(labels(W):find("8:15 am", 1, true) and not labels(W):find("7:45 am", 1, true), "only Tomorrow only open: " .. labels(W))
  eq(W.icon(row(W, "Wake-up time")), OPEN, "the parent stays open")
  click(W, row(W, "Wake-up time"))
  assert(not labels(W):find("Every morning", 1, true), "a second click closes it: " .. labels(W))
end)

test("with no menu.json the menu says Noah's Mac hasn't written it, and the next click closes it", function()
  local W = load({ { "menu%.json", "", 1 } })
  click(W, "moon")
  eq(popup(W), true, "popup")
  eq(labels(W), "Noah's Mac hasn't written its menu", "rows")
  click(W, "moon")
  eq(popup(W), false, "closed")
end)

test("a menu.json that doesn't read says so, rather than that Noah's Mac isn't there", function()
  local W = load({ { "menu%.json", "X\n" } })
  click(W, "moon")
  eq(labels(W), "Can't read Noah's Mac's menu", "rows")
end)

test("with BAR_TEST=1 every row's click is logged and nothing runs for real", function()
  local W = load()
  click(W, "moon")
  local done = {}
  local function sweep()
    for _, r in ipairs(rows(W)) do
      -- By label: a slot shows another row once a group opens.
      if not done[r.label] and W.drawing(r.name) then
        done[r.label] = true
        click(W, r.name)
        if r.icon == CLOSED then sweep() end
      end
    end
  end
  sweep()
  local opened = {}
  for _, c in ipairs(W.commands) do
    local inner = logged(c.cmd)
    if inner then
      local link = inner:match("^open %-g '(noahsmac://[^']*)'$")
      if link then opened[link] = true end
    else
      for part in c.cmd:gmatch("[^;|&]+") do
        local word = part:match("^%s*(%S+)") or ""
        assert(word ~= "open" and not word:match("/hs$") and not word:match("^sketchybar"),
          "ran for real (" .. c.via .. "): " .. c.cmd)
      end
    end
  end
  for _, link in ipairs(LINKS) do assert(opened[link], "not opened: " .. link) end
  assert(not opened["noahsmac://room?do=open-page"], "a disabled row opened its link")
end)

test("a row's own hover and the popup's both run: the moon's and the users' popups stay open under the pointer", function()
  -- SbarLua keeps one function per item and event (the stub too); api.lua makes them add up.
  local W = S.load()
  for _, menu in ipairs({ { "moon", "moon.row.3" }, { "users", "users.row.1" } }) do
    local pill, row = menu[1], menu[2]
    W.fire("mouse.entered", nil, pill)
    W.advance(0.1)
    eq(W.items[pill].props.popup.drawing, true, pill .. " on hover")
    W.fire("mouse.exited", nil, pill)
    W.fire("mouse.entered.global", nil, pill)
    W.fire("mouse.entered", nil, row)
    W.advance(1)
    eq(W.items[pill].props.popup.drawing, true, pill .. " kept open with the pointer in it")
    W.fire("mouse.exited", nil, row)
    W.fire("mouse.exited.global", nil, pill)
    W.advance(1)
    eq(W.items[pill].props.popup.drawing, false, pill .. " closed once the pointer left")
  end
  -- And the row's own hover still highlights it: the first row of the moon's that does something.
  W.fire("mouse.entered", nil, "moon")
  W.advance(0.1)
  local lit
  for k = 1, 32 do
    local row = "moon.row." .. k
    W.fire("mouse.entered", nil, row)
    local bg = W.items[row].props.background or {}
    if bg.drawing == true and bg.color ~= 0 and bg.height ~= 1 then lit = row break end
    W.fire("mouse.exited", nil, row)
  end
  assert(lit, "no moon row lit under the pointer")
  eq(W.items.moon.props.popup.drawing, true, "and the moon's still open")
end)

test("a long note wraps to the width the rows that act need, so hotkeys sit near short names", function()
  local function tsv(...) return table.concat({ ... }, "\t") end
  local NOTE = "The bridge's clock is 24696389 min off, so the wake ramp is held."
  local W = load({ { "menu%.json", table.concat({
    tsv("section", "Room · Sleep", "", "false", "true", "", "", "", "", "", "", ""),
    tsv("info", NOTE, "", "false", "true", "", "", "", "", "", "", ""),
    tsv("item", "Watch", "", "false", "true", "noahsmac://room?do=scene:watch", "", "", "⌃⌥W", "", "", ""),
    tsv("item", "Room off", "Automations stay on", "false", "true", "noahsmac://room?do=off", "", "", "", "", "", ""),
  }, "\n") .. "\n" } })
  click(W, "moon")
  local list = rows(W)
  -- The widest row that acts is "Room off · Automations stay on" (30): Watch's hotkey follows it.
  eq(list[#list - 1].label, "Watch" .. string.rep(" ", 30 - 5 + 4) .. "⌃⌥W", "the hotkey near the names")
  local note = {}
  for i = 2, #list - 2 do note[#note + 1] = list[i].label end
  assert(#note >= 2, "the note didn't wrap: " .. labels(W))
  eq(table.concat(note, " "), NOTE, "the note, whole, across its rows")
  for _, line in ipairs(note) do assert(utf8.len(line) <= 34, "a note line wider than the rows: " .. line) end
end)

S.done()
