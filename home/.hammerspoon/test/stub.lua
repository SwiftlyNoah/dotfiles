-- A stand-in for Hammerspoon, so the whole of init.lua loads in a test with no app, no window and
-- no process. S.load() runs init.lua against stubbed hs.* modules and returns a world: the apps it
-- sees, and every timer, task, command and watcher it made. Nothing runs for real: hs.execute and
-- hs.task answer from the world, and files go in a temporary home (run.sh makes the folder). Time
-- is a clock that moves only when a test says so: W.advance runs timers and task callbacks in
-- order as it moves, and counts each wake-up (a timer firing, a task or command started).
local S = {}

local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
S.init = here .. "../init.lua"
S.root = assert(os.getenv("HS_TEST_HOME"), "run the tests with run.sh")
S.now = 1770751800

local real = { rename = os.rename, execute = os.execute, date = os.date }

-- A new, empty home for one load.
local homes = 0
function S.home()
  homes = homes + 1
  local home = S.root .. "/home" .. homes
  for _, dir in ipairs({ "/.local/state", "/.local/share/agent-browser", "/.local/share/agent-browser-work",
    "/Library/Logs/sketchybar", "/Library/Application Support/Noah's Mac", "/.hammerspoon" }) do
    assert(real.execute('mkdir -p "' .. home .. dir .. '"'))
  end
  return home
end

