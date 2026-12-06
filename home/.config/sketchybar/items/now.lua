-- The now line, in the middle: what's on right now, else what's next and how soon, else (the
-- day done) tomorrow's first thing; beside it an exam within a week and the day's concerns. From
-- today.json, which noah-os rewrites every 10 minutes (Hammerspoon sends `noah_today` the moment
-- it does). A file that stopped changing, or an agenda from a calendar noah-os calls stale, mutes
-- the pill and says how old instead of passing as today. Hover for the rest of the day; click for
-- the portal's Today. Private mode keeps the times and counts, never names.
-- On an account that can't read today.json (a friend's), none of this draws. On a Mac with a
-- notch it sits just right of the notch instead of behind it.
local L = require("lilac")
local U = require("util")
local P = require("items.privacy")

local TODAY = U.home .. "/me/_system/today.json"
local ROWS = 10
-- How much of a title fits: less beside a MacBook's notch, where the right side is shared.
local TITLE = U.notch and 22 or 34
-- Three missed 10 minute ticks.
local STALE = 30 * 60
local EXAM_DAYS = 7

-- One jq run per refresh, null-safe, so a missing list never hides the rest. Tomorrow's agenda
-- joins today's, marked, for once today is done. The concerns are the ones the portal's Today
-- lists, every severity: not those about the data or the system (stale sources, unconfirmed
-- marks, asks waiting, "N more"), which the portal keeps for Activity and the bar for the alerts
-- pill. So the pill's count, its popup and the portal agree.
local QUERY = [[
  ["G", (.generated_at? // ""), (.stale_since? // "")],
  (.concerns[]? | objects
     | select(.area != "system" and ((.source.rule? // "") | IN("concern.source_health",
         "concern.unconfirmed", "concern.more", "concern.asks_waiting") | not))
     | ["K", (.severity // "low"), (.title // "")]),
  ((.agenda[]? | objects), (.tomorrow.agenda[]? | objects | .tomorrow = true)
     | ["A", (.start // ""), (.end // ""), (.all_day == true), (.kind // ""), (.area // ""),
        (.title // ""), (.tomorrow == true)]),
  (.tasks.open[]? | objects | select(.kind == "exam")
     | ["E", (.due // ""), ((.classes // [])[0]? // ""), (.title // "")])
  | @tsv
]]

sbar.add("event", "noah_today")

local icon_for = {
  class = L.glyph.class,
  section = L.glyph.class,
  deadline = L.glyph.deadline,
  event = L.glyph.event,
  block = "\u{F0150}", -- clock outline: time I set aside
}
local EXAM = "\u{F03EB}" -- pencil
local CLASS = { class = true, section = true }
-- What the portal calls each severity.
local SEVERITY = { high = "act now", medium = "soon", low = "heads up" }

local function pill_part(name, props)
  props.position = U.notch and "e" or "center"
  props.drawing = false
  props.click_script = U.open("noahsmac://portal")
  return sbar.add("item", name, props)
end

local now = pill_part("now", {
  update_freq = 30,
  icon = { string = L.glyph.next, color = L.c("foam"), padding_left = 12, padding_right = 6 },
  label = { font = L.text(13.0, "Medium"), color = L.c("bright"), padding_right = 4 },
  popup = { align = "center" },
})

local when = pill_part("now.when", {
  icon = { drawing = false },
  label = { font = L.text(13.0, "Regular"), color = L.c("subtle"), padding_left = 2, padding_right = 12 },
})

local exam = pill_part("now.exam", {
  icon = { string = EXAM, color = L.c("gold"), padding_left = 4, padding_right = 5 },
  label = { font = L.text(12.5, "SemiBold"), color = L.c("gold"), padding_left = 0, padding_right = 12 },
})

local concern = pill_part("now.concern", {
  icon = { string = L.glyph.alert, color = L.c("love"), padding_left = 4, padding_right = 4 },
  label = { font = L.text(12.5, "SemiBold"), color = L.c("love"), padding_left = 0, padding_right = 12 },
})

sbar.add("bracket", "now.pill", { now.name, when.name, exam.name, concern.name }, { background = L.pill })

local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "now.row." .. i, {
    position = "popup." .. now.name,
    drawing = false,
    icon = { font = L.text(12.5, "Regular"), color = L.c("subtle"), width = 92, padding_left = 14, padding_right = 6 },
    label = { font = L.text(13.0, "Regular"), color = L.c("text"), padding_right = 16, max_chars = 64 },
    background = { height = 26 },
  })
end

local state = { items = {}, deadlines = {}, concerns = {}, exams = {} }

-- "40m", "3h", "2d": how long ago, in one short word.
local function ago(seconds)
  local m = math.max(0, seconds) // 60
  if m < 60 then return m .. "m" end
  if m < 48 * 60 then return m // 60 .. "h" end
  return m // 1440 .. "d"
end

-- Calendar days from now's date to t's, so 9 AM tomorrow is 1 even at 11 PM (noon to noon, so a
-- clock change in between can't round it off).
local function days(t, now_)
  local function noon(x)
    local d = os.date("*t", x)
    return os.time({ year = d.year, month = d.month, day = d.day, hour = 12 })
  end
  return math.floor((noon(t) - noon(now_)) / 86400 + 0.5)
end

-- 3:05 PM today, else "Wed 3:05 PM" (short enough for the popup's time column).
local function short_day(t, now_)
  return (days(t, now_) == 0 and "" or os.date("%a ", t)) .. U.clock(t)
end

-- As short_day, but "tomorrow 3:05 PM" for tomorrow.
local function on_day(t, now_)
  return (days(t, now_) == 1 and "tomorrow " .. U.clock(t)) or short_day(t, now_)
end

local function exam_when(d)
  return d == 0 and "today" or d == 1 and "tomorrow" or ("in " .. d .. "d")
end

-- Why the day shown may be wrong, and how old it is: today.json stopped changing (noah-os isn't
-- running its tick), or the calendar behind the agenda is old.
local function staleness(t)
  local file = state.generated and t - state.generated
  if file and file > STALE then
    return "Last updated " .. on_day(state.generated, t) .. ", " .. ago(file) .. " ago", file
  end
  if state.calendar then
    return "Calendar last fetched " .. on_day(state.calendar, t), t - state.calendar
  end
end

local function hide_all()
  for _, item in ipairs({ now, when, exam, concern }) do item:set({ drawing = false }) end
end

local function render()
  for i = 1, ROWS do rows[i]:set({ drawing = false }) end
  if state.broken then
    hide_all()
    now:set({ drawing = true, icon = { string = L.glyph.alert, color = L.c("muted") },
              label = { string = "Can't read today.json", color = L.c("subtle") } })
    return
  end
  if not state.loaded then return hide_all() end

  local t = os.time()
  local private = P.private()
  local stale_why, stale_age = staleness(t)

  local current, next_
  for _, it in ipairs(state.items) do
    if it.kind ~= "deadline" and it.start <= t and it.stop and t < it.stop then
      current = current or it
    elseif it.start > t and not next_ then
      next_ = it
    end
  end

  local title, sub, icon, color
  if current then
    icon, color = icon_for[current.kind] or L.glyph.event, L.c("foam")
    title = private and (CLASS[current.kind] and "In class" or "Now") or U.cut(current.title, TITLE)
    sub = "until " .. U.clock(current.stop)
  elseif next_ then
    local soon = next_.start - t < 15 * 60
    local today = days(next_.start, t) == 0
    icon = today and (icon_for[next_.kind] or L.glyph.next) or L.glyph.moon
    color = soon and L.c("gold") or L.c("iris")
    title = private and (CLASS[next_.kind] and "Next class" or "Next") or U.cut(next_.title, TITLE)
    sub = next_.start - t < 3 * 3600 and U.until_(next_.start, t)
      or (today and "at " or "") .. on_day(next_.start, t)
    if next_.kind == "deadline" then sub = "due " .. on_day(next_.start, t) end
  else
    icon, color, title, sub = L.glyph.moon, L.c("muted"), "Done for today", ""
  end
  if stale_age then sub = (sub == "" and "" or sub .. " · ") .. "stale " .. ago(stale_age) end
  -- Private mode shows on the pill itself: its icon becomes a closed eye.
  if private then icon, color = L.glyph.hidden, L.c("muted") end
  -- Stale, the whole pill goes muted.
  local function tone(c) return stale_age and L.c("muted") or c end
  now:set({ drawing = true, icon = { string = icon, color = tone(color) },
            label = { string = title, color = stale_age and L.c("subtle") or L.c("bright") } })
  when:set({ drawing = sub ~= "", label = { string = sub, color = tone(L.c("subtle")) } })

  -- The nearest exam within a week; the course only while not private.
  local soonest
  for _, e in ipairs(state.exams) do
    local d = days(e.due, t)
    if e.due > t and d <= EXAM_DAYS and (not soonest or e.due < soonest.due) then
      soonest = { due = e.due, d = d, course = e.course }
    end
  end
  exam:set(soonest and {
    drawing = true,
    icon = { color = tone(L.c("gold")) },
    label = { string = ((not private and soonest.course ~= "") and (soonest.course .. " exam ") or "exam ")
      .. exam_when(soonest.d), color = tone(L.c("gold")) },
  } or { drawing = false })

  local top = "low"
  for _, c in ipairs(state.concerns) do
    if c.severity == "high" or (c.severity == "medium" and top == "low") then top = c.severity end
  end
  local concern_color = tone(L.c(L.severity[top] or "foam"))
  concern:set({ drawing = #state.concerns > 0, icon = { color = concern_color },
                label = { string = tostring(#state.concerns), color = concern_color } })

  -- The popup: why it's private, why it may be wrong, what's left of the day (or tomorrow's
  -- start), deadlines, exams, then the concerns.
  local lines = {}
  local function add(key, text, c) lines[#lines + 1] = { key, text, c } end
  if private then add("private", P.why ~= "" and P.why or "on", L.c("iris")) end
  if stale_why then add("stale", stale_why, L.c("gold")) end
  local today_left = false
  for _, it in ipairs(state.items) do
    today_left = today_left or (not it.tomorrow and (it.stop or it.start) >= t)
  end
  local agenda = 0
  for _, it in ipairs(state.items) do
    if (it.stop or it.start) >= t and agenda < 4 and it.tomorrow ~= today_left then
      agenda = agenda + 1
      add(short_day(it.start, t), private and (it.area .. " " .. it.kind) or it.title,
        it == current and L.c("foam") or L.c("text"))
    end
  end
  for _, d in ipairs(state.deadlines) do
    add("today", private and (d.area .. " deadline") or d.title, L.c("gold"))
  end
  for _, e in ipairs(state.exams) do
    local d = days(e.due, t)
    if e.due > t and d <= EXAM_DAYS then add(exam_when(d), P.text(e.title, "an exam"), L.c("gold")) end
  end
  if private and #state.concerns > 0 then
    add(SEVERITY[top], #state.concerns .. (#state.concerns == 1 and " concern" or " concerns"), L.c(L.severity[top]))
  elseif not private then
    for _, c in ipairs(state.concerns) do
      add(SEVERITY[c.severity] or c.severity, c.title, L.c(L.severity[c.severity] or "text"))
    end
  end
  if #lines > ROWS then
    local more = #lines - ROWS + 1
    for i = #lines, ROWS, -1 do lines[i] = nil end
    add("", "+" .. more .. " more", L.c("subtle"))
  end
  for i, l in ipairs(lines) do
    rows[i]:set({ drawing = true, icon = { string = l[1] }, label = { string = l[2], color = l[3] } })
  end
end

local RANK = { high = 1, medium = 2, low = 3 }

local function refresh()
  local file = U.quote(TODAY)
  -- A file that's there but not JSON says so (X) instead of hiding the pill like a missing one.
  sbar.exec("jq -r " .. U.quote(QUERY) .. " " .. file .. " 2>/dev/null || { [ -e " .. file .. " ] && echo X; }",
    function(out)
      local s = { items = {}, deadlines = {}, concerns = {}, exams = {} }
      for _, f in ipairs(U.rows(out)) do
        if f[1] == "X" then
          s = { broken = true }
          break
        elseif f[1] == "G" then
          s.loaded, s.generated, s.calendar = true, U.iso(f[2]), U.iso(f[3])
        elseif f[1] == "K" then
          s.concerns[#s.concerns + 1] = { severity = f[2], title = f[3] }
        elseif f[1] == "A" then
          local it = { start = U.iso(f[2]), stop = U.iso(f[3]), kind = f[5], area = f[6], title = f[7],
                       tomorrow = f[8] == "true" }
          if f[4] == "true" then
            if it.kind == "deadline" and not it.tomorrow then s.deadlines[#s.deadlines + 1] = it end
          elseif it.start then
            s.items[#s.items + 1] = it
          end
        elseif f[1] == "E" and U.iso(f[2]) then
          s.exams[#s.exams + 1] = { due = U.iso(f[2]), course = f[3], title = f[4] }
        end
      end
      if s.items then
        table.sort(s.items, function(a, b) return a.start < b.start end)
        table.sort(s.concerns, function(a, b) return (RANK[a.severity] or 4) < (RANK[b.severity] or 4) end)
      end
      state = s
      render()
    end)
end

now:subscribe({ "routine", "forced" }, render)
now:subscribe({ "noah_today", "system_woke" }, refresh)
U.hover(now, { now, when, exam, concern }, { on_open = render })

P.watch(function() render() end)

-- today.json changes at most every 10 minutes; Hammerspoon's watch makes this a backstop.
sbar.add("item", "now.refresh", { drawing = false, update_freq = 300, updates = true })
  :subscribe("routine", refresh)
refresh()
