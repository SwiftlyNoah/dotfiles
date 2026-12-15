-- The right side's Amphetamine (awake) and Maccy (clipboard) pills: what they read, how little
-- they run while nobody looks, what a click asks of the apps, and that private mode keeps every
-- clipboard preview off the bar and out of the read itself.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

local function count(W, pattern)
  local n = 0
  for _, c in ipairs(W.commands) do
    if c.cmd:match(pattern) then n = n + 1 end
  end
  return n
end

local function last(W, pattern)
  for i = #W.commands, 1, -1 do
    if W.commands[i].cmd:match(pattern) then return W.commands[i].cmd end
  end
end

local function rows(W, prefix, n)
  local out = {}
  for i = 1, n do
    local name = prefix .. ".row." .. i
    if W.drawing(name) and W.label(name) ~= " " then out[#out + 1] = W.label(name) end
  end
  return out
end

local function popup(W, name) return (W.items[name].props.popup or {}).drawing == true end

local function hover(W, name)
  W.fire("mouse.entered", nil, name)
  W.advance(0.1)
end

-- MARK: Awake

-- Amphetamine as each rule leaves it: the assertions and the AppleScript's answer.
local OFF = { "pmset %-g assertions", "on\n" }
local ON = { "pmset %-g assertions",
  '   pid 512(Amphetamine): [0x1] 00:10:00 PreventUserIdleSystemSleep named: "Amphetamine (Single-Use - System)"\n'
    .. '   pid 512(Amphetamine): [0x2] 00:10:00 PreventUserIdleDisplaySleep named: "Amphetamine (Single-Use - Display)"\non\n' }
local function answer(text) return { "osascript.*session time remaining", text } end

local function awake(rules)
  local W = S.load({ rules = rules })
  W.fire("noah_privacy", { ON = "0" })
  return W, package.loaded["items.awake"]
end

test("awake: the readers parse what pmset and Amphetamine say", function()
  local _, A = awake({ OFF })
  eq(A.parse_assertions("off\n").running, false, "not running")
  local on = A.parse_assertions(ON[2])
  eq(on.active, true, "active")
  eq(on.age, 600, "age")
  eq(on.display, false, "display kept awake")
  eq(A.parse_assertions("on\n").active, false, "running, no session")
  local timed = A.parse_query("true,7200,false,false\n")
  eq(timed.left, 7200, "left")
  eq(timed.endless, false, "timed")
  eq(A.parse_query("true,0,true,false").endless, true, "0 seconds left is no end")
  eq(A.parse_query("false,-3,false,false").active, false, "off")
  eq(A.parse_query("off").running, false, "not running")
  eq(A.parse_query("execution error: Not authorized to send Apple events to Amphetamine. (-1743)").access, "denied", "denied")
  eq(A.parse_query("execution error: Amphetamine got an error: AppleEvent timed out. (-1712)").access, "asking", "asking")
  eq(A.parse_query("garbage").error, true, "anything else changes nothing")
end)

test("awake: the moon wanes with the time left, and the next round time is offered", function()
  local _, A = awake({ OFF })
  eq(A.phase(nil, nil), "full", "no end")
  eq(A.phase(7000, 7200), "full", "just started")
  eq(A.phase(4000, 7200), "gibbous", "past a quarter")
  eq(A.phase(3000, 7200), "half", "past half")
  eq(A.phase(600, 7200), "crescent", "nearly out")
  eq(A.span(30), "under a minute", "seconds")
  eq(A.span(45 * 60), "45m", "minutes")
  eq(A.span(72 * 60), "1h 12m", "hours")
  local t, minutes = A.until_choice(S.now) -- 2:30 PM
  eq(os.date("%H:%M", t), "17:00", "5 PM")
  eq(minutes, 150, "minutes")
  local _, late = A.until_choice(S.now + 9 * 3600 + 30 * 60) -- midnight is 0 minutes off: 9 AM
  eq(late, 9 * 60, "past midnight, 9 AM")
end)

test("awake: at rest it reads only the assertions, never AppleScript (no consent prompt)", function()
  local W, A = awake({ OFF })
  local L = package.loaded.lilac
  eq(W.icon("awake"), A.glyph.new, "new moon while the Mac may sleep")
  eq(W.items.awake.props.icon.color, L.c("subtle"), "quiet")
  W.advance(3600)
  eq(count(W, "osascript.*Amphetamine"), 0, "no AppleScript in the background")
  eq(count(W, "pmset"), 1 + 3600 // 300, "one look at load, then every 5 minutes")
end)

test("awake: a session found by the assertions lights the moon", function()
  local W, A = awake({ ON })
  local L = package.loaded.lilac
  eq(W.icon("awake"), A.glyph.full, "full")
  eq(W.items.awake.props.icon.color, L.c("gold"), "lit")
end)

test("awake: hovering asks Amphetamine, then the moon wanes by the clock alone", function()
  local said = answer("true,7200,false,false\n")
  local W, A = awake({ OFF, said })
  hover(W, "awake")
  eq(popup(W, "awake"), true, "open")
  eq(count(W, "osascript.*Amphetamine"), 1, "asked once")
  local r = rows(W, "awake", 9)
  eq(r[1], "Awake · 2h left, until 4:30 PM", "status")
  eq(r[2], "Indefinitely", "choices")
  eq(r[5], "Until 5:00 PM", "until")
  eq(r[6], "End session", "end")
  package.loaded.menus.close()
  said[2] = "garbage" -- from here on only the clock moves the moon
  local before = count(W, "osascript.*Amphetamine")
  W.advance(2000) -- 5200 left of 7200: gibbous, with only the routine look running
  eq(W.icon("awake"), A.glyph.gibbous, "gibbous")
  W.advance(2000)
  eq(W.icon("awake"), A.glyph.half, "half")
  assert(count(W, "osascript.*Amphetamine") - before <= 4000 // 300 + 3, "a look every 5 minutes at most")
end)

test("awake: choices start and end sessions with the display's choice kept", function()
  -- Amphetamine's answers here say nothing usable, so what shows is the bar's own doing.
  local W, A = awake({ OFF, answer("garbage") })
  local L = package.loaded.lilac
  hover(W, "awake")
  local r = rows(W, "awake", 9)
  eq(r[1], "The Mac may sleep", "from the assertions")
  eq(r[3], "1 hour", "row 3")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.4")
  eq(popup(W, "awake"), false, "a choice closes the popup")
  eq(W.icon("awake"), A.glyph.full, "lit at once")
  eq(W.items.awake.props.icon.color, L.c("gold"), "gold at once")
  local start = last(W, "start new session")
  assert(start and start:match("duration:60, interval:minutes, displaySleepAllowed:false"), tostring(start))
  hover(W, "awake")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.3")
  assert(last(W, "start new session"):match("duration:0, interval:0,"), "indefinitely")
  hover(W, "awake")
  eq(rows(W, "awake", 9)[1], "Awake, no end", "endless")
  eq(rows(W, "awake", 9)[6], "End session", "end row")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.8")
  assert(last(W, "end session"), "ended")
  eq(W.icon("awake"), A.glyph.new, "dark at once")

  local W2 = awake({ OFF, answer("false,-3,true,false\n") })
  hover(W2, "awake")
  eq(rows(W2, "awake", 9)[1], "The Mac may sleep", "off")
  W2.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.4")
  assert(last(W2, "start new session"):match("displaySleepAllowed:true"), "the display's choice kept")
end)

test("awake: refused consent says where to allow it and keeps AppleScript out of the background", function()
  local W = awake({ OFF, answer("execution error: Not authorized to send Apple events to Amphetamine. (-1743)\n") })
  hover(W, "awake")
  local r = rows(W, "awake", 9)
  eq(r[1], "The bar may not control Amphetamine", "status")
  eq(r[2], "Allow it in Automation settings", "settings row")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.3")
  assert(last(W, "Privacy_Automation"), "opens Automation settings")
  package.loaded.menus.close()
  local before = count(W, "osascript.*Amphetamine")
  W.advance(1200)
  eq(count(W, "osascript.*Amphetamine"), before, "no AppleScript in the background")
end)

test("awake: an unanswered consent prompt is asked again only on a click", function()
  local W = awake({ OFF, answer("execution error: Amphetamine got an error: AppleEvent timed out. (-1712)\n") })
  hover(W, "awake")
  local r = rows(W, "awake", 9)
  eq(r[1], "Amphetamine isn't allowed yet", "status")
  eq(r[2], "Ask macOS again", "ask row")
  package.loaded.menus.close()
  W.advance(1)
  local before = count(W, "osascript.*Amphetamine")
  hover(W, "awake")
  eq(count(W, "osascript.*Amphetamine"), before, "a hover doesn't put the prompt up again")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "awake.row.3")
  eq(count(W, "osascript.*Amphetamine"), before + 1, "a click does")
end)

test("awake: Amphetamine not running", function()
  local W = awake({ { "pmset %-g assertions", "off\n" } })
  hover(W, "awake")
  local r = rows(W, "awake", 9)
  eq(r[1], "Amphetamine isn't running", "status")
  eq(r[2], "Open Amphetamine", "open row")
end)

-- MARK: Clipboard

local NOW = S.now
local HISTORY = table.concat({
  table.concat({ 748, NOW - 120, 0, "public.utf8-plain-text public.html", "public.utf8-plain-text public.html",
    "a very long first line of copied text that goes on past the column" }, "\t"),
  table.concat({ 747, NOW - 3 * 3600, 1, "public.utf8-plain-text public.url", "public.utf8-plain-text public.url",
    "https://example.com/page" }, "\t"),
  table.concat({ 746, NOW - 2 * 86400, 0, "public.png public.tiff", "public.png public.tiff", "" }, "\t"),
  table.concat({ 628, NOW - 9 * 86400, 0, "public.png public.heic", "", "" }, "\t"),
  table.concat({ 585, NOW - 10 * 86400, 0, "public.file-url com.adobe.pdf", "public.file-url com.adobe.pdf",
    "/Users/wren/Desktop/Report.pdf" }, "\t"),
}, "\n") .. "\n"

local function clipboard(rules, private)
  local W = S.load({ rules = rules })
  W.fire("noah_privacy", { ON = private and "1" or "0" })
  return W, package.loaded["items.clipboard"]
end

local READ = "hs %-q %-c.*ZHISTORYITEM"

test("clipboard: kinds and lines", function()
  local _, C = clipboard({})
  eq(C.kind("public.utf8-plain-text", "public.utf8-plain-text", "hello"), "text", "text")
  eq(C.kind("public.utf8-plain-text", "public.utf8-plain-text", "https://x.y/z"), "link", "a link as text")
  eq(C.kind("public.png", "public.png", ""), "image", "image")
  eq(C.kind("public.png public.heic", "", ""), "gone", "an image Maccy didn't keep")
  eq(C.kind("public.file-url", "public.file-url", "/a/b.pdf"), "file", "file")
  local e = { kind = "text", title = "short", at = NOW - 120 }
  eq(C.line(e, false, NOW), "short" .. string.rep(" ", 30) .. "  2m", "a short line, its age in a column")
  eq(C.line(e, true, NOW), "Text" .. string.rep(" ", 31) .. "  2m", "private: the kind only")
  eq(C.line({ kind = "file", title = "/Users/wren/Desktop/Report.pdf", at = NOW }, false, NOW):match("^%S+"),
    "Report.pdf", "a file by its name")
  eq(C.parse("X"), nil, "unreadable")
  eq(#C.parse("none"), 0, "empty history")
end)

test("clipboard: one read at load (and as private mode ends), none while shut, one per hover", function()
  local W = clipboard({ { READ, HISTORY } })
  eq(count(W, "ZHISTORYITEM"), 2, "at load, without titles, and again with them as private mode ends")
  W.advance(600)
  eq(count(W, "ZHISTORYITEM"), 2, "nothing read while shut")
  hover(W, "clipboard")
  eq(popup(W, "clipboard"), true, "open")
  eq(count(W, "ZHISTORYITEM"), 3, "one read for hover and open")
  assert(last(W, READ):match("ZTITLE"), "titles asked for")
  assert(last(W, READ):match("OPEN_READONLY"), "read-only")
  local r = rows(W, "clipboard", 14)
  eq(#r, 7, "5 copies, Maccy's list, the hint")
  assert(r[1]:match("^a very long first line of copied…%s+12m$"), r[1])
  assert(r[2]:match("^https://example.com/page%s+3h$"), r[2])
  assert(r[3]:match("^Image%s+2d$"), r[3])
  assert(r[4]:match("^Image, not kept%s+9d$"), r[4])
  assert(r[5]:match("^Report.pdf%s+10d$"), r[5])
  eq(r[6], "Search all in Maccy  ⌃⌘V", "Maccy's list")
  local C = package.loaded["items.clipboard"]
  eq(W.icon("clipboard.row.2"), C.glyph.pin, "pinned")
  eq(W.icon("clipboard.row.3"), C.glyph.image, "image")
end)

test("clipboard: only the row under the pointer is lit", function()
  local W = clipboard({ { READ, HISTORY } })
  hover(W, "clipboard")
  local function lit(i)
    local bg = W.items["clipboard.row." .. i].props.background or {}
    return bg.drawing == true and bg.color ~= 0 and bg.height ~= 1
  end
  for i = 1, 14 do
    if W.drawing("clipboard.row." .. i) and W.label("clipboard.row." .. i) ~= " " then eq(lit(i), false, "row " .. i .. " at rest") end
  end
  W.fire("mouse.entered", nil, "clipboard.row.2")
  eq(lit(2), true, "row 2 under the pointer")
  eq(lit(1), false, "row 1")
  W.fire("mouse.exited", nil, "clipboard.row.2")
  eq(lit(2), false, "row 2 after")
end)

test("clipboard: a click copies that copy back; ⌥-click pastes too; a lost image does nothing", function()
  local W = clipboard({ { READ, HISTORY } })
  hover(W, "clipboard")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "clipboard.row.1")
  local copy = last(W, "writeAllData")
  assert(copy and copy:match("ZITEM = 748"), tostring(copy))
  assert(not copy:match("keyStroke"), "no paste on a plain click")
  eq(popup(W, "clipboard"), false, "closed")
  hover(W, "clipboard")
  W.fire("mouse.clicked", { MODIFIER = "alt" }, "clipboard.row.2")
  copy = last(W, "writeAllData")
  assert(copy:match("ZITEM = 747") and copy:match('keyStroke%(%{ "cmd" %}, "v"'), "⌥ pastes")
  hover(W, "clipboard")
  local n = count(W, "writeAllData")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "clipboard.row.4")
  eq(count(W, "writeAllData"), n, "nothing to copy back")
  W.fire("mouse.clicked", { MODIFIER = "none" }, "clipboard.row.7")
  assert(last(W, 'keyStroke%(%{ "ctrl", "cmd" %}, "v"'), "Maccy's own list")
end)

test("clipboard: private mode reads no titles and shows none, and drops those it had", function()
  local W, C = clipboard({ { READ, HISTORY } }, true)
  hover(W, "clipboard")
  assert(not last(W, READ):match("ZTITLE"), "no titles read while private")
  W.fire("noah_privacy", { ON = "0" })
  package.loaded.menus.close()
  W.advance(2)
  hover(W, "clipboard")
  assert(rows(W, "clipboard", 14)[1]:match("^a very long"), "titles once allowed")
  W.fire("noah_privacy", { ON = "1", WHY = "screen shared" })
  for _, line in ipairs(rows(W, "clipboard", 14)) do
    assert(not line:match("very long") and not line:match("example") and not line:match("Report"), line)
  end
  for _, e in ipairs(C.state.entries) do eq(e.title, "", "no title kept in memory") end
  assert(rows(W, "clipboard", 14)[6] == "Previews hidden while private", "says so")
end)

test("clipboard: Hammerspoon can't read it", function()
  local W = clipboard({ { READ, "" } })
  hover(W, "clipboard")
  eq(rows(W, "clipboard", 14)[1], "Hammerspoon can't read Maccy's history", "note")
end)

S.done()
