-- The Studio: CPU as a small framed trace with its percentage, then memory pressure (the number
-- that says whether there's room to run more; "used" counts cache), tinted when macOS starts to
-- squeeze. From the sensor log (apps/studio-sensors) every 10 seconds; on a Mac that isn't the
-- Studio, from `studio-stats --json` over ssh every 30. Hover for power, temperatures and who is
-- using it.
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
  (["Heat", "CPU \(.temp_c.cpu | floor)°C · GPU \(.temp_c.gpu | floor)°C · fans \(.fans_rpm | map(tostring) | join(", ")) rpm"] | @tsv),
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
end

-- One hover for the whole pill: moving from CPU to memory mustn't close and reopen the popup,
-- so a leave waits a moment for the other half to claim the pointer.
local inside = 0
local function enter()
  inside = inside + 1
  cpu:set({ popup = { drawing = true } })
end
local function leave()
  inside = math.max(0, inside - 1)
  sbar.delay(0.12, function()
    if inside == 0 then cpu:set({ popup = { drawing = false } }) end
  end)
end

cpu:subscribe({ "routine", "forced", "system_woke" }, update)
for _, it in ipairs({ cpu, mem }) do
  it:subscribe("mouse.entered", enter)
  it:subscribe("mouse.exited", leave)
end
cpu:subscribe("mouse.exited.global", function()
  inside = 0
  cpu:set({ popup = { drawing = false } })
end)
update()
