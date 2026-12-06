-- What lived in the macOS menu bar, which now stays hidden. Each pill draws only while it has
-- something to say:
--   headphones  connected Bluetooth audio, by model (Andrew Zhao's idea); click for Bluetooth
--   vpn         Cisco Secure Client while it's connected; click for its window (home/bin/vpn)
--   tailnet     only if Tailscale isn't running; click opens Tailscale
--   backup      Time Machine's progress, from Hammerspoon; click for its menu
-- Control Center's parts are in Controls (items/controls.lua); the app menus are ⌘⇧/ and ⌃F2.
local L = require("lilac")
local U = require("util")
local P = require("items.privacy")

local G = {
  headphones = "\u{F02CB}",
  bluetooth_off = "\u{F00B2}",
  vpn = "\u{F099D}", -- shield with a lock
  tailnet = "\u{F0319}", -- network, crossed out
  backup = "\u{F02DA}", -- history (Time Machine)
}

local function pill(name, icon, color, click)
  return sbar.add("item", "tray." .. name, {
    position = "right",
    drawing = false,
    updates = true,
    icon = { string = icon, color = L.c(color), padding_left = L.inset, padding_right = 4 },
    label = { font = L.text(12.5, "Medium"), color = L.c("text"), padding_right = L.inset },
    background = L.pill,
    padding_left = L.gap,
    padding_right = L.gap,
    click_script = click,
  })
end

-- Shows a pill with text, or with its icon alone and centered when the text is empty.
local function say(item, text, props)
  props = props or {}
  props.drawing = true
  props.icon = props.icon or {}
  props.icon.padding_right = text ~= "" and 4 or L.inset
  props.label = { drawing = text ~= "", string = text }
  item:set(props)
end

-- Headphones: the models named here, else any connected device that says it's audio. They
-- change a few times a day, so a look every 2 minutes is the backstop; a wake looks at once, and
-- a new output (SketchyBar sends volume_change when the output device changes) or a switch in
-- Controls (noah_controls) looks 2 seconds later, once for a burst of them.
local MODELS = [[
  def model:
    (.name // "" | ascii_downcase) as $n
    | if $n | contains("airpods pro") then "AirPods Pro"
      elif $n | contains("airpods max") then "AirPods Max"
      elif $n | contains("airpods") then "AirPods"
      elif $n | test("wh-1000xm|wf-1000xm") then ($n | capture("(?<m>w[hf]-1000xm\\d)").m | ascii_upcase)
      elif $n | test("headphone|buds|beats") then .name
      else empty end;
  map(model) | unique | join(", ")
]]
local PROBE = "blueutil --power 2>/dev/null; blueutil --connected --format json 2>/dev/null | jq -r "
  .. U.quote(MODELS)
local headphones = pill("headphones", G.headphones, "foam",
  U.cmd("open 'x-apple.systempreferences:com.apple.BluetoothSettings'"))
headphones:set({ update_freq = 120 })
local heard = { power = nil, names = "" }
-- A device's own name can be a person's ("Wren's Beats"), so private mode says only what it is.
local function show_headphones()
  if heard.power == "0" then
    say(headphones, "", { icon = { string = G.bluetooth_off, color = L.c("muted") } })
  elseif heard.names ~= "" then
    say(headphones, P.text(heard.names, "Headphones"), { icon = { string = G.headphones, color = L.c("foam") } })
  else
    headphones:set({ drawing = false })
  end
end
local function look()
  sbar.exec(PROBE, function(out)
    local power, names = tostring(out or ""):match("^(%d)\n?(.*)$")
    heard.power, heard.names = power, (names or ""):gsub("%s+$", "")
    show_headphones()
  end)
end
local soon = false
headphones:subscribe({ "routine", "forced", "system_woke" }, look)
headphones:subscribe({ "volume_change", "noah_controls" }, function()
  if soon then return end
  soon = true
  sbar.delay(2, function()
    soon = false
    look()
  end)
end)
P.watch(show_headphones)

-- VPN: `vpn connected` reads the tunnel from one ifconfig and answers with its exit code alone:
-- 0 connected, 1 not, 3 it can't tell. On 3, or anything else, the pill stays as it was.
local VPN = U.quote(U.home .. "/.dotfiles/home/bin/vpn")
local vpn = pill("vpn", G.vpn, "foam", U.cmd(VPN .. " >/dev/null 2>&1 &"))
vpn:set({ update_freq = 60, label = { string = "VPN" } })
vpn:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec(VPN .. " connected >/dev/null 2>&1", function(_, code)
    code = tonumber(code)
    if code == 0 or code == 1 then vpn:set({ drawing = code == 0 }) end
  end)
end)

-- SbarLua hands back output that parses as JSON as a table, so no jq is needed here.
local tailnet = pill("tailnet", G.tailnet, "love", U.cmd("open -a Tailscale"))
tailnet:set({ update_freq = 60, label = { string = "tailnet off" } })
tailnet:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec("tailscale status --json 2>/dev/null", function(out)
    local state = type(out) == "table" and out.BackendState
      or tostring(out or ""):match('"BackendState":%s*"(%a+)"') or ""
    tailnet:set({ drawing = state ~= "" and state ~= "Running" })
  end)
end)

-- Backup: Hammerspoon sends TITLE "Backup 17% · 4h 42m left", or just "Backup" in phases with
-- no percent yet, or "" when none runs.
sbar.add("event", "noah_backup")
local backup = pill("backup", G.backup, "iris", U.hs("BarBackupMenu()"))
backup:subscribe("noah_backup", function(env)
  local title = env.TITLE or ""
  if title == "" then
    backup:set({ drawing = false })
  else
    say(backup, (title:gsub("^Backup ?", "")))
  end
end)
