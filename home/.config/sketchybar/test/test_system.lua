-- The system pills: the tray (headphones, VPN, tailnet, backup), the Studio and Controls. How
-- often each one asks the Mac, what it shows from invented device names, disks and fans, and
-- that private mode keeps device and account names off the bar.
local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
package.path = here .. "?.lua;" .. package.path
local S = require("stub")
local F = require("fixture")
local test, eq = S.test, S.eq

-- The fixtures (test/fixtures/system, all invented) go into the fixture home, where the stub lets
-- jq read them.
local SYS = S.home .. "/system"
local function read(rel)
  local f = assert(io.open(here .. "fixtures/system/" .. rel))
  local text = f:read("a")
  f:close()
  return text
end
os.execute("mkdir -p '" .. SYS .. "/stale' '" .. SYS .. "/unread'")
for _, rel in ipairs({ "bluetooth.json", "fans-none.json", "fans-manual.json", "stale/latest.json" }) do
  local f = assert(io.open(SYS .. "/" .. rel, "w"))
  f:write(read(rel))
  f:close()
end
-- A sensor log cut off mid-write.
assert(io.open(SYS .. "/unread/latest.json", "w")):write('{"t": "2026-02-10T14:30:00-05:00", "cpu_pct": 4'):close()

local L = dofile(S.config .. "lilac.lua")
-- Where a test bar would log what it runs.
local LOG = S.home .. "/side-effects.log"

-- Every device name in the fixtures, and the Studio's accounts and processes.
local NAMES = { "Marlow", "marlow", "Kestrel", "Loft", "wren", "juniper", "tidecalc", "kiteview" }

local function count(W, pattern, from)
  local n = 0
  for i = (from or 0) + 1, #W.commands do
    local c = W.commands[i]
    if c.via == "exec" and c.cmd:match(pattern) then n = n + 1 end
  end
  return n
end

local function last(W, pattern)
  for i = #W.commands, 1, -1 do
    if W.commands[i].cmd:match(pattern) then return W.commands[i].cmd end
  end
end

local function prop(W, name, ...)
  local v = W.items[name].props
  for _, k in ipairs({ ... }) do v = v and v[k] end
  return v
end

