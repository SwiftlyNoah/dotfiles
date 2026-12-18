-- Awake: Amphetamine, in Lilac Moon. A moon on the bar that is lit while a session keeps the Mac
-- awake and wanes as a timed one runs out (full, gibbous, half, crescent), and is new (dark) while
-- the Mac may sleep. Hover for the state, the time left, and the choices: indefinitely, 1 hour,
-- 2 hours, until the next round time, and ending the session. A click pins it (menus.lua).
--
-- Two ways to read Amphetamine, so it costs next to nothing while nobody looks:
--   assertions  `pmset -g assertions` for this account's Amphetamine (not another user's): a
--               session holds PreventUserIdleSystemSleep. No permission needed, about 20 ms, every
--               5 minutes and on wake, and when a timed session should have ended.
--   AppleScript Amphetamine's dictionary (sdef): whether a session runs, its seconds left (0 when
--               it has no end, -3 with none), whether the display may sleep, whether a Trigger
--               started it. It answers in about 90 ms but needs macOS's Automation consent
--               ("sketchybar" may control "Amphetamine"), which macOS asks for the first time it is
--               used: so the bar uses it only once the popup opens or a choice is clicked, never
--               in the background until it has worked once. Denied, the popup says where to allow it.
-- Between reads the moon wanes by the clock: one timer to its next phase, none while it's off.
-- Amphetamine's own menu bar icon is hidden (home.nix, menubar-hidden).
local L = require("lilac")
local U = require("util")
local M = require("menus")

local A = {}

local G = {
  full = "\u{F0F62}", -- moon-full: kept awake, no end
  gibbous = "\u{F0F66}", -- moon-waning-gibbous
  half = "\u{F0F63}", -- moon-last-quarter
  crescent = "\u{F0F65}", -- moon-waning-crescent
  new = "\u{F0F64}", -- moon-new: the Mac may sleep
  check = "\u{F012C}",
  infinity = "\u{F06E4}",
  timer = "\u{F13AB}", -- timer-outline
  clock = "\u{F0954}", -- clock-outline
  stop = "\u{F04DB}", -- stop
  lock = "\u{F033E}", -- lock
  open = "\u{F03CC}", -- open-in-app
}
A.glyph = G

local BACKSTOP = 300 -- seconds between background looks
local ROWS = 9

-- The facts, as last read. active nil is unknown; endless a session with no end; left the seconds
-- a timed one had left at `at` (nil: unknown); total its whole length, for the phase; access is the
-- AppleScript's: nil (not tried), "ok", "asking" (macOS's prompt is up), "denied".
local s = { running = nil, active = nil, endless = false, left = nil, total = nil, at = os.time(),
            display = false, trigger = false, access = nil, busy = false }
A.state = s

-- MARK: Reading

-- What `pmset -g assertions` (filtered to this account's Amphetamine) says: "off" when it isn't
-- running, else whether a session runs and how long ago it started, in seconds.
function A.parse_assertions(out)
  out = tostring(out or "")
  if out:match("^off") then return { running = false, active = false } end
  local h, m, sec = out:match("(%d+):(%d%d):(%d%d)%s+PreventUserIdleSystemSleep")
  return {
    running = true,
    active = h ~= nil,
    age = h and (tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)) or nil,
    display = h ~= nil and not out:match("PreventUserIdleDisplaySleep"),
  }
end

-- What the AppleScript query printed: "active,left,display,trigger", "off", or an error.
function A.parse_query(out)
  out = tostring(out or "")
  if out:match("^off") then return { running = false, active = false } end
  local a, left, d, t = out:match("^(%a+),(%-?%d+),(%a+),(%a+)")
  if a then
    left = tonumber(left)
    local on = a == "true"
    return { running = true, active = on, endless = on and left == 0, left = (on and left > 0) and left or nil,
             display = d == "true", trigger = t == "true", access = "ok" }
  end
  if out:match("%-1743") then return { access = "denied" } end
  if out:match("%-1712") then return { access = "asking" } end
  return { error = true }
end

local PROBE = [[p=$(/usr/bin/pgrep -U "$(/usr/bin/id -u)" -x Amphetamine | /usr/bin/head -n 1); ]]
  .. [[if [ -z "$p" ]; then echo off; else /usr/bin/pmset -g assertions | /usr/bin/grep -F "pid $p(Amphetamine)"; echo on; fi]]

