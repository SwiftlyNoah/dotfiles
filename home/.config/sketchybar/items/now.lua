-- The now line, in the middle: what's on right now, else what's next and how soon, with the
-- day's urgent concerns beside it. From today.json, which noah-os rewrites every 10 minutes
-- (Hammerspoon sends `noah_today` the moment it does). Hover for the rest of the day and the
-- concerns; click for the portal's Today. Private mode keeps the times and counts, never names.
-- On an account that can't read today.json (a friend's), none of this draws. On a Mac with a
-- notch it sits just right of the notch instead of behind it.
local L = require("lilac")
local U = require("util")
local P = require("items.privacy")

local TODAY = U.home .. "/me/_system/today.json"
local ROWS = 7
-- How much of a title fits: less beside a MacBook's notch, where the right side is shared.
local TITLE = U.notch and 22 or 34

-- One jq run per refresh: concern counts and titles, timed agenda items, all-day deadlines.
local QUERY = [[
  ["C", ([.concerns[] | select(.severity == "high")] | length),
        ([.concerns[] | select(.severity == "medium")] | length)] ,
  (.concerns[] | select(.severity == "high" or .severity == "medium")
     | ["K", .severity, .title, (.next_action // "")]),
  (.agenda[] | select((.all_day | not) and .start != null)
     | ["A", .start, (.end // ""), .kind, .area, .title, (.location // "")]),
  (.agenda[] | select(.all_day == true) | ["D", .kind, .area, .title])
  | @tsv
]]

sbar.add("event", "noah_today")

local icon_for = {
  class = L.glyph.class,
  deadline = L.glyph.deadline,
  event = L.glyph.event,
}

local now = sbar.add("item", "now", {
  position = U.notch and "e" or "center",
  drawing = false,
  update_freq = 30,
  icon = { string = L.glyph.next, color = L.c("foam"), padding_left = 12, padding_right = 6 },
  label = { font = L.text(13.0, "Medium"), color = L.c("bright"), padding_right = 4 },
  click_script = "open -g 'noahsmac://portal'",
  popup = { align = "center" },
})

local when = sbar.add("item", "now.when", {
  position = U.notch and "e" or "center",
  drawing = false,
  icon = { drawing = false },
  label = { font = L.text(13.0, "Regular"), color = L.c("subtle"), padding_left = 2, padding_right = 12 },
  click_script = "open -g 'noahsmac://portal'",
})

local concern = sbar.add("item", "now.concern", {
  position = U.notch and "e" or "center",
  drawing = false,
  icon = { string = L.glyph.alert, color = L.c("love"), padding_left = 4, padding_right = 4 },
  label = { font = L.text(12.5, "SemiBold"), color = L.c("love"), padding_left = 0, padding_right = 12 },
  click_script = "open -g 'noahsmac://portal'",
})

sbar.add("bracket", "now.pill", { now.name, when.name, concern.name }, { background = L.pill })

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

local state = { items = {}, deadlines = {}, concerns = {}, high = 0, medium = 0, loaded = false }

local function render()
  if not state.loaded then
    now:set({ drawing = false })
    when:set({ drawing = false })
    concern:set({ drawing = false })
    return
  end
  local t = os.time()
  local current, next_
  for _, it in ipairs(state.items) do
    if it.kind ~= "deadline" and it.start <= t and it.stop and t < it.stop then
      current = current or it
    elseif it.start > t and not next_ then
      next_ = it
    end
  end
  local private = P.private()
  local title, sub, icon, color
  if current then
    icon, color = icon_for[current.kind] or L.glyph.event, L.c("foam")
    title = private and "Now" or U.cut(current.title, TITLE)
    sub = "until " .. U.clock(current.stop)
  elseif next_ then
    local soon = next_.start - t < 15 * 60
    icon, color = icon_for[next_.kind] or L.glyph.next, soon and L.c("gold") or L.c("iris")
    title = private and "Next" or U.cut(next_.title, TITLE)
    sub = next_.start - t < 3 * 3600 and U.until_(next_.start, t) or ("at " .. U.clock(next_.start))
    if next_.kind == "deadline" then sub = "due " .. U.clock(next_.start) end
  else
    icon, color, title, sub = L.glyph.moon, L.c("muted"), "Nothing else today", ""
  end
  -- Private mode shows on the pill itself: its icon becomes a closed eye.
  if private then icon, color = L.glyph.hidden, L.c("muted") end
  now:set({ drawing = true, icon = { string = icon, color = color }, label = { string = title } })
  when:set({ drawing = sub ~= "", label = { string = sub } })
  concern:set({ drawing = state.high > 0, label = { string = tostring(state.high) } })

  -- The popup: what's left today, then the concerns.
  local lines = {}
  for _, it in ipairs(state.items) do
    if (it.stop or it.start) >= t and #lines < 4 then
      lines[#lines + 1] = {
        U.clock(it.start),
        private and (it.area .. " " .. it.kind) or it.title,
        it == current and L.c("foam") or L.c("text"),
      }
    end
  end
  for _, d in ipairs(state.deadlines) do
    if #lines < 5 then
      lines[#lines + 1] = { "today", private and (d.area .. " deadline") or d.title, L.c("gold") }
    end
  end
  for _, c in ipairs(state.concerns) do
    if #lines < ROWS then
      lines[#lines + 1] = {
        c.severity == "high" and "act now" or "soon",
        private and "a concern" or c.title,
        L.c(L.severity[c.severity]),
      }
    end
  end
  for i = 1, ROWS do
    local l = lines[i]
    rows[i]:set(l and { drawing = true, icon = { string = l[1] }, label = { string = l[2], color = l[3] } }
      or { drawing = false })
  end
end

local function refresh()
  sbar.exec("jq -r " .. U.quote(QUERY) .. " " .. U.quote(TODAY) .. " 2>/dev/null", function(out)
    local items, deadlines, concerns, high, medium = {}, {}, {}, 0, 0
    local rows_ = U.rows(out)
    for _, f in ipairs(rows_) do
      if f[1] == "C" then
        high, medium = tonumber(f[2]) or 0, tonumber(f[3]) or 0
      elseif f[1] == "K" then
        concerns[#concerns + 1] = { severity = f[2], title = f[3], action = f[4] }
      elseif f[1] == "A" then
        local start = U.iso(f[2])
        if start then
          items[#items + 1] = { start = start, stop = U.iso(f[3]), kind = f[4], area = f[5], title = f[6] }
        end
      elseif f[1] == "D" and f[2] == "deadline" then
        deadlines[#deadlines + 1] = { area = f[3], title = f[4] }
      end
    end
    table.sort(items, function(a, b) return a.start < b.start end)
    table.sort(concerns, function(a, b) return a.severity < b.severity end) -- high before medium
    state = { items = items, deadlines = deadlines, concerns = concerns, high = high, medium = medium,
              loaded = #rows_ > 0 }
    render()
  end)
end

now:subscribe({ "routine", "forced", "system_woke" }, render)
now:subscribe("noah_today", refresh)
now:subscribe("system_woke", refresh)
now:subscribe("mouse.entered", function() now:set({ popup = { drawing = true } }) end)
now:subscribe({ "mouse.exited", "mouse.exited.global" }, function() now:set({ popup = { drawing = false } }) end)
when:subscribe("mouse.entered", function() now:set({ popup = { drawing = true } }) end)
when:subscribe({ "mouse.exited", "mouse.exited.global" }, function() now:set({ popup = { drawing = false } }) end)

P.watch(function() render() end)

-- today.json changes at most every 10 minutes; Hammerspoon's watch makes this a backstop.
sbar.add("item", "now.refresh", { drawing = false, update_freq = 300, updates = true })
  :subscribe("routine", refresh)
refresh()
