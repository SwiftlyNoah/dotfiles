-- When the bar goes private, and why (init.lua's BarPrivacy pushes it to the bar as noah_privacy).
-- Pure functions, so bar-privacy.test.lua can run them under plain Lua.
--
-- Private mode is for when someone else can see the screen: a capture of it (a Zoom, Meet, Teams
-- or FaceTime share, a QuickTime or screencapture recording, any ScreenCaptureKit stream, someone
-- viewing this Mac through Screen Sharing), a mirrored display (a projector), or ⌃⌥H held on.
-- Never the microphone or camera alone: a call, dictation or Siri isn't anyone seeing the screen.
local M = {}

-- Noah's Mac's look (apps/noahs-mac/Sources/BarLook.swift): a line "captured band time", where
-- captured is WindowServer's own answer to whether anything is capturing the screen. Returns
-- captured, band as booleans, or nil when the line is malformed or more than 5 seconds off now
-- (the app isn't running).
function M.parse(line, now)
  local captured, band, at = (line or ""):match("^([01]) ([01]) (%d+)")
  if not at or math.abs(now - tonumber(at)) > 5 then return nil end
  return captured == "1", band == "1"
end

-- Without Noah's Mac, from Hammerspoon's own window list: macOS's StatusIndicator is up while the
-- screen is captured, but also while the microphone or camera runs, so it counts only while
-- neither does. A share during a call goes unseen this way; the app's answer has no such gap.
-- windows: hs.window.list(true)'s entries; width: the main screen's, or nil without one.
-- Returns captured, band.
function M.fromWindows(windows, width, micOrCamera)
  local indicator, band = false, width == nil
  for _, w in ipairs(windows or {}) do
    local owner, b = w.kCGWindowOwnerName or "", w.kCGWindowBounds
    if owner == "Window Server" and w.kCGWindowName == "StatusIndicator" then indicator = true end
    if width and b and b.Y == 0 and b.Width >= width - 1 and owner:find("sketchybar", 1, true) then band = true end
  end
  return indicator and not micOrCamera, band
end

-- The reason the bar shows under its private now line, or nil when it isn't private.
function M.why(manual, mirroring, captured)
  if manual then return "held on (ctrl alt H)" end
  if mirroring then return "a display is mirrored" end
  if captured then return "the screen is shared or recorded" end
  return nil
end

return M
