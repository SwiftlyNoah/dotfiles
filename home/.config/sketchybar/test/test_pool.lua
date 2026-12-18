-- The pool pill: it says only what the noah_pool event says, keeps teammates' names off the bar
-- while private, never runs claude-pool, and asks Noah's Pool again only while it is quiet.
local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
package.path = here .. "?.lua;" .. package.path
local S = require("stub")
local L = dofile(S.config .. "lilac.lua")
local E = dofile(here .. "fixtures/pool/events.lua")
local test, eq = S.test, S.eq

local function load()
  local W = S.load()
  W.fire("noah_privacy", { ON = "0" })
  return W
end

local function color(W, part) return W.items.pool.props[part].color end

local function rows(W)
  local out = {}
  for i = 1, 8 do
    local name = "pool.row." .. i
    if W.drawing(name) then out[#out + 1] = W.icon(name) .. ": " .. W.label(name) end
  end
  return table.concat(out, "\n")
end

local function asks(W)
  local n = 0
  for _, c in ipairs(W.commands) do
    if c.cmd:match("noahspool://pool") then n = n + 1 end
  end
  return n
end

test("my own lane: its 5-hour window in the status line's colors", function()
  local W = load()
  W.fire("noah_pool", E.mine)
  eq(W.label("pool"), "Mine · 37% of 5h", "label")
  eq(color(W, "label"), L.c("text"), "label color")
  eq(color(W, "icon"), L.c("foam"), "star color")
  eq(W.icon("pool"), L.glyph.star, "no dot without a limit")
  W.fire("noah_pool", E.winding)
  eq(color(W, "icon"), L.c("rose"), "star at 91%")
end)

test("a teammate's lane, by name only while nothing is private", function()
  local W = load()
  W.fire("noah_pool", E.moved)
  eq(W.label("pool"), "wren · 62% of 5h, 1 waiting", "label")
  eq(color(W, "label"), L.c("gold"), "moved is gold")
  eq(color(W, "icon"), L.c("gold"), "star at 62%")
  W.fire("noah_privacy", { ON = "1", WHY = "screen shared" })
  eq(W.label("pool"), "Teammate · 62% of 5h, 1 waiting", "label while private")
  W.fire("noah_privacy", { ON = "0" })
  eq(W.label("pool"), "wren · 62% of 5h, 1 waiting", "label once allowed again")
end)

test("moving, and a full lane that says when it has room again", function()
  local W = load()
  W.fire("noah_pool", E.switching)
  eq(W.label("pool"), "Moving…", "switching")
  eq(color(W, "label"), L.c("gold"), "switching color")
  W.fire("noah_pool", E.full)
  eq(W.label("pool"), "Mine · full until 3:30 PM", "full")
  eq(color(W, "label"), L.c("rose"), "full color")
  eq(color(W, "icon"), L.c("rose"), "full star")
  W.fire("noah_pool", { ACCOUNT = "otter", PCT = "100", MOVED = "0", STATE = "full", RESETS = "" })
  eq(W.label("pool"), "Mine · full", "full with no reset known")
  W.fire("noah_pool", E.dead)
  eq(W.label("pool"), "Mine · full", "a dead token")
  eq(color(W, "icon"), L.c("rose"), "a dead token's star")
  assert(rows(W):match("5h window: full\n"), rows(W))
end)

test("LIMITED, any lane's, leaves the star to my lane's fill; ALERTS count in gold as the pool's", function()
  local W = load()
  W.fire("noah_pool", E.limited)
  eq(W.icon("pool"), L.glyph.star, "no mark of another lane's limit on the star")
  eq(color(W, "icon"), L.c("foam"), "the star says how full my lane is, 48%")
  eq(W.label("pool"), "wren · 48% of 5h, 2 pool alerts", "label")
  eq(color(W, "label"), L.c("gold"), "alerts are gold")
  W.fire("noah_pool", E.mine)
  eq(W.label("pool"), "Mine · 37% of 5h", "no alerts")
  W.fire("noah_pool", { ACCOUNT = "otter", PCT = "37", MOVED = "0", STATE = "normal", ALERTS = "1", LIMITED = "0" })
  eq(W.label("pool"), "Mine · 37% of 5h, 1 pool alert", "one alert")
end)

test("fields an older Noah's Pool leaves out are unknown and show nothing", function()
  local W = load()
  W.fire("noah_pool", E.old)
  eq(W.label("pool"), "Mine · 37% of 5h", "label")
  eq(W.icon("pool"), L.glyph.star, "no dot")
  local popup = rows(W)
  assert(not popup:match("Alerts") and not popup:match("Limits"), popup)
  W.fire("noah_pool", E.unread)
  eq(W.label("pool"), "Mine · ?", "a lane not read yet")
  eq(color(W, "icon"), L.c("subtle"), "star not read yet")
  eq(color(W, "label"), L.c("subtle"), "label not read yet")
  assert(rows(W):match("5h window: Not read yet"), rows(W))
  W.fire("noah_pool", {})
  eq(W.label("pool"), "Mine · ?", "an empty event")
  eq(W.stderr, "", "stderr")
end)

test("the popup says the same event in words", function()
  local W = load()
  W.fire("noah_pool", E.moved)
  W.fire("mouse.entered", nil, "pool")
  W.advance(0.1)
  eq(W.items.pool.props.popup.drawing, true, "opens on hover")
  eq(rows(W), table.concat({
    "Lane: wren", "5h window: 62% used, resets 3:30 PM", "Sessions: 4 live, 1 waiting for me", "Alerts: None",
    "Limits: No lane in the pool is limited", ": Click for every lane",
  }, "\n"), "rows")
  W.fire("noah_pool", E.limited)
  assert(rows(W):match("Alerts: 2 alerts in Noah's Pool\nLimits: Some lane in the pool is limited, maybe not mine"),
    rows(W))
  eq(W.items["pool.row.5"].props.label.color, L.c("gold"), "a limit is gold in the popup")
  W.fire("noah_pool", E.winding)
  assert(rows(W):match("Now: Winding down"), rows(W))
end)

test("the popup has a row for everything at once: old, winding down, every field, and the hint", function()
  local W = load()
  W.fire("noah_pool", { ACCOUNT = "wren", PCT = "91", MOVED = "1", STATE = "winding_down", SESSIONS = "4",
    NEEDS = "2", RESETS = "1770755400", ALERTS = "3", LIMITED = "1" })
  W.advance(1200)
  W.fire("mouse.entered", nil, "pool")
  eq(rows(W), table.concat({
    "Last heard: 2:30 PM", "Lane: wren", "5h window: 91% used, resets 3:30 PM",
    "Now: Winding down: sessions leave after their turn", "Sessions: 4 live, 2 waiting for me",
    "Alerts: 3 alerts in Noah's Pool", "Limits: Some lane in the pool is limited, maybe not mine",
    ": Click for every lane",
  }, "\n"), "rows")
end)

test("private mode keeps every account name off the pill and its popup", function()
  local W = S.load()
  local F = require("fixture")
  local secrets = {}
  for _, s in ipairs(F.private) do secrets[#secrets + 1] = s end
  for _, s in ipairs(E.names) do secrets[#secrets + 1] = s end
  local function leaks()
    local found = {}
    for _, name in ipairs(W.order) do
      if name:match("^pool") then
        local text = W.label(name) .. " " .. W.icon(name)
        for _, s in ipairs(secrets) do
          if text:find(s, 1, true) then found[#found + 1] = name .. ": " .. s end
        end
      end
    end
    return table.concat(found, ", ")
  end
  W.fire("mouse.entered", nil, "pool")
  for _, e in ipairs({ E.mine, E.moved, E.switching, E.winding, E.full, E.limited, E.old, E.unread }) do
    W.fire("noah_pool", e)
    eq(leaks(), "", "names while private")
  end
  W.fire("noah_pool", E.moved)
  assert(rows(W):match("Lane: Teammate"), rows(W))
  W.fire("noah_privacy", { ON = "0" })
  assert(rows(W):match("Lane: wren"), rows(W))
  W.fire("noah_pool", E.mine)
  eq(W.label("pool"), "Mine · 37% of 5h", "my own lane, by no name even while nothing is private")
  eq(rows(W):match("otter"), nil, "nor in the popup")
end)

test("hovering runs nothing, a click opens Noah's Pool's panel, and claude-pool never runs", function()
  local W = load()
  W.fire("noah_pool", E.mine)
  local before = #W.commands
  W.fire("mouse.entered", nil, "pool")
  W.advance(0.1)
  W.fire("mouse.exited", nil, "pool")
  W.advance(1)
  eq(#W.commands, before, "commands on hover")
  eq(W.items.pool.props.popup.drawing, false, "closes on leave")
  W.fire("mouse.entered", nil, "pool")
  W.fire("mouse.clicked", nil, "pool")
  eq(#W.commands, before + 1, "commands on a click")
  eq(W.commands[#W.commands].cmd, "open -g 'noahspool://menu'", "the click")
  eq(W.items.pool.props.popup.drawing, false, "the popup makes way for the panel")
  W.advance(24 * 3600)
  W.fire("system_woke")
  for _, c in ipairs(W.commands) do
    assert(not c.cmd:match("claude%-pool"), "ran " .. c.cmd)
  end
end)

test("while Noah's Pool is quiet the bar asks every 5 minutes, then shows what it last said as old", function()
  local W = load()
  eq(asks(W), 1, "asks at load")
  eq(W.label("pool"), "…", "waiting")
  W.advance(299)
  eq(asks(W), 1, "no ask within 5 minutes")
  W.advance(1)
  eq(asks(W), 2, "asks after 5 minutes")
  eq(W.label("pool"), "…", "still waiting")
  W.advance(300)
  eq(W.label("pool"), "?", "no answer in 10 minutes")
  assert(rows(W):match("Noah's Pool hasn't answered"), rows(W))
  W.advance(3000)
  eq(asks(W), 13, "every 5 minutes for an hour of silence")

  W.fire("noah_pool", E.mine)
  eq(W.label("pool"), "Mine · 37% of 5h", "the answer")
  W.advance(599)
  eq(color(W, "label"), L.c("text"), "fresh for 10 minutes")
  W.advance(301)
  eq(color(W, "label"), L.c("subtle"), "old after 10 minutes without an answer")
  eq(color(W, "icon"), L.c("subtle"), "old star")
  assert(rows(W):match("^Last heard: 3:30 PM"), rows(W))
end)

test("an app that answers is asked at most once in 5 minutes, and one that talks is never asked", function()
  local W = load()
  local start = asks(W)
  for _ = 1, 12 do
    W.advance(300)
    W.fire("noah_pool", E.mine) -- the answer to any ask, at once
    eq(color(W, "label"), L.c("text"), "never old")
  end
  assert(asks(W) - start <= 12, "asks in an hour: " .. (asks(W) - start))
  start = asks(W)
  for _ = 1, 60 do
    W.advance(60)
    W.fire("noah_pool", E.moved)
  end
  eq(asks(W) - start, 0, "asks while events keep coming")
  W.fire("system_woke")
  eq(asks(W) - start, 0, "a wake right after an event")
  W.advance(400)
  W.fire("system_woke")
  assert(asks(W) - start >= 1, "a wake after a quiet stretch asks")
end)

S.done()
