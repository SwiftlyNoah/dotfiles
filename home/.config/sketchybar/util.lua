-- Small helpers the items share: time, text, the files the bar reads, and what it runs.
local M = {}

local HOME = os.getenv("HOME")
M.home = HOME

-- Days since 1970-01-01 for a civil date (Howard Hinnant's algorithm), so ISO times with any
-- UTC offset become epoch seconds without asking the shell.
local function days_from_civil(y, m, d)
  if m <= 2 then y = y - 1 end
  local era = (y >= 0 and y or y - 399) // 400
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = (153 * mp + 2) // 5 + d - 1
  local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
  return era * 146097 + doe - 719468
end

-- "2026-12-01T15:00:00-05:00" (fractions and Z allowed) as epoch seconds; nil if it isn't one.
function M.iso(s)
  if not s or s == "" then return nil end
  local Y, Mo, D, h, mi, se, rest = s:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
  if not Y then return nil end
  local t = days_from_civil(tonumber(Y), tonumber(Mo), tonumber(D)) * 86400
    + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
  rest = rest:gsub("^%.%d+", "")
  local sign, oh, om = rest:match("^([+-])(%d%d):?(%d%d)$")
  if sign then
    local off = tonumber(oh) * 3600 + tonumber(om) * 60
    t = t - (sign == "+" and off or -off)
  end
  return t
end

-- 3:05 PM, the way the Mac's own clock says it.
function M.clock(t)
  local h = tonumber(os.date("%I", t))
  return string.format("%d:%s %s", h, os.date("%M", t), os.date("%p", t))
end

-- "in 12m", "in 1h 5m" for a time ahead.
function M.until_(t, now)
  local m = math.max(0, (t - now) // 60)
  if m < 1 then return "now" end
  if m < 60 then return "in " .. m .. "m" end
  local h, r = m // 60, m % 60
  return r == 0 and ("in " .. h .. "h") or string.format("in %dh %dm", h, r)
end

-- Text cut to n characters (counting UTF-8 characters, not bytes), with an ellipsis.
function M.cut(s, n)
  if not s then return "" end
  if utf8.len(s) and utf8.len(s) > n then
    return s:sub(1, utf8.offset(s, n) - 1):gsub("%s+$", "") .. "…"
  end
  return s
end

-- Lines of tab-separated fields, as jq's @tsv prints them.
function M.rows(out)
  local rows = {}
  for line in tostring(out or ""):gmatch("[^\n]+") do
    local f = {}
    for field in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = field end
    rows[#rows + 1] = f
  end
  return rows
end

-- Whether this Mac's built-in display has a notch (every MacBook Pro and Air since 2021): the
-- middle of the bar sits behind it there.
do
  local h = io.popen("/usr/sbin/sysctl -n hw.model 2>/dev/null")
  local model = h and h:read("l") or ""
  if h then h:close() end
  M.notch = model:match("^MacBook") ~= nil
end

-- s as one shell word. A quote inside closes, adds a double-quoted one and reopens, without a
-- backslash: SketchyBar's --query prints click scripts without escaping them, so one would break
-- its JSON.
function M.quote(s)
  return "'" .. tostring(s):gsub("'", [['"'"']]) .. "'"
end

-- Seconds since an ISO time; nil if it isn't one.
function M.age(s, now)
  local t = M.iso(s)
  return t and (now or os.time()) - t
end

-- "40m", "3h", "2d": how long ago, in one short word.
function M.ago(seconds)
  local m = math.max(0, seconds) // 60
  if m < 60 then return m .. "m" end
  if m < 48 * 60 then return m // 60 .. "h" end
  return m // 1440 .. "d"
end

-- Everything the bar does outside itself goes through M.cmd: Hammerspoon, `open`, and the bar's
-- own CLI. SketchyBar names the bar that runs this config (BAR_NAME), so a test bar
-- (test/bar.sh) only ever talks to itself, and with BAR_TEST=1 a command is written to
-- $BAR_TEST_LOG instead of run, so it reaches no app the real bar talks to.
M.bar = os.getenv("BAR_NAME") or "sketchybar"
M.test = os.getenv("BAR_TEST") == "1"
local LOG = os.getenv("BAR_TEST_LOG") or "/dev/stderr"
local HS = "/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"

-- A shell command with a side effect, for sbar.exec or a click_script.
function M.cmd(command)
  if not M.test then return command end
  return "printf '%s\\n' " .. M.quote(command) .. " >> " .. M.quote(LOG)
end

-- Lua run in Hammerspoon.
function M.hs(lua)
  return M.cmd(HS .. " -q -c " .. M.quote(lua) .. " 2>/dev/null")
end

-- A link opened in the background, so the app it wakes doesn't take the focus.
function M.open(link)
  return M.cmd("open -g " .. M.quote(link))
end

-- Runs command now, then again after 5 seconds, 10, 20 and so on up to every 2 minutes, until
-- heard() says the other side has answered: one lost reply must not leave the bar waiting all day.
function M.until_heard(command, heard, wait)
  wait = wait or 5
  sbar.exec(command, function()
    sbar.delay(wait, function()
      if not heard() then M.until_heard(command, heard, math.min(wait * 2, 120)) end
    end)
  end)
end

-- One hover for a pill made of several items: moving from one to the next mustn't close and
-- reopen the popup, so a leave waits a moment for another to claim the pointer. With pin, a
-- click keeps it open until a click outside the bar. on_open runs on every enter and click, to
-- refresh what the popup shows.
function M.hover(owner, items, opts)
  opts = opts or {}
  local refresh = opts.on_open or function() end
  local inside, pinned = 0, false
  local function show(on) owner:set({ popup = { drawing = on } }) end
  local function enter()
    inside = inside + 1
    refresh()
    show(true)
  end
  local function leave()
    inside = math.max(0, inside - 1)
    sbar.delay(0.12, function()
      if inside == 0 and not pinned then show(false) end
    end)
  end
  local function click()
    pinned = not pinned
    refresh()
    show(pinned or inside > 0)
  end
  for _, item in ipairs(items) do
    item:subscribe("mouse.entered", enter)
    item:subscribe("mouse.exited", leave)
    if opts.pin then item:subscribe("mouse.clicked", click) end
  end
  owner:subscribe("mouse.exited.global", function()
    inside, pinned = 0, false
    show(false)
  end)
end

return M
