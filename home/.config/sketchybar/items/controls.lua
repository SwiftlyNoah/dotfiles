-- Controls: what Control Center did, in Lilac Moon, with no permission to grant. It opens on hover
-- (a click pins it, menus.lua):
--   a volume slider (click the speaker to mute), the sound outputs (the one playing marked),
--   Bluetooth on or off (off takes a second click), and System Settings.
-- The outputs come from Noah's Mac (apps/noahs-mac, Outputs.swift), which lists the AirPlay
-- speakers CoreAudio leaves out: opening asks it (noahsmac://outputs) and its rows arrive as
-- `noah_outputs`, outputs.json in the moon's row format. Its last list shows at once while it's
-- asked again, so the rows never jump as the popup opens; before its first answer, or when it
-- doesn't answer within a few seconds, they come from SwitchAudioSource, wired ones only.
-- The rest of Control Center is in System Settings: Focus, Displays and Wi-Fi have rows here.
-- It asks macOS only while the popup is open; a volume key moves the slider from the level
-- SketchyBar sends with it.
local L = require("lilac")
local U = require("util")
local M = require("menus")
local P = require("items.privacy")

local G = {
  tune = "\u{F062E}",
  check = "\u{F012C}",
  speaker = "\u{F04C3}",
  bluetooth = "\u{F00AF}",
  bluetooth_off = "\u{F00B2}",
  settings = "\u{F0493}",
  more = "\u{F01D8}", -- dots (more)
  volume_off = L.glyph.volume_off,
  volume_low = L.glyph.volume_low,
  volume_mid = L.glyph.volume_mid,
  volume_high = L.glyph.volume_high,
}
local OUTPUTS = 6
local FILE = U.home .. "/Library/Application Support/Noah's Mac/outputs.json"
-- How long Noah's Mac has to answer before SwitchAudioSource lists the outputs instead.
local ANSWER = 3

local controls = sbar.add("item", "controls", L.pill_item({
  position = "right",
  icon = { string = G.tune, color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "right" },
}))

-- The popup's rows, one width (fit, below) so each highlight spans the popup; a row that acts
-- (clickable) highlights under the pointer.
local SLIDER = 220
local fitted, clears = {}, {}
local fit
local function row(name, opts, clickable)
  opts.position = "popup." .. controls.name
  opts.padding_left, opts.padding_right = L.join, L.join
  opts.background = opts.background or { height = L.row.height, corner_radius = L.row.corner_radius,
                                         drawing = false, color = L.highlight_color }
  opts.icon = opts.icon or {}
  opts.icon.padding_left = opts.icon.padding_left or (L.row.inset - L.join)
  opts.icon.padding_right = 0
  opts.icon.width = opts.icon.width or 30
  opts.label = opts.label or {}
  opts.label.font = opts.label.font or L.fonts.row
  opts.label.padding_left = L.join
  opts.label.padding_right = 0
  local item = sbar.add("item", "controls." .. name, opts)
  local entry = { item = item, text = opts.label.string or "", font = opts.label.font,
                  drawing = opts.drawing ~= false, lead = opts.icon.width }
  fitted[#fitted + 1] = entry
  -- Every set that changes the text or whether it draws sizes the rows again.
  local set = item.set
  function item.set(self, p)
    local result = set(self, p)
    local refit = false
    if p.label and p.label.string and p.label.string ~= entry.text then entry.text, refit = p.label.string, true end
    if p.drawing ~= nil and (p.drawing ~= false) ~= entry.drawing then entry.drawing, refit = p.drawing ~= false, true end
    if refit and fit then fit() end
    return result
  end
  if clickable then
    clears[#clears + 1] = L.hover_row(item, type(clickable) == "function" and clickable or nil)
  end
  return item
end

-- Sound: a header with the level (a click mutes), the slider, then the outputs.
local sound = row("sound", {
  icon = { string = G.volume_mid, color = L.c("iris") },
  label = { string = "Sound", color = L.c("bright"), font = L.fonts.head },
}, true)

local slider = sbar.add("slider", "controls.volume", SLIDER, {
  position = "popup." .. controls.name,
  slider = {
    highlight_color = L.c("iris"),
    background = { height = 6, corner_radius = 3, color = L.c("overlay") },
    knob = { string = "\u{F09DE}", font = L.text(16.0), color = L.c("bright") },
  },
  icon = { drawing = false },
  label = { drawing = false },
  background = { height = 28, color = 0x00000000 },
  padding_left = L.row.inset,
  padding_right = L.row.inset,
})

-- Every row as wide as the widest, and never narrower than the slider; the slider spans it. A
-- row is its icon's width and its label's (the paddings inside them), L.join in from the
-- popup's sides; the slider sits L.row.inset in, so its track starts under the row's icon.
local width
fit = function()
  local total = SLIDER + 2 * (L.row.inset - L.join)
  for _, e in ipairs(fitted) do
    if e.drawing then
      total = math.max(total, e.lead + L.join + L.text_width(utf8.len(e.text) or 0, 1, e.font.size) + L.row.trail)
    end
  end
  if total == width then return end
  width = total
  for _, e in ipairs(fitted) do e.item:set({ label = { width = total - e.lead } }) end
  slider:set({ slider = { width = total - 2 * (L.row.inset - L.join) } })
end

local outputs = {}
for i = 1, OUTPUTS do
  outputs[i] = row("output." .. i, {
    drawing = false,
    icon = { string = "", color = L.c("foam") },
    label = { color = L.c("text") },
  }, true)
end

local bluetooth = row("bluetooth", {
  icon = { string = G.bluetooth, color = L.c("foam") },
  label = { string = "Bluetooth", color = L.c("text") },
}, true)

-- The rest of Control Center, one click into System Settings each.
for _, place in ipairs({
  { "focus", "\u{F0376}", "Focus…", "com.apple.Focus-Settings.extension" },
  { "displays", "\u{F0379}", "Displays…", "com.apple.Displays-Settings.extension" },
  { "wifi", "\u{F05A9}", "Wi-Fi…", "com.apple.wifi-settings-extension" },
}) do
  row(place[1], {
    icon = { string = place[2], color = L.c("subtle") },
    label = { string = place[3], color = L.c("subtle") },
    click_script = U.cmd("open 'x-apple.systempreferences:" .. place[4] .. "'"),
  }, true):subscribe("mouse.clicked", M.close)
end

row("settings", {
  icon = { string = G.settings, color = L.c("subtle") },
  label = { string = "System Settings…", color = L.c("subtle") },
  click_script = U.cmd("open -b com.apple.systempreferences"),
}, true):subscribe("mouse.clicked", M.close)

fit()

sbar.add("event", "noah_controls")
sbar.add("event", "noah_outputs")

local function open() return M.is_open(controls.name) end

local function volume_glyph(v, muted)
  if muted or v == 0 then return G.volume_off end
  return v < 34 and G.volume_low or v < 67 and G.volume_mid or G.volume_high
end

local function show_volume(v, muted)
  sound:set({ icon = { string = volume_glyph(v, muted), color = muted and L.c("muted") or L.c("iris") },
              label = { string = muted and "Sound" .. L.sep .. "muted" or ("Sound" .. L.sep .. v .. "%") } })
  slider:set({ slider = { percentage = v, highlight_color = muted and L.c("muted") or L.c("iris") } })
end

-- Output names are often a person's ("Wren's AirPods"): private mode numbers them instead.
-- From Noah's Mac (mac, its rows, unless it was asked and didn't answer within ANSWER) or
-- SwitchAudioSource (playing, names).
local playing, names, mac, heard, asked = nil, {}, nil, nil, nil
local function from_mac()
  local unanswered = asked ~= nil and (heard or 0) < asked and os.time() - asked >= ANSWER
  return mac ~= nil and not unanswered
end

local function show_outputs()
  local list = {}
  if from_mac() then
    for _, r in ipairs(mac) do
      if r.kind == "item" and r.link then list[#list + 1] = r end
    end
  else
    for _, name in ipairs(names) do list[#list + 1] = { text = name, checked = name == playing } end
  end
  for i = 1, OUTPUTS do
    local r = list[i]
    if r then
      local on, more = r.checked, r.link and r.link:match("picker") ~= nil
      local text = more and r.text or P.text(r.text, "Output " .. i)
      if r.subtitle then text = text .. L.sep .. r.subtitle end
      outputs[i]:set({
        drawing = true,
        icon = { string = on and G.check or more and G.more or G.speaker,
                 color = on and L.c("foam") or L.c("muted") },
        label = { string = text, color = on and L.c("bright") or more and L.c("subtle") or L.c("text") },
        -- Noah's Mac's rows are clicked in Lua (below); SwitchAudioSource's switch in the shell.
        click_script = r.link and "" or U.cmd("SwitchAudioSource -t output -s " .. U.quote(r.text)
          .. " >/dev/null; " .. U.bar .. " --trigger noah_controls"),
      })
    else
      outputs[i]:set({ drawing = false })
    end
  end
  return list
end
P.watch(show_outputs)

for i = 1, OUTPUTS do
  outputs[i]:subscribe("mouse.clicked", function()
    if not from_mac() then return end
    local list = show_outputs()
    local r = list[i]
    if not (r and r.link) then return end
    sbar.exec(U.open(r.link))
    -- The Sound settings take over from here.
    if r.link:match("picker") then M.close() end
  end)
end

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
      or { string = bt_on == nil and "Bluetooth" or "Bluetooth" .. L.sep .. (on and "on" or "off"), color = L.c("text") },
  })
end

local function refresh()
  sbar.exec("osascript -e 'set s to get volume settings' -e 'return (output volume of s as text) & \" \" & (output muted of s as text)'",
    function(out)
      local v, m = tostring(out or ""):match("(%d+)%s+(%a+)")
      show_volume(tonumber(v) or 0, m == "true")
    end)
  -- A plain first line keeps the output text: SbarLua hands back output that parses as JSON as a
  -- table instead. Not while Noah's Mac answers: its list has the AirPlay speakers too.
  local function wired()
    sbar.exec("echo outputs; SwitchAudioSource -c -t output -f json 2>/dev/null; echo '--'; "
      .. "SwitchAudioSource -a -t output -f json 2>/dev/null",
      function(out)
        local current, all = tostring(out or ""):match("^outputs\n(.-)%-%-\n(.*)$")
        playing, names = device(current or ""), {}
        for line in (all or ""):gmatch("[^\n]+") do names[#names + 1] = device(line) end
        show_outputs()
      end)
  end
  asked = os.time()
  sbar.exec(U.open("noahsmac://outputs"))
  if not mac then
    wired()
  else
    sbar.delay(ANSWER, function()
      if not from_mac() then wired() end
    end)
  end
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
      sound:set({ label = { string = "Sound" .. L.sep .. "this output can't mute" } })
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

local lit = L.interactive(controls, { controls })
U.hover(controls, { controls }, {
  pin = true,
  on_open = function()
    lit.open(true)
    refresh()
  end,
  on_close = function()
    lit.open(false)
    for _, clear in ipairs(clears) do clear() end
    armed = false
    show_bluetooth()
  end,
})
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
-- Read even while shut (it comes only when asked, or as a speaker is found), so the next open
-- shows it at once; and once as the bar starts, from the list Noah's Mac wrote last, so even the
-- first open has its rows.
local function read_mac()
  U.read_rows(FILE, function(list)
    if list then
      mac = list
      show_outputs()
    end
  end)
end
controls:subscribe("noah_outputs", function()
  heard = os.time()
  read_mac()
end)
read_mac()
