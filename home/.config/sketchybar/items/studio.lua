-- The Studio: CPU as a small framed trace with its percentage, then memory pressure (the number
-- that says whether there's room to run more; "used" counts cache), tinted when macOS starts to
-- squeeze. From the sensor log (apps/studio-sensors) every 10 seconds; on a Mac that isn't the
-- Studio, from `studio-stats --json` over ssh every 30. Hover for power, temperatures, the fans
-- and who is using it; click to pin it open and set the fans (fan-speed, apps/fan-control):
-- a speed, for how long, or back to automatic.
local L = require("lilac")
local U = require("util")

local DIR = os.getenv("STUDIO_SENSORS_DIR") or "/Users/Shared/studio-sensors"
local LOCAL = os.execute("test -d " .. U.quote(DIR))
local SOURCE = LOCAL and ("cat " .. U.quote(DIR .. "/latest.json"))
  or (U.home .. "/.dotfiles/home/bin/studio-stats --json")
-- One jq run: the pill's numbers on the first line, the popup's rows after it.
local FIELDS = [[
  ([.t, .cpu_pct, .mem.pressure_pct, .mem.pressure_level] | @tsv),
  (["Power", "\(.power_w.all | floor) W chip · \(.power_w.sys | floor) W whole Mac"] | @tsv),
  (["CPU", "\(.cpu_pct | floor)%  ·  performance \(.pcpu_pct | floor)%, efficiency \(.ecpu_pct | floor)%"] | @tsv),
  (["GPU", "\(.gpu_pct | floor)%  ·  \(.gpu_mhz) MHz"] | @tsv),
  (["Memory", "\(.mem.pressure_pct)% pressure  ·  about \((.mem.total_gb * (100 - .mem.pressure_pct) / 100) | floor) of \(.mem.total_gb | floor) GB free" + (if .mem.swap_gb > 0 then "  ·  swap \(.mem.swap_gb) GB" else "" end)] | @tsv),
  (["Heat", "CPU \(.temp_c.cpu | floor)°C · GPU \(.temp_c.gpu | floor)°C"] | @tsv),
  (.users | to_entries | sort_by(-.value.cpu_pct) | .[] | ["who:" + .key, "\(.value.cpu_pct)% CPU · \(.value.mem_gb | floor) GB"] | @tsv),
  (.top[]? | ["top:" + .name, "\(.user) · \(.cpu_pct)% CPU"] | @tsv)
]]

local level_color = { [0] = "foam", [1] = "gold", [2] = "love" }

-- Right items are added from the screen's edge inward: memory first, then CPU, so CPU reads first.
local mem = sbar.add("item", "studio.mem", {
  position = "right",
  icon = { string = L.glyph.gauge, color = L.c("foam"), padding_left = 6, padding_right = 4 },
  label = { string = "…", font = L.text(12.5, "Medium"), color = L.c("text"), padding_left = 0, padding_right = 12 },
  padding_right = L.gap,
})

local cpu = sbar.add("graph", "studio.cpu", 36, {
  position = "right",
  update_freq = LOCAL and 10 or 30,
  graph = { color = L.c("foam"), fill_color = L.c("foam", 0.22), line_width = 1.2 },
  -- The background sets the trace's height and centers it on the band; it's clear, so only the
  -- trace shows.
  background = { height = 14, drawing = true, color = 0x00000000 },
  icon = { string = L.glyph.chip, color = L.c("subtle"), padding_left = 12, padding_right = 4 },
  label = { string = "…", font = L.text(12.5, "Medium"), color = L.c("text"), padding_left = 6,
            padding_right = 6, width = 38, align = "left" },
  padding_left = L.gap,
  popup = { align = "right" },
})

sbar.add("bracket", "studio", { mem.name, cpu.name }, { background = L.pill })

-- The popup: one row per figure, then who is using the Mac and its busiest processes.
local ROWS = 12
local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "studio.row." .. i, {
    position = "popup." .. cpu.name,
    drawing = false,
    icon = { font = L.text(12.5, "Medium"), color = L.c("subtle"), width = 140, padding_left = 14, max_chars = 15 },
    label = { font = L.text(12.5, "Regular"), color = L.c("text"), padding_right = 16, max_chars = 70 },
  })
end

