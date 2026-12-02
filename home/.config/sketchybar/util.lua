-- Small helpers the items share: time, text and the files the bar reads.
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

function M.quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

return M