-- The AppleScript runs in Hammerspoon (hs.osascript), which holds the Automation consent for
-- Amphetamine: macOS's switch for a bare shell (the bar's bash) can't be turned on in System
-- Settings. A failure prints its error number in parentheses, as osascript would.
local function osa(lines, timeout)
  local src = "with timeout of " .. (timeout or 10) .. " seconds\n" .. table.concat(lines, "\n") .. "\nend timeout"
  local lua = string.format("local ok, r, e = hs.osascript.applescript(%q) "
    .. "if ok then return tostring(r) end "
    .. "return 'error (' .. tostring(e and e.NSAppleScriptErrorNumber) .. ')'", src)
  return U.HS .. " -q -t " .. ((timeout or 10) + 5) .. " -c " .. U.quote(lua) .. " </dev/null 2>&1"
end

local APP = 'application id "com.if.Amphetamine"'
-- A minute for macOS's consent prompt, the first time: Noah has time to read it and allow.
A.QUERY = osa({
  "if not (" .. APP .. " is running) then return \"off\"",
  "tell " .. APP .. " to return (session is active as text) & \",\" & (session time remaining as text) & \",\" & "
    .. "(display sleep allowed as text) & \",\" & (session is Trigger as text)",
}, 60)

-- A session of `minutes` (0: no end), keeping the display's choice as it is.
function A.start_command(minutes, display)
  local opts = string.format("{duration:%d, interval:%s, displaySleepAllowed:%s}", minutes,
    minutes == 0 and "0" or "minutes", display and "true" or "false")
  return osa({ "tell " .. APP .. " to start new session with options " .. opts }, 30)
end
A.END = osa({ "tell " .. APP .. " to end session" }, 30)

-- MARK: Showing

-- Seconds a timed session has left now; nil when none runs, it has no end, or it's unknown.
local function left_now()
  if not s.active or s.endless or not s.left then return nil end
  return math.max(0, s.left - (os.time() - s.at))
end

-- The moon's phase for the seconds a session has left of total (nil: no end, or unknown).
function A.phase(left, total)
  if left == nil or not total or total <= 0 then return "full" end
  local f = left / total
  if f > 0.75 then return "full" elseif f > 0.5 then return "gibbous" elseif f > 0.25 then return "half" end
  return "crescent"
end

-- "1h 12m", "45m", "under a minute".
function A.span(seconds)
  local m = (seconds + 59) // 60
  if seconds < 60 then return "under a minute" end
  if m < 60 then return m .. "m" end
  local h, r = m // 60, m % 60
  return r == 0 and (h .. "h") or string.format("%dh %dm", h, r)
end

-- The next round time at least 45 minutes ahead: 9 AM, noon, 5 PM or midnight. Returns its epoch
-- seconds and minutes from now.
function A.until_choice(now)
  now = now or os.time()
  local d = os.date("*t", now)
  for day = 0, 1 do
    for _, hour in ipairs({ 9, 12, 17, 24 }) do
      local t = os.time({ year = d.year, month = d.month, day = d.day + day, hour = hour, min = 0, sec = 0 })
      if t - now >= 45 * 60 then return t, (t - now + 59) // 60 end
    end
  end
end

