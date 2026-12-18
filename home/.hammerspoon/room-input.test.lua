-- room-input.lua's tests, under plain Lua 5.4 (`lua home/.hammerspoon/room-input.test.lua`; the
-- flake's lint check runs it): a fake clock and timers, and the actions it asks for, in order.
local here = arg[0]:match("^(.*)/") or "."
local RoomInput = dofile(here .. "/room-input.lua")

local failed, passed = 0, 0
local function test(name, body)
  local ok, err = pcall(body)
  if ok then
    passed = passed + 1
    print("ok    " .. name)
  else
    failed = failed + 1
    print("FAIL  " .. name .. "\n  " .. tostring(err))
  end
end

local function same(a, b, what)
  local function show(t) return type(t) == "table" and "{" .. table.concat(t, ", ") .. "}" or tostring(t) end
  if show(a) ~= show(b) then error((what or "") .. ": got " .. show(a) .. ", wanted " .. show(b), 2) end
end

-- A world with its own clock: `wait(s)` moves it on, running each timer that comes due.
local function world()
  local w = { t = 100, timers = {}, did = {} }
  local input = RoomInput.new({
    now = function() return w.t end,
    after = function(seconds, fn)
      local timer = { at = w.t + seconds, fn = fn }
      function timer:stop() self.stopped = true end
      table.insert(w.timers, timer)
      return timer
    end,
    act = function(kind, what) table.insert(w.did, kind .. " " .. what) end,
  })
  function w.wait(seconds)
    local stop = w.t + seconds
    while true do
      local due
      for _, timer in ipairs(w.timers) do
        if not timer.stopped and not timer.ran and timer.at <= stop and (not due or timer.at < due.at) then due = timer end
      end
      if not due then break end
      w.t = due.at
      due.ran = true
      due.fn()
    end
    w.t = stop
  end
  w.input = input
  return w
end

test("forward and back step the scenes once their pair can't come", function()
  local w = world()
  w.input.button("next")
  same(w.did, {}, "waits for a pair")
  w.wait(0.2)
  same(w.did, { "scene next" })
  w.input.button("prev")
  w.wait(0.2)
  same(w.did, { "scene next", "scene prev" })
end)

test("both side buttons together: the rainbow wave, and no step", function()
  local w = world()
  w.input.button("prev")
  w.wait(0.08)
  w.input.button("next")
  w.wait(1)
  same(w.did, { "effect rainbow" })
  -- Too far apart is two steps.
  w.input.button("next")
  w.wait(0.2)
  w.input.button("prev")
  w.wait(0.2)
  same(w.did, { "effect rainbow", "scene next", "scene prev" })
end)

test("two quick presses of one button are two steps, the first not lost", function()
  local w = world()
  w.input.button("next")
  w.wait(0.05)
  w.input.button("next")
  same(w.did, { "scene next" })
  w.wait(0.2)
  same(w.did, { "scene next", "scene next" })
end)

test("Caps Lock twice: the wave, and Caps Lock back as it was", function()
  local w = world()
  same(w.input.capsToggled(true), nil, "the first toggle restores nothing")
  w.wait(0.2)
  same(w.input.capsToggled(false), false, "ends off, as before the first")
  same(w.input.listening(), true)
  w.wait(RoomInput.FIRST_LETTER + 0.01)
  same(w.did, { "effect rainbow" })
  same(w.input.listening(), false, "the buffer is gone")
  -- From Caps Lock on: ends on.
  local on = world()
  on.input.capsToggled(false)
  same(on.input.capsToggled(true), true)
end)

test("Caps Lock twice too slowly is two plain toggles", function()
  local w = world()
  w.input.capsToggled(true)
  w.wait(0.5)
  same(w.input.capsToggled(false), nil)
  w.wait(5)
  same(w.did, {})
  same(w.input.listening(), false)
end)

test("three quick toggles are one double tap and a fresh first", function()
  local w = world()
  w.input.capsToggled(true)
  w.input.capsToggled(false)
  same(w.input.capsToggled(true), nil, "the third starts over")
end)

test("Caps Lock twice, then party: the party burst in place of the wave", function()
  local w = world()
  w.input.capsToggled(true)
  w.input.capsToggled(false)
  w.wait(0.8)
  for c in ("party"):gmatch(".") do
    w.input.key(c)
    w.wait(0.3)
  end
  w.wait(5)
  same(w.did, { "effect party" })
  same(w.input.listening(), false)
end)

test("the p late, or the word too slow, or another key: the wave", function()
  local late = world()
  late.input.capsToggled(true)
  late.input.capsToggled(false)
  late.wait(RoomInput.FIRST_LETTER + 0.1)
  late.input.key("p")
  same(late.did, { "effect rainbow" }, "the wave started before the p")

  local slow = world()
  slow.input.capsToggled(true)
  slow.input.capsToggled(false)
  slow.input.key("p")
  slow.wait(1)
  slow.input.key("a")
  slow.wait(2.1)
  same(slow.did, { "effect rainbow" }, "the whole word within the window")
  slow.input.key("r")
  same(slow.did, { "effect rainbow" }, "nothing after it ended")

  local other = world()
  other.input.capsToggled(true)
  other.input.capsToggled(false)
  other.input.key("p")
  other.input.key("x")
  same(other.did, { "effect rainbow" }, "a wrong letter")
  local special = world()
  special.input.capsToggled(true)
  special.input.capsToggled(false)
  special.input.key(nil)
  same(special.did, { "effect rainbow" }, "a key that types nothing")
  special.wait(5)
  same(special.did, { "effect rainbow" }, "once")
end)

test("keys with no double tap before them are never looked at", function()
  local w = world()
  for c in ("party"):gmatch(".") do w.input.key(c) end
  w.wait(5)
  same(w.did, {})
end)

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
