-- The bar across displays (room.lua): each item on the display its role names, the pool saying
-- less only where it shares a narrow bar with the now pill, and the middle's room measured from
-- the pills either side.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local function display(id, x, w)
  return { ["arrangement-id"] = id, frame = { x = x, y = 0, w = w, h = 1080 } }
end
local TWO = { display(1, 0, 1920), display(2, 1920, 1920) }

test("two displays: the day on the main one, the machines on the other, the menus with focus", function()
  local W = S.load({ displays = TWO })
  for _, name in ipairs({ "now", "now.when", "now.pill", "users", "awake", "clipboard" }) do
    eq(W.items[name].props.display, 1, name)
  end
  for _, name in ipairs({ "pool", "studio", "studio.cpu", "alerts" }) do
    eq(W.items[name].props.display, 2, name)
  end
  eq(W.items.front_app.props.display, "active", "front app")
  for _, name in ipairs({ "moon", "clock", "controls", "edge.band" }) do
    eq(W.items[name].props.display, nil, name .. " is on every display")
  end
  eq(W.order[#W.order], "edge.band", "the band still comes last")
end)

test("one display, or none listed (a locked screen): every role on the main display", function()
  local W = S.load({ displays = { display(1, 0, 1512) } })
  eq(W.items.pool.props.display, 1, "pool, one display")
  W = S.load({})
  eq(W.items.pool.props.display, 1, "pool, no list")
end)

test("the roles look again until the displays are listed, then move the machines across", function()
  local W = S.load({})
  eq(W.items.pool.props.display, 1, "pool before")
  W.displays = TWO
  W.fire("routine", nil, "room.roles")
  eq(W.items.pool.props.display, 2, "pool after")
end)

test("the pool says less only beside the now pill on a narrow display", function()
  local R
  S.load({ displays = { display(1, 0, 1920) } })
  R = require("room")
  eq(R.snug, true, "one 1920 display")
  S.load({ displays = TWO })
  R = require("room")
  eq(R.snug, false, "two displays: the pool has its own bar")
  S.load({ displays = { display(1, 0, 3440) } })
  R = require("room")
  eq(R.snug, false, "one wide display")
end)

test("the middle's room: twice the way from the middle to the nearer side, less a gap each side", function()
  local W = S.load({ displays = TWO })
  local R = require("room")
  local function at(x, w) return { ["display-1"] = { origin = { x, 0 }, size = { w, 40 } } } end
  W.frames.moon = at(16, 34)
  W.frames.users = at(1300, 34)
  -- Left pills end at 50, right ones start at 1300: the right is nearer the middle (960).
  eq(R.center(), 2 * (1300 - 960 - 8), "room")
  -- Nothing measured: unknown, so the title stays as it is.
  W.frames = {}
  eq(R.center(), nil, "no frames")
end)

test("one 1920 display: the now pill is the right side's innermost, in reading order, and says it all", function()
  local W = S.load({ displays = { display(1, 0, 1920) } })
  eq(W.items.now.props.position, "right", "now on the right")
  local rights = {}
  for _, name in ipairs(W.order) do
    local item = W.items[name]
    if item.kind ~= "bracket" and tostring(item.props.position) == "right" then rights[#rights + 1] = name end
  end
  -- Right items run from the edge inward: the pill's parts come last, its title innermost, then
  -- the spacer every right bracket keeps on its inner side.
  eq(table.concat({ rights[#rights - 4], rights[#rights - 3], rights[#rights - 2], rights[#rights - 1], rights[#rights] }, " "),
    "now.concern now.exam now.when now now.pill.gap", "the pill's parts, edge inward")
  assert(not W.label("clock.seconds"):match(":%d%d"), "no seconds on a snug bar: " .. W.label("clock.seconds"))
  -- Two displays: in the middle again, with its seconds.
  W = S.load({ displays = TWO })
  eq(W.items.now.props.position, "center", "now in the middle")
  assert(W.label("clock.seconds"):match("^:%d%d"), "seconds back")
end)

test("on a snug bar the now pill's room runs from the left side's pills to the right side's", function()
  local W = S.load({ displays = { display(1, 0, 1920) } })
  local R = require("room")
  local function at(x, w) return { ["display-1"] = { origin = { x, 0 }, size = { w, 40 } } } end
  W.frames.app_menus = nil
  W.frames.moon = at(16, 34)
  W.frames.pool = at(1200, 100)
  eq(R.center(), 1200 - 50 - 2 * 8, "room")
end)

S.done()