local function leaks(W)
  local found = {}
  for _, name in ipairs(W.order) do
    local text = W.label(name) .. " " .. W.icon(name)
    for _, secret in ipairs(NAMES) do
      if text:find(secret, 1, true) then found[#found + 1] = name .. ": " .. secret end
    end
  end
  return table.concat(found, ", ")
end

-- The processes a command starts, as ps would see them: a single simple command is one (sh runs
-- it in its own place), anything else is sh plus each command that isn't a shell builtin.
-- `vpn connected` is zsh and one ifconfig.
local BUILTIN = { echo = true, printf = true, test = true }
local function processes(cmd)
  local plain = cmd:gsub("'[^']*'", "Q"):gsub("%d*>&%d", ""):gsub("%d*>>?%s*[^%s;|&]+", "")
  local words, external = 0, 0
  for part in (plain .. ";"):gmatch("(.-)[;|&]+") do
    local word = part:match("^%s*(%S+)")
    if word then
      words = words + 1
      if not BUILTIN[word] then external = external + 1 end
    end
  end
  local n = (words == 1 and external == 1) and 1 or 1 + external
  return cmd:match("/vpn' connected") and n + 1 or n
end

local SYSTEM = { "blueutil", "/vpn'", "tailscale", "jq %-rn", "^df ", "osascript", "SwitchAudioSource" }
local function system_forks(W, from)
  local n = 0
  for i = from + 1, #W.commands do
    local c = W.commands[i]
    for _, p in ipairs(SYSTEM) do
      if c.via == "exec" and c.cmd:match(p) then
        n = n + processes(c.cmd)
        break
      end
    end
  end
  return n
end

local function load(opts)
  opts = opts or {}
  opts.env = opts.env or {}
  opts.env.FAN_CONTROL_STATE = opts.env.FAN_CONTROL_STATE or (SYS .. "/fans-manual.json")
  return S.load(opts)
end

test("in an hour the system pills start about 11 processes a minute, and no slow probe", function()
  local W = load({ rules = { { "^df ", read("df-70.txt") }, { "blueutil", "1\n" } } })
  local from = #W.commands
  W.advance(3600)
  eq(count(W, "^jq %-rn ", from), 360, "Studio reads, one jq for sensors and fans every 10 s")
  eq(count(W, "^cat ", from), 0, "cat runs")
  eq(count(W, "^df %-k /System/Volumes/Data$", from), 12, "df, every 5 minutes")
  eq(count(W, "blueutil", from), 30, "headphone looks, every 2 minutes")
  eq(count(W, "/vpn' connected", from), 60, "VPN probes, every minute")
  eq(count(W, "/vpn' status", from), 0, "slow VPN status runs")
  eq(count(W, "^tailscale status %-%-json 2>/dev/null$", from), 60, "tailnet probes, with no jq")
  eq(count(W, "osascript", from) + count(W, "SwitchAudioSource", from), 0, "Controls asks with its popup shut")
  local per_minute = system_forks(W, from) / 60
  assert(per_minute <= 11.5, string.format("%.2f processes a minute", per_minute))
end)

test("headphones: wakes look at once, device changes once 2 seconds after a burst", function()
  local W = load({ rules = { { "blueutil", "1\n" } } })
  local from = #W.commands
  W.fire("system_woke")
  eq(count(W, "blueutil", from), 1, "looks on wake")
  for _ = 1, 5 do W.fire("volume_change", { INFO = "40" }) end
  W.fire("noah_controls")
  eq(count(W, "blueutil", from), 1, "waits out the burst")
  W.advance(2)
  eq(count(W, "blueutil", from), 2, "one look for the burst")
  W.advance(10)
  eq(count(W, "blueutil", from), 2, "and no more")
end)

test("headphones: models by name in any case, a person's device name only when not private", function()
  local W = load()
  W.fire("forced")
  local probe = last(W, "blueutil %-%-connected")
  local models = W.shell(probe:match("| (jq %-r '.*')$") .. " '" .. SYS .. "/bluetooth.json'", "test")
  eq(models, "AirPods Pro, Marlow's Beats Flex, WH-1000XM4\n", "models")

  W = load({ rules = { { "blueutil", "1\n" .. models } } })
  W.advance(120)
  assert(W.drawing("tray.headphones"), "hidden with headphones connected")
  eq(W.label("tray.headphones"), "Headphones", "private label")
  W.fire("noah_privacy", { ON = "0" })
  eq(W.label("tray.headphones"), "AirPods Pro, Marlow's Beats Flex, WH-1000XM4", "label once allowed")
  W.fire("noah_privacy", { ON = "1" })
  eq(W.label("tray.headphones"), "Headphones", "private again")
end)

test("headphones: Bluetooth off is the icon alone, centered", function()
  local W = load({ rules = { { "blueutil", "0\n" } } })
  W.advance(120)
  assert(W.drawing("tray.headphones"), "hidden with Bluetooth off")
  eq(prop(W, "tray.headphones", "label", "drawing"), false, "label drawn")
  eq(prop(W, "tray.headphones", "icon", "padding_right"), L.inset, "the icon's right inset, as its left")
end)

test("VPN: exit 0 shows the pill, 1 hides it, 3 and a missing script leave it as it was", function()
  local rule = { "/vpn' connected", "", 0 }
  local W = load({ rules = { rule } })
  W.advance(60)
  assert(W.drawing("tray.vpn"), "hidden on 0")
  rule[3] = 3
  W.advance(60)
  assert(W.drawing("tray.vpn"), "hidden on 3")
  rule[3] = 127
  W.advance(60)
  assert(W.drawing("tray.vpn"), "hidden with no script")
  rule[3] = 1
  W.advance(60)
  assert(not W.drawing("tray.vpn"), "shown on 1")
  rule[3] = 3
  W.advance(60)
  assert(not W.drawing("tray.vpn"), "shown on 3 after 1")
  eq(last(W, "/vpn' connected"), "'" .. S.home .. "/.dotfiles/home/bin/vpn' connected >/dev/null 2>&1", "probe")
end)

test("tailnet reads BackendState itself, from a table or text", function()
  local rule = { "^tailscale", '{"BackendState": "Stopped", "Peer": {}}' }
  local W = load({ rules = { rule } })
  W.advance(60)
  assert(W.drawing("tray.tailnet"), "hidden while stopped")
  rule[2] = '{"BackendState": "Running"}'
  W.advance(60)
  assert(not W.drawing("tray.tailnet"), "shown while running")
end)

test("backup: a phase with no percent is the icon alone, and the click opens Hammerspoon's menu as before", function()
  local W = load()
  W.fire("noah_backup", { TITLE = "Backup" })
  assert(W.drawing("tray.backup"), "hidden while backing up")
  eq(prop(W, "tray.backup", "label", "drawing"), false, "empty label drawn")
  eq(prop(W, "tray.backup", "icon", "padding_right"), L.inset, "icon padding alone")
  W.fire("noah_backup", { TITLE = "Backup 17% · 4h 42m left" })
  eq(W.label("tray.backup"), "17% · 4h 42m left", "progress")
  eq(prop(W, "tray.backup", "label", "drawing"), true, "label drawn")
  eq(prop(W, "tray.backup", "icon", "padding_right"), L.join, "icon padding with text")
  W.fire("noah_backup", { TITLE = "" })
  assert(not W.drawing("tray.backup"), "shown with no backup")
  eq(prop(W, "tray.backup", "click_script"),
    "/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs -q -c 'BarBackupMenu()' 2>/dev/null", "click")
  local T = load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG } })
  eq(prop(T, "tray.backup", "click_script"), "printf '%s\\n' '/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs "
    .. "-q -c '\"'\"'BarBackupMenu()'\"'\"' 2>/dev/null' >> '" .. LOG .. "'", "click in a test bar")
