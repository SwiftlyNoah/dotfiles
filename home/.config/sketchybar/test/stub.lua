-- A stand-in for SbarLua and the shell, so the whole config loads in a test with no bar and no
-- window. S.load() runs sketchybarrc and returns a world that holds every item and its
-- properties, every subscription, and every command the config ran or could run on a click.
-- Commands get their output from fixture rules; only read-only jq, cat and test run for real,
-- and only on files in the fixture home. Time is a fixed clock that moves only when a test
-- says so: command callbacks, timers and `routine` events run in order as it moves.
local S = {}

local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
S.config = here:gsub("test/$", "")
S.now = 1770751800 -- Tue 10 Feb 2026, 2:30 PM in New York (run.sh sets TZ)
S.home = assert(os.getenv("BAR_FIXTURE_HOME"), "run the tests with run.sh")

local real = {
  getenv = os.getenv, time = os.time, date = os.date, popen = io.popen, path = package.path,
}

-- Commands answered without running anything: the first rule whose pattern matches wins.
S.rules = {
  { "sysctl %-n hw%.model", "Mac14,14\n" }, -- a Mac Studio: no notch
  { "fan%-control%.json", "", 1 }, -- no fan control here
}

local function merge(into, from)
  for k, v in pairs(from) do
    if type(v) == "table" and type(into[k]) == "table" then
      merge(into[k], v)
    elseif v == "toggle" then
      into[k] = not (into[k] == true or into[k] == "on")
    elseif type(v) == "table" then
      into[k] = merge({}, v)
    else
      into[k] = v
    end
  end
  return into
end
S.merge = merge