-- Enough JSON for the files init.lua keeps: {"reloads":[1,2]} and {"restarts":[1.5]}.
local function decode(text)
  if not text:match("^%s*{.*}%s*$") then error("not JSON") end
  local key, list = text:match('"(%w+)"%s*:%s*%[([^%]]*)%]')
  if not key then return {} end
  local out = {}
  for n in list:gmatch("[-%d%.e]+") do out[#out + 1] = tonumber(n) end
  return { [key] = out }
end
local function encode(data)
  local key, list = next(data)
  local parts = {}
  for _, n in ipairs(list) do parts[#parts + 1] = tostring(n) end
  return '{"' .. key .. '":[' .. table.concat(parts, ",") .. "]}"
end

-- [[days-]hours:]minutes:seconds, as ps prints a process's elapsed time.
local function etime(seconds)
  seconds = math.floor(seconds)
  local days, rest = seconds // 86400, seconds % 86400
  local clock = string.format("%02d:%02d:%02d", rest // 3600, rest % 3600 // 60, rest % 60)
  return (days > 0 and days .. "-" or "") .. clock
end

-- opts: home, now, config (the local config), bar (false: no SketchyBar installed), login (true:
-- the session started a moment ago), apps (list of S.chrome(...) and the like, running at load),
-- backup (tmutil status), dnd (a DoNotDisturb folder exists).
function S.load(opts)
  opts = opts or {}
  local home = opts.home or S.home()
  local W = {
    home = home, now = opts.now or S.now, seq = 0, timers = {}, queue = {}, tasks = {}, executes = {},
    apps = {}, hotkeys = {}, appWatchers = {}, caffeinateWatchers = {}, uiWatchers = {}, paths = {},
    windows = {}, listed = 0, locked = false, console = true, idle = 0, cameras = {}, mics = {}, delayed = {},
    sketchybar = true, backup = opts.backup or { Running = false }, mtimes = {}, axQueries = 0,
    fires = 0, firesAt = {}, started = {}, filters = {},
  }
  local barPath = "/etc/profiles/per-user/tester/bin/sketchybar"

  -- Timers: one list, each with the time it fires next (`at`), or none while stopped. A wake-up
  -- is counted per init.lua line that made the timer.
  local function line()
    for level = 3, 6 do
      local info = debug.getinfo(level, "Sl")
      if info and info.source == "@" .. S.init then return info.currentline end
    end
    return 0
  end
  local function schedule(t, seconds)
    W.seq = W.seq + 1
    t.at, t.order = W.now + seconds, W.seq
  end
  local function timer(fields)
    local t = fields
    t.line = line()
    W.timers[#W.timers + 1] = t
    function t:start(seconds)
      self.starts = (self.starts or 0) + 1
      schedule(self, seconds or self.every or self.delay)
      return self
    end
    function t:stop() self.at = nil return self end
    function t:running() return self.at ~= nil end
    function t:setNextTrigger(seconds) schedule(self, seconds) return self end
    return t
  end
  local timers = {
    secondsSinceEpoch = function() return W.now end,
    doEvery = function(seconds, fn) return timer({ every = seconds, fn = fn }):start() end,
    new = function(seconds, fn) return timer({ every = seconds, fn = fn }) end,
    doAfter = function(seconds, fn) return timer({ delay = seconds, fn = fn }):start() end,
    waitUntil = function(pred, fn, seconds)
      local t
      t = timer({ every = seconds or 1, fn = function() if pred() then t:stop() fn(t) end end })
      return t:start()
    end,
    delayed = { new = function(seconds, fn)
      local t = timer({ delay = seconds, fn = fn })
      W.delayed[#W.delayed + 1] = t
      return t
    end },
  }

  -- Task callbacks run once the code that started them returns, as they do for real.
  function W.settle()
    local n = 0
    while #W.queue > 0 do
      table.remove(W.queue, 1)()
      n = n + 1
      assert(n < 10000, "task callbacks never settle")
    end
  end

  -- Moves the clock on, firing each timer when it is due.
  function W.advance(seconds)
    local stop = W.now + seconds
    W.settle()
    while true do
      local next
      for _, t in ipairs(W.timers) do
        if t.at and t.at <= stop and (not next or t.at < next.at or (t.at == next.at and t.order < next.order)) then
          next = t
        end
      end
      if not next then break end
      W.now = math.max(W.now, next.at)
      if next.every then schedule(next, next.every) else next.at = nil end
      W.fires = W.fires + 1
      W.firesAt[next.line] = (W.firesAt[next.line] or 0) + 1
      next.fn(next)
      W.settle()
    end
    W.now = stop
  end

  -- Tasks: each answers from the world when it starts, or keeps running until a test ends it.
  local answers = {
    tmutil = function()
      return 0, "tmutil status"
    end,
    sketchybar = function(args)
      if args[1] == "--reload" then return nil end
      return 0, ""
    end,
    notifyutil = function() return nil end,
  }
  local function newTask(path, done, args)
    local t = { path = path, done = done, args = args or {}, name = path:match("[^/]+$") }
    function t:start()
      if W.failTasks then return false end
      self.started_at, self.on = W.now, true
      W.tasks[#W.tasks + 1] = self
      W.started[self.name] = (W.started[self.name] or 0) + 1
      local answer = answers[self.name] or function() return 0, "" end
      local code, out = answer(self.args)
      if code then W.queue[#W.queue + 1] = function() self:finish(code, out) end end
      return self
    end
    function t:finish(code, out, err)
      if not self.on then return end
      self.on = false
      if self.done then self.done(code, out or "", err or "") end
    end
    function t:isRunning() return self.on == true end
    function t:terminate() self:finish(15) return self end
    return t
  end
  -- The tasks started with this tool (by file name) that are still running.
  function W.running(name)
    local out = {}
    for _, t in ipairs(W.tasks) do
      if t.name == name and t.on then out[#out + 1] = t end
    end
    return out
  end

  -- Commands, answered from the world.
  local function execute(cmd)
    W.executes[#W.executes + 1] = cmd
    local pid = cmd:match("^/bin/ps %-o command= %-p (%d+)$")
    if pid then
      local app = W.apps[tonumber(pid)]
      return app and app.command .. "\n" or "", true
    end
    pid = cmd:match("^/bin/ps %-o etime= %-p (%d+)$")
    if pid then
      local app = W.apps[tonumber(pid)]
      local since = app and app.launchedAt or (tonumber(pid) == 99 and W.sessionStart)
      return since and "   " .. etime(W.now - since) .. "\n" or "", since ~= nil or nil
    end
    if cmd:match("loginwindow$") then return "99\n", true end
    if cmd:match("pgrep %-qx") then return "", W.sketchybar or nil end
    return "", true
  end
  W.sessionStart = opts.login and W.now - 5 or W.now - 86400

  -- Apps: S.chrome and the like make one; each has the methods init.lua uses.
  local function appObject(a)
    local app = {}
    function app:pid() return a.pid end
    function app:bundleID() return a.bundleID end
    function app:name() return a.name end
    function app:isRunning() return W.apps[a.pid] ~= nil end
    -- Asked of the app itself (an accessibility call), so each is counted.
    function app:isHidden()
      W.axQueries = W.axQueries + 1
      return a.hidden
    end
    function app:hide() a.hidden, a.hides = true, (a.hides or 0) + 1 return true end
    function app:unhide() a.hidden = false return true end
    function app:isFrontmost() return W.front == a end
    function app:allWindows() return a.windows end
    function app:visibleWindows() return a.hidden and {} or a.windows end
    function app:focusedWindow() return a.windows[1] end
    function app:mainWindow() return a.windows[1] end
    function app:activate() W.front = a return true end
    function app:kill() W.apps[a.pid] = nil end
    -- Hammerspoon can hand back a watcher only once hs.uielement has loaded; before, it's nil.
    function app:newWatcher(fn)
      if not W.uielementLoaded then return nil end
      local w = { app = a, fn = fn }
      function w:start(events)
        self.events, self.on = events, true
        W.uiWatchers[#W.uiWatchers + 1] = self
        return self
      end
      function w:stop() self.on = false return self end
      return w
    end
    return app
  end
  function W.add(a)
    a.command = (a.command or ""):gsub("HOME", home)
    a.windows = a.windows or {}
    a.launchedAt = a.launchedAt or W.now
    a.object = a.object or appObject(a)
    W.apps[a.pid] = a
    return a
  end
  for _, a in ipairs(opts.apps or {}) do W.add(a) end
  W.add({ pid = 50, bundleID = "com.apple.dock", name = "Dock", command = "/System/Library/CoreServices/Dock.app" })

  -- Application watcher events, by their Hammerspoon numbers.
  local appEvents = { launching = 0, launched = 1, terminated = 2, hidden = 3, unhidden = 4, activated = 5,
    deactivated = 6 }
  function W.appEvent(name, a)
    for _, w in ipairs(W.appWatchers) do
      if w.on then w.fn(a.name, appEvents[name], a.object) end
    end
    W.settle()
  end
  -- Accessibility events an app posts, heard by the watchers started on it.
  function W.axEvent(a, event)
    for _, w in ipairs(W.uiWatchers) do
      if w.on and w.app == a then
        for _, e in ipairs(w.events) do
          if e == event then w.fn(a.object, event, w) end
        end
      end
    end
    W.settle()
  end
  -- The ui watchers listening to an app now.
  function W.listening(a)
    local n = 0
    for _, w in ipairs(W.uiWatchers) do
      if w.on and w.app == a then n = n + 1 end
    end
    return n
  end
  function W.launch(a)
    W.add(a)
    W.appEvent("launched", a)
  end
  function W.quit(a)
    W.apps[a.pid] = nil
    W.appEvent("terminated", a)
  end

  -- What ran, from one point on: W.mark() then W.since(mark).
  function W.mark()
    return { fires = W.fires, ax = W.axQueries, tasks = #W.tasks, executes = #W.executes, now = W.now }
  end
  function W.since(m)
    local tasks = {}
    for i = m.tasks + 1, #W.tasks do
      local name = W.tasks[i].name
      tasks[name] = (tasks[name] or 0) + 1
    end
    return { fires = W.fires - m.fires, ax = W.axQueries - m.ax, tasks = tasks, executes = #W.executes - m.executes,
      seconds = W.now - m.now }
  end

  local caffeinate = { watcher = {
    screensDidSleep = 1, screensDidLock = 2, systemWillSleep = 3, sessionDidResignActive = 4,
    screensDidWake = 5, screensDidUnlock = 6, systemDidWake = 7, sessionDidBecomeActive = 8, systemWillPowerOff = 9,
  } }
  function caffeinate.watcher.new(fn)
    local w = { fn = fn }
    function w:start() self.on = true return self end
    function w:stop() self.on = false return self end
    W.caffeinateWatchers[#W.caffeinateWatchers + 1] = w
    return w
  end
  function caffeinate.sessionProperties()
    return { CGSSessionScreenIsLocked = W.locked or nil, kCGSSessionOnConsoleKey = W.console }
  end
  function W.caffeinate(event)
    for _, w in ipairs(W.caffeinateWatchers) do
      if w.on then w.fn(event) end
    end
    W.settle()
  end

  local function chain(t)
    return setmetatable(t, { __index = function() return function(self) return self end end })
  end
  W.menubar = {}
  local hs = {
    configdir = home .. "/.hammerspoon",
    execute = execute,
    task = { new = newTask },
    timer = timers,
    application = {
      applicationsForBundleID = function(id)
        local out = {}
        for _, a in pairs(W.apps) do
          if a.bundleID == id then out[#out + 1] = a end
        end
        table.sort(out, function(x, y) return x.pid < y.pid end)
        for i, a in ipairs(out) do out[i] = a.object end
        return out
      end,
      frontmostApplication = function() return W.front and W.front.object end,
      launchOrFocusByBundleID = function() end,
      watcher = setmetatable({ new = function(fn)
        local w = { fn = fn }
        function w:start() self.on = true return self end
        function w:stop() self.on = false return self end
        W.appWatchers[#W.appWatchers + 1] = w
        return w
      end }, { __index = appEvents }),
    },
    fs = {
      attributes = function(path)
        if path == barPath then return W.bar ~= false and { mode = "file" } or nil end
        if path:sub(1, #home) ~= home or not real.rename(path, path) then return nil end
        W.mtimes[path] = W.mtimes[path] or W.now
        return { mode = "file", modification = W.mtimes[path] }
      end,
      -- ~/.hammerspoon/init.lua is a link to the repo's, so the files beside it are the repo's.
      pathToAbsolute = function(path)
        if path == home .. "/.hammerspoon/init.lua" then return S.init end
        return path
      end,
    },
    json = {
      read = function(path)
        if path:match("/local/config%.json$") then return opts.config or { chromeProfiles = {}, browsers = {} } end
      end,
      decode = decode,
      write = function(data, path)
        local f = io.open(path, "w")
        if not f then return false end
        f:write(encode(data))
        f:close()
        return true
      end,
    },
    plist = { readString = function(text)
      if text ~= "tmutil status" then return nil end
      local copy = {}
      for k, v in pairs(W.backup) do copy[k] = v end
      return copy
    end },
    menubar = { new = function()
      local m = W.menubar
      function m:setTitle(title) self.title = title return self end
      function m:setMenu(menu) self.menu = menu return self end
      function m:returnToMenuBar() self.shown = true return self end
      function m:removeFromMenuBar() self.shown = false return self end
      function m:popupMenu() return self end
      return m
    end },
    hotkey = { bind = function(mods, key, fn) W.hotkeys[table.concat(mods, "+") .. "+" .. key] = fn end },
    alert = { show = function() end, closeAll = function() end },
    notify = { new = function() return chain({}) end },
    canvas = setmetatable({ new = function() return chain({}) end, windowLevels = { floating = 3, status = 25 } }, {}),
    image = { imageFromPath = function() return {} end },
    geometry = { rect = function(x, y, w, h) return { x = x, y = y, w = w, h = h } end },
    keycodes = { map = { f19 = 80, f20 = 90, capslock = 57, ["["] = 33, ["]"] = 30 } },
    eventtap = {
      new = function() return chain({ isEnabled = function() return true end }) end,
      event = {
        types = { keyDown = 10, flagsChanged = 12, otherMouseDown = 25, otherMouseUp = 26 },
        properties = { keyboardEventAutorepeat = 8, mouseEventButtonNumber = 3 },
        rawFlagMasks = { alphaShift = 0x10000 },
      },
      isSecureInputEnabled = function() return false end,
    },
    hid = { capslock = { get = function() return false end, set = function() end } },
    distributednotifications = { new = function() return chain({}) end },
    spaces = {
      activeSpaceOnScreen = function() return nil end,
      spaceType = function() return "user" end,
      watcher = { new = function() return chain({}) end },
    },
    axuielement = { applicationElement = function() return nil end },
    pathwatcher = { new = function(path, fn)
      W.paths[path] = fn
      return chain({})
    end },
    window = {
      focusedWindow = function() return nil end,
      allWindows = function() return {} end,
      list = function()
        W.listed = W.listed + 1
        return W.windows
      end,
      filter = {
        windowCreated = "created", windowMoved = "moved", windowVisible = "visible", windowFocused = "focused",
        windowUnfocused = "unfocused", windowDestroyed = "destroyed", windowMinimized = "minimized",
        new = function()
          local f = { subs = {} }
          function f:subscribe(events, fn)
            for _, e in ipairs(type(events) == "table" and events or { events }) do
              self.subs[e] = self.subs[e] or {}
              table.insert(self.subs[e], fn)
            end
            return self
          end
          W.filters[#W.filters + 1] = f
          return f
        end,
      },
    },
    screen = {
      primaryScreen = function() return { fullFrame = function() return { x = 0, y = 0, w = 3440, h = 1440 } end } end,
      allScreens = function() return {} end,
      watcher = { new = function() return chain({}) end },
    },
    caffeinate = caffeinate,
    host = { idleTime = function() return W.idle end },
    camera = {
      allCameras = function() return W.cameras end,
      setWatcherCallback = function(fn) W.cameraWatcher = fn end,
      startWatcher = function() end,
    },
    audiodevice = {
      allInputDevices = function() return W.mics end,
      watcher = { setCallback = function(fn) W.audioWatcher = fn end, start = function() end },
    },
    mouse = { absolutePosition = function() return { x = 0, y = 0 } end },
    closeConsole = function() end,
    reload = function() end,
    autoLaunch = function() end,
    dockIcon = function() end,
    menuIcon = function() end,
  }
  -- Loaded on first use, as Hammerspoon loads its modules.
  local uielement = { watcher = { applicationShown = "AXApplicationShown", windowCreated = "AXWindowCreated" } }
  setmetatable(hs, { __index = function(_, key)
    if key == "uielement" then
      W.uielementLoaded = true
      return uielement
    end
  end })
  W.hs = hs

  W.cameras, W.mics = opts.cameras or {}, opts.mics or {}
  W.windows = opts.windows or {}

  local fakeOs = setmetatable({
    time = function(t) return t and os.time(t) or math.floor(W.now) end,
    date = function(f, t) return real.date(f, t or math.floor(W.now)) end,
    getenv = function(k)
      if k == "HOME" then return home end
      if k == "USER" then return "tester" end
    end,
  }, { __index = os })
  local env = setmetatable({
    hs = hs,
    os = fakeOs,
    require = function(name) assert(name:match("^hs%."), "init.lua required " .. name) return {} end,
  }, { __index = _G })
  -- The files init.lua loads beside it see the same globals, hs among them, as in Hammerspoon.
  env.dofile = function(path) return assert(loadfile(path, "t", env))() end
  W.G = env
  local f = assert(io.open(S.init))
  local source = f:read("a")
  f:close()
  assert(load(source, "@" .. S.init, "t", env))()
  W.settle()
  return W
end

-- A camera or microphone, with the watcher methods init.lua calls; `fn` is its callback.
function S.device(kind, uid)
  local d = { uid = function() return uid end, kind = kind, started = 0 }
  function d:setPropertyWatcherCallback(fn) self.fn = fn return self end
  function d:startPropertyWatcher() self.started = self.started + 1 return self end
  function d:watcherCallback(fn) self.fn = fn return self end
  function d:watcherStart() self.started = self.started + 1 return self end
  return d
end

-- A Chrome: mine (personal), or a shared browser's (its id: "main" or another). Hidden unless
-- fields say otherwise; W.add puts the world's home in its command line.
local pids = 1000
function S.chrome(owner, fields)
  pids = pids + 1
  local command = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  if owner == "main" then
    command = command .. " --user-data-dir=HOME/.local/share/agent-browser/profile --remote-debugging-port=9222"
  elseif owner ~= "personal" then
    command = command .. " --user-data-dir=HOME/.local/share/agent-browser-" .. owner .. "/profile"
  end
  local a = { pid = pids, bundleID = "com.google.Chrome", name = "Google Chrome", command = command, hidden = true,
    owner = owner }
  for k, v in pairs(fields or {}) do a[k] = v end
  return a
end
-- The smallest test runner: test(name, fn), then done() prints the tally and sets the exit code.
local passed, failed = 0, 0
function S.test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    io.stdout:write("FAIL ", name, "\n", tostring(err), "\n")
  end
end

function S.eq(got, want, what)
  if got ~= want then
    error(string.format("%s: got %q, want %q", what or "value", tostring(got), tostring(want)), 2)
  end
end

function S.done()
  io.stdout:write(string.format("%s: %d passed, %d failed\n", arg and arg[0] or "tests", passed, failed))
  os.exit(failed == 0 and 0 or 1)
end

return S