end)

test("every click in these files goes through U.cmd", function()
  local W = load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG },
                   rules = { { "SwitchAudioSource", read("outputs.txt") }, { "blueutil %-%-power 2", "1\n" } } })
  W.fire("mouse.clicked", nil, "controls")
  W.fire("mouse.clicked", nil, "controls.sound")
  W.fire("mouse.clicked", { PERCENTAGE = "30" }, "controls.volume")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.fire("mouse.clicked", { PERCENTAGE = "70" }, "studio.fan.slider")
  W.fire("mouse.clicked", nil, "studio.fan.auto")
  for _, name in ipairs({ "tray.headphones", "tray.vpn", "tray.tailnet", "tray.backup", "controls.output.1",
    "controls.focus", "controls.settings" }) do
    local click = prop(W, name, "click_script")
    assert(click and click:match("^printf "), name .. " click runs for real: " .. tostring(click))
  end
  for _, word in ipairs({ "set volume", "blueutil %-%-power [01]", "fan%-speed" }) do
    for _, c in ipairs(W.commands) do
      if c.cmd:match(word) then assert(c.cmd:match("^printf "), "runs for real: " .. c.cmd) end
    end
    assert(last(W, word), "never asked: " .. word)
  end
end)

test("Studio: one jq for both files, a fan row without -1%, and no sample from an old reading", function()
  local W = load({ env = { FAN_CONTROL_STATE = SYS .. "/fans-none.json" } })
  local read_cmd = last(W, "^jq %-rn ")
  assert(read_cmd:find(S.home .. "/studio/latest.json", 1, true) and read_cmd:find("fans-none.json", 1, true),
    "reads both files: " .. read_cmd)
  eq(W.label("studio.fan.state"), "automatic", "fans with no reading")
  eq(W.label("studio.cpu"), "42%", "CPU")
  eq(W.label("studio.mem"), "31%", "memory")
  eq(#W.items["studio.cpu"].pushed, 1, "samples at load")
  W.advance(10)
  eq(#W.items["studio.cpu"].pushed, 2, "a sample every 10 s")
  W.fire("mouse.entered", nil, "studio.cpu")
  W.fire("noah_privacy", { ON = "0" })
  eq(#W.items["studio.cpu"].pushed, 2, "no samples from a hover or private mode")

  W = load()
  eq(W.label("studio.fan.state"), "58% · set to 60% until 2:45 PM · 2100, 2110 rpm", "manual fans")
  assert(W.drawing("studio.fan.auto"), "no way back to automatic")
  eq(prop(W, "studio.fan.slider", "slider", "percentage"), 60, "slider")

  W = load({ env = { STUDIO_SENSORS_DIR = SYS .. "/stale" } })
  eq(#W.items["studio.cpu"].pushed, 0, "samples from an old reading")
  eq(prop(W, "studio.cpu", "label", "color"), L.c("subtle"), "old reading's color")
  eq(prop(W, "studio.row.1", "label", "color"), L.c("subtle"), "an old figure, quieter but readable")
  eq(prop(W, "studio.row.1", "icon", "color"), L.c("muted"), "its key a step below it")
end)

test("Studio disk: a popup row always, even with no sensor read, and a gold pill only below 10% free", function()
  local function disk_row(W)
    for i = 1, 13 do
      if W.icon("studio.row." .. i) == "Disk" and W.drawing("studio.row." .. i) then return W.label("studio.row." .. i) end
    end
  end
  local W = load({ rules = { { "^df ", read("df-70.txt") } } })
  eq(disk_row(W), "307 GB free of 1.0 TB · 30%", "70% used row")
  assert(not W.drawing("studio.disk"), "a disk pill at 30% free")

  W = load({ env = { STUDIO_SENSORS_DIR = SYS .. "/unread" }, rules = { { "^df ", read("df-70.txt") } } })
  eq(W.label("studio.cpu"), "–", "CPU with no sensor read")
  eq(disk_row(W), "307 GB free of 1.0 TB · 30%", "the disk row with no sensor read")
  assert(not W.drawing("studio.row.2"), "a sensor row with no sensor read")

  W = load({ rules = { { "^df ", read("df-95.txt") } } })
  eq(disk_row(W), "51 GB free of 1.0 TB · 5%", "95% used row")
  assert(W.drawing("studio.disk"), "no disk pill at 5% free")
  eq(W.label("studio.disk"), "51 GB free", "disk pill")
  eq(prop(W, "studio.disk", "label", "color"), L.c("gold"), "disk pill color")
  eq(W.icon("studio.disk"), L.glyph.disk, "disk glyph")
  local members = {}
  for _, m in ipairs(W.items.studio.members) do members[m] = true end
  assert(members["studio.disk"], "the disk is outside the Studio pill")
end)

test("Studio: accounts and processes only when not private", function()
  local W = load()
  local function rows()
    local out = {}
    for i = 1, 13 do
      if W.drawing("studio.row." .. i) then out[#out + 1] = W.icon("studio.row." .. i) .. "=" .. W.label("studio.row." .. i) end
    end
    return table.concat(out, "; ")
  end
  eq(leaks(W), "", "names while private")
  assert(rows():find("Who=2 accounts", 1, true), rows())
  W.fire("noah_privacy", { ON = "0" })
  assert(rows():find("wren=30.1% CPU · 40 GB", 1, true) and rows():find("tidecalc=wren · 22.0% CPU", 1, true), rows())
  assert(not rows():find("Who=", 1, true), rows())
end)

test("Controls: asks macOS only while open; a volume key moves the slider from INFO", function()
  local W = load({ rules = { { "SwitchAudioSource", read("outputs.txt") }, { "blueutil", "1\n" },
                             { "osascript %-e 'set s", "55 false\n" } } })
  local from = #W.commands
  W.fire("volume_change", { INFO = "40" })
  eq(count(W, "osascript", from) + count(W, "SwitchAudioSource", from), 0, "asks with the popup shut")
  eq(prop(W, "controls.volume", "slider", "percentage"), 40, "slider from INFO")
  eq(W.label("controls.sound"), "Sound · 40%", "header from INFO")
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "osascript", from), 1, "volume read on open")
  eq(count(W, "SwitchAudioSource", from), 1, "outputs read on open")
  eq(W.label("controls.sound"), "Sound · 55%", "header on open")
  W.fire("volume_change", { INFO = "60" })
  eq(count(W, "osascript", from), 2, "volume read while open")
  W.fire("mouse.exited.global", nil, "controls")
  W.advance(1)
  W.fire("volume_change", { INFO = "20" })
  W.fire("noah_controls")
  eq(count(W, "osascript", from), 2, "reads once shut")
  W.fire("mouse.clicked", nil, "controls")
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "osascript", from), 3, "a click that shuts it reads nothing")
end)

test("Controls: outputs mark the one playing, by number while private", function()
  local W = load({ rules = { { "SwitchAudioSource", read("outputs.txt") } } })
  W.fire("mouse.clicked", nil, "controls")
  eq(leaks(W), "", "names while private")
  eq(W.label("controls.output.1"), "Output 1", "private output")
  eq(W.icon("controls.output.2"), "\u{F012C}", "the one playing, while private")
  W.fire("noah_privacy", { ON = "0" })
  eq(W.label("controls.output.1"), "Kestrel Desk Speakers", "output once allowed")
  eq(W.label("controls.output.2"), "Marlow's AirPods Pro", "playing output")
  eq(prop(W, "controls.output.2", "label", "color"), require("lilac").c("bright"), "playing color")
  eq(W.label("controls.output.3"), 'Studio "Loft" Display', "a name with a quote")
  eq(W.label("controls.output.4"), 'Kestrel "Den", left', "a quote, then a comma")
  assert(prop(W, "controls.output.1", "click_script"):match("SwitchAudioSource %-t output %-s 'Kestrel Desk Speakers'"),
    "click")

  W = load({ rules = { { "SwitchAudioSource", read("outputs-no-current.txt") } } })
  W.fire("mouse.clicked", nil, "controls")
  for i = 1, 2 do eq(W.icon("controls.output." .. i), "\u{F04C3}", "output " .. i .. " with no current output") end
end)

test("Controls: the mute click asks first, and says when an output can't mute", function()
  local W = load({ rules = { { "missing value", "none\n" } } })
  W.fire("mouse.clicked", nil, "controls")
  W.fire("mouse.clicked", nil, "controls.sound")
  local mute = last(W, "missing value")
  assert(mute:match("^osascript %-e 'set s to get volume settings' %-e 'if output muted of s is missing value then "
    .. "return \"none\"' %-e 'set volume output muted %(not output muted of s%)'$"), mute)
  eq(W.label("controls.sound"), "Sound · this output can't mute", "no mute control")

  W = load({ rules = { { "missing value", "" }, { "osascript %-e 'set s to get volume settings' %-e 'return", "30 true\n" } } })
  W.fire("mouse.clicked", nil, "controls")
  local reads = count(W, "'return")
  W.fire("mouse.clicked", nil, "controls.sound")
  eq(count(W, "'return"), reads + 1, "reads again after a mute")
  eq(W.label("controls.sound"), "Sound · muted", "muted")
end)

test("Controls: Bluetooth goes off only on a second click, and back on in one", function()
  local power = { "blueutil %-%-power 2", "1\n" }
  local W = load({ rules = { power } })
  W.fire("mouse.clicked", nil, "controls")
  eq(W.label("controls.bluetooth"), "Bluetooth · on", "on")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  eq(W.label("controls.bluetooth"), "Click again to turn Bluetooth off", "asks first")
  eq(count(W, "blueutil %-%-power 0"), 0, "turned off on one click")
  W.advance(5)
  eq(W.label("controls.bluetooth"), "Bluetooth · on", "the question goes away")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  eq(last(W, "blueutil %-%-power 0"), "blueutil --power 0; sketchybar --trigger noah_controls", "off on the second click")

  -- A new arming gets its full 4 seconds, whatever an earlier arming's delay does: armed at t, off at
  -- t+2, armed again at t+3 while macOS hasn't said it's off yet; still asking at t+4.
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.advance(2)
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.advance(1)
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  W.advance(1.5)
  eq(W.label("controls.bluetooth"), "Click again to turn Bluetooth off", "the second arming, past the first's delay")
  W.advance(3)
  eq(W.label("controls.bluetooth"), "Bluetooth · on", "and its own delay disarms it")

  power[2] = "0\n"
  W.fire("noah_controls")
  eq(W.label("controls.bluetooth"), "Bluetooth · off", "off")
  W.fire("mouse.clicked", nil, "controls.bluetooth")
  eq(last(W, "blueutil %-%-power 1"), "blueutil --power 1; sketchybar --trigger noah_controls", "on in one click")
end)

test("Controls: Noah's Mac's outputs, AirPlay speakers among them, once it answers; SwitchAudioSource until then", function()
  local dir = S.home .. "/Library/Application Support/Noah's Mac"
  assert(os.execute('mkdir -p "' .. dir .. '"'))
  os.remove(dir .. "/outputs.json")
  S.forget()
  -- No list from Noah's Mac yet: the bar starts with none.
  local W = load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG },
                   rules = { { "SwitchAudioSource", read("outputs.txt") }, { "blueutil", "1\n" } } })
  local f = assert(io.open(dir .. "/outputs.json", "w"))
  f:write([[{"rows": [
    {"kind": "item", "text": "Kestrel Desk Speakers", "link": "noahsmac://output?uid=FixtureDeskSpeakers"},
    {"kind": "item", "text": "Loft", "subtitle": "AirPlay", "checked": true, "link": "noahsmac://output?airplay=Loft"},
    {"kind": "item", "text": "Marlow's Kitchen", "subtitle": "AirPlay", "link": "noahsmac://output?airplay=Marlow%27s%20Kitchen"},
    {"kind": "item", "text": "More outputs…", "subtitle": "AirPlay nearby", "link": "noahsmac://output?picker=1"}
  ]}]])
  f:close()
  S.forget()
  local from = #W.commands
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "SwitchAudioSource", from), 1, "the wired list first")
  assert(last(W, "noahsmac://outputs"), "Noah's Mac wasn't asked")
  eq(W.label("controls.output.1"), "Output 1", "SwitchAudioSource's, private")
  W.fire("noah_outputs")
  eq(W.label("controls.output.2"), "Output 2 · AirPlay", "a speaker, private")
  W.fire("noah_privacy", { ON = "0" })
  eq(W.label("controls.output.1"), "Kestrel Desk Speakers", "wired")
  eq(W.label("controls.output.2"), "Loft · AirPlay", "the AirPlay speaker playing")
  eq(W.icon("controls.output.2"), "\u{F012C}", "checked")
  eq(W.label("controls.output.4"), "More outputs… · AirPlay nearby", "the Sound settings")
  assert(not W.drawing("controls.output.5"), "a row too many")
  eq(prop(W, "controls.output.3", "click_script"), "", "no shell switch for Noah's Mac's rows")
  -- A click opens the row's link and keeps the popup; the Sound settings close it.
  W.fire("mouse.clicked", nil, "controls.output.3")
  assert(last(W, "noahsmac://output%?airplay=Marlow%%27s%%20Kitchen"), "the speaker's link")
  eq(prop(W, "controls", "popup", "drawing"), true, "open after picking a speaker")
  W.fire("mouse.clicked", nil, "controls.output.4")
  assert(last(W, "noahsmac://output%?picker=1"), "the picker's link")
  eq(prop(W, "controls", "popup", "drawing"), false, "the Sound settings take over")
  -- Opened again while Noah's Mac answers: no SwitchAudioSource.
  W.advance(30)
  local before = count(W, "SwitchAudioSource", from)
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "SwitchAudioSource", from), before, "SwitchAudioSource with Noah's Mac answering")
  eq(W.label("controls.output.2"), "Loft · AirPlay", "its list straight away")
  W.fire("noah_outputs")
  W.advance(3)
  eq(count(W, "SwitchAudioSource", from), before, "SwitchAudioSource after Noah's Mac answered")
  W.fire("mouse.clicked", nil, "controls")
  -- Later, its last list shows at once while it's asked again (no rows jumping as it opens), and
  -- SwitchAudioSource's takes over only when it doesn't answer.
  W.advance(200)
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "SwitchAudioSource", from), before, "SwitchAudioSource before Noah's Mac had its chance")
  eq(W.label("controls.output.2"), "Loft · AirPlay", "the last list while it's asked")
  W.advance(3)
  eq(count(W, "SwitchAudioSource", from), before + 1, "SwitchAudioSource once Noah's Mac is quiet")
  eq(W.label("controls.output.1"), "Kestrel Desk Speakers", "its list")
  -- A bar started with Noah's Mac's last list on disk opens on it, with no wired list first.
  W = load({ env = { BAR_TEST = "1", BAR_TEST_LOG = LOG },
             rules = { { "SwitchAudioSource", read("outputs.txt") }, { "blueutil", "1\n" } } })
  from = #W.commands
  W.fire("mouse.clicked", nil, "controls")
  eq(count(W, "SwitchAudioSource", from), 0, "SwitchAudioSource with a list on disk")
  eq(W.label("controls.output.4"), "More outputs… · AirPlay nearby", "the list on disk")
  os.remove(dir .. "/outputs.json")
  S.forget()
end)

test("volume: takes no room on the bar, hangs below its right end 2 s after the last change", function()
  local W = load()
  local function v() return W.items.volume.props end
  eq(v().width, 0, "no slot on the band")
  eq(v().popup.align, "right", "hangs from the right end")
  eq(W.items["volume.level"].props.position, "popup.volume", "the level is its popup's row")
  -- Its anchor is the first right item after the edge, so the popup lines up with the clock's end.
  local rights = {}
  for _, name in ipairs(W.order) do
    if tostring(W.items[name].props.position) == "right" then rights[#rights + 1] = name end
  end
  eq(rights[2], "volume", "next to the right edge")
  W.fire("volume_change", { INFO = "40" })
  eq(W.label("volume.level"), "40%", "level")
  eq(W.items["volume.level"].props.slider.percentage, 40, "the bar")
  eq(v().popup.drawing, true, "shown")
  W.advance(1.5)
  W.fire("volume_change", { INFO = "100" })
  W.advance(1.5)
  eq(v().popup.drawing, true, "a new level holds it another 2 s")
  W.advance(1)
  eq(v().popup.drawing, false, "gone 2 s after the last change")
end)

S.done()
