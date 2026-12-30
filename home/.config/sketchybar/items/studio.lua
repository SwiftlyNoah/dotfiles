-- The Studio: CPU as a small framed trace with its percentage, then memory pressure (the number
-- that says whether there's room to run more; "used" counts cache), tinted when macOS starts to
-- squeeze, and the disk only when less than a tenth of it is free. From the sensor log
-- (apps/studio-sensors) every 10 seconds; on a Mac that isn't the Studio, from
-- `studio-stats --json` over ssh every 30. Hover for power, temperatures, the disk, the fans and
-- who is using it; click to pin it open and set the fans (fan-speed, apps/fan-control): a speed,
-- for how long, or back to automatic.
local L = require("lilac")
local R = require("room")
local U = require("util")
local P = require("items.privacy")

local DIR = os.getenv("STUDIO_SENSORS_DIR") or "/Users/Shared/studio-sensors"
local LOCAL = os.execute("test -d " .. U.quote(DIR))
-- fan-control's state; FAN_CONTROL_STATE moves it, for a test.
local FAN_STATE = os.getenv("FAN_CONTROL_STATE") or "/Users/Shared/fan-control.json"
local HAS_FANS = os.execute("test -f " .. U.quote(FAN_STATE))

-- One jq run reads the sensors and the fans together, telling them apart by their fields. Every
-- line starts with what it is: "now" for the pill, "fans", or a popup row's name.
local FIELDS = [[
  [inputs] as $in
  | ($in | map(objects | select(has("mode"))) | .[0]) as $fan
  | ($in | map(objects | select(has("cpu_pct"))) | .[0]) as $s
  | ($fan | select(.) | ["fans", .mode, (.percent // -1), (.until // 0), (.why // ""),
      ((.fans // []) | if length > 0 then (map(.percent) | add / length | floor) else -1 end),
      ((.fans // []) | map(.rpm | floor | tostring) | join(", "))] | @tsv),
    ($s | select(.) |
      (["now", .t, .cpu_pct, .mem.pressure_pct, .mem.pressure_level] | @tsv),
      (["Power", "\(.power_w.all | floor) W chip · \(.power_w.sys | floor) W whole Mac"] | @tsv),
      (["CPU", "\(.cpu_pct | floor)% · performance \(.pcpu_pct | floor)%, efficiency \(.ecpu_pct | floor)%"] | @tsv),
      (["GPU", "\(.gpu_pct | floor)% · \(.gpu_mhz) MHz"] | @tsv),
      (["Memory", "\(.mem.pressure_pct)% pressure · about \((.mem.total_gb * (100 - .mem.pressure_pct) / 100) | floor) of \(.mem.total_gb | floor) GB free" + (if .mem.swap_gb > 0 then " · swap \(.mem.swap_gb) GB" else "" end)] | @tsv),
      (["Heat", "CPU \(.temp_c.cpu | floor)°C · GPU \(.temp_c.gpu | floor)°C"] | @tsv),
      (.users | to_entries | sort_by(-.value.cpu_pct) | .[] | ["who:" + .key, "\(.value.cpu_pct)% CPU · \(.value.mem_gb | floor) GB"] | @tsv),
      (.top[]? | ["top:" + .name, "\(.user) · \(.cpu_pct)% CPU"] | @tsv))
]]
local inputs = LOCAL and U.quote(DIR .. "/latest.json") or "-"
if HAS_FANS then inputs = inputs .. " " .. U.quote(FAN_STATE) end
local READ = (LOCAL and "" or (U.quote(U.home .. "/.dotfiles/home/bin/studio-stats") .. " --json 2>/dev/null | "))
  .. "jq -rn " .. U.quote(FIELDS) .. " " .. inputs .. " 2>/dev/null"

-- The disk: one df every 5 minutes, only on the Studio itself (df elsewhere would be this Mac's).
local DF = "df -k /System/Volumes/Data"
local DF_EVERY = 300
local LOW_DISK = 10 -- % free, below which the pill shows it

local level_color = { [0] = "foam", [1] = "gold", [2] = "love" }

-- Right items are added from the screen's edge inward: the disk first, then memory, then CPU,
-- so CPU reads first. Each figure's label ends L.inset before the next figure's icon, or the
-- pill's end.
local disk = sbar.add("item", "studio.disk", {
  position = "right",
  drawing = false,
  icon = { string = L.glyph.disk, color = L.c("gold"), padding_left = 0 },
  label = { color = L.c("gold") },
})

local mem = sbar.add("item", "studio.mem", {
  position = "right",
  -- The popup hangs from memory, the pill's last figure that always shows, so its right edge
  -- lines up with the pill's as every other popup's does (from CPU it ended 56 pt short).
  popup = { align = "right" },
  icon = { string = L.glyph.gauge, color = L.c("foam"), padding_left = 0 },
  label = { string = "…" },
})

local cpu = sbar.add("graph", "studio.cpu", 36, {
  position = "right",
  update_freq = LOCAL and 10 or 30,
  graph = { color = L.c("foam"), fill_color = L.c("foam", 0.22), line_width = 1.2 },
  -- The background sets the trace's height and centers it on the band; it's clear, so only the
  -- trace shows.
  background = { height = 14, drawing = true, color = 0x00000000 },
  icon = { string = L.glyph.chip, color = L.c("subtle") },
  -- A fixed width, room for "100%" (four 7.8 pt characters of the mono font) and the inset, so the
  -- pills beside it don't shift as it changes.
  -- The trace keeps 2 * L.join from its percentage, so the line never touches the digits.
  label = { string = "…", width = L.join + 32 + L.inset, align = "left", padding_left = 2 * L.join },
})

L.bracket("studio", { disk.name, mem.name, cpu.name }, "right")

-- The popup: one row per figure and the disk, then who is using the Mac and its busiest
-- processes.
-- Every row one width (L.fitter), its key in a column KEY wide; a section's title sits in the
-- key column in the header font, with no value beside it.
local ROWS = 15
local KEY = 140
local fan_slider
local fit = L.fitter({
  on_width = function(total)
    if fan_slider then fan_slider:set({ slider = { width = total - KEY - (L.row.inset - L.join) } }) end
  end,
})
local rows = {}
for i = 1, ROWS do
  local props = {
    position = "popup." .. mem.name,
    drawing = false,
    icon = { font = L.fonts.key, color = L.c("subtle"), width = KEY, padding_left = L.row.inset - L.join, max_chars = 15 },
    label = { font = L.fonts.row, color = L.c("text"), padding_left = L.join, max_chars = 70 },
  }
  rows[i] = fit.add(sbar.add("item", "studio.row." .. i, props), KEY, props)
end

local update
local fan_clears = {}

-- The fans: their speed and who has them, then the controls (only on the Mac that runs
-- fan-control). Speeds are % of the fans' top speed.
local FAN_SPEED = U.quote(U.home .. "/.dotfiles/home/bin/fan-speed")
-- A click on the duration cycles through these; the slider uses whichever shows.
local DURATIONS = { { "15 minutes", "15m" }, { "an hour", "1h" }, { "4 hours", "4h" }, { "until I change it", nil } }
local duration = 2
local fan_row, fan_for, fan_auto
if HAS_FANS then
  local function popup_row(name, opts)
    opts.position = "popup." .. mem.name
    opts.icon = opts.icon or {}
    opts.icon.font = opts.icon.font or L.fonts.key
    opts.icon.width, opts.icon.padding_left = KEY, L.row.inset - L.join
    opts.label = opts.label or {}
    opts.label.font, opts.label.padding_left = opts.label.font or L.fonts.row, L.join
    opts.background = { height = L.row.height, corner_radius = L.row.corner_radius, drawing = false,
                        color = L.highlight_color }
    return fit.add(sbar.add("item", "studio.fan." .. name, opts), KEY, opts)
  end
  popup_row("head", { icon = { string = "Fans", font = L.fonts.head, color = L.c("subtle") }, label = { string = "" } })
  fan_row = popup_row("state", { icon = { string = "Speed", color = L.c("subtle") }, label = { string = "…" } })
  fan_slider = sbar.add("slider", "studio.fan.slider", 200, {
    position = "popup." .. mem.name,
    slider = {
      highlight_color = L.c("foam"),
      background = { height = 6, corner_radius = 3, color = L.c("overlay") },
      knob = { string = "\u{F09DE}", font = L.text(16.0), color = L.c("bright") },
    },
    icon = { string = "Set speed", font = L.fonts.key, color = L.c("muted"), width = KEY,
             padding_left = L.row.inset - L.join },
    label = { drawing = false },
    background = { height = 28, color = 0x00000000 },
    padding_left = L.join,
    padding_right = L.row.inset,
  })
  fan_for = popup_row("for", { icon = { string = "For", color = L.c("muted") }, label = { string = DURATIONS[duration][1], color = L.c("iris") } })
  fan_auto = popup_row("auto", { icon = { string = "" }, label = { string = "Back to automatic", color = L.c("iris") } })
  -- The two rows that act light up under the pointer, as a menu's do.
  local clear_for, clear_auto = L.hover_row(fan_for), L.hover_row(fan_auto)
  fan_clears = { clear_for, clear_auto }

  -- fan-control applies a request within 2 seconds; then read again, without a graph sample.
  local function fan_speed(args)
    sbar.exec(U.cmd(FAN_SPEED .. " " .. args .. " >/dev/null"))
    sbar.delay(2.5, function() update(false) end)
  end
  fan_slider:subscribe("mouse.clicked", function(env)
    local d = DURATIONS[duration][2]
    fan_speed(math.floor(tonumber(env.PERCENTAGE) or 0) .. (d and (" " .. d) or ""))
  end)
  fan_for:subscribe("mouse.clicked", function()
    duration = duration % #DURATIONS + 1
    fan_for:set({ label = { string = DURATIONS[duration][1] } })
  end)
  fan_auto:subscribe("mouse.clicked", function() fan_speed("auto") end)
end

-- A fan figure fan-control couldn't read is -1: it's left out rather than shown as "-1%".
local function show_fans(f)
  if not fan_row or not f then return end
  local mode, set, until_, why = f[2], tonumber(f[3]) or -1, tonumber(f[4]) or 0, f[5] or ""
  local now_pct, rpms = tonumber(f[6]) or -1, f[7] or ""
  local parts = {}
  if now_pct >= 0 then parts[#parts + 1] = now_pct .. "%" end
  if mode == "manual" and set >= 0 then
    parts[#parts + 1] = string.format("set to %d%% %s", set, until_ > 0 and ("until " .. U.clock(until_)) or "until changed")
  else
    parts[#parts + 1] = "automatic"
  end
  if why ~= "" then parts[#parts + 1] = why end
  if rpms ~= "" then parts[#parts + 1] = rpms .. " rpm" end
  fan_row:set({ label = { string = table.concat(parts, L.sep), color = mode == "manual" and L.c("foam") or L.c("text") } })
  fan_slider:set({ slider = { percentage = math.max(0, mode == "manual" and set or now_pct) } })
  fan_auto:set({ drawing = mode == "manual" })
end

-- Disk sizes the way Finder counts them (1 GB is 10^9 bytes).
local function size(kb)
  local gb = kb * 1024 / 1e9
  return gb >= 1000 and string.format("%.1f TB", gb / 1000) or string.format("%d GB", math.floor(gb + 0.5))
end

local free -- { kb, of, pct } from the last df
local function show_disk()
  local low = free ~= nil and free.pct < LOW_DISK
  -- On a snug bar (room.lua) the figure alone: the gold and the disk glyph already say it's low.
  disk:set({ drawing = low, label = { string = low and (size(free.kb) .. (R.snug and "" or " free")) or "" } })
end

local last -- the last read, shown again when private mode changes
local function show(out, sample)
  last = out
  local pill, fans, figures, people, busiest = nil, nil, {}, {}, {}
  for _, r in ipairs(U.rows(out)) do
    local key = r[1]
    if key == "now" then pill = r
    elseif key == "fans" then fans = r
    elseif key:match("^who:") then people[#people + 1] = { key:sub(5), r[2] or "" }
    elseif key:match("^top:") then busiest[#busiest + 1] = { key:sub(5), r[2] or "" }
    else figures[#figures + 1] = { key, r[2] or "" } end
  end
  show_fans(fans)
  -- Popup rows: { key, value, key color, value color }.
  local list = {}
  if pill and tonumber(pill[3]) then
    -- An old sample says so in a quieter color, and stays out of the trace.
    local stale = (os.time() - (U.iso(pill[2]) or 0)) > 60
    local c, p, lvl = tonumber(pill[3]), tonumber(pill[4]) or 0, tonumber(pill[5]) or 0
    local text = stale and "subtle" or "text"
    if sample and not stale then cpu:push({ math.min(1, c / 100) }) end
    cpu:set({ label = { string = string.format("%d%%", math.floor(c + 0.5)), color = L.c(text) } })
    mem:set({
      icon = { color = L.c(stale and "subtle" or level_color[lvl] or "foam") },
      label = { string = string.format("%d%%", p), color = L.c(text) },
    })
    -- Old figures go a step quieter, keys and values both, so each value still reads above its key.
    for _, r in ipairs(figures) do
      list[#list + 1] = { r[1], r[2], stale and "muted" or "subtle", stale and "subtle" or "text" }
    end
  else
    -- No sensor read: the figures go, and the disk row (from df) stays.
    cpu:set({ label = { string = "–", color = L.c("subtle") } })
    mem:set({ label = { string = "–", color = L.c("subtle") }, icon = { color = L.c("subtle") } })
    people, busiest = {}, {}
  end
  if free then
    list[#list + 1] = { "Disk", string.format("%s free of %s" .. L.sep .. "%d%%", size(free.kb), size(free.of), free.pct),
      "subtle", "text" }
  end
  -- Account names and their processes are people's: private mode says only how many.
  local n = #people
  local summary = n > 0 and { { "Who", n == 1 and "1 account" or (n .. " accounts") } } or {}
  -- A section: its title in the key column, in the header font.
  local function section(title) list[#list + 1] = { title, "", "subtle", "text", head = true } end
  if not P.private() and #people > 0 then section("Accounts") end
  for _, r in ipairs(P.text(people, summary)) do list[#list + 1] = { r[1], r[2], "muted", "subtle" } end
  if not P.private() and #busiest > 0 then section("Busiest") end
  for _, r in ipairs(P.text(busiest, {})) do list[#list + 1] = { r[1], r[2], "muted", "subtle" } end
  for i = 1, ROWS do
    local r = list[i]
    rows[i]:set(r and { drawing = true,
                        icon = { string = r[1], color = L.c(r[3]), font = r.head and L.fonts.head or L.fonts.key },
                        label = { string = r[2], color = L.c(r[4]) } }
      or { drawing = false })
  end
end

local disk_at
update = function(sample)
  sbar.exec(READ, function(out) show(out, sample) end)
  if LOCAL and (not disk_at or os.time() - disk_at >= DF_EVERY) then
    disk_at = os.time()
    sbar.exec(DF, function(out)
      local kb_of, kb = tostring(out or ""):match("\n%S+%s+(%d+)%s+%d+%s+(%d+)")
      kb_of, kb = tonumber(kb_of), tonumber(kb)
      free = kb_of and kb_of > 0 and { kb = kb, of = kb_of, pct = math.floor(kb * 100 / kb_of) } or nil
      show_disk()
      if last then show(last, false) end
    end)
  end
end

cpu:subscribe({ "routine", "forced", "system_woke" }, function() update(true) end)
-- One hover for the whole pill; a click pins it open, for the fan controls.
local lit = L.interactive("studio", { cpu, mem, disk })
U.hover(mem, { cpu, mem, disk }, {
  pin = true,
  on_open = function() lit.open(true) end,
  on_close = function()
    lit.open(false)
    for _, clear in ipairs(fan_clears) do clear() end
  end,
})
P.watch(function()
  if last then show(last, false) end
end)
update(true)
