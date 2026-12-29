-- App hotkeys. Each opens or focuses its app, and when that app is already in front,
-- moves to its next window: ⌘⇧A again and again steps through Chrome's windows.
-- ⌘⇧Space stays unbound: macOS keeps it for the Screenshot app's visual intelligence.
--
-- Your own parts come from the local config (home/lib/local-config.zsh): the shared
-- browsers (each with an optional "key", its ⌥ key), and "chromeProfiles", a ⌘⇧ key for
-- each Chrome profile of yours (one on A takes ⌘⇧A for that profile's windows only). A
-- profile is known by its Google account, so the key finds it whatever folder Chrome gave
-- it on this Mac; home/bin/chrome-profiles gives each the name its window titles end with.

-- First, so the `hs` command line tool (inside Hammerspoon.app) works even if a later line fails.
require("hs.ipc")

local apps = {
  D = "com.apple.MobileSMS", -- Messages
  X = "com.apple.dt.Xcode",
  -- Takes ⌘⇧W from every app: Chrome, Safari and Xcode close a window with it.
  W = "com.github.wez.wezterm", -- WezTerm
  C = "com.anthropic.claudefordesktop", -- the Claude desktop app
}
local HOME = os.getenv("HOME")
local localConfig = hs.json.read(HOME .. "/.dotfiles/local/config.json")
  or hs.json.read(HOME .. "/.dotfiles/local.example.json")

local function standardWindows(app)
  local windows = {}
  for _, w in ipairs(app:allWindows()) do
    if w:isStandard() then table.insert(windows, w) end
  end
  return windows
end

-- Focuses the window after `current` among `windows`, in a fixed order, so repeated presses
-- visit every window instead of bouncing between two. False when there is nowhere to go.
local function cycle(windows, current)
  if #windows < 2 or not current then return false end
  -- A sorted copy: callers keep their front-to-back order for when this returns false.
  local sorted = { table.unpack(windows) }
  table.sort(sorted, function(a, b) return a:id() < b:id() end)
  for i, w in ipairs(sorted) do
    if w:id() == current:id() then
      sorted[i % #sorted + 1]:focus()
      return true
    end
  end
  return false
end

-- The agents' shared browsers (home/lib/agent-browser.zsh) are Chromes too: the same app,
-- each started with its own --user-data-dir. Which one a Chrome is: "personal" for mine
-- (the only one started with no --user-data-dir), the shared browser's id, or "other" for
-- any other Chrome with a folder of its own, such as a script's headless one: counted as mine,
-- it had no windows, so every ⌘⇧ profile key opened a new window instead of finding the
-- profile's (2026-11-18). Remembered per process, since asking costs a `ps`.
-- Their profiles live where home/lib/agent-browser.zsh puts them: main's in
-- ~/.local/share/agent-browser, each other's in ~/.local/share/agent-browser-<id>.
local AGENT_STATE = HOME .. "/.local/share/agent-browser"
local function agentState(name) return AGENT_STATE .. (name == "main" and "" or "-" .. name) end
local owners = {}
local function chromeOwner(app)
  local pid = app:pid()
  if owners[pid] == nil then
    local command = hs.execute("/bin/ps -o command= -p " .. pid)
    local prefix = "--user-data-dir=" .. AGENT_STATE
    local at = command:find(prefix, 1, true)
    local suffix = at and command:sub(at + #prefix):match("^(%-?[%w_]*)/profile%f[%s%z]")
    if suffix then
      owners[pid] = suffix == "" and "main" or suffix:sub(2)
    else
      owners[pid] = command:find("--user-data-dir=", 1, true) and "other" or "personal"
    end
  end
  return owners[pid]
end

-- My own Chrome. The app's bundle ID alone could land on one of the agents'.
local function personalChrome()
  for _, app in ipairs(hs.application.applicationsForBundleID("com.google.Chrome")) do
    if chromeOwner(app) == "personal" then return app end
  end
end

-- A new process hands its arguments to my running Chrome (or starts it), which opens a
-- window: in the given profile, or the last one used.
local function openChrome(...)
  hs.task.new("/usr/bin/open", nil, { "-na", "Google Chrome", "--args", ... }):start()
end

-- The profiles Chrome has loaded, from the files it holds open in each profile's folder.
local function loadedProfiles(app)
  local loaded, count = {}, 0
  for dir in hs.execute("/usr/sbin/lsof -p " .. app:pid() .. " -Fn"):gmatch("/Google/Chrome/([^/\n]+)/") do
    if not loaded[dir] and (dir == "Default" or dir:match("^Profile %d+$")) then
      loaded[dir] = true
      count = count + 1
    end
  end
  return loaded, count
end

-- The folder of the profile signed in to `email` ("Profile 8"), as home/bin/chrome-profiles
-- last found it: macOS keeps Hammerspoon out of Chrome's own folder.
local function profileDir(email)
  local dirs = hs.json.read(HOME .. "/.local/state/chrome-profiles.json")
  return dirs and dirs[email]
end

-- Which windows belong to a profile ({ email = "me@school.edu", name = "School" }). Chrome
-- names the profile at the end of each window's title ("… - Google Chrome - Noah (School)")
-- only while two or more profiles are loaded; with one, every window is that profile's.
local function profileWindows(app, profile)
  local loaded, count = loadedProfiles(app)
  local dir = profileDir(profile.email)
  if not dir or not loaded[dir] then return {} end
  local windows = {}
  for _, w in ipairs(standardWindows(app)) do
    local title = w:title()
    -- Browser windows only, not the profile picker ("Who's using Chrome?").
    local browser = title:find("Google Chrome", 1, true)
    local named = title:match("%(" .. profile.name .. "%)$") or title:match("%- " .. profile.name .. "$")
    if browser and (count == 1 or named) then table.insert(windows, w) end
  end
  return windows
end

local function chrome()
  local app = personalChrome()
  if not app or #standardWindows(app) == 0 then return openChrome() end
  local front = hs.application.frontmostApplication()
  if front and front:pid() == app:pid() and cycle(standardWindows(app), app:focusedWindow()) then return end
  app:activate()
end

local function chromeProfile(profile)
  local app = personalChrome()
  local windows = app and profileWindows(app, profile) or {}
  if #windows == 0 then
    local dir = profileDir(profile.email)
    if not dir then
      hs.alert.show("No Chrome profile signed in to " .. profile.email .. ": run chrome-profiles")
      return
    end
    return openChrome("--profile-directory=" .. dir)
  end
  local front = hs.application.frontmostApplication()
  if front and front:pid() == app:pid() and cycle(windows, app:focusedWindow()) then return end
  -- allWindows lists front to back: the profile's window used last.
  windows[1]:focus()
end

-- Reachable from the `hs` tool, to check them without pressing keys.
Hotkeys = {
  chrome = chrome, chromeProfile = chromeProfile, personalChrome = personalChrome,
  profileWindows = profileWindows, profileDir = profileDir,
}

local profileKeys = {}
for _, profile in ipairs(localConfig.chromeProfiles) do
  profileKeys[profile.key] = true
  hs.hotkey.bind({ "cmd", "shift" }, profile.key, function() chromeProfile(profile) end)
end
if not profileKeys.A then hs.hotkey.bind({ "cmd", "shift" }, "A", chrome) end
for key, bundleID in pairs(apps) do
  hs.hotkey.bind({ "cmd", "shift" }, key, function()
    local front = hs.application.frontmostApplication()
    if front and front:bundleID() == bundleID and cycle(standardWindows(front), front:focusedWindow()) then
      return
    end
    -- Also reopens a window when the app is running with none open.
    hs.application.launchOrFocusByBundleID(bundleID)
  end)
end

-- The shared browsers I open from their launchers (agent-browser-mode). Each window of one
-- wears its icon as a badge in the bottom-right corner while it's in front, so I always
-- know whose browser I'm typing in. They run windowed but hidden, and stay out of sight
-- until I open one: from its launcher, its Dock icon or ⌘Tab. One that shows itself
-- (Chrome starting and restoring its windows, an agent's new tab un-hiding it) is hidden
-- again, and one I opened goes back once I'm done with it: when I close its last window,
-- hide it, or leave it out of the front for a while.
local IDLE = 15 * 60
local function agentBrowser(app)
  local name = app and app:bundleID() == "com.google.Chrome" and chromeOwner(app)
  return name ~= "personal" and name or nil
end

local badge = hs.canvas.new({ x = 0, y = 0, w = 36, h = 36 }):level(hs.canvas.windowLevels.floating)
local badgeFor
local function updateBadge()
  local window = hs.window.focusedWindow()
  local name = window and agentBrowser(window:application())
  local icon = name and HOME .. "/.config/agent-browser/" .. name .. "/icon.png"
  if not (icon and hs.fs.attributes(icon) and window:isStandard()) then
    badge:hide()
    return
  end
  if badgeFor ~= name then
    badge[1] = { type = "image", image = hs.image.imageFromPath(icon), imageScaling = "scaleProportionally" }
    badgeFor = name
  end
  local frame = window:frame()
  badge:topLeft({ x = frame.x + frame.w - 46, y = frame.y + frame.h - 46 }):show()
end
-- hs.window.filter loads hs.spaces, which reads the Dock's app as it loads and fails while
-- the Dock isn't running yet. At login Hammerspoon can start minutes before it.
local function dockRunning() return #hs.application.applicationsForBundleID("com.apple.dock") > 0 end
DockWaiter = hs.timer.waitUntil(dockRunning, function()
  BadgeWatcher = hs.window.filter.new("Google Chrome")
    :subscribe({ hs.window.filter.windowFocused, hs.window.filter.windowUnfocused, hs.window.filter.windowMoved,
      hs.window.filter.windowDestroyed, hs.window.filter.windowMinimized }, function() hs.timer.doAfter(0, updateBadge) end)
end, 1)
-- Whether I have it open to look at (agent-browser-mode keeps the same file).
local function opened(name) return hs.fs.attributes(agentState(name) .. "/visible") ~= nil end
local function setOpened(name, yes)
  local path = agentState(name) .. "/visible"
  if yes then
    local file = io.open(path, "w")
    if file then file:close() end
  else
    os.remove(path)
  end
end

-- How long a process has run, in seconds. A shared Chrome brings itself to the front while
-- it starts and restores its windows, which isn't me opening it. (Asked of the process,
-- since the app watcher can report its launch after that.)
local STARTING = 20
local function runningFor(pid)
  local elapsed = hs.execute("/bin/ps -o etime= -p " .. pid):match("[%d:%-]+")
  if not elapsed then return math.huge end
  -- [[days-]hours:]minutes:seconds
  local days, clock = elapsed:match("^(%d+)%-(.+)$")
  local seconds = 0
  for part in (clock or elapsed):gmatch("%d+") do seconds = seconds * 60 + tonumber(part) end
  return (tonumber(days) or 0) * 86400 + seconds
end
local function agentChromes()
  local found = {}
  for _, app in ipairs(hs.application.applicationsForBundleID("com.google.Chrome")) do
    local name = agentBrowser(app)
    if name then found[name] = app end
  end
  return found
end

-- One I haven't opened stays hidden. Chrome un-hides itself when it opens a window (as it
-- starts, or for an agent's tab) without telling the app watcher, but accessibility hears it:
-- each shared Chrome is watched for being shown and for a new window, and looked at half a
-- second later, by when a Dock click or ⌘Tab that showed it has marked it opened (FocusWatcher
-- below). While one starts it is also looked at every second, and its watcher is started
-- again once it has settled, since one started too early hears nothing. HideTimer below is
-- the backstop.
local function hideUnopened()
  for name, app in pairs(agentChromes()) do
    if not opened(name) and not app:isHidden() then app:hide() end
  end
end
local hideLater = hs.timer.delayed.new(0.5, hideUnopened)
local function hideSoon()
  if not hideLater:running() then hideLater:start() end
end
-- Named before any app:newWatcher: loading hs.uielement is what lets that return a watcher.
local SHOWN = { hs.uielement.watcher.applicationShown, hs.uielement.watcher.windowCreated }
ShownWatchers = {}
local function watchShown(app)
  local pid = app:pid()
  if ShownWatchers[pid] then ShownWatchers[pid]:stop() end
  ShownWatchers[pid] = app:newWatcher(hideSoon):start(SHOWN)
end
local startingUntil = 0
KeepHidden = hs.timer.new(1, function()
  hideUnopened()
  if os.time() < startingUntil then return end
  KeepHidden:stop()
  for _, app in pairs(agentChromes()) do watchShown(app) end
end)
local function chromeStarted(app)
  watchShown(app)
  startingUntil = os.time() + STARTING
  if not KeepHidden:running() then KeepHidden:start() end
end

local watcher = hs.application.watcher
FocusWatcher = watcher.new(function(_, event, app)
  if event == watcher.activated or event == watcher.deactivated then updateBadge() end
  if not (app and app:bundleID() == "com.google.Chrome") then return end
  local name = agentBrowser(app)
  if not name then return end
  if event == watcher.activated then
    if not opened(name) and runningFor(app:pid()) < STARTING then
      app:hide()
    else
      -- I picked it, from the Dock or ⌘Tab.
      setOpened(name, true)
    end
  elseif event == watcher.hidden then
    setOpened(name, false)
  elseif event == watcher.unhidden then
    hideSoon()
  elseif event == watcher.launched then
    chromeStarted(app)
  elseif event == watcher.terminated then
    owners[app:pid()], ShownWatchers[app:pid()] = nil, nil
  end
end):start()
for _, app in pairs(agentChromes()) do chromeStarted(app) end

-- For agent-browser-mode, through the `hs` tool: macOS lets only the app in front (or one
-- with Hammerspoon's permissions) bring another app forward. True when that browser runs.
AgentBrowsers = {
  show = function(name)
    setOpened(name, true)
    local app = agentChromes()[name]
    if not app then return false end
    app:unhide()
    -- Through its window: macOS ignores a request to activate an app that comes from one
    -- that isn't in front, Hammerspoon included, but focusing a window still works. A
    -- window that was hidden a moment ago takes a moment to be reachable.
    local function focus(tries)
      local window = app:mainWindow() or standardWindows(app)[1]
      if window then
        window:focus()
      elseif tries > 0 then
        hs.timer.doAfter(0.1, function() focus(tries - 1) end)
      else
        app:activate(true)
      end
    end
    focus(20)
    return true
  end,
  hide = function(name)
    setOpened(name, false)
    local app = agentChromes()[name]
    if app then app:hide() end
    return app ~= nil
  end,
}

-- When the session ends (logout, restart, shutdown), close the shared browsers' Chromes over
-- their DevTools ports and keep their jobs from starting new ones: macOS's own quit request
-- goes unanswered by a Chrome with no windows left, which stops the logout with "Google Chrome
-- interrupted log out" (home/bin/agent-browser-logout). Detached with nohup, so it finishes
-- even after macOS has quit Hammerspoon.
LogoutWatcher = hs.caffeinate.watcher.new(function(event)
  if event == hs.caffeinate.watcher.systemWillPowerOff then
    hs.execute("nohup " .. HOME .. "/.dotfiles/home/bin/agent-browser-logout >/dev/null 2>&1 &")
  end
end):start()

-- A login ends at a clean desktop. macOS 27 relaunches apps on its own at login, from its
-- persistent apps list (~/Library/Group Containers/group.com.apple.loginwindow.persistent-apps,
-- kept by loginwindow whatever "Reopen windows" says), and those show their windows:
-- ColorSlurp's, AltTab's settings, Hammerspoon's console, and my Chrome with an empty New Tab. So for the first minute of a session,
-- the menu bar helpers' windows close (the apps keep running) and a Chrome of mine that macOS
-- just started with nothing but new tabs quits. Anything I open in that minute is left alone.
-- Logi Options+'s window (com.logi.optionsplus) is opened by its agent as the session starts, not
-- by macOS, and no setting of its own stops it; the agent (com.logi.cp-dev-mgr) drives the
-- mouse's buttons and wheel, so it keeps running, and the window's app quits instead, for the
-- first two minutes: Options+ opened after that stays open.
local QUIT_AT_LOGIN, QUIT_FOR = { "com.logi.optionsplus" }, 120
local QUIET_AT_LOGIN = {
  "com.IdeaPunch.ColorSlurp", "com.ideapunch.colorslurp", "com.objective-see.lulu.app", "com.objective-see.oversight",
  "com.lwouis.alt-tab-macos",
}
local sessionPid = hs.execute("/usr/bin/pgrep -n -x -u $(/usr/bin/id -u) loginwindow"):match("%d+")
if sessionPid and runningFor(sessionPid) < QUIT_FOR then
  local sessionAge = runningFor(sessionPid)
  local quietUntil, quitUntil = os.time() + 60, os.time() + QUIT_FOR - sessionAge
  LoginQuiet = hs.timer.doEvery(1, function()
    if os.time() > quitUntil then
      LoginQuiet:stop()
      return
    end
    for _, id in ipairs(QUIT_AT_LOGIN) do
      for _, app in ipairs(hs.application.applicationsForBundleID(id)) do app:kill() end
    end
    if os.time() > quietUntil then return end
    hs.closeConsole() -- shown when Hammerspoon is opened again while it runs
    for _, id in ipairs(QUIET_AT_LOGIN) do
      for _, app in ipairs(hs.application.applicationsForBundleID(id)) do
        for _, window in ipairs(app:visibleWindows()) do window:close() end
      end
    end
    local mine = personalChrome()
    if mine and runningFor(mine:pid()) < 120 then
      local windows = mine:allWindows()
      local onlyNewTabs = #windows > 0
      for _, window in ipairs(windows) do
        if not (window:title() or ""):match("^New Tab") then onlyNewTabs = false end
      end
      if onlyNewTabs then mine:kill() end
    end
  end)
end

-- A shared browser's "key" in the local config opens it with ⌥ and that key, the way its
-- launcher does (agent-browser-mode, which also waits for a Chrome that is restarting).
-- Pressed again while it is in front, it steps through its windows like the app hotkeys.
-- ⌥ plus a letter types a character on a Mac keyboard (⌥E is the acute accent), so each one
-- bound here no longer types its character anywhere.
for _, browser in ipairs(localConfig.browsers) do
  if browser.key then
    hs.hotkey.bind({ "alt" }, browser.key, function()
      local front = hs.application.frontmostApplication()
      if front and agentBrowser(front) == browser.id and cycle(standardWindows(front), front:focusedWindow()) then
        return
      end
      hs.task.new(HOME .. "/.dotfiles/home/bin/agent-browser-mode", nil, { browser.id, "show" }):start()
    end)
  end
end

local lastSeen = {}
HideTimer = hs.timer.doEvery(30, function()
  for _, app in ipairs(hs.application.applicationsForBundleID("com.google.Chrome")) do
    local name = agentBrowser(app)
    local visible = name and hs.fs.attributes(agentState(name) .. "/visible")
    if name and not visible then
      lastSeen[name] = nil
      -- Missed while Hammerspoon wasn't running, say.
      if not app:isHidden() then app:hide() end
    elseif name then
      if app:isFrontmost() or not lastSeen[name] then lastSeen[name] = os.time() end
      -- A moment's grace after it's opened, while it opens a window for its tab.
      local settled = os.time() - visible.modification > 10
      if settled and (#standardWindows(app) == 0 or os.time() - lastSeen[name] > IDLE) then
        lastSeen[name] = nil
        app:hide()
      end
    end
  end
end)

-- A Time Machine backup's progress in the menu bar ("Backup 17% · 4h 42m left") while one
-- runs; gone the rest of the time. Clicking it shows the details. Its place, at the left end,
-- is in home.nix (home.activation.menuBarOrder).
-- Time Machine tells no app when a backup starts, but backupd posts com.apple.backupd.progress
-- (a notifyd notification) about twice a second while one runs. So while none runs, `notifyutil
-- -1` waits for the first of those, costing nothing; while one runs, tmutil is asked every 15
-- seconds until it says the backup is done. A progress note with no backup running holds off the
-- next wait for 15 seconds, so it can't spin, and BackupTimer looks every 10 minutes in case a
-- macOS update renames the notification.
local function duration(seconds)
  local hours, minutes = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
  return hours > 0 and string.format("%dh %dm", hours, minutes) or string.format("%dm", math.max(minutes, 1))
end
local function gigabytes(bytes) return string.format("%.0f GB", bytes / 1e9) end

local BACKUP_EVERY = 15
BackupItem = hs.menubar.new(false, "backup")
-- The tasks are kept: Hammerspoon ends a task it has let go of.
local updateBackup, backupWaiter, backupLook
local backupNext = hs.timer.delayed.new(BACKUP_EVERY, function() updateBackup() end)
local function waitForBackup()
  if backupWaiter and backupWaiter:isRunning() then return end
  backupWaiter = hs.task.new("/usr/bin/notifyutil", function() updateBackup(true) end,
    { "-1", "com.apple.backupd.progress" })
  backupWaiter:start()
end
local backupWaitLater = hs.timer.delayed.new(BACKUP_EVERY, waitForBackup)
function updateBackup(heard)
  backupLook = hs.task.new("/usr/bin/tmutil", function(_, out)
    local status = hs.plist.readString(out or "") or {}
    if not status.Running then
      BackupItem:removeFromMenuBar()
      if BarBackup then BarBackup("") end
      if heard then backupWaitLater:start() else waitForBackup() end
      return
    end
    backupWaitLater:stop()
    backupNext:start()
    local progress = status.Progress or {}
    local percent = tonumber(progress.Percent or status.Percent or -1) or -1
    local left = tonumber(progress.TimeRemaining)
    local title = "Backup"
    if percent >= 0 then title = title .. string.format(" %d%%", math.floor(percent * 100)) end
    if left then title = title .. " · " .. duration(left) .. " left" end
    -- Phases are CamelCase names (ThinningPreBackup): split into words for the menu.
    local phase = (status.BackupPhase or "Starting"):gsub("(%l)(%u)", "%1 %2")
    local menu = { { title = "Time Machine: " .. phase, disabled = true } }
    if progress.bytes and progress.totalBytes then
      table.insert(menu, { title = gigabytes(progress.bytes) .. " of " .. gigabytes(progress.totalBytes) .. " copied", disabled = true })
    end
    if status.DestinationMountPoint then
      table.insert(menu, { title = "To " .. status.DestinationMountPoint, disabled = true })
    end
    table.insert(menu, { title = "-" })
    table.insert(menu, { title = "Time Machine Settings…", fn = function()
      hs.execute("/usr/bin/open 'x-apple.systempreferences:com.apple.Time-Machine-Settings.extension'")
    end })
    BackupItem:setTitle(title):setMenu(menu):returnToMenuBar()
    if BarBackup then BarBackup(title) end
  end, { "status", "-X" })
  backupLook:start()
end
updateBackup()
BackupTimer = hs.timer.doEvery(600, function() updateBackup() end)

-- A display plugged in (or switched to a new resolution) gets the Lilac Moon wallpaper on its
-- own: wallpaper/new-displays.sh builds the size if it's new (about a minute) and sets it.
-- Plugging in sends a burst of events, so it runs once things have been quiet for 3 seconds.
local wallpaperTask, wallpaperAgain
local function wallpaperForDisplays()
  -- A change during a build runs it once more afterward, for a display plugged in meanwhile.
  if wallpaperTask and wallpaperTask:isRunning() then wallpaperAgain = true return end
  wallpaperTask = hs.task.new("/bin/sh", function(code, built, err)
    if code ~= 0 then
      hs.notify.new({ title = "Wallpaper", informativeText = "Couldn't set up the new display's wallpaper: run ~/.dotfiles/wallpaper/new-displays.sh to see why." }):send()
      print("wallpaper: new-displays.sh exited " .. code .. "\n" .. (err or ""))
    elseif built ~= "" then
      hs.notify.new({ title = "Wallpaper", informativeText = "Lilac Moon is on the new display." }):send()
    end
    if wallpaperAgain then
      wallpaperAgain = false
      hs.timer.doAfter(0, wallpaperForDisplays)
    end
  end, { HOME .. "/.dotfiles/wallpaper/new-displays.sh" })
  wallpaperTask:start()
end
local wallpaperDelay = hs.timer.delayed.new(3, wallpaperForDisplays)
DisplayWatcher = hs.screen.watcher.new(function() wallpaperDelay:start() end):start()
-- Also at login and on each reload, for a display plugged in while Hammerspoon wasn't running.
wallpaperDelay:start()

-- The Q1 Ultra's lighting key (Fn+Q) steps through only my lighting modes, and Fn+A steps back:
-- `q1-light bind` makes those keys send F19 and F20, and these run `q1-light next` and `prev`
-- (home/lib/q1-light.swift has the modes). Over USB, and likely through the 2.4 GHz receiver
-- (untested); on Bluetooth the keyboard can't be reached, so the keys do nothing.
local lightTask
local function stepLight(direction)
  -- A press while the last one is still talking to the keyboard is dropped, not queued.
  if lightTask and lightTask:isRunning() then return end
  lightTask = hs.task.new(HOME .. "/.dotfiles/home/bin/q1-light", function(code, out, err)
    if code == 0 then
      hs.alert.closeAll()
      hs.alert.show("Lighting: " .. (out:match("^(%w+):") or "?"), 0.8)
    else
      print("q1-light " .. direction .. " exited " .. code .. "\n" .. (err or ""))
    end
  end, { direction })
  lightTask:start()
end
-- An event tap, not hs.hotkey: something on this Mac holds F13 to F19 as global hotkeys, so a
-- hotkey on F19 never fired (2026-11-30). The tap sees the keys first and keeps them to itself.
local lightKeys = { [hs.keycodes.map.f19] = "next", [hs.keycodes.map.f20] = "prev" }
LightKeyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(event)
  local direction = lightKeys[event:getKeyCode()]
  if not direction then return false end
  if event:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) ~= 1 then stepLight(direction) end
  return true
end):start()
-- macOS turns a tap off if it ever answers too slowly: turn it back on.
LightKeyTimer = hs.timer.doEvery(30, function()
  if not LightKeyTap:isEnabled() then LightKeyTap:start() end
  if RoomKeyTap and not RoomKeyTap:isEnabled() then RoomKeyTap:start() end
  if RoomMouseTap and not RoomMouseTap:isEnabled() then RoomMouseTap:start() end
end)

-- The room's lights from the mouse and Caps Lock (room-input.lua says what each press means):
-- the MX Master's forward and back buttons step through the scenes, both together start the
-- rainbow wave, as does Caps Lock tapped twice; Caps Lock twice and then "party" plays the party
-- burst (about 5 s, then the room as it was; the Party scene itself is ⌃⌥P and the menus).
-- Each runs `noah room` (noah-os) here, or on the local config's roomHost over ssh, as Noah's
-- Mac does. A scene press while the last is still running is dropped, not queued, as is a wave
-- while one runs. The buttons arrive as mouse buttons 4 and 5 (Hammerspoon's 3 and 4) when
-- Logi Options+ leaves them alone, or, as Options+ sends its Back and Forward as swipe gestures
-- nothing else can tell apart, as the keystrokes ⌃⌥⇧⌘[ and ⌃⌥⇧⌘] that Options+ is set to send
-- for them. Either way they are kept from the app in front, so a browser doesn't also go back.
local roomInputPath = hs.fs.pathToAbsolute(hs.configdir .. "/init.lua"):match("^(.*)/") .. "/room-input.lua"
local NOAH = HOME .. "/coding/noah-os/bin/noah"
local roomTasks, sceneNames = {}, nil

-- `noah room <args>` here, or on roomHost (the Mac with noah-os) when this Mac has none.
local function roomCommand(args)
  if hs.fs.attributes(NOAH) then return NOAH, { "room", table.unpack(args) } end
  local host = localConfig and localConfig.roomHost
  if type(host) ~= "string" or host == "" then return nil end
  return "/usr/bin/ssh", { "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", host,
    '"$HOME/coding/noah-os/bin/noah" room ' .. table.concat(args, " ") }
end

-- The scenes' names ("lilac-moon" is Lilac Moon), from the room's public export, read once.
local function loadSceneNames()
  local exe, args = roomCommand({ "export", "--public" })
  if not exe or sceneNames then return end
  sceneNames = {}
  hs.task.new(exe, function(code, out)
    local export = code == 0 and hs.json.decode(out or "")
    for _, scene in ipairs(export and export.scenes or {}) do sceneNames[scene.key] = scene.name end
  end, args):start()
end

local function sceneName(key)
  return (sceneNames and sceneNames[key]) or (key:gsub("-", " "):gsub("^%l", string.upper))
end

-- One `noah room` run per kind ("scene", "effect") at a time.
local function roomRun(kind, what)
  if roomTasks[kind] and roomTasks[kind]:isRunning() then return end
  local exe, args = roomCommand(kind == "scene" and { "scene", what, "--json" } or { "effect", what, "--json" })
  if not exe then
    hs.alert.show("No noah room on this Mac", 1.5)
    return
  end
  loadSceneNames()
  roomTasks[kind] = hs.task.new(exe, function(code, out, err)
    hs.alert.closeAll()
    if code == 0 then
      if kind == "effect" then
        hs.alert.show(what == "party" and "Party!" or "Rainbow wave", 0.8)
        return
      end
      -- next and prev answer with the scene they set; without one, no name is better than a wrong one.
      local ok, result = pcall(hs.json.decode, out or "")
      local key = ok and type(result) == "table" and type(result.scene) == "string" and result.scene
        or (what ~= "next" and what ~= "prev" and what)
      if key then hs.alert.show("Lights: " .. sceneName(key), 0.8) end
      return
    end
    -- Words only, never what the room said: its answers can carry presence and sleep times.
    print("noah room " .. kind .. " " .. what .. " exited " .. code .. "\n" .. (err or ""))
    if code == 4 then
      hs.alert.show("The room service isn't running", 1.5)
    elseif code == 2 then
      hs.alert.show("The room service doesn't know " .. (kind == "effect" and "that effect" or "that scene") .. " yet", 1.5)
    else
      hs.alert.show("The lights didn't change", 1.5)
    end
  end, args)
  roomTasks[kind]:start()
end

local loadedInput, RoomInput = pcall(dofile, roomInputPath)
if not loadedInput then
  print("room-input.lua didn't load: " .. tostring(RoomInput))
else
  RoomPresses = RoomInput.new({
    now = hs.timer.secondsSinceEpoch,
    after = hs.timer.doAfter,
    act = roomRun,
  })

  local types, props = hs.eventtap.event.types, hs.eventtap.event.properties
  local sideButtons = { [3] = "prev", [4] = "next" }
  RoomMouseTap = hs.eventtap.new({ types.otherMouseDown, types.otherMouseUp }, function(event)
    local direction = sideButtons[event:getProperty(props.mouseEventButtonNumber)]
    if not direction then return false end
    if event:getType() == types.otherMouseDown then RoomPresses.button(direction) end
    return true
  end):start()

  -- The chords Logi Options+ sends for the side buttons, and Caps Lock's toggles. While
  -- Options+ is in front its own keystroke field gets the chord, so it can be recorded there.
  local capsLock = hs.keycodes.map.capslock or 57
  local alphaShift = hs.eventtap.event.rawFlagMasks.alphaShift
  local chords = { [hs.keycodes.map["["]] = "prev", [hs.keycodes.map["]"]] = "next" }
  local capsOn = hs.hid.capslock.get()
  local capsQuietUntil = 0
  RoomKeyTap = hs.eventtap.new({ types.keyDown, types.flagsChanged }, function(event)
    if event:getType() == types.flagsChanged then
      if event:getKeyCode() ~= capsLock then return false end
      local on = (event:rawFlags() & alphaShift) ~= 0
      -- Only a real change of state is a toggle, and not the one this sets back itself.
      if on == capsOn then return false end
      capsOn = on
      if hs.timer.secondsSinceEpoch() < capsQuietUntil then return false end
      local restore = RoomPresses.capsToggled(on)
      if restore ~= nil then
        hs.timer.doAfter(0.25, function()
          if hs.hid.capslock.get() ~= restore then
            capsQuietUntil = hs.timer.secondsSinceEpoch() + 0.5
            hs.hid.capslock.set(restore)
          end
        end)
      end
      return false
    end
    local held = event:getProperty(props.keyboardEventAutorepeat) == 1
    local flags = event:getFlags()
    local direction = chords[event:getKeyCode()]
    if direction and flags:containExactly({ "cmd", "alt", "ctrl", "shift" }) then
      local front = hs.application.frontmostApplication()
      if front and front:bundleID() == "com.logi.optionsplus" then return false end
      if not held then RoomPresses.button(direction) end
      return true
    end
    if held then return false end
    -- Only right after a double tap, and never in a password field (macOS keeps those keys
    -- from every tap anyway while secure input is on).
    if not RoomPresses.listening() or hs.eventtap.isSecureInputEnabled() then return false end
    local char
    if not (flags.cmd or flags.ctrl or flags.alt) then
      char = event:getCharacters(true)
      char = char and char:lower():match("^%l$")
    end
    RoomPresses.key(char)
    return false
  end):start()
end

-- The Lilac Moon bar (home/.config/sketchybar). Three things it can't do itself:
-- - Private mode. While anything captures the screen (a Zoom, Meet, Teams or FaceTime share, a
--   recording, someone viewing this Mac through Screen Sharing; never the microphone or camera
--   alone), while a display is mirrored (a projector), or while ⌃⌥H holds it on, the bar's now
--   line shows times and counts, never what's on my day (bar-privacy.lua). It hears `noah_privacy`; the bar asks for it with
--   `hs -c 'BarPrivacy.push(true)'` when it starts, and stays private until it hears.
-- - today.json and freshness.json are rewritten every noah-os tick: `noah_today` tells the bar
--   at once instead of it reading them over and over.
-- - The frame and the windows inside it: see drawFrames and keepBelowBar below.
local barPath = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin/sketchybar"
local function barTrigger(args)
  if hs.fs.attributes(barPath) == nil then return end
  hs.task.new(barPath, nil, args):start()
end
-- Each event goes to the bar only when what it says changed. The last of each is kept, and all
-- of them are sent again when the bar starts and every minute (BarPrivacy.push below), so one
-- the bar missed (its `hs` call timed out) is put right within a minute.
local barSent = {}
local function barSend(event, force, ...)
  local args = { "--trigger", event, ... }
  local last = barSent[event]
  barSent[event] = args
  if force or not last or table.concat(last, "\n") ~= table.concat(args, "\n") then barTrigger(args) end
end

-- The app in front's menus, for the bar's titles and their popups (app-menus.lua). Reachable from
-- the bar as AppMenus.want, .press, .native and .look.
-- Beside this file in the repo, as room-input.lua is.
-- Only where the bar is installed. A rebuild swaps the profile's bin for a moment, and a reload
-- then (home-manager reloads this config as it activates) found no bar and left the titles dead
-- until the next reload: so it looks again for a minute.
do
  local realPath = roomInputPath:match("^(.*)/") .. "/app-menus.lua"
  local function startAppMenus()
    local ok, module = pcall(dofile, realPath)
    if ok then
      AppMenus = module.start(barTrigger)
    else
      print("app menus: " .. tostring(module))
    end
    AppMenusWatcher = hs.pathwatcher.new(realPath, hs.reload):start()
  end
  if realPath and hs.fs.attributes(barPath) then
    startAppMenus()
  elseif realPath then
    local tries = 0
    AppMenusWait = hs.timer.doEvery(2, function()
      tries = tries + 1
      if hs.fs.attributes(barPath) then
        AppMenusWait:stop()
        startAppMenus()
      elseif tries >= 30 then
        AppMenusWait:stop()
      end
    end)
  end
end

-- Time Machine's progress (BackupItem above, hidden with the menu bar) shows in the bar's tray;
-- a click there opens the same menu at the pointer.
function BarBackup(title)
  barSend("noah_backup", false, "TITLE=" .. (title or ""))
end
function BarBackupMenu()
  BackupItem:popupMenu(hs.mouse.absolutePosition())
end

-- Focus, for the bar: the mode that's on, from macOS's own records (reading them needs Full
-- Disk Access for Hammerspoon). `noah_focus` carries ID, MODE (its name) and TINT (its system color name);
-- empty when no Focus is on.
local dndDir = os.getenv("HOME") .. "/Library/DoNotDisturb/DB"
-- nil for a file that's missing or half written.
local function readJSON(path)
  local f = io.open(path)
  if not f then return nil end
  local text = f:read("a")
  f:close()
  local ok, data = pcall(hs.json.decode, text)
  return ok and type(data) == "table" and data or nil
end
local function pushFocus(force)
  local id, name, tint = "", "", ""
  local assertions = readJSON(dndDir .. "/Assertions.json")
  local records = assertions and assertions.data and assertions.data[1] and assertions.data[1].storeAssertionRecords
  if records and #records > 0 then
    local details = records[#records].assertionDetails or {}
    id = details.assertionDetailsModeIdentifier or ""
    local modes = readJSON(dndDir .. "/ModeConfigurations.json")
    local mode = modes and modes.data and modes.data[1] and modes.data[1].modeConfigurations
      and modes.data[1].modeConfigurations[id] and modes.data[1].modeConfigurations[id].mode or {}
    name, tint = mode.name or "Focus", mode.tintColorName or ""
  end
  barSend("noah_focus", force, "ID=" .. id, "MODE=" .. name, "TINT=" .. tint)
end
function BarFocus() pushFocus(true) end
if hs.fs.attributes(dndDir) then
  BarFocusWatcher = hs.pathwatcher.new(dndDir, function() pushFocus(false) end):start()
end
pushFocus(true)

-- The bar's watchdog. SketchyBar has lost its windows while it kept running (2026-12-02, a click
-- through to macOS's clock opening Notification Center), leaving no bar. Each look at the windows
-- (BarPrivacy.push below) also finds the band, a full-width window at the top of the main screen,
-- and once it has been missing for 9 seconds SketchyBar is restarted. It holds back whenever the
-- band isn't meant to show: the screen locked or asleep (on 2026-12-03 a night of those restarts
-- left launchd refusing to start the bar at all), or a full-screen app in front, where SketchyBar
-- hides its bar by design (a full-screen video used to set off a reload 9 seconds in, every
-- time). And it holds to one restart a minute and five an hour, counted in a file so a
-- Hammerspoon reload doesn't forget them. What it does goes to its log.
-- Noah's Mac's guard (apps/noahs-mac/Sources/BarGuard.swift) owns the rest: a SketchyBar that
-- isn't running, doesn't answer or is half loaded. So this leaves a stopped SketchyBar alone and
-- holds off for a minute after the guard restarts it (its bar-guard.json, Swift dates).
-- The other way round, each restart's time is in BAR_RELOADS, ~/.local/state/bar-watchdog.json,
-- written whole before the restart starts: {"reloads":[1765000000,1765003600]}, Unix seconds,
-- oldest first, only the last hour's. The guard can read it to hold off a minute after one.
local BAR_LOG = HOME .. "/Library/Logs/sketchybar/watchdog.log"
local BAR_RELOADS = HOME .. "/.local/state/bar-watchdog.json"
-- SketchyBar's launchd job (home.nix's programs.sketchybar).
local BAR_JOB = "gui/" .. (hs.execute("/usr/bin/id -u") or ""):gsub("%s", "") .. "/org.nix-community.home.sketchybar"
local GUARD_RESTARTS = HOME .. "/Library/Application Support/Noah's Mac/bar-guard.json"
local SWIFT_EPOCH = 978307200 -- the guard writes Swift dates: seconds since 2001
local function barLog(line)
  local file = io.open(BAR_LOG, "a")
  if not file then return print("bar: " .. line) end
  file:write(os.date("%Y-%m-%d %H:%M:%S "), line, "\n")
  file:close()
end
-- Times from the last hour, oldest first, as Unix times. A time from the future is dropped too,
-- so a clock set back can't hold reloads off.
local function lastHour(times, now, epoch)
  local kept = {}
  for _, t in ipairs(type(times) == "table" and times or {}) do
    t = type(t) == "number" and t + epoch
    if t and now - t >= 0 and now - t < 3600 then kept[#kept + 1] = t end
  end
  table.sort(kept)
  return kept
end
local barMissingSince, barScreensAway, barReloading, barHolding = nil, false, false, false
local barReloads = lastHour((readJSON(BAR_RELOADS) or {}).reloads, os.time(), 0)
-- For a look from the hs tool: hs -c 'return BarWatch()'.
function BarWatch()
  return string.format("missing=%ds away=%s reloading=%s reloads=%d",
    barMissingSince and os.time() - barMissingSince or 0, tostring(barScreensAway ~= false), tostring(barReloading), #barReloads)
end
local function barRunning()
  local _, ok = hs.execute("/usr/bin/pgrep -qx -u " .. os.getenv("USER") .. " sketchybar")
  return ok == true
end
-- barScreensAway is when the screens went away (asleep, locked or switched from), or false, and
-- it holds off the 2 second look and the watchdog. The caffeinate events below set and clear it,
-- but after a missed wake a screen share would wait for the minute's heal to go private. So it
-- holds only while the session agrees: locked, off the console, or no keyboard or mouse since
-- (either would have woken the screens). Otherwise it clears itself.
local function screensAway()
  if not barScreensAway then return false end
  local session = hs.caffeinate.sessionProperties() or {}
  if session.CGSSessionScreenIsLocked or session.kCGSSessionOnConsoleKey == false
    or hs.host.idleTime() >= os.time() - barScreensAway - 2 then
    return true
  end
  barScreensAway = false
  barLog("the screens were marked away, but I'm using them; looking again")
  return false
end
-- Whether the space showing on a screen is a full-screen app's (macOS's own space type).
local function fullScreenOn(screen)
  local space = screen and hs.spaces.activeSpaceOnScreen(screen)
  return space ~= nil and hs.spaces.spaceType(space) == "fullscreen"
end
local function watchBand(band)
  -- A restart that never reported back holds off the next only for 30 seconds.
  if barReloading and os.time() - barReloading > 30 then barReloading = false end
  if band or screensAway() or barReloading or hs.fs.attributes(barPath) == nil
    or fullScreenOn(hs.screen.primaryScreen()) then
    barMissingSince, barHolding = nil, false
    return
  end
  local now = os.time()
  barMissingSince = barMissingSince or now
  if now - barMissingSince < 9 then return end
  barMissingSince = nil
  local session = hs.caffeinate.sessionProperties() or {}
  if session.CGSSessionScreenIsLocked or not barRunning() then return end
  barReloads = lastHour(barReloads, now, 0)
  local guard = lastHour((readJSON(GUARD_RESTARTS) or {}).restarts, now, SWIFT_EPOCH)
  if #barReloads >= 5 or now - math.max(barReloads[#barReloads] or 0, guard[#guard] or 0) < 60 then
    if not barHolding then barLog("the band is missing, but SketchyBar was restarted recently; holding off") end
    barHolding = true
    return
  end
  barHolding = false
  barReloads[#barReloads + 1] = now
  -- Renamed into place, so the guard never reads a half-written file.
  local partial = BAR_RELOADS .. ".partial"
  if not (hs.json.write({ reloads = barReloads }, partial, false, true) and os.rename(partial, BAR_RELOADS)) then
    barLog("couldn't save the reload count to " .. BAR_RELOADS)
  end
  barReloading = now
  -- A restart of the launchd job, not `sketchybar --reload`: a reload rebuilds the bar inside the
  -- running SketchyBar, whose own state (the hover watch, a stage waiting to show) outlives it,
  -- and a reload has left the bar drawing but deaf to the pointer, its popups never opening, until
  -- a restart. A new SketchyBar starts clean. Run in the background, since launchctl can wait
  -- while launchd throttles the job.
  barLog("the band was missing for 9 seconds; restarting SketchyBar")
  local task = hs.task.new("/bin/launchctl", function(code)
    barReloading = false
    if code ~= 0 then barLog("launchctl kickstart exited " .. code) end
  end, { "kickstart", "-k", BAR_JOB })
  if not (task and task:start()) then
    barReloading = false
    barLog("couldn't start launchctl kickstart")
  end
end

-- The user switcher's rows (the bar's items/users.lua) switch through Control Center, the one
-- process macOS lets switch straight to another person's session: its Fast User Switching menu
-- extra (com.apple.menuextra.user, kept in the menu bar by home.nix and drawn under the bar) is
-- pressed, and in the panel it opens, that person's button. macOS then shows their own login, with
-- their password or Touch ID. No password passes through here. When the panel or the person
-- isn't found within 2 seconds, the login window comes up instead, as before.
BarUsers = {}
local function userExtra()
  for _, app in ipairs(hs.application.applicationsForBundleID("com.apple.MenuBarAgent")) do
    local el = hs.axuielement.applicationElement(app)
    if el then
      el:setTimeout(1)
      local bar = el:attributeValue("AXExtrasMenuBar")
      for _, group in ipairs(bar and bar:attributeValue("AXChildren") or {}) do
        for _, item in ipairs(group:attributeValue("AXChildren") or {}) do
          if item:attributeValue("AXIdentifier") == "com.apple.menuextra.user" then return item end
        end
      end
    end
  end
end
-- The person's button in Control Center's open panel, by the name it shows.
local function userButton(fullName)
  local cc = hs.application.get("com.apple.controlcenter")
  local el = cc and hs.axuielement.applicationElement(cc)
  if not el then return nil end
  el:setTimeout(1)
  local function find(e, depth)
    if depth > 6 then return nil end
    if e:attributeValue("AXRole") == "AXButton" then
      local label = e:attributeValue("AXAttributedDescription")
      label = type(label) == "userdata" and label:getString() or e:attributeValue("AXDescription")
      if label == fullName then return e end
    end
    for _, c in ipairs(e:attributeValue("AXChildren") or {}) do
      local hit = find(c, depth + 1)
      if hit then return hit end
    end
  end
  for _, w in ipairs(el:attributeValue("AXWindows") or {}) do
    local hit = find(w, 0)
    if hit then return hit end
  end
end
-- Run after this call returns, so the bar's `hs` call never waits on Control Center.
function BarUsers.switch(fullName)
  local function fallback(why)
    barLog("user switch: " .. why .. "; the login window instead")
    hs.execute("/usr/bin/open -g 'noahsmac://login-window'")
  end
  hs.timer.doAfter(0, function()
    local extra = userExtra()
    if not extra then return fallback("no Fast User Switching item in the menu bar") end
    extra:performAction("AXPress")
    local tries = 0
    BarUsersTimer = hs.timer.doEvery(0.05, function()
      tries = tries + 1
      local button = userButton(fullName)
      if button then
        BarUsersTimer:stop()
        button:performAction("AXPress")
      elseif tries >= 40 then
        BarUsersTimer:stop()
        extra:performAction("AXCancel")
        fallback("Control Center didn't list " .. fullName)
      end
    end)
  end)
end

BarPrivacy = { manual = false, why = "", on = nil }
-- Which moments make the bar private, and the reason it shows: bar-privacy.lua, beside this file.
local privacy = dofile(roomInputPath:match("^(.*)/") .. "/bar-privacy.lua")
local function mirrored()
  -- A mirrored display isn't its own screen to hs.screen; CoreGraphics knows. Asked only when
  -- the displays change, since system_profiler takes a moment.
  local out = hs.execute("/usr/sbin/system_profiler SPDisplaysDataType 2>/dev/null")
  return out and out:find("Mirror: On") ~= nil
end
local mirroring = mirrored()
-- One look answers two things: whether anything is capturing the screen, and whether the band is
-- up. Noah's Mac asks WindowServer 4 times a second and reads the window list once a second, off
-- its main thread, and writes "captured band time" here (apps/noahs-mac/Sources/BarLook.swift):
-- listing the windows here took 40 to 60 ms of Hammerspoon's main thread, and the key and mouse
-- taps waited behind it. Listed here only when that file is stale (the app not running).
local BAR_LOOK = HOME .. "/Library/Application Support/Noah's Mac/bar-look"
local function lookFile()
  local file = io.open(BAR_LOOK, "r")
  if not file then return nil end
  local line = file:read("l")
  file:close()
  return privacy.parse(line, os.time())
end
local function micOrCamera()
  for _, mic in ipairs(hs.audiodevice.allInputDevices()) do
    if mic:inUse() then return true end
  end
  for _, camera in ipairs(hs.camera.allCameras()) do
    if camera:isInUse() then return true end
  end
  return false
end
local function look()
  local captured, band = lookFile()
  if captured ~= nil then return captured, band end
  local screen = hs.screen.primaryScreen()
  return privacy.fromWindows(hs.window.list(true), screen and screen:fullFrame().w, micOrCamera())
end
-- With `all`, privacy goes out together with everything else the bar was last told, in one call:
-- for the bar's hello (privacy.lua asks with true when it starts, and the backup pill has no ask
-- of its own), the minute's heal and a wake.
function BarPrivacy.push(all)
  local captured, band = look()
  local why = privacy.why(BarPrivacy.manual, mirroring, captured)
  BarPrivacy.on, BarPrivacy.why = why ~= nil, why or ""
  local on, reason = "ON=" .. (BarPrivacy.on and "1" or "0"), "WHY=" .. BarPrivacy.why
  if all then
    barSent.noah_privacy = { "--trigger", "noah_privacy", on, reason }
    local args = {}
    for _, sent in pairs(barSent) do table.move(sent, 1, #sent, #args + 1, args) end
    barTrigger(args)
  else
    barSend("noah_privacy", false, on, reason)
  end
  watchBand(band)
end
local function barHeal() BarPrivacy.push(true) end
-- Noah's Mac posts each change of its look (a capture starting or stopping, the band coming or
-- going), so the bar goes private within a quarter second; the 2 second look below is for the
-- band's watchdog, and for privacy only when the app isn't running.
-- Only where the bar is installed (a Lilac Moon account: home.nix's programs.sketchybar).
if hs.fs.attributes(barPath) then
  hs.hotkey.bind({ "ctrl", "alt" }, "H", function()
    BarPrivacy.manual = not BarPrivacy.manual
    hs.alert.show(BarPrivacy.manual and "Bar: private" or "Bar: back to normal", 0.8)
    BarPrivacy.push()
  end)
  BarLookNotice = hs.distributednotifications.new(function() BarPrivacy.push() end,
    "com.noahbrauner.noahs-mac.bar-look"):start()
  BarLook = hs.timer.doEvery(2, function() if not screensAway() then BarPrivacy.push() end end)
  BarHeal = hs.timer.doEvery(60, barHeal)
end
BarScreenWatcher = hs.screen.watcher.new(function()
  mirroring = mirrored()
  BarPrivacy.push()
end):start()
BarScreenSleep = hs.caffeinate.watcher.new(function(event)
  local w = hs.caffeinate.watcher
  if event == w.screensDidSleep or event == w.screensDidLock or event == w.systemWillSleep
    or event == w.sessionDidResignActive then
    barScreensAway = os.time()
  elseif event == w.screensDidWake or event == w.screensDidUnlock or event == w.systemDidWake
    or event == w.sessionDidBecomeActive then
    barScreensAway, barMissingSince = false, nil
    barHeal()
  end
end):start()
BarPrivacy.push(true)

local systemDir = os.getenv("HOME") .. "/me/_system"
if hs.fs.attributes(systemDir) then
  BarTodayWatcher = hs.pathwatcher.new(systemDir, function(paths)
    for _, p in ipairs(paths) do
      if p:match("/today%.json$") or p:match("/freshness%.json$") then
        barTrigger({ "--trigger", "noah_today" })
        return
      end
    end
  end):start()
end

-- The frame: the bar's band continues down the sides and along the bottom of every screen as a
-- thin Lilac Moon border in the band's own translucent color, with rounded inner corners, so the
-- desktop sits inside one frame instead of under a strip. Drawn click-through above windows,
-- which stay inside it. While a full-screen app (a video, a game) has a screen, that screen's
-- frame steps aside, as SketchyBar's band does there, and comes back as the app leaves full screen
-- (syncFrames below).
-- side + gap (16) is where the bar's outer pills start and end too (bar.lua's padding), so they
-- line up with the windows' edges. The radius is the windows' own (16) plus the gap, so the
-- frame's corner runs parallel to a window's tucked into it.
-- Screens side by side are one window onto the scene, as the wallpaper spans them (wallpaper/
-- build.sh --span): an edge that meets another screen has no border and no rounded corners,
-- so only the row's outer corners round, and the bezels are the only line down the middle.
-- (Windows still keep side + gap from that edge, lined up with the pills.) A hairline of the
-- moon's iris traces the inside edge, so the border reads the same over sky, lake or a window.
local FRAME = { top = 40, side = 10, radius = 22, gap = 6, line = 0.16 }
local function frameColor()
  local ok, palette = pcall(hs.json.read, HOME .. "/.dotfiles/palette.json")
  local moon = ok and palette and palette.moon or {}
  -- the band's color (home/.config/sketchybar/bar.lua), and the moon's iris for the hairline
  return { hex = moon.base or "#1f1d30", alpha = 0.66, iris = moon.iris }
end
BarFrames = {}
local syncFrames
-- Which of a screen's left, right and bottom edges meet another screen along most of their
-- length (a screen above meets the band, which is the bar's already).
local function meets(screen)
  local f, out = screen:fullFrame(), { left = false, right = false, bottom = false }
  for _, other in ipairs(hs.screen.allScreens()) do
    if other ~= screen then
      local o = other:fullFrame()
      local rows = math.min(f.y + f.h, o.y + o.h) - math.max(f.y, o.y)
      local cols = math.min(f.x + f.w, o.x + o.w) - math.max(f.x, o.x)
      if rows > f.h / 2 and math.abs(o.x + o.w - f.x) <= 1 then out.left = true end
      if rows > f.h / 2 and math.abs(f.x + f.w - o.x) <= 1 then out.right = true end
      if cols > f.w / 2 and math.abs(f.y + f.h - o.y) <= 1 then out.bottom = true end
    end
  end
  return out
end

local function drawFrames()
  for _, f in ipairs(BarFrames) do f.canvas:delete() end
  BarFrames = {}
  if hs.fs.attributes(barPath) == nil then return end
  local color = frameColor()
  local line = { hex = (color.iris or "#c4a7e7"), alpha = FRAME.line }
  for _, screen in ipairs(hs.screen.allScreens()) do
    local f = screen:fullFrame()
    local m = meets(screen)
    -- The opening: inset by the border on a free edge; on an edge that meets another screen, run
    -- past it by the radius, so its corners round off screen and the edge stays square and open.
    local over = FRAME.radius + 2
    local x = m.left and -over or FRAME.side
    local right = m.right and f.w + over or f.w - FRAME.side
    local bottom = m.bottom and f.h + over or f.h - FRAME.side
    local opening = { x = x, y = FRAME.top, w = right - x, h = bottom - FRAME.top }
    local radii = { xRadius = FRAME.radius, yRadius = FRAME.radius }
    local c = hs.canvas.new(f)
    c:level(hs.canvas.windowLevels.status)
    c:behavior({ "canJoinAllSpaces", "stationary" })
    c:appendElements(
      { type = "rectangle", action = "fill", fillColor = { hex = color.hex, alpha = color.alpha } },
      -- The band itself is the bar's: leave its strip to it.
      { type = "rectangle", action = "fill", compositeRule = "clear",
        frame = { x = 0, y = 0, w = f.w, h = FRAME.top } },
      { type = "rectangle", action = "fill", compositeRule = "clear", roundedRectRadii = radii, frame = opening },
      -- The hairline, half a point inside the opening so it draws whole on the pixel grid.
      { type = "rectangle", action = "stroke", strokeWidth = 1, strokeColor = line, roundedRectRadii = radii,
        frame = { x = opening.x + 0.5, y = opening.y + 0.5, w = opening.w - 1, h = opening.h - 1 } }
    )
    BarFrames[#BarFrames + 1] = { canvas = c, screen = screen, shown = false }
  end
  syncFrames()
end
-- Each screen's frame shown, unless a full-screen app has that screen. A short fade, so neither
-- way is a flash: going full screen, macOS slides the app's space in over 0.4 s or so, and the
-- frame fades out under it; coming back it fades in as the desktop arrives, with SketchyBar's
-- band. With hideOnly (a window going full screen or coming back, which macOS says as the slide
-- starts) it only hides: shown then, it was drawn over the video for a frame before the slide.
syncFrames = function(hideOnly)
  for _, f in ipairs(BarFrames) do
    local show = not fullScreenOn(f.screen)
    if show ~= f.shown and not (show and hideOnly) then
      f.shown = show
      if show then f.canvas:show(0.15) else f.canvas:hide(0.1) end
    end
  end
end
drawFrames()
BarFrameScreens = hs.screen.watcher.new(function() hs.timer.doAfter(1, drawFrames) end):start()
-- A space change (into or out of a full-screen app's space) shows or hides it as the slide ends;
-- the window filter below hears a window go full screen a moment sooner, as the slide starts, and
-- the 2 second look puts right anything both missed.
BarFrameSpaces = hs.spaces.watcher.new(function() syncFrames() end):start()
BarFrameHeal = hs.timer.doEvery(2, function() syncFrames() end)

local function keepBelowBar(window)
  if not window or not window:isStandard() or window:isFullScreen() then return end
  local screen = window:screen()
  if not screen then return end
  local full, frame = screen:fullFrame(), window:frame()
  local inner = hs.geometry.rect(full.x + FRAME.side + FRAME.gap, full.y + FRAME.top + FRAME.gap,
    full.w - 2 * (FRAME.side + FRAME.gap), full.h - FRAME.top - FRAME.side - 2 * FRAME.gap)
  local x = math.max(frame.x, inner.x)
  local y = math.max(frame.y, inner.y)
  local right = math.min(frame.x + frame.w, inner.x + inner.w)
  local bottom = math.min(frame.y + frame.h, inner.y + inner.h)
  local fixed = hs.geometry.rect(x, y, math.max(300, right - x), math.max(200, bottom - y))
  if math.abs(fixed.x - frame.x) + math.abs(fixed.y - frame.y) + math.abs(fixed.w - frame.w) + math.abs(fixed.h - frame.h) > 1 then
    window:setFrame(fixed, 0)
  end
end
BarDockWaiter = hs.timer.waitUntil(dockRunning, function()
  if hs.fs.attributes(barPath) == nil then return end
  BarWindows = hs.window.filter.new()
    :subscribe({ hs.window.filter.windowCreated, hs.window.filter.windowMoved, hs.window.filter.windowVisible },
      function(window) hs.timer.doAfter(0.05, function() keepBelowBar(window) end) end)
    :subscribe({ hs.window.filter.windowFullscreened, hs.window.filter.windowUnfullscreened },
      function() syncFrames(true) end)
  for _, window in ipairs(hs.window.allWindows()) do keepBelowBar(window) end
end, 1)

-- This file is a live link into the dotfiles repo: watch the real file, and reload on a save,
-- and the same for room-input.lua and bar-privacy.lua beside it.
ConfigWatcher = hs.pathwatcher.new(hs.fs.pathToAbsolute(hs.configdir .. "/init.lua"), hs.reload):start()
RoomInputWatcher = hs.pathwatcher.new(roomInputPath, hs.reload):start()
BarPrivacyWatcher = hs.pathwatcher.new(roomInputPath:match("^(.*)/") .. "/bar-privacy.lua", hs.reload):start()
hs.autoLaunch(true)
hs.dockIcon(false)
hs.menuIcon(false)
