-- The Studio: a CPU trace, then memory pressure (the number that says whether there's room to
-- run more; "used" counts cache), tinted when macOS starts to squeeze. From the sensor log
-- (apps/studio-sensors) every 10 seconds; on a Mac that isn't the Studio, from `studio-stats`
-- over ssh every 30. Hover for power, temperatures and who is using it.
local L = require("lilac")
local U = require("util")

local DIR = os.getenv("STUDIO_SENSORS_DIR") or "/Users/Shared/studio-sensors"
local LOCAL = os.execute("test -d " .. U.quote(DIR))
local FIELDS = [[[.t, .cpu_pct, .gpu_pct, .mem.pressure_pct, .mem.pressure_level, .power_w.all,
  .power_w.sys, .temp_c.cpu, .mem.swap_gb] | @tsv]]
local READ = LOCAL and ("jq -r " .. U.quote(FIELDS) .. " " .. U.quote(DIR .. "/latest.json") .. " 2>/dev/null")
  or (U.home .. "/.dotfiles/home/bin/studio-stats --json 2>/dev/null | jq -r " .. U.quote(FIELDS))
local WHO = U.home .. "/.dotfiles/home/bin/studio-stats 2>/dev/null"

local cpu = sbar.add("graph", "studio.cpu", 48, {
  position = "right",
  graph = { color = L.c("foam"), fill_color = L.c("foam", 0.18), line_width = 1.2 },
  background = { height = 18, color = 0x00000000, drawing = true },
  icon = { string = L.glyph.chip, color = L.c("subtle"), padding_left = 12, padding_right = 6 },
  label = { string = "…", font = L.text(12.5, "Medium"), color = L.c("text"), width = 42, align = "right",
            padding_left = 6, padding_right = 4 },
  update_freq = LOCAL and 10 or 30,
  padding_left = L.gap,
  popup = { align = "right" },
})

local mem = sbar.add("item", "studio.mem", {
  position = "right",
  icon = { string = L.glyph.gauge, color = L.c("foam"), padding_left = 6, padding_right = 4 },
  label = { string = "…", font = L.text(12.5, "Medium"), color = L.c("text"), padding_right = 12 },
  padding_right = L.gap,
})

-- Right items are added from the edge inward, so the bracket lists them in screen order.
sbar.add("bracket", "studio", { mem.name, cpu.name }, { background = L.pill })

local ROWS = 8
local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "studio.row." .. i, {
    position = "popup." .. cpu.name,
    drawing = false,
    icon = { drawing = false },
    label = { font = L.text(12.0, "Regular"), color = L.c("text"), padding_left = 14, padding_right = 14 },
    background = { height = 22 },
  })
end

local level_color = { [0] = "foam", [1] = "gold", [2] = "love" }

local function update()
  sbar.exec(READ, function(out)
    local f = U.rows(out)[1]
    if not f or not f[2] then
      cpu:set({ label = { string = "–", color = L.c("muted") } })
      mem:set({ label = { string = "–", color = L.c("muted") }, icon = { color = L.c("muted") } })
      return
    end
    local stale = (os.time() - (U.iso(f[1]) or 0)) > 60
    local c, p, lvl = tonumber(f[2]) or 0, tonumber(f[4]) or 0, tonumber(f[5]) or 0
    cpu:push({ math.min(1, c / 100) })
    cpu:set({ label = { string = string.format("%d%%", math.floor(c + 0.5)), color = stale and L.c("muted") or L.c("text") } })
    mem:set({
      icon = { color = stale and L.c("muted") or L.c(level_color[lvl] or "foam") },
      label = { string = string.format("%d%%", p), color = stale and L.c("muted") or L.c("text") },
    })
  end)
end

local function details()
  sbar.exec(WHO, function(out)
    local i = 0
    for line in tostring(out or ""):gmatch("[^\n]+") do
      i = i + 1
      if i > ROWS then break end
      rows[i]:set({ drawing = true, label = { string = line:gsub("^%s+", "") } })
    end
    for j = i + 1, ROWS do rows[j]:set({ drawing = false }) end
  end)
end

cpu:subscribe({ "routine", "forced", "system_woke" }, update)
for _, it in ipairs({ cpu, mem }) do
  it:subscribe("mouse.entered", function() details(); cpu:set({ popup = { drawing = true } }) end)
  it:subscribe({ "mouse.exited", "mouse.exited.global" }, function() cpu:set({ popup = { drawing = false } }) end)
end
update()
