-- What lived in the macOS menu bar, which now stays hidden. Each pill draws only while it has
-- something to say:
--   headphones  connected Bluetooth audio, by model (Andrew Zhao's idea); click for Bluetooth
--   vpn         Cisco Secure Client while it's connected; click for its window (home/bin/vpn)
--   tailnet     only if Tailscale isn't running; click opens Tailscale
--   backup      Time Machine's progress, from Hammerspoon; click for its menu
-- Control Center's parts are in Controls (items/controls.lua); the app menus are ⌘⇧/ and ⌃F2.
local L = require("lilac")
local U = require("util")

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
    icon = { string = icon, color = L.c(color), padding_left = 11, padding_right = 4 },
    label = { font = L.text(12.5, "Medium"), color = L.c("text"), padding_right = 11 },
    background = L.pill,
    padding_left = L.gap,
    padding_right = L.gap,
    click_script = click,
  })
end

-- Headphones: the models named here, else any connected device that says it's audio.
local MODELS = [[
  def model:
    (.name // "" | ascii_downcase) as $n
    | if $n | contains("airpods pro") then "AirPods Pro"
      elif $n | contains("airpods max") then "AirPods Max"
      elif $n | contains("airpods") then "AirPods"
      elif $n | test("wh-1000xm|wf-1000xm") then (.name | capture("(?<m>W[HF]-1000XM\\d)").m)
      elif $n | test("headphone|buds|beats") then .name
      else empty end;
  map(model) | unique | join(", ")
]]
local headphones = pill("headphones", G.headphones, "foam",
  "open 'x-apple.systempreferences:com.apple.BluetoothSettings'")
headphones:set({ update_freq = 15 })
headphones:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec("blueutil --power 2>/dev/null; blueutil --connected --format json 2>/dev/null | jq -r "
    .. U.quote(MODELS), function(out)
    local power, names = tostring(out or ""):match("^(%d)\n?(.*)$")
    names = (names or ""):gsub("%s+$", "")
    if power == "0" then
      headphones:set({ drawing = true, icon = { string = G.bluetooth_off, color = L.c("muted") },
                       label = { drawing = false } })
    elseif names ~= "" then
      headphones:set({ drawing = true, icon = { string = G.headphones, color = L.c("foam") },
                       label = { drawing = true, string = names } })
    else
      headphones:set({ drawing = false })
    end
  end)
end)

local VPN = U.home .. "/.dotfiles/home/bin/vpn"
local vpn = pill("vpn", G.vpn, "foam", U.quote(VPN) .. " >/dev/null 2>&1 &")
vpn:set({ update_freq = 60, label = { string = "VPN" } })
vpn:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec(U.quote(VPN) .. " status 2>/dev/null", function(out)
    vpn:set({ drawing = tostring(out or ""):match("^Connected") ~= nil })
  end)
end)

local tailnet = pill("tailnet", G.tailnet, "love", "open -a Tailscale")
tailnet:set({ update_freq = 60, label = { string = "tailnet off" } })
tailnet:subscribe({ "routine", "forced", "system_woke" }, function()
  sbar.exec("tailscale status --json 2>/dev/null | jq -r .BackendState", function(out)
    local state = tostring(out or ""):gsub("%s+", "")
    tailnet:set({ drawing = state ~= "" and state ~= "Running" })
  end)
end)

sbar.add("event", "noah_backup")
local backup = pill("backup", G.backup, "iris",
  "/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs -q -c 'BarBackupMenu()'")
backup:subscribe("noah_backup", function(env)
  local title = env.TITLE or ""
  backup:set({ drawing = title ~= "", label = { string = (title:gsub("^Backup ?", "")) } })
end)
