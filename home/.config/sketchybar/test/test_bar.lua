-- The bar as a whole: it loads, one broken item can't take the rest down, a test bar reaches
-- nothing outside itself, and the shared helpers (side effects, privacy, hover) do what they say.
package.path = (debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "?.lua;" .. package.path
local S = require("stub")
local F = require("fixture")
local test, eq = S.test, S.eq

-- What a command would do outside the bar: run open, Hammerspoon's hs, or a SketchyBar CLI.
local function reaches_out(cmd)
  for part in cmd:gmatch("[^;|&]+") do
    local word = part:match("^%s*(%S+)") or ""
    if word == "open" or word:match("/hs$") or word:match("^sketchybar") then return true end
  end
  return false
end

local function find(list, pattern)
  for _, c in ipairs(list) do
    if c.cmd:match(pattern) then return c end
  end
end

local clean = S.load()

test("the whole config loads, and edge.band comes last", function()
  eq(clean.stderr, "", "stderr")
  for _, name in ipairs({ "edge.left", "edge.right", "privacy", "moon", "space.1", "space.10", "spaces",
    "front_app", "now", "now.when", "now.concern", "now.pill", "clock", "clock.seconds", "controls",
    "studio.cpu", "studio.mem", "studio", "pool", "alerts", "tray.headphones", "tray.vpn", "tray.tailnet",
    "tray.backup", "volume" }) do
    assert(clean.items[name], "missing item " .. name)
  end
  assert(not clean.items["bar.error"], "an error pill on a clean load")
  eq(clean.order[#clean.order], "edge.band", "last item")
  local members = {}
  for _, m in ipairs(clean.items["edge.band"].members) do members[m] = true end
  for _, name in ipairs(clean.order) do
    local item = clean.items[name]
    local position = tostring(item.props.position or "")
    if item.kind ~= "bracket" and position ~= "" and not position:match("^popup") then
      assert(members[name], name .. " is not in edge.band, so its hover would stop working")
    end
  end
  eq(clean.bar.position, "top", "bar position")
  eq(clean.bar_name, "sketchybar", "bar name")
end)

test("a broken item still leaves every other item, edge.band, and a pill that says so", function()
  local W = S.load({ preload = { ["items.pool"] = function() error("pool fixture is broken") end } })
  for _, name in ipairs(clean.order) do
    if not name:match("^pool") then assert(W.items[name], "missing item " .. name) end
  end
  assert(not W.items.pool, "the broken item drew anyway")
  eq(W.order[#W.order], "edge.band", "last item")
  eq(W.label("bar.error"), "bar: pool failed", "error pill")
  eq(W.items["bar.error"].props.label.color, require("lilac").c("love"), "error pill color")
  assert(W.drawing("bar.error"), "the error pill is hidden")
  assert(W.stderr:match("items/pool%.lua failed: .*pool fixture is broken.*traceback"), W.stderr)
end)

test("a broken privacy fails closed: every item that can show a name goes with it, alerts stay and count", function()
  local W = S.load({ preload = { ["items.privacy"] = function() error("privacy fixture is broken") end } })
  local pill = W.label("bar.error")
  for _, name in ipairs({ "now", "pool", "controls", "studio", "tray" }) do
    assert(pill:match("^bar: privacy, .*" .. name), "error pill: " .. pill)
    assert(not W.items[name], name .. " drew without privacy")
  end
  eq(W.label("alerts"), "2", "alerts still count")
  W.fire("mouse.entered", nil, "alerts")
  eq(W.label("alerts.row.1"), "2 open alerts, hidden while private", "the popup stays private")
  assert(not W.drawing("alerts.row.2"), "no alert titles")
  eq(W.order[#W.order], "edge.band", "last item")
end)

test("with BAR_TEST=1 nothing reaches outside the bar: every side effect is logged instead", function()
  local log = S.home .. "/side-effects.log"
  local W = S.load({
    env = { BAR_TEST = "1", BAR_TEST_LOG = log, BAR_NAME = "sketchybar-test-1" },
    rules = { { "SwitchAudioSource", 'outputs\n{"name": "Desk Speakers"}\n--\n{"name": "Desk Speakers"}\n' } },
  })
  W.fire("mouse.clicked", nil, "controls") -- fills the outputs, each with a click script
  W.fire("mouse.clicked", nil, "pool")
  W.advance(600)
  local logged = {}
  local written = "^printf '%%s\\n' '(.*)' >> '" .. log:gsub("%p", "%%%0") .. "'$"
  for _, c in ipairs(W.commands) do
    local inner = c.cmd:match(written)
    if inner then
      logged[#logged + 1] = { cmd = inner:gsub([['"'"']], "'") }
    else
      assert(not reaches_out(c.cmd), "ran for real (" .. c.via .. "): " .. c.cmd)
    end
  end
  for _, want in ipairs({ "^open %-g 'noahsmac://moon'$", "^open %-g 'noahspool://pool'", "/hs %-q %-c 'BarPrivacy",
    "/hs %-q %-c 'BarFocus%(%)'", "^open %-g 'noahsmac://portal'$", "^open %-g 'noahspool://menu'$",
    "sketchybar%-test%-1 %-%-trigger noah_controls$" }) do
    assert(find(logged, want), "not logged: " .. want)
  end
  eq(W.bar_name, "sketchybar-test-1", "bar name")
  eq(W.bar.position, "bottom", "a test bar's position")
  assert(W.bar.margin > 0 and W.bar.y_offset > 0, "a test bar must sit off the screen's top edge")
end)

test("without BAR_TEST the load asks Noah's Mac, Noah's Pool and Hammerspoon (twice), and clicks name this bar", function()
  local W = S.load({ env = { BAR_NAME = "sketchybar-x" },
    rules = { { "SwitchAudioSource", 'outputs\n{"name": "Desk"}\n--\n{"name": "Desk"}\n' } } })
  local ran = {}
  for _, c in ipairs(W.commands) do
    if c.via == "exec" and reaches_out(c.cmd) then ran[#ran + 1] = c end
  end
  eq(#ran, 6, "side effects at load")
  assert(find(ran, "^open %-g 'noahsmac://moon'$") and find(ran, "^open %-g 'noahspool://pool'")
    and find(ran, "BarPrivacy%.push%(true%)") and find(ran, "BarFocus%(%)") and find(ran, "AppMenus%.look%(true%)")
    and find(ran, "hs%.sqlite3%.open"),
    "the six load-time asks (the last a read-only look at Maccy's history)")
  W.fire("noah_controls") -- nothing while shut
  W.fire("mouse.clicked", nil, "controls")
  local switch = W.items["controls.output.1"].props.click_script or ""
  assert(switch:match("; sketchybar%-x %-%-trigger noah_controls$"), switch)
  eq(W.bar_name, "sketchybar-x", "bar name")
end)

test("private mode: P.text, P.watch and P.why, failing closed", function()
  local W = S.load()
  local P = package.loaded["items.privacy"]
  local seen = {}
  P.watch(function(on) seen[#seen + 1] = on end)
  eq(P.private(), true, "private before Hammerspoon answers")
  eq(P.text("real", "fallback"), "fallback", "text while private")
  eq(P.text("real"), "", "text while private, no fallback")
  W.fire("noah_privacy", { ON = "0", WHY = "" })
  eq(P.text("real", "fallback"), "real", "text after ON=0")
  W.fire("noah_privacy", { ON = "1", WHY = "screen shared" })
  eq(P.why, "screen shared", "why")
  W.fire("noah_privacy", { ON = "" })
  eq(P.private(), true, "an unreadable ON is private")
  eq(table.concat({ tostring(seen[1]), tostring(seen[2]), tostring(seen[3]) }, " "), "true false true", "watch")
end)

test("the privacy handshake retries, slower each time, until Hammerspoon answers", function()
  local W = S.load()
  local function asks()
    local n = 0
    for _, c in ipairs(W.commands) do
      if c.cmd:match("BarPrivacy%.push") then n = n + 1 end
    end
    return n
  end
  eq(asks(), 1, "asks at load")
  W.advance(5)
  eq(asks(), 2, "asks after 5 s")
  W.advance(10)
  eq(asks(), 3, "asks after 15 s")
  W.advance(1000) -- then 20, 40, 80, and every 120 s
  eq(asks(), 13, "asks in the next 1000 s")
  W.fire("noah_privacy", { ON = "0" })
  W.advance(3600)
  eq(asks(), 13, "asks once Hammerspoon has answered")
end)

test("private mode keeps every fixture name off the bar, and the now line shows it once allowed", function()
  local W = S.load()
  local function leaks()
    local found = {}
    for _, name in ipairs(W.order) do
      local text = W.label(name) .. " " .. W.icon(name)
      for _, secret in ipairs(F.private) do
        if text:find(secret, 1, true) then found[#found + 1] = name .. ": " .. secret end
      end
    end
    return table.concat(found, ", ")
  end
  W.fire("mouse.entered", nil, "now")
  W.fire("mouse.entered", nil, "alerts")
  eq(leaks(), "", "names while private")
  eq(W.label("now"), "Next class", "now while private")
  eq(W.label("now.when"), "in 25m", "when while private")
  W.fire("noah_privacy", { ON = "0" })
  eq(W.label("now"), "Signals of the Sea", "now once allowed")
  eq(W.label("now.concern"), "3", "concerns, as the portal counts them")
end)

test("the clock runs on the stub's clock", function()
  local W = S.load()
  eq(W.icon("clock"), "Tue Feb 10", "day")
  eq(W.label("clock"), "2:30", "time")
  eq(W.label("clock.seconds"), ":00 PM", "seconds")
  W.advance(61)
  eq(W.label("clock"), "2:31", "a minute on")
  W = S.load({ now = S.now - 9 * 86400 - 5 * 3600 })
  eq(W.icon("clock") .. " " .. W.label("clock") .. W.label("clock.seconds"), "Sun Feb 1 9:30:00 AM",
    "no leading zeros")
end)

test("U.age and U.iso read noah-os times with any offset", function()
  S.load()
  local U = package.loaded.util
  eq(U.iso("2026-02-10T14:30:00-05:00"), S.now, "offset")
  eq(U.iso("2026-02-10T19:30:00.25Z"), S.now, "Z with a fraction")
  eq(U.age("2026-02-10T14:20:00-05:00"), 600, "age")
  eq(U.age("yesterday"), nil, "not a time")
end)

-- Two popups on a test bar of their own: a, a pill of two items (a1, a2) with one row, and b,
-- a pill of one with a row, plus c, a pill with no popup. Returns the world, the opens and closes
-- each popup saw, and helpers to move the pointer.
local function menus_world()
  local W = S.load()
  local U = package.loaded.util
  local Mn = package.loaded.menus
  local a1 = sbar.add("item", "t.a1", { position = "left" })
  local a2 = sbar.add("item", "t.a2", { position = "left" })
  local b = sbar.add("item", "t.b", { position = "left" })
  local c = sbar.add("item", "t.c", { position = "left" })
  local log = {}
  U.hover(a1, { a1, a2 }, { pin = true, on_open = function() log[#log + 1] = "open a" end,
    on_close = function() log[#log + 1] = "close a" end })
  U.hover(b, { b }, { pin = true, on_open = function() log[#log + 1] = "open b" end,
    on_close = function() log[#log + 1] = "close b" end })
  Mn.row("t.a1", sbar.add("item", "t.a.row", { position = "popup.t.a1" }))
  Mn.row("t.b", sbar.add("item", "t.b.row", { position = "popup.t.b" }))
  Mn.neutral({ c })
  local P = {}
  function P.shown(name)
    local p = W.items[name].props.popup
    return p ~= nil and p.drawing == true
  end
  -- The popups on show, by pill: "a", "b" or "" (never both: a handoff swaps them in one message).
  function P.open()
    return (P.shown("t.a1") and "a" or "") .. (P.shown("t.b") and "b" or "")
  end
  function P.enter(name) W.fire("mouse.entered", nil, name) end
  function P.leave(name) W.fire("mouse.exited", nil, name) end
  function P.away() W.fire("mouse.exited.global", nil, "t.a1") end
  function P.back() W.fire("mouse.entered.global", nil, "t.a1") end
  function P.click(name) W.fire("mouse.clicked", nil, name) end
  return W, log, P
end

test("hover: a popup opens once the pointer rests on its pill, and a quick sweep across opens nothing", function()
  local W, log, P = menus_world()
  P.enter("t.a1")
  eq(P.open(), "", "not yet")
  W.advance(0.1)
  eq(P.open(), "a", "open after a moment")
  P.leave("t.a1")
  W.advance(1)
  eq(P.open(), "", "closed after leaving")
  -- Across a, then b, then off the bar, a few hundredths of a second each.
  P.enter("t.a1")
  W.advance(0.03)
  P.leave("t.a1")
  P.enter("t.b")
  W.advance(0.03)
  P.leave("t.b")
  W.advance(1)
  eq(table.concat(log, ", "), "open a, close a", "a sweep opened something")
end)

test("hover: one popup across a pill's items, and back in time keeps it", function()
  local W, log, P = menus_world()
  P.enter("t.a1")
  W.advance(0.1)
  P.leave("t.a1")
  P.enter("t.a2")
  W.advance(1)
  eq(P.open(), "a", "still open on the pill's next item")
  P.leave("t.a2")
  W.advance(0.2)
  P.enter("t.a2")
  W.advance(1)
  eq(P.open(), "a", "back within the grace")
  eq(table.concat(log, ", "), "open a", "no close and reopen")
end)

test("hover: crossing the gap down into the popup keeps it, and inside it stays open over the corners", function()
  local W, log, P = menus_world()
  P.enter("t.a1")
  W.advance(0.1)
  -- Down off the pill, over the bar's edge and the gap, into the popup, slowly.
  P.leave("t.a1")
  W.advance(0.1)
  P.away()
  W.advance(0.15)
  P.back()
  W.advance(0.1)
  P.enter("t.a.row")
  W.advance(1)
  eq(P.open(), "a", "closed on the way down")
  -- Off the row into the popup's empty corner, for as long as it likes.
  P.leave("t.a.row")
  W.advance(5)
  eq(P.open(), "a", "closed in the popup's corner")
  -- Onto a pill with no popup: closes.
  P.enter("t.c")
  W.advance(0.2)
  eq(P.open(), "", "open over a pill with no popup")
  eq(table.concat(log, ", "), "open a, close a", "opens and closes")
end)

test("handoff: with one popup open, the next pill's opens at once, and only one stays open", function()
  local W, log, P = menus_world()
  P.enter("t.a1")
  W.advance(0.1)
  P.leave("t.a1")
  P.enter("t.b")
  eq(P.open(), "b", "swapped at once, in one message")
  P.leave("t.b")
  P.enter("t.a2")
  W.advance(0.06)
  eq(P.open(), "a", "and back")
  W.advance(1)
  eq(table.concat(log, ", "), "open a, close a, open b, close b, open a", "each close before the next open")
  -- A pinned popup hands its pin on: the next stays open with the pointer gone.
  P.click("t.a2")
  P.leave("t.a2")
  P.enter("t.b")
  P.leave("t.b")
  W.advance(1)
  eq(P.open(), "b", "the pin went with the handoff")
end)

test("handoff: the next popup draws and the last hides in one message, the next first", function()
  local Mn = package.loaded.menus
  local calls, timers = {}, {}
  local m = Mn.machine(function(name, on) calls[#calls + 1] = name .. (on and " on" or " off") end,
    function(_, fn) timers[#timers + 1] = fn end)
  m.add("a")
  m.add("b")
  m.click("a")
  m.enter("b", "pill")
  eq(table.concat(calls, ", "), "a on, b on, a off", "the next drawn first, the last hidden with it")
  eq(#timers, 0, "nothing left for later")
  -- With a swap delay (a SketchyBar without the staged-frames patch), the last hides later, and
  -- stays drawn if it opened again meanwhile.
  local swap = Mn.timing.swap
  Mn.timing.swap = 0.05
  calls, timers = {}, {}
  m.enter("a", "pill")
  eq(table.concat(calls, ", "), "a on", "the next is drawn first")
  for _, fn in ipairs(timers) do fn() end
  eq(table.concat(calls, ", "), "a on, b off", "then the last hides")
  calls, timers = {}, {}
  m.enter("b", "pill")
  m.enter("a", "pill")
  for _, fn in ipairs(timers) do fn() end
  eq(table.concat(calls, ", "), "b on, a on, b off", "a, open again, isn't hidden")
  Mn.timing.swap = swap
end)

test("click: pins a hovered popup, a second click closes it until the pointer comes back", function()
  local W, log, P = menus_world()
  P.enter("t.b")
  W.advance(0.1)
  P.click("t.b")
  P.leave("t.b")
  W.advance(1)
  eq(P.open(), "b", "pinned stays open off the pill")
  P.enter("t.b")
  P.click("t.b")
  eq(P.open(), "", "a second click closes")
  W.advance(1)
  eq(P.open(), "", "and hovering on doesn't reopen it")
  P.leave("t.b")
  P.enter("t.b")
  W.advance(0.1)
  eq(P.open(), "b", "back on the pill reopens it")
  -- A click before the hover's moment opens and pins at once.
  P.leave("t.b")
  W.advance(1)
  P.enter("t.a1")
  P.click("t.a1")
  eq(P.open(), "a", "a click opens at once")
  eq(table.concat(log, ", "), "open b, close b, open b, close b, open a", "opens and closes")
end)

test("away: leaving the bar and every popup closes even a pinned one, unless the pointer is back in time", function()
  local W, log, P = menus_world()
  P.click("t.a1")
  P.away()
  W.advance(0.1)
  P.back()
  P.enter("t.a.row")
  W.advance(1)
  eq(P.open(), "a", "back in time")
  P.away()
  -- SketchyBar sends every item mouse.exited after mouse.exited.global.
  P.leave("t.a.row")
  P.leave("t.a1")
  W.advance(1)
  eq(P.open(), "", "gone for good")
end)

test("from the pill straight into its popup's window counts as inside, off its rows too", function()
  local W, _, P = menus_world()
  P.enter("t.b")
  W.advance(0.1)
  eq(P.open(), "b", "open on hover")
  -- Down into the popup where no row reaches (a right-aligned popup's empty side).
  P.leave("t.b")
  P.back()
  W.advance(1)
  eq(P.open(), "b", "kept open in the popup's empty side")
  -- Out of it, into the desktop: closes.
  P.away()
  P.leave("t.b")
  W.advance(1)
  eq(P.open(), "", "closed once the pointer left")
  -- Off the pill along the bar (no window entered): closes as before.
  P.enter("t.b")
  W.advance(0.1)
  P.leave("t.b")
  W.advance(1)
  eq(P.open(), "", "closed off the pill along the bar")
  -- Back on the bar from the desktop after leaving: not counted as the popup.
  P.enter("t.b")
  W.advance(0.1)
  P.away()
  P.leave("t.b")
  P.back()
  W.advance(1)
  eq(P.open(), "", "the bar's gap isn't the popup")
end)

test("a row's action closes its popup through the machine, and the next hover opens it again", function()
  local W, log, P = menus_world()
  P.enter("t.b")
  W.advance(0.1)
  P.enter("t.b.row")
  package.loaded.menus.close()
  eq(P.open(), "", "closed by the row")
  -- Popups closed from outside the machine come back on the next enter all the same.
  P.leave("t.b.row")
  P.enter("t.a1")
  W.advance(0.1)
  W.items["t.a1"].props.popup.drawing = false
  P.leave("t.a1")
  P.enter("t.a2")
  eq(P.open(), "a", "shown again")
  eq(table.concat(log, ", "), "open b, close b, open a", "opens and closes")
end)

test("the bar's popups: every popup's rows count as inside it, and pills with none as neutral", function()
  local W = S.load({ rules = { { "SwitchAudioSource", 'outputs\n{"name": "Desk"}\n--\n{"name": "Desk"}\n' } } })
  W.fire("mouse.entered", nil, "controls")
  W.advance(0.1)
  eq(W.items.controls.props.popup.drawing, true, "Controls on hover")
  W.fire("mouse.exited", nil, "controls")
  W.fire("mouse.entered", nil, "controls.bluetooth")
  W.advance(1)
  eq(W.items.controls.props.popup.drawing, true, "kept open in its rows")
  W.fire("mouse.exited", nil, "controls.bluetooth")
  W.fire("mouse.entered", nil, "pool")
  W.advance(0.06)
  eq(W.items.controls.props.popup.drawing, false, "handed off to the pool")
  eq(W.items.pool.props.popup.drawing, true, "the pool's open")
  W.fire("mouse.exited", nil, "pool")
  W.fire("mouse.entered", nil, "front_app")
  W.advance(1)
  eq(W.items.pool.props.popup.drawing, false, "closed over the app in front")
  W.fire("mouse.entered", nil, "moon")
  W.advance(0.1)
  W.fire("mouse.exited", nil, "moon")
  W.fire("mouse.entered", nil, "moon.row.1")
  W.advance(1)
  eq(W.items.moon.props.popup.drawing, true, "the moon's slots are its rows")
  local open = 0
  for _, name in ipairs(W.order) do
    local p = W.items[name].props.popup
    if p and p.drawing == true then open = open + 1 end
  end
  eq(open, 1, "popups open at once")
end)

test("L.pill_item lays props over the shared pill, its gap on the side away from the edge", function()
  S.load()
  local L = package.loaded.lilac
  local p = L.pill_item({ position = "left", icon = { string = "x" }, background = { color = 1 } })
  eq(p.icon.string, "x", "own icon")
  eq(p.padding_left .. " " .. p.padding_right, "0 " .. L.gap, "a left pill's gap")
  p = L.pill_item({ position = "right" })
  eq(p.padding_left .. " " .. p.padding_right, L.gap .. " 0", "a right pill's gap")
  p = L.pill_item({ position = "center", background = { color = 1 } })
  eq(p.padding_left .. " " .. p.padding_right, "0 0", "the middle's")
  eq(p.background.color, 1, "own color")
  eq(p.background.corner_radius, L.pill.corner_radius, "pill shape")
  assert(L.pill.color ~= 1, "the shared pill changed")
end)

test("one rhythm: every padding is one of lilac's, every text one of its two sizes, and pills keep one gap", function()
  local W = S.load()
  local L = package.loaded.lilac
  W.fire("noah_privacy", { ON = "0" })
  W.fire("mouse.clicked", nil, "moon") -- its rows exist only while open
  local paddings = { [0] = true, [L.join / 2] = true, [L.join] = true, [L.inset] = true, [L.gap] = true }
  for _, name in ipairs(W.order) do
    local p = W.items[name].props
    local popup = tostring(p.position or ""):match("^popup") ~= nil
    if not popup then
      for _, part in ipairs({ p, p.icon or {}, p.label or {} }) do
        for _, side in ipairs({ "padding_left", "padding_right" }) do
          assert(part[side] == nil or paddings[part[side]], name .. " " .. side .. " " .. tostring(part[side]))
        end
      end
    end
    local font = p.label and p.label.font
    if font and p.label.string ~= " " then
      eq(font.size, popup and L.fonts.row.size or L.fonts.label.size, name .. " text size")
    end
    -- A pill of one item keeps its gap on the side away from the edge; a bracket's spacer does.
    local bg = p.background or {}
    if bg.color == L.pill.color and W.items[name].kind ~= "bracket" and p.position ~= "center" then
      local inner = p.position == "left" and p.padding_right or p.padding_left
      eq(inner, L.gap, name .. " gap")
    elseif W.items[name].kind == "bracket" and name ~= "edge.band" and name ~= "now.pill" then
      eq(W.items[name .. ".gap"].props.width, L.gap, name .. " spacer")
    end
  end
  eq(W.default.label.font.size, L.fonts.label.size, "the default text")
end)

test("the Spaces pill draws only while there are two Spaces or more", function()
  local W = S.load()
  local function space(i, mask) W.items["space." .. i].props.geometry = { associated_display_mask = mask } end
  for i = 1, 10 do space(i, 1 << 30) end -- SketchyBar's mask for a Space on no display
  space(1, 2)
  W.fire("space_change", { SELECTED = "true" }, "spaces.end")
  for _, name in ipairs({ "space.1", "spaces", "spaces.end", "spaces.gap" }) do
    assert(not W.drawing(name), name .. " draws with one Space")
  end
  -- A second Space, switched to while the pill is hidden: its chip is lit when the pill comes back.
  space(2, 2)
  W.fire("space_change", { SELECTED = "false" }, "space.1")
  W.fire("space_change", { SELECTED = "true" }, "space.2")
  W.fire("space_change", nil, "spaces.end")
  for _, name in ipairs({ "space.1", "space.2", "spaces", "spaces.end", "spaces.gap" }) do
    assert(W.drawing(name), name .. " hidden with two Spaces")
  end
  local L = package.loaded.lilac
  eq(W.items["space.2"].props.label.color, L.c("base"), "the Space in front")
  eq(W.items["space.1"].props.label.color, L.c("subtle"), "the Space behind")
  space(2, 1 << 30)
  W.fire("display_change", nil, "spaces.end")
  assert(not W.drawing("spaces"), "one Space again")
  space(2, 2)
  W.fire("space_change", nil, "spaces.end")
  assert(W.drawing("spaces"), "back to two Spaces")
end)

test("api.lua: a set sends only what changed, and nothing at all when nothing did", function()
  local sent, subs = {}, {}
  local fake = {
    set = function(name, props) sent[#sent + 1] = name end,
    remove = function() end,
    add = function(kind, name)
      return {
        name = name,
        set = function(self, props) sent[#sent + 1] = { self.name, props } end,
        subscribe = function(self, event, fn) subs[event] = fn end,
      }
    end,
  }
  package.loaded.api = nil
  require("api").install(fake)
  local item = fake.add("item", "x", { label = { string = "a", width = "dynamic" }, popup = { drawing = false } })
  item:set({ label = { string = "a", width = "dynamic", font = { family = "F", style = "R", size = 12 } } })
  eq(#sent, 1, "the font, new")
  eq(sent[1][2].label.string, nil, "the same label sent again")
  eq(sent[1][2].label.font.family, "F", "a font goes whole")
  item:set({ label = { string = "a", font = { family = "F", style = "R", size = 12 } } })
  eq(#sent, 1, "a set that changes nothing")
  item:set({ drawing = false, icon = { drawing = false } })
  item:set({ drawing = false, icon = { drawing = false } })
  eq(#sent, 2, "false is remembered too")
  item:set({ label = { string = "b", font = { family = "F", style = "R", size = 13 } } })
  eq(sent[3][2].label.string, "b", "a new label")
  eq(sent[3][2].label.font.size, 13, "a new font size, the font whole")
  item:set({ popup = { drawing = false }, slider = { percentage = 5 }, drawing = "toggle" })
  item:set({ popup = { drawing = false }, slider = { percentage = 5 }, drawing = "toggle" })
  eq(#sent, 5, "what SketchyBar changes by itself is always sent")
  local ran = {}
  item:subscribe("mouse.entered", function() ran[#ran + 1] = 1 end)
  item:subscribe({ "mouse.entered", "routine" }, function() ran[#ran + 1] = 2 end)
  subs["mouse.entered"]({})
  eq(table.concat(ran, ","), "1,2", "both subscriptions ran, in order")
  package.loaded.api = nil
end)

test("api.lua: a background off with a color stays off, whatever order SbarLua sends it in", function()
  local sent = {}
  local fake = {
    set = function(name, props) sent[#sent + 1] = { name, props } end,
    remove = function() end,
    add = function(kind, name)
      return { name = name, set = function(self, props) sent[#sent + 1] = { self.name, props } end,
        subscribe = function() end }
    end,
  }
  package.loaded.api = nil
  require("api").install(fake)
  local item = fake.add("item", "x", { label = { background = { drawing = false, color = 1 } },
    background = { drawing = false, color = 2, height = 22 } })
  eq(#sent, 1, "the add, then drawing off once more")
  eq(sent[1][2].background.drawing, false, "the item's own background")
  eq(sent[1][2].background.color, nil, "only drawing")
  eq(sent[1][2].label.background.drawing, false, "a label's background")
  item:set({ background = { drawing = true, color = 3 } })
  eq(#sent, 2, "on with a color needs nothing more")
  item:set({ background = { drawing = false, color = 4 } })
  eq(#sent, 4, "off with a new color: the set, then drawing off")
  eq(sent[4][2].background.drawing, false, "drawing off last")
  item:set({ background = { drawing = true } })
  eq(#sent, 5, "drawing alone")
  fake.set("y", { background = { drawing = false, color = 5 } })
  eq(#sent, 7, "sbar.set too")
  package.loaded.api = nil
end)

test("rehearsal: once loaded, every popup opens far below the screen and closes, and goes back", function()
  local W = S.load({ env = { BAR_REHEARSE = "1" } })
  local M = package.loaded.menus
  W.advance(2.1)
  eq(W.items.moon.props.popup.drawing, true, "the moon's drawn")
  eq(W.items.moon.props.popup.y_offset, M.OFFSCREEN, "off screen")
  eq(W.items.users.props.popup.y_offset, M.OFFSCREEN, "every popup")
  eq(W.items["app_menus.title.1"].props.popup and W.items["app_menus.title.1"].props.popup.y_offset, nil,
    "but the app menus, whose rows are lent as one opens")
  -- The pointer opens one meanwhile: it stays open where it belongs.
  W.fire("mouse.entered", nil, "users")
  W.advance(0.1)
  eq(W.items.users.props.popup.y_offset, 6, "the one the pointer opened comes back at once")
  W.advance(0.4)
  eq(W.items.moon.props.popup.drawing, false, "closed again")
  eq(W.items.moon.props.popup.y_offset, 6, "back where it hangs")
  eq(W.items.users.props.popup.drawing, true, "the hovered one stays open")
  eq(W.items.users.props.popup.y_offset, 6, "where it belongs")
end)

test("rehearsal: a popup an earlier run left off screen (a reload mid rehearsal) comes back home", function()
  local W = S.load({ env = { BAR_REHEARSE = "1" } })
  local M = package.loaded.menus
  W.items.awake.props.popup.y_offset = M.OFFSCREEN
  W.items.moon.props.popup.y_offset = M.OFFSCREEN
  W.advance(2.6)
  eq(W.items.awake.props.popup.y_offset, 6, "awake's popup home")
  eq(W.items.moon.props.popup.y_offset, 6, "the moon's popup home")
end)

S.done()