local awake = sbar.add("item", "awake", L.pill_item({
  position = "right",
  icon = { string = G.new, color = L.c("subtle"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "right", height = L.row.cell },
  update_freq = BACKSTOP,
  updates = true,
}))

local slots, list, clears, under = {}, {}, {}, {}

-- cut: set without the motion, as the bar loads (SbarLua's animate would commit the config's
-- batch early).
local function pill(cut)
  local color, glyph
  if s.running == false or not s.active then
    glyph, color = G.new, s.running == false and "muted" or "subtle"
  else
    glyph, color = G[A.phase(left_now(), s.total)], "gold"
  end
  local function set() awake:set({ icon = { string = glyph, color = L.c(color) } }) end
  if cut then set() else L.animate("change", set) end
end

-- The popup's rows: { icon, text, color, action, kind }.
local function rows()
  local out = {}
  local function add(r) out[#out + 1] = r end
  local left = left_now()
  if s.running == false then
    add({ kind = "status", icon = G.new, color = "subtle", text = "Amphetamine isn't running" })
    add({ kind = "divider" })
    add({ icon = G.open, text = "Open Amphetamine", action = "launch" })
    return out
  end
  if s.access == "denied" then
    add({ kind = "status", icon = G.lock, color = "gold", text = "The bar may not control Amphetamine" })
    add({ kind = "divider" })
    add({ icon = G.open, text = "Allow it in Automation settings", action = "settings" })
    return out
  end
  if s.busy and s.access ~= "ok" then
    -- The first ask: macOS may put up its consent prompt for it now.
    add({ kind = "status", icon = G.lock, color = "gold", text = "Asking Amphetamine…" })
    add({ kind = "note", text = "If macOS asks, Allow lets the bar control it" })
    return out
  end
  if s.access == "asking" then
    -- macOS's prompt went unanswered: asked again only on a click, never on a hover.
    add({ kind = "status", icon = G.lock, color = "gold", text = "Amphetamine isn't allowed yet" })
    add({ kind = "divider" })
    add({ icon = G.lock, text = "Ask macOS again", action = "ask" })
    add({ icon = G.open, text = "Open Automation settings", action = "settings" })
    return out
  end
  if s.active then
    local text = (s.endless and "Awake, no end") or (left == nil and "Awake")
      or ("Awake" .. L.sep .. A.span(left) .. " left, until " .. U.clock(os.time() + left))
    if s.trigger then text = text .. " (Trigger)" end
    add({ kind = "status", icon = G[A.phase(left, s.total)], color = "gold", text = text })
  elseif s.active == false then
    add({ kind = "status", icon = G.new, color = "subtle", text = "The Mac may sleep" })
  else
    add({ kind = "status", icon = G.new, color = "subtle", text = "Asking Amphetamine…" })
  end
  add({ kind = "divider" })
  local indefinite = s.active and s.endless
  add({ icon = indefinite and G.check or G.infinity, text = "Indefinitely", action = 0, on = indefinite })
  add({ icon = G.timer, text = "1 hour", action = 60 })
  add({ icon = G.timer, text = "2 hours", action = 120 })
  local t, minutes = A.until_choice()
  add({ icon = G.clock, text = "Until " .. U.clock(t), action = minutes })
  if s.active then
    add({ kind = "divider" })
    add({ icon = G.stop, text = "End session", action = "end" })
  end
  return out
end

-- The rows are one width (L.fit), at least this, so the popup keeps its size as the status line
-- changes.
local WIDTH = 250

local function render()
  list = rows()
  local props = {}
  for i = 1, ROWS do
    local r = list[i]
    if r and r.kind == "divider" then
      props[i] = { drawing = true, divider = true }
    elseif r then
      local p = L.row_props(r.kind == "note" and "note" or "row")
      p.drawing = true
      p.icon.string = r.icon or ""
      -- SketchyBar counts an icon's padding inside its width: the column starts after the inset.
      p.icon.width = L.row.inset + L.row.icon
      p.icon.drawing = true
      p.icon.color = L.c(r.color or (r.on and "foam" or "iris"))
      p.label.string = r.text
      if r.kind == "status" then p.label.color, p.label.font = L.c("bright"), L.fonts.key end
      -- A row that acts keeps the highlight L.hover_row gave it; any other has none.
      -- Lit only under the pointer (a slot that was a divider has its line's background on).
      p.background.color = (r.action ~= nil and under[i] == true) and L.highlight_color or L.clear
      props[i] = p
    end
  end
  local shown = {}
  for i = 1, ROWS do if props[i] then shown[#shown + 1] = props[i] end end
  L.fit(shown, WIDTH)
  for i = 1, ROWS do slots[i]:set(props[i] or { drawing = false }) end
end

local function show(cut)
  pill(cut)
  render()
end

-- One timer at a time: to the moon's next phase while a timed session runs, and a look just
-- after it should end.
local timer = 0
local function schedule(look)
  timer = timer + 1
  local mine = timer
  local left = left_now()
  if not (s.active and left and left > 0) then return end
  local total = s.total or left
  local wait = left + 2
  -- The next quarter boundary below the fraction left now.
  for _, q in ipairs({ 0.75, 0.5, 0.25 }) do
    local at = left - q * total
    if at > 0 then
      wait = math.min(wait, at + 1)
      break
    end
  end
  sbar.delay(wait, function()
    if timer ~= mine then return end
    if (left_now() or 0) <= 0 then look() else show(); schedule(look) end
  end)
end

local look

-- Takes a reading. by: "query" (AppleScript) or "probe" (assertions).
local function apply(r, by)
  if r.error then return render() end
  if r.access then s.access = r.access end
  if r.running ~= nil then s.running = r.running end
  if r.active ~= nil then
    s.active = r.active
    if not r.active then s.endless, s.left, s.total = false, nil, nil end
  end
  if by == "query" and r.active then
    -- A session the bar didn't start: the time it had left when first seen stands for its length.
    if r.endless or not s.total or r.left > s.total then s.total = r.left end
    s.endless, s.left, s.at, s.display, s.trigger = r.endless, r.left, os.time(), r.display, r.trigger
  elseif by == "query" then
    s.display, s.trigger = r.display or false, false
  elseif by == "probe" and r.active and s.left == nil then
    -- Known to run, not for how long: a full moon until the AppleScript says more.
    s.at = os.time()
  end
  show()
  schedule(look)
end

local function query()
  s.busy = true
  sbar.exec(U.cmd(A.QUERY), function(out)
    s.busy = false
    local r = A.parse_query(out)
    -- Timed out with no answer: the consent prompt went unanswered. Asking again opens it again.
    if r.access == "asking" then s.access = "asking" end
    apply(r, "query")
  end)
end

local function probe()
  sbar.exec(PROBE, function(out) apply(A.parse_assertions(out), "probe") end)
end

-- The background look: AppleScript once it has worked, else the assertions.
look = function()
  if s.access == "ok" then query() else probe() end
end
A.look = look

-- MARK: Acting

local function act(action)
  if action == "launch" then
    sbar.exec(U.cmd("open -g -b com.if.Amphetamine"))
    sbar.delay(2, probe)
  elseif action == "ask" then
    query()
    render()
  elseif action == "settings" then
    sbar.exec(U.open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"))
  elseif action == "end" then
    s.active, s.endless, s.left, s.total = false, false, nil, nil
    show()
    sbar.exec(U.cmd(A.END), function() query() end)
  elseif type(action) == "number" then
    -- Shown at once; Amphetamine's own answer follows.
    s.running, s.active, s.at, s.endless = true, true, os.time(), action == 0
    s.left = action > 0 and action * 60 or nil
    s.total = s.left
    show()
    schedule(look)
    sbar.exec(U.cmd(A.start_command(action, s.display)), function() query() end)
  end
end

for i = 1, ROWS do
  local slot = sbar.add("item", "awake.row." .. i, {
    position = "popup." .. awake.name,
    drawing = false,
  })
  slot:subscribe("mouse.clicked", function()
    local r = list[i]
    if not (r and r.action ~= nil) then return end
    M.close()
    act(r.action)
  end)
  slot:subscribe("mouse.entered", function() under[i] = true end)
  slot:subscribe("mouse.exited", function() under[i] = nil end)
  clears[i] = L.hover_row(slot, function() return list[i] ~= nil and list[i].action ~= nil end)
  slots[i] = slot
end

-- While open, the time left ticks each minute from what's known, with nothing run.
local opened = 0
local function tick(mine)
  sbar.delay(60 - os.time() % 60 + 0.05, function()
    if opened ~= mine or not M.is_open(awake.name) then return end
    render()
    tick(mine)
  end)
end

local lit = L.interactive(awake, { awake })
U.hover(awake, { awake }, {
  pin = true,
  on_open = function()
    lit.open(true)
    opened = opened + 1
    render()
    tick(opened)
    if not s.busy and s.access ~= "asking" then
      query()
      render()
    end
  end,
  on_close = function()
    lit.open(false)
    opened = opened + 1
    for _, clear in ipairs(clears) do clear() end
    under = {}
  end,
})

awake:subscribe({ "routine", "system_woke" }, function() look() end)

show(true)
probe()

return A
