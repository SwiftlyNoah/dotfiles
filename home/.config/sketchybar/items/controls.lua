-- Controls: what Control Center did, in Lilac Moon, with no permission to grant. A click opens:
--   a volume slider (click the speaker to mute), the sound outputs (the one playing marked),
--   Bluetooth on or off (off takes a second click), and System Settings.
-- The rest of Control Center is in System Settings: Focus, Displays and Wi-Fi have rows here.
-- It asks macOS only while the popup is open; a volume key moves the slider from the level
-- SketchyBar sends with it.
local L = require("lilac")
local U = require("util")
local P = require("items.privacy")

local G = {
  tune = "\u{F062E}",
  check = "\u{F012C}",
  speaker = "\u{F04C3}",
  bluetooth = "\u{F00AF}",
  bluetooth_off = "\u{F00B2}",
  settings = "\u{F0493}",
  volume_off = L.glyph.volume_off,
  volume_low = L.glyph.volume_low,
  volume_mid = L.glyph.volume_mid,
  volume_high = L.glyph.volume_high,
}
local OUTPUTS = 4

local controls = sbar.add("item", "controls", L.pill_item({
  position = "right",
  icon = { string = G.tune, color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "right" },
}))

local function row(name, opts)
  opts.position = "popup." .. controls.name
  opts.background = opts.background or { height = 28 }
  opts.icon = opts.icon or {}
  opts.icon.padding_left = opts.icon.padding_left or 14
  opts.icon.width = opts.icon.width or 30
  opts.label = opts.label or {}
  opts.label.font = opts.label.font or L.fonts.row
  opts.label.padding_right = opts.label.padding_right or 16
  return sbar.add("item", "controls." .. name, opts)
end

-- Sound: a header with the level, the slider, then the outputs.
local sound = row("sound", {
  icon = { string = G.volume_mid, color = L.c("iris") },
  label = { string = "Sound", color = L.c("bright"), font = L.fonts.head },
})

local slider = sbar.add("slider", "controls.volume", 220, {
  position = "popup." .. controls.name,
  slider = {
    highlight_color = L.c("iris"),
    background = { height = 6, corner_radius = 3, color = L.c("overlay") },
    knob = { string = "\u{F09DE}", font = L.text(16.0), color = L.c("bright") },
  },
  background = { height = 28, color = 0x00000000 },
  padding_left = 14,
  padding_right = 16,
})

local outputs = {}
for i = 1, OUTPUTS do
  outputs[i] = row("output." .. i, {
    drawing = false,
    icon = { string = "", color = L.c("foam") },
    label = { color = L.c("text") },
  })
end

local bluetooth = row("bluetooth", {
  icon = { string = G.bluetooth, color = L.c("foam") },
  label = { string = "Bluetooth", color = L.c("text") },
})

-- The rest of Control Center, one click into System Settings each.
for _, place in ipairs({
  { "focus", "\u{F0376}", "Focus…", "com.apple.Focus-Settings.extension" },
  { "displays", "\u{F0379}", "Displays…", "com.apple.Displays-Settings.extension" },
  { "wifi", "\u{F05A9}", "Wi-Fi…", "com.apple.wifi-settings-extension" },
}) do
  row(place[1], {
    icon = { string = place[2], color = L.c("subtle") },
    label = { string = place[3], color = L.c("subtle") },
    click_script = U.cmd("open 'x-apple.systempreferences:" .. place[4] .. "'; " .. U.bar
      .. " --set controls popup.drawing=off"),
  })
end

row("settings", {
  icon = { string = G.settings, color = L.c("subtle") },
  label = { string = "System Settings…", color = L.c("subtle") },
  click_script = U.cmd("open -b com.apple.systempreferences; " .. U.bar .. " --set controls popup.drawing=off"),
})

sbar.add("event", "noah_controls")

-- Rows close the popup through SketchyBar's CLI, so whether it's open is SketchyBar's to say.
local function open()
  local drawing = (controls:query().popup or {}).drawing
  return drawing == true or drawing == "on"
end

local function volume_glyph(v, muted)
  if muted or v == 0 then return G.volume_off end
  return v < 34 and G.volume_low or v < 67 and G.volume_mid or G.volume_high
end

local function show_volume(v, muted)
  sound:set({ icon = { string = volume_glyph(v, muted), color = muted and L.c("muted") or L.c("iris") },
              label = { string = muted and "Sound · muted" or ("Sound · " .. v .. "%") } })
  slider:set({ slider = { percentage = v, highlight_color = muted and L.c("muted") or L.c("iris") } })
end

