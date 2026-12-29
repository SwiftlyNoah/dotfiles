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
local R = require("room")

local TODAY = U.home .. "/me/_system/today.json"
local ROWS = 10
-- How much of a title fits: less beside a MacBook's notch, where the right side is shared.
-- Elsewhere the pill fits itself to the room the side pills leave (room.lua, fit below), from
-- 10 to 48 characters, starting at 34.
local TITLE_MIN, TITLE_MAX = 10, 48
local TITLE = U.notch and 22 or 34
-- Whether the title on the pill now was cut (so more room would show more of it).
local cut = false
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
     | ["E", (.due // ""), (.due_kind // ""), (.expires // ""), (.title // "")])
  | @tsv
]]

sbar.add("event", "noah_today")

local EXAM = "\u{F03EB}" -- pencil
local icon_for = {
  class = L.glyph.class,
  section = L.glyph.class,
  exam = EXAM,
  deadline = L.glyph.deadline,
  event = L.glyph.event,
  block = "\u{F0150}", -- clock outline: time I set aside
}
-- What the pill says while private, for the kinds worth naming; anything else is just now or next.
local PRIVATE_NOW = { class = "In class", section = "In class", exam = "In an exam" }
local PRIVATE_NEXT = { class = "Next class", section = "Next class", exam = "Next exam" }
-- How much of an exam's title fits beside its countdown. noah-os starts it with the course code
-- (two words, like OCEAN 205), and beside a notch only that fits.
local function exam_title(s)
  if U.notch then s = s:match("^%S+%s+%S+") or s end
  return U.cut(s, U.notch and 13 or 18)
end
-- What the portal calls each severity.
local SEVERITY = { high = "act now", medium = "soon", low = "heads up" }

-- Where the pill sits: in the middle of the bar; beside a MacBook's notch, just right of it; and
-- on a snug bar (room.lua: one display under 1440p), on the right beside the status pills, where
-- it has the room between the app's menus and them (in the middle it had only twice the way
-- from the middle to the nearest status pill, about 200 points of a 1920 point bar). items/init.lua
-- loads it after the right side's pills then, so it is their innermost.
local SIDE = U.notch and "e" or R.snug and "right" or "center"

local function pill_part(name, props)
  props.position = SIDE
  props.drawing = false
  props.click_script = U.open("noahsmac://portal")
  return sbar.add("item", name, props)
end

-- Each part's label ends L.inset from what follows, the next part or the pill's end, so the
-- parts sit apart as groups whichever of them draw. Only the title is closer to its time.
-- Right items are laid out from the screen's edge inward, so on the right they are added last
-- part first, to read in the same order.
local parts = {
  { "now", {
    update_freq = 30,
    icon = { string = L.glyph.next, color = L.c("foam") },
    label = { color = L.c("bright") },
    popup = { align = "center" },
  } },
  { "now.when", {
    icon = { drawing = false },
    label = { color = L.c("subtle") },
  } },
  { "now.exam", {
    icon = { string = EXAM, color = L.c("gold"), padding_left = L.join },
    label = { font = L.fonts.strong, color = L.c("gold") },
  } },
  { "now.concern", {
    icon = { string = L.glyph.alert, color = L.c("love"), padding_left = L.join },
    label = { font = L.fonts.strong, color = L.c("love") },
  } },
}
local made = {}
for i = 1, #parts do
  local part = parts[SIDE == "right" and #parts + 1 - i or i]
  made[part[1]] = pill_part(part[1], part[2])
end
local now, when, exam, concern = made["now"], made["now.when"], made["now.exam"], made["now.concern"]

if SIDE == "right" then
  L.bracket("now.pill", { now.name, when.name, exam.name, concern.name }, "right")
else
  sbar.add("bracket", "now.pill", { now.name, when.name, exam.name, concern.name }, { background = L.pill })
end

local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "now.row." .. i, {
    position = "popup." .. now.name,
    drawing = false,
    icon = { font = L.fonts.key, color = L.c("subtle"), width = 124, padding_left = L.row.inset },
    label = { font = L.fonts.row, color = L.c("text"), padding_right = L.row.trail },
    background = { height = 26 },
  })
end

local state = { items = {}, deadlines = {}, concerns = {}, exams = {} }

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

-- Days until an exam within the week, 0 on its day; nil once it's over or further off. noah-os
-- dates most exams by the day, due at the midnight it starts, so it isn't over until that day is.
local function exam_days(e, t)
  local d = math.max(0, days(e.due, t))
  if t < e.ends and d <= EXAM_DAYS then return d end
end

-- When an exam stops counting: its expires, else the end of its day for a day exam, else its due.
local function exam_ends(due, kind, expires)
  if expires then return expires end
  if kind ~= "day" then return due end
  local d = os.date("*t", due)
  return os.time({ year = d.year, month = d.month, day = d.day + 1, hour = 0 })
end

-- Why the day shown may be wrong, and how old it is: today.json stopped changing (noah-os isn't
-- running its tick), or the calendar behind the agenda is old.
local function staleness(t)
  local file = state.generated and t - state.generated
  if file and file > STALE then
    return "Last updated " .. on_day(state.generated, t) .. ", " .. U.ago(file) .. " ago", file
  end
  if state.calendar then
    return "Calendar last fetched " .. on_day(state.calendar, t), t - state.calendar
  end
end

-- The popup's lines, each { time column, text, color }: one set per row, so an open popup
-- doesn't flicker as it refreshes.
-- A long line ends in an ellipsis, not cut off mid-word at the popup's edge.
local function show_rows(lines)
  for i = 1, ROWS do
    local l = lines[i]
    rows[i]:set(l and { drawing = true, icon = { string = l[1] }, label = { string = U.cut(l[2], 64), color = l[3] } }
      or { drawing = false })
  end