-- The real thing, for the read-only commands a test may run, and only on fixture files. The
-- fixtures don't change during a run, so each command runs once.
local ran = {}
-- For a test that rewrites a fixture: the commands run again.
function S.forget() ran = {} end
local function run_real(cmd)
  if not ran[cmd] then
    for path in cmd:gmatch("'(/[^']*)'") do
      assert(path:sub(1, #S.home) == S.home, "a test tried to read a real file: " .. cmd)
    end
    local h = real.popen(cmd)
    local out = h:read("a")
    local _, _, code = h:close()
    ran[cmd] = { out, code or 0 }
  end
  return ran[cmd][1], ran[cmd][2]
end

function S.load(opts)
  opts = opts or {}
  local W = { items = {}, order = {}, events = {}, commands = {}, queue = {}, timers = {}, seq = 0,
              stderr = "", now = opts.now or S.now, bar = {}, default = {} }
  local env = merge({
    HOME = S.home, BAR_NAME = "sketchybar", STUDIO_SENSORS_DIR = S.home .. "/studio", TZ = real.getenv("TZ"),
    BAR_REHEARSE = "0", -- the popups' rehearsal at load (menus.lua) only where a test asks for it
  }, opts.env or {})
  local rules = {}
  for _, r in ipairs(opts.rules or {}) do rules[#rules + 1] = r end
  for _, r in ipairs(S.rules) do rules[#rules + 1] = r end

  -- Every command, from any path, comes through here.
  function W.shell(cmd, via)
    W.commands[#W.commands + 1] = { cmd = cmd, via = via }
    for _, r in ipairs(rules) do
      if cmd:match(r[1]) then return r[2] or "", r[3] or 0 end
    end
    if cmd:match("^jq ") or cmd:match("^cat ") or cmd:match("^test %-[df] ") then return run_real(cmd) end
    return "", 0
  end

  -- A click script is a command the config could run, so it is recorded as one.
  local function set(name, props)
    merge(W.items[name].props, props)
    if type(props.click_script) == "string" then W.shell(props.click_script, "click") end
  end

  local function handle(name)
    local h = { name = name }
    function h:set(props) set(name, props) end
    -- As SbarLua does: one function per item and event, a later subscribe replacing it (api.lua
    -- makes them add up).
    function h:subscribe(events, fn)
      for _, e in ipairs(type(events) == "table" and events or { events }) do
        W.items[name].subs[e] = { fn }
      end
    end
    function h:push(values) W.items[name].pushed[#W.items[name].pushed + 1] = values end
    function h:query() return W.items[name].props end
    return h
  end

  local sbar = {}
  function sbar.add(kind, name, ...)
    if kind == "event" then
      W.events[name] = true
      return
    end
    local args = { ... }
    local item = { name = name, kind = kind, subs = {}, pushed = {}, props = {} }
    if kind == "bracket" then item.members = args[1] end
    if kind == "slider" or kind == "graph" then item.width = args[1] end
    W.items[name] = item
    W.order[#W.order + 1] = name
    set(name, type(args[#args]) == "table" and args[#args] or {})
    return handle(name)
  end
  sbar.set = set
  -- A custom event, sent to its listeners once the handler running now returns, as SketchyBar
  -- sends it back through the config's event loop.
  function sbar.trigger(event, vars)
    W.queue[#W.queue + 1] = function() W.fire(event, vars) end
  end
  -- What --query answers: the displays (opts.displays, SketchyBar's list; none, an error, as
  -- while the screen is locked) and an item's frames (W.frames[name], by display), else nothing.
  W.displays, W.frames = opts.displays, opts.frames or {}
  function sbar.query(what)
    if what == "displays" then
      if not W.displays then error("no displays") end
      return W.displays
    end
    local item = W.items[what]
    if not item then error("no item " .. tostring(what)) end
    return { geometry = { drawing = item.props.drawing == false and "off" or "on" },
             bounding_rects = W.frames[what] or {}, popup = item.props.popup }
  end
  function sbar.remove(name)
    W.items[name] = nil
    for i, n in ipairs(W.order) do
      if n == name then table.remove(W.order, i) break end
    end
  end
  function sbar.bar(props) merge(W.bar, props) end
  function sbar.default(props) merge(W.default, props) end
  function sbar.set_bar_name(name) W.bar_name = name end
  function sbar.begin_config() end
  function sbar.end_config() end
  function sbar.event_loop() end
  function sbar.exec(cmd, fn)
    local out, code = W.shell(cmd, "exec")
    W.queue[#W.queue + 1] = function() if fn then fn(out, code) end end
  end
  -- An animation runs its sets at once, and is recorded: { curve, frames, names it set }.
  W.animations = {}
  function sbar.animate(curve, frames, fn)
    local record = { curve = curve, frames = frames }
    W.animations[#W.animations + 1] = record
    fn()
  end
  function sbar.delay(seconds, fn)
    W.seq = W.seq + 1
    W.timers[#W.timers + 1] = { at = W.now + seconds, seq = W.seq, fn = fn }
  end

  -- Command callbacks run once the code that started them returns, as they do for real.
  function W.settle()
    local n = 0
    while #W.queue > 0 do
      table.remove(W.queue, 1)()
      n = n + 1
      assert(n < 10000, "command callbacks never settle")
    end
  end

  -- Whether an item hears an event: SketchyBar passes only `forced` to an item whose updates are
  -- off, or that is hidden while they are when_shown (the bar's default).
  local function hears(item, event)
    local updates = item.props.updates
    if updates == nil then updates = W.default.updates end
    if event == "forced" or updates == nil or updates == true or updates == "on" then return true end
    return updates == "when_shown" and W.drawing(item.name)
  end

  -- Sends an event to every item that listens (or only to the one named), as SketchyBar does.
  function W.fire(event, vars, only)
    for _, name in ipairs(W.order) do
      local item = W.items[name]
      if item and (not only or only == name) and hears(item, event) then
        for _, fn in ipairs(item.subs[event] or {}) do
          fn(merge({ NAME = name, SENDER = event }, vars or {}))
        end
      end
    end
    W.settle()
  end

  -- Moves the clock on: timers when due, and `routine` to each item on its update_freq.
  function W.advance(seconds)
    local stop = W.now + seconds
    while true do
      table.sort(W.timers, function(a, b) return a.at < b.at or (a.at == b.at and a.seq < b.seq) end)
      local timer, tick = W.timers[1], math.floor(W.now) + 1
      if timer and timer.at <= stop and timer.at <= tick then
        table.remove(W.timers, 1)
        W.now = math.max(W.now, timer.at)
        timer.fn()
        W.settle()
      elseif tick <= stop then
        W.now = tick
        for _, name in ipairs(W.order) do
          local item = W.items[name]
          local freq = item and item.props.update_freq
          if freq and freq > 0 and tick % freq == 0 then W.fire("routine", nil, name) end
        end
      else
        break
      end
    end
    W.now = stop
  end

  -- The label (or icon) text of an item, "" when it has none.
  function W.label(name) return (W.items[name] and W.items[name].props.label or {}).string or "" end
  function W.icon(name) return (W.items[name] and W.items[name].props.icon or {}).string or "" end
  function W.drawing(name)
    local d = W.items[name] and W.items[name].props.drawing
    return d ~= false and d ~= "off"
  end

  -- The world replaces what the config could reach: SbarLua, the shell, the clock, the env.
  os.getenv = function(k) return env[k] end
  os.time = function(t) return t and real.time(t) or math.floor(W.now) end
  os.date = function(f, t) return real.date(f, t or math.floor(W.now)) end
  os.execute = function(cmd)
    if not cmd then return true end
    local _, code = W.shell(cmd, "execute")
    return code == 0 or nil, "exit", code
  end
  io.popen = function(cmd)
    local out = W.shell(cmd, "popen")
    return {
      read = function(_, fmt)
        if fmt == "a" or fmt == "*a" then return out end
        return out:match("^[^\n]*")
      end,
      lines = function() return out:gmatch("[^\n]+") end,
      close = function() return true, "exit", 0 end,
    }
  end
  io.stderr = { write = function(self, ...) W.stderr = W.stderr .. table.concat({ ... }) return self end }
  package.path = real.path
  for name in pairs(package.loaded) do
    if name == "bar" or name == "lilac" or name == "util" or name == "menus" or name == "room" or name == "api" or name == "items" or name:match("^items%.")
      or name == "sketchybar" or name == "icon_map" then
      package.loaded[name] = nil
    end
  end
  package.preload["sketchybar"] = function() return sbar end
  for name, fn in pairs(opts.preload or {}) do package.preload[name] = fn end

  local ok, err = pcall(function()
    dofile(S.config .. "sketchybarrc")
    W.settle()
  end)
  for name in pairs(opts.preload or {}) do package.preload[name] = nil end
  if not ok then error(err, 0) end
  return W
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
