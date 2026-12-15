-- Something broken: noah-os's open alerts (a job failing, a source gone stale), from
-- freshness.json, which every scheduler tick rewrites. The count is of the alerts that ask me to
-- act (severity "action", or none given); notices only follow them in the popup, quieter, and
-- nothing draws while none needs me. When the file stops changing the scheduler itself has
-- stopped, and no alert can say so (the scheduler writes them), so the pill does. Hover for each
-- alert and how to fix it; click for the portal. While private the popup says only how many.
local L = require("lilac")
local U = require("util")
-- A broken privacy module mustn't also hide a stopped scheduler, so without it the pill still
-- draws and its popup stays private.
local ok, P = pcall(require, "items.privacy")
if not ok then P = { private = function() return true end, watch = function() end } end

local FRESHNESS = U.home .. "/me/_system/freshness.json"
-- Three missed 10 minute ticks.
local STOPPED = 30 * 60
local QUERY = [[
  ["G", (.generated_at? // ""), ((.scheduler.tick_age_minutes? // "") | tostring)],
  ((.alerts.open? // [])[]? | objects
     | ["A", (.title // .what // "alert"), (.fix // ""), (.severity // "action")])
  | @tsv
]]

local alerts = sbar.add("item", "alerts", L.pill_item({
  position = "right",
  drawing = false,
  update_freq = 120,
  updates = true,
  icon = { string = L.glyph.alert, color = L.c("love") },
  label = { font = L.fonts.strong, color = L.c("love") },
  click_script = U.open("noahsmac://portal"),
  popup = { align = "right" },
}))

local ROWS = 12
local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "alerts.row." .. i, {
    position = "popup." .. alerts.name,
    drawing = false,
    icon = { drawing = false },
    label = { font = L.fonts.row, color = L.c("text"), padding_left = L.row.inset, padding_right = L.row.trail, max_chars = 80 },
    background = { height = L.row.height - 2 },
  })
end

local state = { action = {}, notice = {} }

local function count(n, what) return n .. " " .. what .. (n == 1 and "" or "s") end

local function render()
  local action, notice, lines = state.action, state.notice, {}
  -- A line: text, its color, and whether it's a fix, set in under its alert.
  local function add(text, color, fix) lines[#lines + 1] = { text, color, fix } end
  local stopped = state.tick and state.tick > STOPPED
  local label, color = tostring(#action), L.c("love")
  if state.broken then
    label, color = "?", L.c("gold")
    add("Can't read freshness.json", L.c("gold"))
  elseif stopped then
    label, color = "scheduler stopped", L.c("gold")
    add("noah-os last ran " .. U.ago(state.tick) .. " ago"
      .. (#action + #notice > 0 and ", so these may be old" or ""), L.c("gold"))
  end
  alerts:set({ drawing = state.broken or stopped or #action > 0,
               icon = { color = color }, label = { string = label, color = color } })

  if P.private() then
    local parts = {}
    if #action > 0 then parts[#parts + 1] = count(#action, "open alert") end
    if #notice > 0 then parts[#parts + 1] = count(#notice, "notice") end
    if #parts > 0 then add(table.concat(parts, " and ") .. ", hidden while private", L.c("subtle")) end
  else
    -- The alerts that need me, each a step above its fix and a step quieter while the scheduler is
    -- stopped, then the notices, quietest.
    local list = {}
    for _, a in ipairs(action) do
      list[#list + 1] = { a, stopped and "subtle" or "text", stopped and "muted" or "subtle" }
    end
    for _, a in ipairs(notice) do list[#list + 1] = { a, "muted", "muted" } end
    local shown = 0
    for i, item in ipairs(list) do
      local a = item[1]
      -- Room for this alert, its fix, and a last line for the rest if any are left.
      if #lines + (a.fix ~= "" and 2 or 1) + (i < #list and 1 or 0) > ROWS then break end
      add(a.title, L.c(item[2]))
      if a.fix ~= "" then add(a.fix, L.c(item[3]), true) end
      shown = i
    end
    if shown < #list then add("+" .. (#list - shown) .. " more in the portal", L.c("subtle")) end
  end
  for i = 1, ROWS do
    local l = lines[i]
    rows[i]:set(l and {
      drawing = true,
      label = { string = l[1], color = l[2], padding_left = l[3] and L.row.inset + 12 or L.row.inset },
    } or { drawing = false })
  end
end

local function update()
  local file = U.quote(FRESHNESS)
  -- A file that's there but not JSON says so (X) instead of passing for "all well".
  sbar.exec("jq -r " .. U.quote(QUERY) .. " " .. file .. " 2>/dev/null || { [ -e " .. file .. " ] && echo X; }",
    function(out)
      local s = { action = {}, notice = {} }
      for _, f in ipairs(U.rows(out)) do
        if f[1] == "X" then
          s = { action = {}, notice = {}, broken = true }
          break
        elseif f[1] == "G" then
          -- How long since the last tick: the file's age plus how old the tick was when written.
          local age = U.age(f[2])
          s.tick = age and age + (tonumber(f[3]) or 0) * 60
        elseif f[1] == "A" then
          -- Any severity but notice counts as one to act on, so a new one never hides an alert.
          table.insert(f[4] == "notice" and s.notice or s.action, { title = f[2], fix = f[3] })
        end
      end
      state = s
      render()
    end)
end

alerts:subscribe({ "routine", "forced", "system_woke", "noah_today" }, update)
local lit = L.interactive(alerts, { alerts })
U.hover(alerts, { alerts }, {
  on_open = function() lit.open(true) end,
  on_close = function() lit.open(false) end,
})
P.watch(function() render() end)
update()
