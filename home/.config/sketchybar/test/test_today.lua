-- The now pill and the alerts pill against today.json and freshness.json in every state that
-- matters: fresh, stale, missing and unreadable; mid-day and the day done; exams near and far;
-- private on and off. Each case is its own home, written from test/fixtures/today (all invented).
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local L = dofile(S.config .. "lilac.lua")
local test, eq = S.test, S.eq

local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
local MIN, HOUR, DAY = 60, 3600, 86400
local EVENING = S.now + 6 * HOUR + 30 * MIN -- 9:00 PM, the day's agenda done

local function read(name)
  local f = assert(io.open(here .. "fixtures/today/" .. name))
  local text = f:read("a")
  f:close()
  return text
end

local function iso(t)
  local z = os.date("%z", t)
  return os.date("%Y-%m-%dT%H:%M:%S", t) .. z:sub(1, 3) .. ":" .. z:sub(4)
end

-- A fixture with each @NAME@ replaced by vars[NAME], then each "@+25m@", "@-3h@" or "@+6d@" by
-- that time from now.
local function fill(text, vars, now)
  text = text:gsub("@(%u+)@", function(k) return assert(vars[k], "no value for " .. k) end)
  return (text:gsub("@([+-]%d+)([mhd])@", function(n, unit)
    return iso(now + tonumber(n) * ({ m = MIN, h = HOUR, d = DAY })[unit])
  end))
end

