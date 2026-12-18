-- bar-privacy.lua's tests, under plain Lua 5.4 (`lua home/.hammerspoon/bar-privacy.test.lua`; the
-- flake's lint check runs it): when the bar goes private, from Noah's Mac's look or Hammerspoon's
-- own window list, and the reason it shows. The windows are as hs.window.list(true) gives them on
-- macOS 27: the StatusIndicator is up for the Sound pane's microphone as for a recording.
local here = arg[0]:match("^(.*)/") or "."
local P = dofile(here .. "/bar-privacy.lua")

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
  if a ~= b then error((what or "") .. ": got " .. tostring(a) .. ", wanted " .. tostring(b), 2) end
end
local function pair(a, b) return tostring(a) .. " " .. tostring(b) end

local NOW = 1797357653
test("the app's look: captured and band, fresh within 5 seconds either way", function()
  same(pair(P.parse("1 1 " .. NOW, NOW)), "true true", "captured")
  same(pair(P.parse("0 1 " .. NOW, NOW + 5)), "false true", "5 seconds old")
  same(pair(P.parse("0 0 " .. (NOW + 3), NOW)), "false false", "a clock a little behind")
  same(P.parse("1 1 " .. NOW, NOW + 6), nil, "stale: the app isn't running")
  same(P.parse("1 1 " .. NOW, NOW - 6), nil, "from the future")
end)

test("the app's look: a malformed or missing line reads as no look", function()
  for _, line in ipairs({ "", "1 1", "2 1 " .. NOW, "yes 1 " .. NOW, "1 1 soon" }) do
    same(P.parse(line, NOW), nil, "'" .. line .. "'")
  end
  same(P.parse(nil, NOW), nil, "no file")
end)

local band = { kCGWindowOwnerName = "sketchybar", kCGWindowBounds = { X = 0, Y = 0, Width = 3440, Height = 40 } }
local indicator = { kCGWindowOwnerName = "Window Server", kCGWindowName = "StatusIndicator",
  kCGWindowBounds = { X = 3000, Y = 0, Width = 20, Height = 20 } }
local menubar = { kCGWindowOwnerName = "Window Server", kCGWindowName = "Menubar",
  kCGWindowBounds = { X = 0, Y = 0, Width = 3440, Height = 30 } }

test("without the app: the indicator alone is a capture", function()
  same(pair(P.fromWindows({ menubar, band, indicator }, 3440, false)), "true true")
  same(pair(P.fromWindows({ menubar, band }, 3440, false)), "false true", "no indicator")
end)

test("without the app: the indicator while the microphone or camera runs isn't", function()
  same(pair(P.fromWindows({ menubar, band, indicator }, 3440, true)), "false true")
end)

test("without the app: the band is a full-width SketchyBar window at the top", function()
  same(select(2, P.fromWindows({ menubar }, 3440, false)), false, "only the menu bar")
  local short = { kCGWindowOwnerName = "sketchybar", kCGWindowBounds = { X = 0, Y = 0, Width = 600, Height = 40 } }
  same(select(2, P.fromWindows({ short }, 3440, false)), false, "a popup isn't the band")
  local low = { kCGWindowOwnerName = "sketchybar", kCGWindowBounds = { X = 0, Y = 40, Width = 3440, Height = 40 } }
  same(select(2, P.fromWindows({ low }, 3440, false)), false, "not at the top")
  same(select(2, P.fromWindows({}, nil, false)), true, "no screen: nothing to miss")
end)

test("the reason: ctrl alt H first, then a mirrored display, then a capture", function()
  same(P.why(true, true, true), "held on (ctrl alt H)")
  same(P.why(false, true, true), "a display is mirrored")
  same(P.why(false, false, true), "the screen is shared or recorded")
  same(P.why(false, false, false), nil, "nobody can see the screen")
end)

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
