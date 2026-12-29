-- The bar across displays, and the room in its middle.
--
-- Roles. Every display has the moon, its own Spaces, the clock and Controls. The main display
-- carries the day: the now pill in the middle, the people, Awake and the clipboard. The second
-- display carries the machines: the pool, the Studio and the alerts. So each bar has room for
-- what it says, and the now pill gets the main bar's middle to itself. The front app and its
-- menus ride on the display with the focused window (SketchyBar's "active"), as macOS's own menu
-- bar does, so they sit over what they act on. With one display every role is that display. Popups open on the display under the pointer (the SketchyBar patch
-- sketchybar-popup-follows-pointer), so a pill on either bar opens its popup where it is.
--
-- Room. The now pill sits in the middle of the main bar, between the app's menus on the left and
-- the status pills on the right. Its title gets whatever room the nearer of the two leaves: the
-- pill measures itself and the pills around it after they draw (M.center), so a long title is cut
-- to fit instead of running under the pool's pill on a 1920 point display, and runs long on a
-- wide one. On a snug bar (one display under 1440p, M.snug) the pills say less and the now pill
-- sits on the right instead (items/now.lua), and the bar restarts when that changes.
local M = {}

-- Each item's role, by its name's first word. Popup rows follow their pill, so have none.
local MAIN = { now = true, users = true, awake = true, clipboard = true }
local SECOND = { pool = true, studio = true, alerts = true }
local ACTIVE = { front_app = true, app_menus = true }
M.left, M.right = {}, {} -- the main bar's pills on either side, by name, for the measures

function M.role(name)
  local word = name:match("^[^.]+")
  if MAIN[word] then return 1 end
  if SECOND[word] then return M.second end
  if ACTIVE[word] then return "active" end
  return nil
end

-- The main display's frame in points ({x, w}), from SketchyBar's own list (arrangement 1 is the
-- main display). A laptop's width when it can't be read.
M.main = { x = 0, w = 1512 }
M.second = 1 -- the second display's arrangement id, or the main's when it's alone
-- Returns whether the displays read differently from the last read.
function M.read()
  local before = M.main.x .. " " .. M.main.w .. " " .. M.second .. " " .. tostring(M.snug)
  local ok, list = pcall(sbar.query, "displays")
  local known = false
  M.second = 1
  if ok and type(list) == "table" then
    for _, d in ipairs(list) do
      if tonumber(d["arrangement-id"]) == 2 then M.second = 2 end
      if tonumber(d["arrangement-id"]) == 1 and type(d.frame) == "table" and tonumber(d.frame.w) then
        M.main, known = { x = tonumber(d.frame.x) or 0, w = tonumber(d.frame.w) }, true
      end
    end
  end
  M.width = M.main.w
  -- The pool sharing a display narrower than 1440p with the now pill, without a notch, is short
  -- of room: it says less. (A notch puts the middle beside it instead, where the pills always
  -- fit; on a second display the pool has a bar's right side to itself; unknown, as it was.)
  M.snug = known and M.second == 1 and not require("util").notch and M.width < 2400
  M.known = known
  return before ~= M.main.x .. " " .. M.main.w .. " " .. M.second .. " " .. tostring(M.snug)
end

-- Gives every item its display. Called once every item exists, and again when displays change.
function M.assign(names)
  for _, name in ipairs(names) do
    local role = M.role(name)
    if role then sbar.set(name, { display = role }) end
  end
end

-- An item's frame on the main display ({x, w}), or nil when it doesn't draw there.
local function frame(name)
  local ok, q = pcall(sbar.query, name)
  if not ok or type(q) ~= "table" or type(q.bounding_rects) ~= "table" then return nil end
  if q.geometry and q.geometry.drawing == "off" then return nil end
  local r = q.bounding_rects["display-1"]
  if type(r) ~= "table" or type(r.origin) ~= "table" or type(r.size) ~= "table" then return nil end
  local w = tonumber(r.size[1]) or 0
  if w <= 1 then return nil end
  return { x = tonumber(r.origin[1]) or 0, w = w }
end

-- The room the now pill can take, in points. In the middle: twice the distance from the bar's
-- middle to the nearer of the two sides' pills, less a gap either side. On a snug bar, where it
-- is the right side's innermost pill: all the way from the left side's pills to the right
-- side's others, less a gap either side. nil when nothing could be measured.
function M.center()
  local mid = M.main.x + M.main.w / 2
  local left, right = M.main.x, M.main.x + M.main.w
  local seen = false
  for _, name in ipairs(M.left) do
    local f = frame(name)
    if f then left, seen = math.max(left, f.x + f.w), true end
  end
  for _, name in ipairs(M.right) do
    local f = frame(name)
    if f then right, seen = math.min(right, f.x), true end
  end
  if not seen then return nil end
  local L = require("lilac")
  if M.snug then return math.max(0, right - left - 2 * L.gap) end
  return 2 * math.max(0, math.min(mid - left, right - mid) - L.gap)
end

-- What a pill's own frame is now on the main display (for the middle to measure itself).
M.frame = frame

-- Tells the middle that a side pill changed width, so it fits itself again.
function M.changed()
  sbar.trigger("bar_room")
end

sbar.add("event", "bar_room")
M.read()
return M
