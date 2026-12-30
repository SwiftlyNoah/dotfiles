-- The Claude pool, as Noah's Pool tells it: the lane this Mac's sessions are in ("Mine", or in
-- gold the teammate's account they moved to) and how full that lane's 5-hour window is, with the
-- star in the status line's colors (foam, then gold, then rose as it fills). Sessions waiting for
-- me at a dialog and the pool's own alerts follow as counts ("pool alerts", so they never pass
-- for noah-os's alerts pill beside it). Hover for the details, among them whether any lane in the
-- pool is limited, whoever's it is; click for Noah's Pool's own panel with every lane. While
-- private, a teammate's lane is only "Teammate".
--
-- One source: the `noah_pool` event (claude-pool docs/menubar.md, "A bar in place of the menu
-- bar"), which the app sends when a value changes and again whenever the bar asks with
-- noahspool://pool. The app can go quiet for hours when nothing changes, so after 5 minutes
-- without an event the bar asks, and what it last said turns quieter once 10 minutes pass with no
-- answer, so old numbers never pass for fresh. Nothing here runs claude-pool: its `room --json`
-- takes 4 seconds and counts the lanes differently from the app.
local L = require("lilac")
local U = require("util")
local M = require("menus")
local P = require("items.privacy")
local R = require("room")

local ASK = 300 -- seconds without an event before the bar asks for one
local STALE = 600 -- seconds without one before what the pill says is old
-- The most the popup says: last heard, lane, window, now, sessions, alerts, limits, the hint.
local ROWS = 8

sbar.add("event", "noah_pool")

local pool = sbar.add("item", "pool", L.pill_item({
  position = "right",
  update_freq = ASK,
  updates = true,
  icon = { string = L.glyph.star, color = L.c("subtle") },
  label = { string = "…", color = L.c("subtle") },
  popup = { align = "right" },
}))

local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "pool.row." .. i, {
    position = "popup." .. pool.name,
    drawing = false,
    icon = { font = L.fonts.key, color = L.c("subtle"), width = 100, padding_left = L.row.inset },
    label = { font = L.fonts.row, padding_right = L.row.trail },
    background = { height = L.row.height - 2 },
  })
end

-- The event's fields. Empty or missing means unknown: an older Noah's Pool sends fewer.
local function read(env)
  local function num(k) return tonumber(env[k] or "") end
  return {
    account = env.ACCOUNT or "",
    pct = num("PCT"),
    moved = env.MOVED == "1",
    state = env.STATE or "",
    sessions = num("SESSIONS"),
    needs = num("NEEDS") or 0,
    resets = num("RESETS"),
    alerts = num("ALERTS"),
    limited = ({ ["1"] = true, ["0"] = false })[env.LIMITED],
  }
end

local ev, heard, born = nil, nil, os.time()
local shown -- the pill's text now, so a change of width tells the middle (room.lua)

local function fill(pct)
  if pct >= 85 then return "rose" elseif pct >= 60 then return "gold" end
  return "foam"
end

local function count(n, what) return n .. " " .. what .. (n == 1 and "" or "s") end

local function lane(e)
  if not e.moved then return "Mine" end
  return P.text(e.account ~= "" and e.account or "Teammate", "Teammate")
end

-- On a narrow display (room.lua's snug) the pill says less: no "of 5h", and the lane only when
-- it isn't mine. The popup still says it all.
local function room(e)
  if e.state == "full" then return e.resets and ("full until " .. U.clock(e.resets)) or "full" end
  return e.pct and (e.pct .. (R.snug and "%" or "% of 5h")) or "?"
end

local function pill(stale)
  if not ev then
    pool:set({ icon = { color = L.c("subtle") }, label = { string = stale and "?" or "…", color = L.c("subtle") } })
    return
  end
  local text = ev.state == "switching" and "Moving…"
    or ((R.snug and not ev.moved) and room(ev) or (lane(ev) .. " · " .. room(ev)))
  local alerts = ev.alerts or 0
  local also = R.snug and L.sep or ", "
  if ev.needs > 0 then text = text .. also .. ev.needs .. " waiting" end
  if alerts > 0 then text = text .. also .. count(alerts, R.snug and "alert" or "pool alert") end
  local full = ev.state == "full"
  local unread = not ev.pct and not full and ev.state ~= "switching"
  local color = (stale or unread) and "subtle" or full and "rose"
    or (ev.moved or ev.state == "switching" or ev.needs > 0 or alerts > 0) and "gold" or "text"
  local star = stale and "subtle" or full and "rose" or ev.state == "switching" and "gold"
    or ev.pct and fill(ev.pct) or "subtle"
  local was = shown
  shown = text
  pool:set({ icon = { color = L.c(star) }, label = { string = text, color = L.c(color) } })
  if was ~= text then R.changed() end
end

-- The popup: the same event in words, so it can never disagree with the pill.
local function details(stale)
  local list = {}
  local function row(key, value, color) list[#list + 1] = { key, value, color or "text" } end
  if not ev then
    row("Pool", stale and "Noah's Pool hasn't answered" or "Waiting for Noah's Pool", "gold")
  else
    if stale then row("Last heard", U.clock(heard), "gold") end
    row("Lane", lane(ev))
    local window = ev.pct and (ev.pct .. "% used" .. (ev.resets and (", resets " .. U.clock(ev.resets)) or ""))
    row("5h window", ev.state == "full" and room(ev) or window or "Not read yet")
    if ev.state == "switching" then row("Now", "Sessions are moving lanes", "gold") end
    if ev.state == "winding_down" then row("Now", "Winding down: sessions leave after their turn", "gold") end
    if ev.sessions then
      row("Sessions", ev.sessions .. " live" .. (ev.needs > 0 and (", " .. ev.needs .. " waiting for me") or ""))
    end
    if ev.alerts then row("Alerts", ev.alerts == 0 and "None" or count(ev.alerts, "alert") .. " in Noah's Pool") end
    if ev.limited ~= nil then
      row("Limits", ev.limited and "Some lane in the pool is limited, maybe not mine" or "No lane in the pool is limited",
        ev.limited and "gold" or nil)
    end
  end
  row("", "Click for every lane", "muted")
  for i = 1, ROWS do
    local r = list[i]
    rows[i]:set(r and { drawing = true, icon = { string = r[1] }, label = { string = r[2], color = L.c(r[3]) } }
      or { drawing = false })
  end
end

local function render()
  local stale = os.time() - (heard or born) >= STALE
  pill(stale)
  details(stale)
end

pool:subscribe("noah_pool", function(env)
  ev, heard = read(env), os.time()
  render()
end)

local function ask() sbar.exec(U.open("noahspool://pool")) end

-- The backstop: one `open` every 5 minutes, only while the app is quiet.
pool:subscribe({ "routine", "system_woke" }, function()
  if os.time() - (heard or born) >= ASK then ask() end
  render()
end)

-- A click opens Noah's Pool's panel at the pointer, in place of this popup.
local lit = L.interactive(pool, { pool })
U.hover(pool, { pool }, {
  on_open = function()
    lit.open(true)
    render()
  end,
  on_close = function() lit.open(false) end,
})
pool:subscribe("mouse.clicked", function()
  M.close()
  sbar.exec(U.open("noahspool://menu"))
end)

P.watch(render)
ask()