-- Output names are often a person's ("Wren's AirPods"): private mode numbers them instead.
local playing, names = nil, {}
local function show_outputs()
  for i = 1, OUTPUTS do
    local name = names[i]
    if name then
      local on = name == playing
      outputs[i]:set({
        drawing = true,
        icon = { string = on and G.check or G.speaker, color = on and L.c("foam") or L.c("muted") },
        label = { string = P.text(name, "Output " .. i), color = on and L.c("bright") or L.c("text") },
        click_script = U.cmd("SwitchAudioSource -t output -s " .. U.quote(name)
          .. " >/dev/null; " .. U.bar .. " --trigger noah_controls"),
      })
    else
      outputs[i]:set({ drawing = false })
    end
  end
end
P.watch(show_outputs)

-- SwitchAudioSource's JSON, one device a line: {"name": "…", "type": "output", …}. Escaped quotes
-- stand aside as \1 while the name is matched, so one inside it doesn't cut it short.
local function device(line)
  local name = line:gsub('\\.', function(e) return e == '\\"' and "\1" or e end):match('"name":%s*"([^"]*)"')
  return name and (name:gsub("\1", '"'):gsub("\\(.)", "%1"))
end

-- Bluetooth goes off only on a second click within a few seconds: on a desktop with a Bluetooth
-- mouse, one stray click could leave no way to click it back on.
local bt_on, armed, arms = nil, false, 0
local function show_bluetooth()
  local on = bt_on ~= false
  bluetooth:set({
    icon = { string = on and G.bluetooth or G.bluetooth_off, color = on and L.c("foam") or L.c("muted") },
    label = armed and { string = "Click again to turn Bluetooth off", color = L.c("love") }
      or { string = bt_on == nil and "Bluetooth" or on and "Bluetooth · on" or "Bluetooth · off", color = L.c("text") },
  })
end

local function refresh()
  sbar.exec("osascript -e 'set s to get volume settings' -e 'return (output volume of s as text) & \" \" & (output muted of s as text)'",
    function(out)
      local v, m = tostring(out or ""):match("(%d+)%s+(%a+)")
      show_volume(tonumber(v) or 0, m == "true")
    end)
  -- A plain first line keeps the output text: SbarLua hands back output that parses as JSON as a
  -- table instead.
  sbar.exec("echo outputs; SwitchAudioSource -c -t output -f json 2>/dev/null; echo '--'; "
    .. "SwitchAudioSource -a -t output -f json 2>/dev/null",
    function(out)
      local current, all = tostring(out or ""):match("^outputs\n(.-)%-%-\n(.*)$")
      playing, names = device(current or ""), {}
      for line in (all or ""):gmatch("[^\n]+") do names[#names + 1] = device(line) end
      show_outputs()
    end)
  sbar.exec("blueutil --power 2>/dev/null", function(out)
    bt_on = tostring(out or ""):match("^1") ~= nil
    show_bluetooth()
  end)
end

-- Outputs with no mute control (some USB and HDMI ones) answer `missing value`; asking first
-- keeps the click from failing with -1700, and says so instead.
sound:subscribe("mouse.clicked", function()
  sbar.exec(U.cmd("osascript -e 'set s to get volume settings' -e 'if output muted of s is missing value then return \"none\"' "
    .. "-e 'set volume output muted (not output muted of s)'"), function(out)
    if tostring(out or ""):match("none") then
      sound:set({ label = { string = "Sound · this output can't mute" } })
    else
      refresh()
    end
  end)
end)

slider:subscribe("mouse.clicked", function(env)
  local p = tonumber(env.PERCENTAGE)
  if p then sbar.exec(U.cmd("osascript -e 'set volume output volume " .. math.floor(p) .. "'")) end
end)

bluetooth:subscribe("mouse.clicked", function()
  if bt_on ~= false and not armed then
    armed, arms = true, arms + 1
    local mine = arms
    show_bluetooth()
    -- Only this arming's own delay disarms it, so a fresh one always gets its full 4 seconds.
    sbar.delay(4, function()
      if armed and mine == arms then
        armed = false
        show_bluetooth()
      end
    end)
    return
  end
  armed = false
  sbar.exec(U.cmd("blueutil --power " .. (bt_on == false and "1" or "0") .. "; " .. U.bar .. " --trigger noah_controls"))
end)

controls:subscribe("mouse.clicked", function()
  controls:set({ popup = { drawing = "toggle" } })
  if open() then refresh() end
end)
controls:subscribe("mouse.exited.global", function()
  armed = false
  controls:set({ popup = { drawing = false } })
end)
controls:subscribe("volume_change", function(env)
  local v = tonumber(env.INFO)
  if open() then
    refresh()
  elseif v then
    show_volume(math.floor(v), false)
  end
end)
controls:subscribe("noah_controls", function()
  if open() then refresh() end
end)
