-- The user switcher, drawn from an invented users.json the way Noah's Mac writes it: opening asks
-- Noah's Mac for the list, this account is checked and the others marked when signed in, private
-- mode numbers the people, a click opens a row's link and closes the popup, and with BAR_TEST=1
-- nothing reaches outside the bar.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local USERS = [[{"rows": [
  {"kind": "section", "text": "Switch user"},
  {"kind": "item", "text": "Wren Marlow", "subtitle": "this account", "checked": true, "enabled": false},
  {"kind": "item", "text": "Juniper Kestrel", "subtitle": "signed in", "link": "noahsmac://switch-user?name=juniper"},
  {"kind": "item", "text": "Harbor Kiosk", "link": "noahsmac://switch-user?name=kiosk"},
  {"kind": "separator"},
  {"kind": "item", "text": "Login Window…", "link": "noahsmac://login-window"},
  {"kind": "item", "text": "Users & Groups Settings…", "link": "noahsmac://users-settings"}
]}]]
local NAMES = { "Wren", "Marlow", "Juniper", "Kestrel", "Harbor Kiosk" }

local dir = S.home .. "/Library/Application Support/Noah's Mac"
assert(os.execute('mkdir -p "' .. dir .. '"'))
local LOG = S.home .. "/side-effects.log"

local function write(text)
  local f = assert(io.open(dir .. "/users.json", "w"))
  f:write(text)
  f:close()
end

local function load(rules)
  return S.load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG }, rules = rules })
end

local function rows(W)
  local out = {}
  for i = 1, 10 do
    local name = "users.row." .. i
    if W.drawing(name) then out[#out + 1] = W.label(name) end
  end
  return table.concat(out, " | ")
end

local function logged(W, pattern)
  for _, c in ipairs(W.commands) do
    if c.cmd:match("^printf") and c.cmd:match(pattern) then return true end
  end
  return false
end

local function popup(W) return (W.items.users.props.popup or {}).drawing == true end

write(USERS)

test("hover opens the list Noah's Mac wrote and asks it for a fresh one", function()
  local W = load()
  W.fire("noah_privacy", { ON = "0" })
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  eq(popup(W), true, "open on hover")
  assert(logged(W, "noahsmac://users"), "Noah's Mac wasn't asked")
  eq(rows(W), "Switch user | Wren Marlow  ·  this account | Juniper Kestrel  ·  signed in | Harbor Kiosk |   | "
    .. "Login Window… | Users & Groups Settings…", "rows")
  local L = package.loaded.lilac
  eq(W.icon("users.row.2"), "\u{F012C}", "this account checked")
  eq(W.items["users.row.2"].props.label.color, L.c("bright"), "this account bright")
  eq(W.items["users.row.3"].props.icon.color, L.c("foam"), "signed in")
  eq(W.items["users.row.4"].props.icon.color, L.c("muted"), "not signed in")
end)

test("private mode numbers the people and keeps every name off the bar", function()
  local W = load()
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  local text = rows(W)
  for _, name in ipairs(NAMES) do assert(not text:find(name, 1, true), "a name while private: " .. text) end
  eq(text, "Switch user | This account | Account 2  ·  signed in | Account 3 |   | "
    .. "Login Window… | Users & Groups Settings…", "rows")
end)

test("a click opens the row's link and closes the popup; this account's row does nothing", function()
  local W = load()
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  W.fire("mouse.entered", nil, "users.row.2")
  W.fire("mouse.clicked", nil, "users.row.2")
  eq(popup(W), true, "this account's row closed it")
  assert(not logged(W, "switch%-user%?name=wren"), "this account's row did something")
  W.fire("mouse.clicked", nil, "users.row.3")
  assert(logged(W, "noahsmac://switch%-user%?name=juniper"), "the switch link")
  eq(popup(W), false, "closed after the switch")
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  W.fire("mouse.clicked", nil, "users.row.6")
  assert(logged(W, "noahsmac://login%-window"), "the login window")
  for _, c in ipairs(W.commands) do
    for part in c.cmd:gmatch("[^;|&]+") do
      local word = part:match("^%s*(%S+)") or ""
      assert(word ~= "open" and not word:match("^sketchybar"), "ran for real (" .. c.via .. "): " .. c.cmd)
    end
  end
end)

test("before Noah's Mac has written a list, the popup says it's asking, and its answer fills it", function()
  local W = load({ { "users%.json", "", 1 } })
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  eq(rows(W), "Asking Noah's Mac…", "before any answer")
  W = load()
  W.fire("noah_privacy", { ON = "0" })
  W.fire("noah_users")
  assert(rows(W):find("Juniper Kestrel", 1, true), rows(W))
end)

test("account pictures stand in for the glyph; while private only this account's shows", function()
  write([[{"rows": [
    {"kind": "section", "text": "Switch user"},
    {"kind": "item", "text": "Wren Marlow", "subtitle": "this account", "checked": true, "enabled": false, "image": "/cache/wren-1.png"},
    {"kind": "item", "text": "Juniper Kestrel", "subtitle": "signed in", "link": "noahsmac://switch-user?name=juniper", "image": "/cache/juniper-2.png"},
    {"kind": "item", "text": "Harbor Kiosk", "link": "noahsmac://switch-user?name=kiosk"}
  ]}]])
  S.forget()
  local W = load()
  local function picture(i)
    local bg = (W.items["users.row." .. i].props.icon or {}).background or {}
    return bg.drawing == true and bg.image and bg.image.string or nil
  end
  W.fire("noah_privacy", { ON = "0" })
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  eq(picture(2), "/cache/wren-1.png", "this account's picture")
  eq(W.label("users.row.2"), "Wren Marlow  ·  this account  \u{F012C}", "its check after the name")
  eq(picture(3), "/cache/juniper-2.png", "another's picture")
  eq(W.icon("users.row.3"), "", "no glyph over the picture")
  eq(picture(4), nil, "no picture, the glyph")
  eq(W.icon("users.row.4"), "\u{F0004}", "the person glyph")
  W.fire("noah_privacy", { ON = "1" })
  eq(picture(2), "/cache/wren-1.png", "this account's picture while private")
  eq(picture(3), nil, "another's picture while private")
  eq(W.icon("users.row.3"), "\u{F0004}", "the glyph in its place")
  write(USERS)
  S.forget()
end)

S.done()
