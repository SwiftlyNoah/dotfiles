-- What Hammerspoon does for the Lilac Moon bar (init.lua, from "-- The Lilac Moon bar"): private
-- mode, the events it sends only when they change, the minute's heal, the quick looks on camera,
-- microphone and new windows, and the watchdog that reloads SketchyBar when its band is gone.
local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
package.path = here .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local band = { kCGWindowOwnerName = "sketchybar", kCGWindowBounds = { X = 0, Y = 0, Width = 3440, Height = 40 } }
local indicator = { kCGWindowOwnerName = "Window Server", kCGWindowName = "StatusIndicator",
  kCGWindowBounds = { X = 3416, Y = 1, Width = 28, Height = 28 } }

-- The sketchybar calls from task `from` on, each as one string.
local function triggers(W, from)
  local out = {}
  for i = (from or 0) + 1, #W.tasks do
    local t = W.tasks[i]
    if t.name == "sketchybar" then out[#out + 1] = table.concat(t.args, " ") end
  end
  return out
end
local function reloads(W)
  local n = 0
  for _, t in ipairs(W.tasks) do
    if t.name == "sketchybar" and t.args[1] == "--reload" then n = n + 1 end
  end
  return n
end
local function lastReload(W)
  for i = #W.tasks, 1, -1 do
    if W.tasks[i].args[1] == "--reload" then return W.tasks[i] end
  end
end
-- The 2 second look and the minute's heal, run now.
local function tick(W)
  W.G.BarLook.fn()
  W.settle()
end
local function heal(W)
  W.G.BarHeal.fn()
  W.settle()
end
local function lines(path)
  local f = io.open(path)
  if not f then return {} end
  local out = {}
  for l in f:lines() do out[#out + 1] = l end
  f:close()
  return out
end
local function write(path, text)
  local f = assert(io.open(path, "w"))
  f:write(text)
  f:close()
end
local function pgreps(W, from)
  local n = 0
  for i = from + 1, #W.executes do
    if W.executes[i]:match("pgrep %-qx") then n = n + 1 end
  end
  return n
end
-- The two quick looks (0.2 and 1.2 seconds after a camera, microphone or window says so).
local function quickLooks(W)
  local out = {}
  for _, t in ipairs(W.delayed) do
    if t.delay == 0.2 or t.delay == 1.2 then out[#out + 1] = t end
  end
  table.sort(out, function(a, b) return a.delay < b.delay end)
  return out
end

test("at load: focus, then privacy with everything else in one call; a look every 2 s and a heal every minute",
  function()
    local W = S.load({ windows = { band } })
    local t = triggers(W)
    eq(#t, 3, "triggers at load: " .. table.concat(t, " | "))
    eq(t[1], "--trigger noah_focus ID= MODE= TINT=", "focus at load")
    eq(t[2]:find("--trigger noah_privacy ON=0 WHY=", 1, true) ~= nil and t[2]:find("--trigger noah_focus", 1, true) ~= nil,
      true, "privacy at load, with the rest: " .. t[2])
    eq(t[3], "--trigger noah_backup TITLE=", "no backup running, once tmutil answers")
    eq(W.G.BarLook.every, 2, "the look")
    eq(W.G.BarHeal.every, 60, "the heal")
    eq(W.G.BarWatchdog == nil and W.G.BarPrivacyTimer == nil, true, "old timers are gone")
  end)

test("a look with nothing changed starts nothing; the StatusIndicator flips privacy on once", function()
  local W = S.load({ windows = { band } })
  local n = #W.tasks
  tick(W)
  tick(W)
  eq(#W.tasks, n, "no spawn when nothing changed")
  W.windows = { band, indicator }
  tick(W)
  local after = triggers(W, n)
  eq(#after, 1, "one trigger")
  eq(after[1], "--trigger noah_privacy ON=1 WHY=the screen, camera or microphone is in use", "privacy flips on")
  tick(W)
  eq(#W.tasks, n + 1, "no repeat while it stays on")
end)

test("the backup pill is sent only when it changes, and the heal resends everything in one call", function()
  local W = S.load({ windows = { band, indicator } })
  local m = #W.tasks
  W.G.BarBackup("Backup 17%")
  W.G.BarBackup("Backup 17%")
  W.G.BarBackup("Backup 17%")
  W.G.BarBackup("")
  local b = triggers(W, m)
  eq(table.concat(b, " | "), "--trigger noah_backup TITLE=Backup 17% | --trigger noah_backup TITLE=", "only changes")
  local h = #W.tasks
  heal(W)
  local healed = triggers(W, h)
  eq(#healed, 1, "heal is one spawn")
  local s = healed[1]
  eq(s:find("--trigger noah_privacy ON=1 WHY=the screen", 1, true) ~= nil and s:find("--trigger noah_focus ID=", 1, true) ~= nil
    and s:find("--trigger noah_backup TITLE=", 1, true) ~= nil, true, "heal resends privacy, focus and backup: " .. s)
end)

test("screens away: the 2 s look does nothing; waking looks at once and resends everything", function()
  local W = S.load({ windows = { band, indicator } })
  W.caffeinate(W.hs.caffeinate.watcher.screensDidSleep)
  local listed = W.listed
  tick(W)
  tick(W)
  eq(W.listed, listed, "no window list while the screens are away")
  local w0 = #W.tasks
  W.windows = { band }
  W.caffeinate(W.hs.caffeinate.watcher.screensDidWake)
  local woke = triggers(W, w0)
  eq(#woke, 1, "one call")
  eq(woke[1]:find("--trigger noah_privacy ON=0 WHY=", 1, true) ~= nil and woke[1]:find("noah_backup", 1, true) ~= nil, true,
    "waking resends everything: " .. woke[1])
end)

test("ctrl alt H holds privacy on, with its reason", function()
  local W = S.load({ windows = { band } })
  local k = #W.tasks
  W.hotkeys["ctrl+alt+H"]()
  eq(triggers(W, k)[1], "--trigger noah_privacy ON=1 WHY=held on (ctrl alt H)", "held on")
  W.hotkeys["ctrl+alt+H"]()
  eq(W.G.BarPrivacy.on, false, "and off again")
end)

test("camera, microphone and new windows each get a look at once and a second later", function()
  local cam, mic = S.device("camera", "cam-1"), S.device("mic", "mic-1")
  local W = S.load({ windows = { band }, cameras = { cam }, mics = { mic } })
  eq(cam.started == 1 and mic.started == 1, true, "camera and microphone watched")
  local looks = quickLooks(W)
  eq(#looks, 2, "two quick looks")
  cam.fn(cam, "gone", "glob", 0)
  eq(looks[1].starts == 1 and looks[2].starts == 1, true, "camera start asks for both looks")
  mic.fn("mic-1", "vmvc", "glob", 0)
  eq(looks[1].starts, 1, "a volume change asks for nothing")
  mic.fn("mic-1", "gone", "glob", 0)
  eq(looks[1].starts, 2, "microphone start asks for a look")
  W.advance(1)
  local windows
  for _, f in ipairs(W.filters) do
    if f.subs.created then windows = f end
  end
  windows.subs.created[2](nil)
  eq(looks[1].starts, 3, "a new window asks for a look")
  W.windows = { band, indicator }
  local n = #W.tasks
  looks[1].fn()
  W.settle()
  eq(triggers(W, n)[1], "--trigger noah_privacy ON=1 WHY=the screen, camera or microphone is in use", "quick look flips privacy")
  local mic2 = S.device("mic", "mic-2")
  W.mics[#W.mics + 1] = mic2
  W.audioWatcher("dev#")
  eq(mic.started == 1 and mic2.started == 1, true, "new microphone watched, old one not restarted")
  W.audioWatcher("dOut")
  eq(mic2.started, 1, "default output change does nothing")
end)

test("the watchdog reloads after 9 s missing, logs and counts it, holds off a minute, and leaves a stopped bar alone",
  function()
    local W = S.load({ windows = { band } })
    local home = W.home
    local p = #W.executes
    W.windows = {}
    for _ = 1, 4 do tick(W) W.now = W.now + 2 end -- missing at 0, 2, 4, 6
    eq(reloads(W), 0, "no reload before 9 s")
    eq(pgreps(W, p), 0, "no pgrep before 9 s")
    W.now = W.now + 4 -- 10 s
    tick(W)
    eq(reloads(W), 1, "reload after 9 s missing")
    eq(W.executes[#W.executes], "/usr/bin/pgrep -qx -u tester sketchybar", "exact pgrep for my own SketchyBar")
    local log = lines(home .. "/Library/Logs/sketchybar/watchdog.log")
    eq(#log == 1 and log[1]:match("reloading SketchyBar$") ~= nil, true, "reload logged to the file")
    eq(table.concat(lines(home .. "/.local/state/bar-watchdog.json")), '{"reloads":[' .. W.now .. ']}', "counted")
    eq(W.G.BarWatch():match("reloading=%d+") ~= nil, true, "BarWatch shows the reload in flight")
    for _ = 1, 10 do W.now = W.now + 2 tick(W) end
    eq(reloads(W), 1, "no second reload while one is in flight")
    lastReload(W):finish(0)
    W.now = W.now + 1
    for _ = 1, 12 do tick(W) W.now = W.now + 2 end
    log = lines(home .. "/Library/Logs/sketchybar/watchdog.log")
    eq(reloads(W), 1, "held off within a minute of the last reload")
    eq(#log == 2 and log[2]:match("holding off$") ~= nil, true, "hold off logged once")
    W.now = W.now + 60
    for _ = 1, 6 do tick(W) W.now = W.now + 2 end
    eq(reloads(W), 2, "second reload after a minute")
    local recorded = table.concat(lines(home .. "/.local/state/bar-watchdog.json"))
    local first, second = recorded:match('^{"reloads":%[(%d+),(%d+)%]}$')
    eq(first ~= nil and tonumber(first) < tonumber(second) and tonumber(second) == lastReload(W).started_at, true,
      "both reloads recorded, oldest first: " .. recorded)
    eq(io.open(home .. "/.local/state/bar-watchdog.json.partial"), nil, "no partial file left behind")
    lastReload(W):finish(1, "", "boom")
    log = lines(home .. "/Library/Logs/sketchybar/watchdog.log")
    eq(log[#log]:match("exited 1$") ~= nil, true, "failed reload logged")
    W.sketchybar = false
    W.now = W.now + 120
    for _ = 1, 10 do tick(W) W.now = W.now + 2 end
    eq(reloads(W), 2, "a stopped SketchyBar is left alone")
    W.sketchybar, W.locked = true, true
    for _ = 1, 10 do tick(W) W.now = W.now + 2 end
    eq(reloads(W), 2, "locked: left alone")
    W.locked = false
    W.windows = {}
    tick(W) W.now = W.now + 6
    W.windows = { band }
    tick(W) W.now = W.now + 2
    W.windows = {}
    tick(W) W.now = W.now + 6
    tick(W)
    eq(reloads(W), 2, "the band coming back restarts the 9 s")
  end)

test("Noah's Mac's guard restarted the bar 20 s ago: hold off; its old restarts don't count", function()
  local home = S.home()
  write(home .. "/Library/Application Support/Noah's Mac/bar-guard.json",
    '{"restarts":[' .. (S.now - 978307200 - 20) .. ']}')
  local W = S.load({ home = home, windows = { band } })
  W.windows = {}
  for _ = 1, 6 do tick(W) W.now = W.now + 2 end
  eq(reloads(W), 0, "held off after the guard's restart")
  W.now = W.now + 60
  for _ = 1, 6 do tick(W) W.now = W.now + 2 end
  eq(reloads(W), 1, "acts once the guard's restart is a minute old")
end)

test("five reloads this hour, read back after a Hammerspoon reload, hold it off; future and old ones don't count",
  function()
    local home, now = S.home(), S.now
    write(home .. "/.local/state/bar-watchdog.json",
      '{"reloads":[' .. table.concat({ now - 4000, now - 3000, now - 2500, now - 2000, now - 1000, now + 500 }, ",") .. "]}")
    local W = S.load({ home = home, windows = { band } })
    eq(W.G.BarWatch():match("reloads=4$") ~= nil, true, "four of them count: " .. W.G.BarWatch())
    write(home .. "/.local/state/bar-watchdog.json",
      '{"reloads":[' .. table.concat({ now - 3000, now - 2500, now - 2000, now - 1500, now - 1000 }, ",") .. "]}")
    W = S.load({ home = home, windows = { band } })
    W.windows = {}
    for _ = 1, 6 do tick(W) W.now = W.now + 2 end
    eq(reloads(W), 0, "five this hour: hold off")
  end)

test("a half-written state file doesn't stop the load; it counts as no reloads", function()
  local home = S.home()
  write(home .. "/.local/state/bar-watchdog.json", '{"reloads":[12')
  local ok, W = pcall(S.load, { home = home, windows = { band } })
  eq(ok, true, "loads: " .. tostring(W))
  eq(W.G.BarWatch():match("reloads=0$") ~= nil, true, "no reloads")
end)

test("a missed wake never stops privacy for good: the flag holds only while the session agrees", function()
  local W = S.load({ windows = { band } })
  local away = W.hs.caffeinate.watcher
  W.caffeinate(away.systemWillSleep) -- then the sleep never happens and no wake comes
  local listed = W.listed
  W.now = W.now + 30
  W.idle = 31 -- nobody has touched anything since
  tick(W)
  tick(W)
  eq(W.listed, listed, "no input since: the flag holds")
  eq(W.G.BarWatch():match("away=true") ~= nil, true, "BarWatch says away")
  W.idle, W.locked = 1, true
  tick(W)
  eq(W.listed, listed, "locked: the flag holds even with input")
  W.locked, W.console = false, false
  tick(W)
  eq(W.listed, listed, "off the console: the flag holds")
  W.windows = { band, indicator }
  local n = #W.tasks
  heal(W)
  eq(W.listed, listed + 1, "the heal looks while away")
  eq(triggers(W, n)[1]:find("noah_privacy ON=1", 1, true) ~= nil, true, "and goes private")
  W.windows = { band }
  heal(W)
  listed = W.listed
  W.console = true
  W.windows = { band, indicator }
  n = #W.tasks
  tick(W)
  eq(W.listed, listed + 1, "input since the flag: the 2 s look runs again")
  eq(triggers(W, n)[1], "--trigger noah_privacy ON=1 WHY=the screen, camera or microphone is in use", "private at once")
  eq(W.G.BarWatch():match("away=false") ~= nil, true, "the flag cleared itself")
  local log = lines(W.home .. "/Library/Logs/sketchybar/watchdog.log")
  eq(#log == 1 and log[1]:match("looking again$") ~= nil, true, "clearing it is logged once")
  W.windows = {}
  for _ = 1, 6 do tick(W) W.now = W.now + 2 end
  eq(reloads(W), 1, "the watchdog works again once the flag cleared")
  W.windows = { band }
  W.caffeinate(away.screensDidSleep)
  listed = W.listed
  for _ = 1, 5 do W.now = W.now + 600 W.idle = W.idle + 600 tick(W) end
  eq(W.listed, listed, "a screen asleep with no input since stays away")
end)

test("the bar's hello gets the backup pill back at once, with privacy and focus, in one call", function()
  local W = S.load({ windows = { band } })
  W.G.BarBackup("Backup 42% · 1h 5m left")
  W.windows = { band, indicator } -- privacy changes at the same moment: still one call
  local n = #W.tasks
  W.G.BarPrivacy.push(true)
  local hello = triggers(W, n)
  eq(#hello, 1, "the hello is one spawn")
  local _, privacies = hello[1]:gsub("noah_privacy", "")
  eq(hello[1]:find("--trigger noah_backup TITLE=Backup 42% · 1h 5m left", 1, true) ~= nil
    and hello[1]:find("noah_focus", 1, true) ~= nil and hello[1]:find("noah_privacy ON=1", 1, true) ~= nil and privacies == 1,
    true, "the hello resends backup, focus and privacy: " .. hello[1])
  n = #W.tasks
  tick(W)
  eq(#W.tasks, n, "nothing more on the next look")
end)

S.done()