end

local function hide_all()
  for _, item in ipairs({ now, when, exam, concern }) do item:set({ drawing = false }) end
  show_rows({})
end

local function render()
  if state.broken then
    hide_all()
    now:set({ drawing = true, icon = { string = L.glyph.alert, color = L.c("subtle") },
              label = { string = "Can't read today.json", color = L.c("subtle"), padding_right = L.inset } })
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
    title = private and (PRIVATE_NOW[current.kind] or "Now") or U.cut(current.title, TITLE)
    cut = not private and utf8.len(current.title or "") ~= nil and utf8.len(current.title) > TITLE
    sub = "until " .. U.clock(current.stop)
  elseif next_ then
    local soon = next_.start - t < 15 * 60
    local today = days(next_.start, t) == 0
    icon = today and (icon_for[next_.kind] or L.glyph.next) or L.glyph.moon
    color = soon and L.c("gold") or L.c("iris")
    title = private and (PRIVATE_NEXT[next_.kind] or "Next") or U.cut(next_.title, TITLE)
    cut = not private and utf8.len(next_.title or "") ~= nil and utf8.len(next_.title) > TITLE
    sub = next_.start - t < 3 * 3600 and U.until_(next_.start, t)
      or (today and "at " or "") .. on_day(next_.start, t)
    if next_.kind == "deadline" then sub = "due " .. on_day(next_.start, t) end
  else
    icon, color, title, sub = L.glyph.moon, L.c("subtle"), "Done for today", ""
  end
  if stale_age then sub = (sub == "" and "" or sub .. " · ") .. "stale " .. U.ago(stale_age) end
  -- Private mode shows on the pill itself: its icon becomes a closed eye.
  if private then icon, color = L.glyph.hidden, L.c("iris") end
  -- Stale, the pill goes quiet but for its time, which says how old in gold.
  local function tone(c) return stale_age and L.c("subtle") or c end
  now:set({ drawing = true, icon = { string = icon, color = tone(color) },
            label = { string = title, color = tone(L.c("bright")), padding_right = sub ~= "" and L.join or L.inset } })
  when:set({ drawing = sub ~= "", label = { string = sub, color = stale_age and L.c("gold") or L.c("subtle") } })

  -- The nearest exam within a week (state.exams is in due order), named by its title only while
  -- not private.
  local soonest, soonest_d
  for _, e in ipairs(state.exams) do
    soonest_d = exam_days(e, t)
    if soonest_d then soonest = e break end
  end
  exam:set(soonest and {
    drawing = true,
    icon = { color = tone(L.c("gold")) },
    label = { string = ((not private and soonest.title ~= "") and exam_title(soonest.title) or "exam")
      .. " " .. exam_when(soonest_d), color = tone(L.c("gold")) },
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
  if private and P.why ~= "" then add("private", P.why, L.c("iris")) end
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
    local d = exam_days(e, t)
    if d then add(exam_when(d), P.text(e.title, "an exam"), L.c("gold")) end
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
    add("", "+" .. more .. " more in the portal", L.c("subtle"))
  end
  show_rows(lines)
end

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
          local due = U.iso(f[2])
          s.exams[#s.exams + 1] = { due = due, ends = exam_ends(due, f[3], U.iso(f[4])), title = f[5] }
        end
      end
      -- The concerns stay in noah-os's order, the portal's.
      if s.items then
        table.sort(s.items, function(a, b) return a.start < b.start end)
        table.sort(s.exams, function(a, b) return a.due < b.due end)
      end
      state = s
      render()
    end)
end

-- Fits the title to the room: once the pill and the pills either side have drawn, it measures
-- the room the middle may take (room.lua) against the pill's width now, and takes the difference
-- in characters of the label font off the title, or gives them back while it's cut. A change
-- renders again and measures again, so it settles in a step or two; a measure that changes
-- nothing ends it.
local CHAR = L.text_width(1, 1, L.fonts.label.size)
local render_only = render
local fitting = 0
local function fit(depth)
  if U.notch then return end
  fitting = fitting + 1
  local mine = fitting
  sbar.delay(0.25, function()
    if mine ~= fitting then return end
    local room, pill = R.center(), R.frame("now.pill")
    if not room or not pill then return end
    local slack = room - pill.w
    local want = TITLE
    if slack < 0 then
      want = math.max(TITLE_MIN, TITLE - math.ceil(-slack / CHAR))
    elseif cut and slack >= CHAR then
      want = math.min(TITLE_MAX, TITLE + math.floor(slack / CHAR))
    end
    if want ~= TITLE and (depth or 0) < 3 then
      TITLE = want
      render_only()
      fit((depth or 0) + 1)
    end
  end)
end

render = function()
  render_only()
  fit()
end

now:subscribe({ "routine", "forced" }, render)
now:subscribe("bar_room", function() fit() end)
now:subscribe({ "noah_today", "system_woke" }, refresh)
local lit = L.interactive("now.pill", { now, when, exam, concern })
U.hover(now, { now, when, exam, concern }, {
  on_open = function()
    lit.open(true)
    render()
  end,
  on_close = function() lit.open(false) end,
})

-- Private mode shows on the pill: the closed eye, and an iris edge.
P.watch(function(on)
  lit.private(on)
  render()
end)

-- today.json changes at most every 10 minutes; Hammerspoon's watch makes this a backstop.
sbar.add("item", "now.refresh", { drawing = false, update_freq = 300, updates = true })
  :subscribe("routine", refresh)
refresh()