-- Every title, place, fix and data class in the fixtures: what private mode must never show.
local secrets = {}
for _, name in ipairs({ "today.json", "done.json", "freshness.json" }) do
  local text = read(name)
  for _, key in ipairs({ "title", "location", "fix", "why", "next_action" }) do
    for value in text:gmatch('"' .. key .. '": "([^"]+)"') do secrets[#secrets + 1] = value end
  end
  for list in text:gmatch('"classes": %[([^%]]*)%]') do
    for value in list:gmatch('"([^"]+)"') do secrets[#secrets + 1] = value end
  end
end
assert(#secrets > 30, "the fixtures' names weren't found")

-- Local midnight at the start of the day d days from the stub's today.
local function midnight(d)
  local t = os.date("*t", S.now)
  return os.time({ year = t.year, month = t.month, day = t.day + d, hour = 0 })
end

-- An exam d days off dated by the day, as noah-os dates most: due at the midnight its day starts,
-- expiring a second before the next.
local function day_exam(d)
  return { KIND = '"day"', EXAM = '"' .. iso(midnight(d)) .. '"', EXPIRES = '"' .. iso(midnight(d + 1) - 1) .. '"' }
end

-- Homes are written now, before any S.load takes over os.execute.
local FRESH = day_exam(2)
for k, x in pairs({ GEN = "@-5m@", CAL = "null", TICK = "2" }) do FRESH[k] = x end
local function with(over)
  local v = {}
  for k, x in pairs(FRESH) do v[k] = x end
  for k, x in pairs(over or {}) do v[k] = x end
  return v
end
local TOMORROW = '[{ "all_day": false, "start": "@+12h@", "end": "@+13h@", "kind": "class", "area": "school",'
  .. ' "title": "Current Math" }]'

local cases = {
  fresh = { now = S.now, today = { "today.json", with() }, freshness = { "freshness.json", with() } },
  stale = { now = S.now, today = { "today.json", with({ GEN = "@-3h@" }) },
            freshness = { "freshness.json", with({ GEN = "@-3h@", TICK = "0" }) } },
  calendar = { now = S.now, today = { "today.json", with({ CAL = '"@-5h@"' }) } },
  tick = { now = S.now, freshness = { "freshness.json", with({ GEN = "@-2m@", TICK = "45" }) } },
  missing = { now = S.now },
  malformed = { now = S.now, today = "{ not json", freshness = '{"alerts": ' },
  done = { now = EVENING, today = { "done.json", { TOMORROW = TOMORROW } } },
  done_empty = { now = EVENING, today = { "done.json", { TOMORROW = "[]" } } },
}
local exams = {
  -- Due at this morning's midnight, and today until tonight's.
  exam0 = day_exam(0), exam1 = day_exam(1), exam6 = day_exam(6), exam8 = day_exam(8),
  exam_yesterday = day_exam(-1),
  -- With no expires, a day exam still lasts its whole day.
  exam0_open = { EXAM = day_exam(0).EXAM, EXPIRES = "null" },
  -- An exam at a time lasts until that time.
  exam_at = { KIND = '"at"', EXAM = '"@+2h@"', EXPIRES = "null" },
  exam_at_past = { KIND = '"at"', EXAM = '"@-1h@"', EXPIRES = "null" },
}
for name, over in pairs(exams) do
  cases[name] = { now = S.now, today = { "today.json", with(over) } }
end
local GENERATED = '"generated_at": "' .. iso(S.now - 5 * MIN) .. '"'
cases.long_title = { now = S.now, today = '{' .. GENERATED .. ', "tasks": {"open": ['
  .. '{"kind": "exam", "title": "OCEAN 205 Comparative Tidepool Studies final", "due": ' .. day_exam(0).EXAM
  .. ', "due_kind": "day", "classes": ["grades"]}]}}' }
-- An exam on the calendar, an hour off.
cases.calendar_exam = { now = S.now, today = '{' .. GENERATED .. ', "agenda": [{"all_day": false, "start": "'
  .. iso(S.now + HOUR) .. '", "end": "' .. iso(S.now + 3 * HOUR) .. '", "kind": "exam", "area": "school",'
  .. ' "title": "Wave Physics final"}]}' }
-- More than the popup has rows for.
local many = {}
for i = 1, 12 do
  many[i] = '{"severity": "low", "area": "life", "title": "Rinse wetsuit ' .. i .. '", "source": {"rule": "concern.x"}}'
end
cases.overflow = { now = S.now, today = '{' .. GENERATED .. ', "concerns": [' .. table.concat(many, ", ") .. ']}' }
cases.stopped_clear = { now = S.now, freshness = '{"generated_at": "' .. iso(S.now - 3 * HOUR) .. '",'
  .. ' "scheduler": {"tick_age_minutes": 0}, "alerts": {"open": []}}' }
-- Alerts with a severity, as noah-os marks them: action asks me to act, notice only tells me.
local function alerts_home(open)
  return '{"generated_at": "' .. iso(S.now - 2 * MIN) .. '", "scheduler": {"tick_age_minutes": 1},'
    .. ' "alerts": {"open": [' .. table.concat(open, ", ") .. ']}}'
end
cases.severity = { now = S.now, freshness = alerts_home({
  '{"title": "Kelp feed is late", "fix": "Check the kelp token", "severity": "notice"}',
  '{"title": "Lagoon sweep failed", "fix": "Sign in to Lagoon again", "severity": "action"}',
  '{"title": "Coral notes are late", "fix": "", "severity": "notice"}',
  '{"title": "Anchor job exited 1", "fix": ""}',
  '{"title": "Harbor sweep is slow", "fix": "", "severity": "info"}',
}) }
cases.notices = { now = S.now, freshness = alerts_home({
  '{"title": "Kelp feed is late", "fix": "", "severity": "notice"}',
}) }

for name, c in pairs(cases) do
  c.home = S.home .. "/today/" .. name
  assert(os.execute("mkdir -p '" .. c.home .. "/me/_system'"))
  for file, spec in pairs({ ["today.json"] = c.today, ["freshness.json"] = c.freshness }) do
    if spec then
      local out = assert(io.open(c.home .. "/me/_system/" .. file, "w"))
      out:write(type(spec) == "string" and spec or fill(read(spec[1]), spec[2], c.now))
      out:close()
    end
  end
end

-- The bar for a case, private (as it starts) unless open.
local function load(name, open)
  local W = S.load({ now = cases[name].now, env = { HOME = cases[name].home } })
  if open then W.fire("noah_privacy", { ON = "0", WHY = "" }) end
  return W
end

-- The popup rows of an item that draw, as "time column | text".
local function popup(W, item)
  local out = {}
  for i = 1, 20 do
    local row = item .. ".row." .. i
    if W.items[row] and W.drawing(row) then
      local icon = W.items[row].props.icon
      local key = (icon and icon.drawing ~= false) and W.icon(row) or ""
      out[#out + 1] = (key ~= "" and key .. " | " or "") .. W.label(row)
    end
  end
  return out
end

local function color(W, item, part) return W.items[item].props[part or "label"].color end

test("fresh, mid-day: the next class, an exam in 2 days, and the concerns the portal lists", function()
  local W = load("fresh", true)
  eq(W.label("now"), "Ocean Acoustics", "now")
  eq(W.icon("now"), L.glyph.class, "a class has the class glyph")
  eq(color(W, "now", "icon"), L.c("iris"), "next, not soon")
  eq(W.label("now.when"), "in 25m", "when")
  eq(W.label("now.exam"), "OCEAN 101 Midterm in 2d", "exam, by its title")
  eq(color(W, "now.exam"), L.c("gold"), "exam color")
  -- Not the source_health one, nor the system one: those are the alerts pill's.
  eq(W.label("now.concern"), "3", "concerns")
  eq(color(W, "now.concern"), L.c("love"), "a high one makes it love")
  local rows = table.concat(popup(W, "now"), "\n")
  for _, want in ipairs({ "2:55 PM | Ocean Acoustics", "6:30 PM | Sandcastle meetup", "today | Essay on sea glass",
    "in 2d | OCEAN 101 Midterm", "act now | Pay the kayak club dues", "soon | Return the tide tables",
    "heads up | Swim twice this week" }) do
    assert(rows:find(want, 1, true), "popup lacks " .. want .. ":\n" .. rows)
  end
  assert(not rows:find("Gull") and not rows:find("Buoy") and not rows:find("Reef"), rows)
  eq(#popup(W, "now"), 7, "popup rows")
end)

test("fresh alerts: each with its fix, then how many more", function()
  local W = load("fresh", true)
  eq(W.label("alerts"), "7", "count")
  eq(color(W, "alerts"), L.c("love"), "color")
  local rows = popup(W, "alerts")
  eq(#rows, 12, "rows")
  eq(rows[1], "Lagoon sweep failed", "first title")
  eq(rows[2], "Sign in to Lagoon again", "its fix")
  eq(rows[5], "Anchor job exited 1", "an alert with no fix takes one row")
  eq(rows[12], "+1 more in the portal", "the rest")
  eq(W.items["alerts.row.2"].props.label.padding_left, 26, "a fix sits in under its alert")
end)

test("the alerts pill counts only those that ask me to act; notices follow in the popup, quieter", function()
  local W = load("severity", true)
  eq(W.label("alerts"), "3", "action, none given, and one it doesn't know all count")
  local rows = popup(W, "alerts")
  eq(table.concat(rows, "\n"), table.concat({
    "Lagoon sweep failed", "Sign in to Lagoon again", "Anchor job exited 1", "Harbor sweep is slow",
    "Kelp feed is late", "Check the kelp token", "Coral notes are late",
  }, "\n"), "the ones to act on first, in order, then the notices")
  eq(color(W, "alerts.row.1"), L.c("text"), "an alert to act on")
  eq(color(W, "alerts.row.5"), L.c("muted"), "a notice")
  eq(color(W, "alerts.row.6"), L.c("muted"), "a notice's fix")
  W.fire("noah_privacy", { ON = "1", WHY = "" })
  eq(table.concat(popup(W, "alerts"), "\n"), "3 open alerts and 2 notices, hidden while private", "private")

  W = load("notices", true)
  assert(not W.drawing("alerts"), "a pill for a notice alone")
  W.fire("noah_privacy", { ON = "1", WHY = "" })
  eq(table.concat(popup(W, "alerts"), "\n"), "1 notice, hidden while private", "no zero alerts")
end)

test("private: names never show, popups count, and the now popup says why first", function()
  local W = load("fresh")
  W.fire("noah_privacy", { ON = "1", WHY = "screen shared" })
  W.fire("mouse.entered", nil, "now")
  W.fire("mouse.entered", nil, "alerts")
  for _, name in ipairs(W.order) do
    if name:match("^now") or name:match("^alerts") then
      local text = W.label(name) .. " " .. W.icon(name)
      for _, secret in ipairs(secrets) do
        assert(not text:find(secret, 1, true), name .. " shows " .. secret .. " while private")
      end
    end
  end
  eq(W.label("now"), "Next class", "now")
  eq(W.icon("now"), L.glyph.hidden, "the closed eye")
  eq(W.label("now.when"), "in 25m", "the time still shows")
  eq(W.label("now.exam"), "exam in 2d", "exam without its course")
  eq(W.label("now.concern"), "3", "the count still shows")
  local rows = popup(W, "now")
  eq(rows[1], "private | screen shared", "why it's private, first")
  eq(rows[#rows], "act now | 3 concerns", "concerns as a count")
  eq(table.concat(popup(W, "alerts"), "\n"), "7 open alerts, hidden while private", "alerts as a count")
  W.fire("noah_privacy", { ON = "0", WHY = "" })
  eq(W.label("now"), "Ocean Acoustics", "names once allowed")
  eq(popup(W, "alerts")[1], "Lagoon sweep failed", "alert titles once allowed")
  eq(popup(W, "now")[1], "2:55 PM | Ocean Acoustics", "no private row once allowed")
end)

test("in class, then the next thing: only a class says class while private", function()
  local W = load("fresh")
  W.advance(30 * MIN) -- 3:00, the class has started (and the file is 35 minutes old)
  eq(W.label("now"), "In class", "during a class")
  eq(W.label("now.when"), "until 4:10 PM · stale 35m", "until")
  W.advance(2 * HOUR) -- 5:00, the picnic next
  eq(W.label("now"), "Next", "an event is just next")
  eq(W.label("now.when"), "in 1h 30m · stale 2h", "when")
end)

test("a today.json 3 hours old goes quiet and says how old in gold, a freshness.json too", function()
  local W = load("stale", true)
  eq(W.label("now"), "Ocean Acoustics", "still shows the day")
  eq(color(W, "now", "icon"), L.c("subtle"), "quiet icon")
  eq(color(W, "now"), L.c("subtle"), "quiet title")
  eq(W.label("now.when"), "in 25m · stale 3h", "says how old")
  eq(color(W, "now.when"), L.c("gold"), "the one text that says it's old stays easy to read")
  eq(color(W, "now.concern"), L.c("subtle"), "quiet concerns")
  eq(color(W, "now.exam"), L.c("subtle"), "quiet exam")
  eq(popup(W, "now")[1], "stale | Last updated 11:30 AM, 3h ago", "the popup leads with it")
  eq(W.label("alerts"), "scheduler stopped", "a frozen freshness.json")
  eq(color(W, "alerts"), L.c("gold"), "a warning, not an alert")
  eq(popup(W, "alerts")[1], "noah-os last ran 3h ago, so these may be old", "how old")
  eq(color(W, "alerts.row.2"), L.c("subtle"), "the old alerts, quieter")
  eq(color(W, "alerts.row.3"), L.c("muted"), "and their fixes a step below them")
end)

test("freshness.json says the tick itself is old", function()
  local W = load("tick", true)
  eq(W.label("alerts"), "scheduler stopped", "tick age counts")
  eq(popup(W, "alerts")[1], "noah-os last ran 47m ago, so these may be old", "file age plus tick age")
end)

test("an agenda from a stale calendar is muted too", function()
  local W = load("calendar", true)
  eq(W.label("now.when"), "in 25m · stale 5h", "calendar age")
  eq(popup(W, "now")[1], "stale | Calendar last fetched 9:30 AM", "popup")
end)

test("a fresh pill turns stale as time passes with no new file", function()
  local W = load("fresh", true)
  eq(W.label("now.when"), "in 25m", "fresh")
  W.advance(20 * MIN)
  eq(W.label("now.when"), "in 5m", "still fresh at 25 minutes")
  W.advance(10 * MIN)
  eq(W.label("now.when"), "until 4:10 PM · stale 35m", "stale at 35 minutes")
end)

test("missing files draw nothing, as on a friend's account", function()
  local W = load("missing", true)
  for _, name in ipairs({ "now", "now.when", "now.exam", "now.concern", "alerts" }) do
    assert(not W.drawing(name), name .. " draws without its file")
  end
end)

test("unreadable files say so instead of hiding", function()
  local W = load("malformed", true)
  eq(W.label("now"), "Can't read today.json", "now")
  assert(not W.drawing("now.when") and not W.drawing("now.concern") and not W.drawing("now.exam"), "the rest hide")
  eq(W.label("alerts"), "?", "alerts")
  eq(table.concat(popup(W, "alerts"), "\n"), "Can't read freshness.json", "alerts popup")
end)

test("the day done: tomorrow's first thing, with null concerns and tasks", function()
  local W = load("done", true)
  eq(W.label("now"), "Current Math", "tomorrow's first")
  eq(W.icon("now"), L.glyph.moon, "the moon: today is done")
  eq(W.label("now.when"), "tomorrow 9:00 AM", "when")
  assert(not W.drawing("now.concern") and not W.drawing("now.exam"), "nothing to count")
  eq(table.concat(popup(W, "now"), "\n"), "Wed 9:00 AM | Current Math", "popup")
  W.fire("noah_privacy", { ON = "1", WHY = "projector" })
  eq(W.label("now"), "Next class", "private")
  eq(W.label("now.when"), "tomorrow 9:00 AM", "private when")
end)

test("the day done with nothing tomorrow", function()
  local W = load("done_empty", true)
  eq(W.label("now"), "Done for today", "now")
  assert(not W.drawing("now.when"), "no when")
end)

test("exams count down by the calendar within a week, until their day is over", function()
  for name, want in pairs({ exam0 = "today", exam0_open = "today", exam_at = "today", exam1 = "tomorrow",
    exam6 = "in 6d" }) do
    local W = load(name, true)
    eq(W.label("now.exam"), "OCEAN 101 Midterm " .. want, name)
    assert(table.concat(popup(W, "now"), "\n"):find(want .. " | OCEAN 101 Midterm", 1, true), name .. " popup")
  end
  for _, name in ipairs({ "exam8", "exam_yesterday", "exam_at_past" }) do
    local W = load(name, true)
    assert(not W.drawing("now.exam"), name .. " draws")
    for _, row in ipairs(popup(W, "now")) do assert(not row:find("Midterm"), name .. " in the popup") end
  end
end)

test("an exam today counts until midnight", function()
  local W = load("exam0", true)
  W.advance(9 * HOUR + 29 * MIN) -- 11:59 PM
  eq(W.label("now.exam"), "OCEAN 101 Midterm today", "still today")
  W.advance(2 * MIN) -- 12:01 AM
  assert(not W.drawing("now.exam"), "over at midnight")
end)

test("a long exam title is cut on the pill, and beside a notch to its course code", function()
  eq(load("long_title", true).label("now.exam"), "OCEAN 205 Compara… today", "cut")
  local notched = S.load({ now = cases.long_title.now, env = { HOME = cases.long_title.home },
    rules = { { "sysctl %-n hw%.model", "MacBookPro18,1\n" } } })
  notched.fire("noah_privacy", { ON = "0", WHY = "" })
  eq(notched.label("now.exam"), "OCEAN 205 today", "beside a notch")
end)

test("an exam's data class never names it on the pill", function()
  for _, name in ipairs({ "fresh", "long_title", "exam0", "exam6" }) do
    for _, open in ipairs({ true, false }) do
      local label = load(name, open).label("now.exam")
      assert(label ~= "" and not label:find("grades"), name .. " reads " .. label)
    end
  end
end)

test("an exam on the calendar has the exam pencil, and says so while private", function()
  local W = load("calendar_exam", true)
  eq(W.label("now"), "Wave Physics final", "next")
  eq(W.icon("now"), "\u{F03EB}", "the pencil")
  W.fire("noah_privacy", { ON = "1", WHY = "" })
  eq(W.label("now"), "Next exam", "private, next")
  W.advance(HOUR + MIN)
  eq(W.label("now"), "In an exam", "private, during")
end)

test("a popup with more lines than rows ends with how many more", function()
  local rows = popup(load("overflow", true), "now")
  eq(#rows, 10, "nothing past the last row")
  eq(rows[9], "heads up | Rinse wetsuit 9", "the last that fits")
  eq(rows[10], "+3 more in the portal", "the rest, as the alerts popup words it")
end)

test("a stopped scheduler with nothing open just says when it last ran", function()
  local W = load("stopped_clear", true)
  eq(W.label("alerts"), "scheduler stopped", "pill")
  eq(table.concat(popup(W, "alerts"), "\n"), "noah-os last ran 3h ago", "popup")
end)

test("hover: the concern count opens the popup, and moving across the pill keeps it open", function()
  local W = load("fresh", true)
  local function shown() return W.items.now.props.popup.drawing end
  W.fire("mouse.entered", nil, "now.concern")
  W.advance(0.1)
  eq(shown(), true, "opens on the concern count")
  W.fire("mouse.exited", nil, "now.concern")
  W.fire("mouse.entered", nil, "now.when")
  W.advance(1)
  eq(shown(), true, "still open on the next part")
  W.fire("mouse.exited", nil, "now.when")
  W.advance(1)
  eq(shown(), false, "closed after leaving")
  W.fire("mouse.entered", nil, "alerts")
  W.advance(0.1)
  eq(W.items.alerts.props.popup.drawing, true, "the alerts popup")
end)

S.done()