-- The fans: their speed and who has them, then the controls (only on the Mac that runs
-- fan-control). Speeds are % of the fans' top speed.
local FAN_STATE = "/Users/Shared/fan-control.json"
local FAN_SPEED = U.quote(U.home .. "/.dotfiles/home/bin/fan-speed")
local HAS_FANS = os.execute("test -f " .. U.quote(FAN_STATE))
-- A click on the duration cycles through these; the slider uses whichever shows.
local DURATIONS = { { "15 minutes", "15m" }, { "an hour", "1h" }, { "4 hours", "4h" }, { "until I change it", nil } }
local duration = 2
local fan_row, fan_slider, fan_for, fan_auto, show_fans
if HAS_FANS then
  local function popup_row(name, opts)
    opts.position = "popup." .. cpu.name
    opts.icon = opts.icon or {}
    opts.icon.font, opts.icon.width, opts.icon.padding_left = L.text(12.5, "Medium"), 140, 14
    opts.label = opts.label or {}
    opts.label.font, opts.label.padding_right = opts.label.font or L.text(12.5, "Regular"), 16
    return sbar.add("item", "studio.fan." .. name, opts)
  end
  fan_row = popup_row("state", { icon = { string = "Fans", color = L.c("subtle") }, label = { string = "…" } })
  fan_slider = sbar.add("slider", "studio.fan.slider", 200, {
    position = "popup." .. cpu.name,
    slider = {
      highlight_color = L.c("foam"),
      background = { height = 6, corner_radius = 3, color = L.c("overlay") },
      knob = { string = "\u{F09DE}", font = L.text(16.0), color = L.c("bright") },
    },
    icon = { string = "Set speed", font = L.text(12.5, "Medium"), color = L.c("muted"), width = 140, padding_left = 14 },
    background = { height = 28, color = 0x00000000 },
    padding_right = 16,
  })
  fan_for = popup_row("for", { icon = { string = "For", color = L.c("muted") }, label = { string = DURATIONS[duration][1], color = L.c("iris") } })
  fan_auto = popup_row("auto", { icon = { string = "" }, label = { string = "Back to automatic", color = L.c("iris") } })

  fan_slider:subscribe("mouse.clicked", function(env)
    local p = math.floor(tonumber(env.PERCENTAGE) or 0)
    local d = DURATIONS[duration][2]
    sbar.exec(FAN_SPEED .. " " .. p .. (d and (" " .. d) or "") .. " >/dev/null")
    sbar.delay(2.5, function() show_fans() end)
  end)
  fan_for:subscribe("mouse.clicked", function()
    duration = duration % #DURATIONS + 1
    fan_for:set({ label = { string = DURATIONS[duration][1] } })
  end)
  fan_auto:subscribe("mouse.clicked", function()
    sbar.exec(FAN_SPEED .. " auto >/dev/null")
    sbar.delay(2.5, function() show_fans() end)
  end)
end

local FAN_FIELDS = [[[.mode, (.percent // -1), (.until // 0), (.why // ""),
  ((.fans // []) | if length > 0 then (map(.percent) | add / length | floor) else -1 end),
  ((.fans // []) | map(.rpm | floor | tostring) | join(", "))] | @tsv]]

show_fans = function()
  if not HAS_FANS then return end
  sbar.exec("jq -r " .. U.quote(FAN_FIELDS) .. " " .. U.quote(FAN_STATE) .. " 2>/dev/null", function(out)
    local f = U.rows(out)[1]
    if not f then return end
    local mode, set, until_, why, now_pct, rpms = f[1], tonumber(f[2]) or -1, tonumber(f[3]) or 0, f[4] or "", tonumber(f[5]) or -1, f[6] or ""
    local text
    if mode == "manual" then
      text = string.format("%d%% · set to %d%% %s", now_pct, set, until_ > 0 and ("until " .. U.clock(until_)) or "until changed")
    else
      text = string.format("%d%% · automatic", now_pct) .. (why ~= "" and ("  ·  " .. why) or "")
    end
    fan_row:set({ label = { string = text .. "  ·  " .. rpms .. " rpm", color = mode == "manual" and L.c("foam") or L.c("text") } })
    fan_slider:set({ slider = { percentage = mode == "manual" and set or now_pct } })
    fan_auto:set({ drawing = mode == "manual" })
  end)
end

local function show(out)
  local list = U.rows(out)
  local f = list[1]
  if not f or not f[2] then
    cpu:set({ label = { string = "–", color = L.c("muted") } })
    mem:set({ label = { string = "–", color = L.c("muted") }, icon = { color = L.c("muted") } })
    return
  end
  local stale = (os.time() - (U.iso(f[1]) or 0)) > 60
  local c, p, lvl = tonumber(f[2]) or 0, tonumber(f[3]) or 0, tonumber(f[4]) or 0
  local text = stale and L.c("muted") or L.c("text")
  cpu:push({ math.min(1, c / 100) })
  cpu:set({ label = { string = string.format("%d%%", math.floor(c + 0.5)), color = text } })
  mem:set({
    icon = { color = stale and L.c("muted") or L.c(level_color[lvl] or "foam") },
    label = { string = string.format("%d%%", p), color = text },
  })
  for i = 1, ROWS do
    local r = list[i + 1]
    if r then
      local key, value = r[1], r[2] or ""
      local who, top = key:match("^who:(.*)$"), key:match("^top:(.*)$")
      rows[i]:set({
        drawing = true,
        icon = { string = who or top or key, color = (who or top) and L.c("muted") or L.c("subtle") },
        label = { string = value, color = (who or top) and L.c("subtle") or L.c("text") },
      })
    else
      rows[i]:set({ drawing = false })
    end
  end
end

local function update()
  sbar.exec(SOURCE .. " 2>/dev/null | jq -r " .. U.quote(FIELDS), show)
  show_fans()
end

-- One hover for the whole pill: moving from CPU to memory mustn't close and reopen the popup,
-- so a leave waits a moment for the other half to claim the pointer.
-- A click pins it open, for the fan controls; a click outside the bar closes it.
local inside, pinned = 0, false
local function enter()
  inside = inside + 1
  show_fans()
  cpu:set({ popup = { drawing = true } })
end
local function leave()
  inside = math.max(0, inside - 1)
  sbar.delay(0.12, function()
    if inside == 0 and not pinned then cpu:set({ popup = { drawing = false } }) end
  end)
end
local function click()
  pinned = not pinned
  show_fans()
  cpu:set({ popup = { drawing = pinned or inside > 0 } })
end

cpu:subscribe({ "routine", "forced", "system_woke" }, update)
for _, it in ipairs({ cpu, mem }) do
  it:subscribe("mouse.entered", enter)
  it:subscribe("mouse.exited", leave)
  it:subscribe("mouse.clicked", click)
end
cpu:subscribe("mouse.exited.global", function()
  inside, pinned = 0, false
  cpu:set({ popup = { drawing = false } })
end)
update()
