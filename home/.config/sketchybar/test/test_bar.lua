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

test("without BAR_TEST the load asks Noah's Mac, Noah's Pool and Hammerspoon, and clicks name this bar", function()
  local W = S.load({ env = { BAR_NAME = "sketchybar-x" } })
  local ran = {}
  for _, c in ipairs(W.commands) do
    if c.via == "exec" and reaches_out(c.cmd) then ran[#ran + 1] = c end
  end
  eq(#ran, 4, "side effects at load")
  assert(find(ran, "^open %-g 'noahsmac://moon'$") and find(ran, "^open %-g 'noahspool://pool'")
    and find(ran, "BarPrivacy%.push%(true%)") and find(ran, "BarFocus%(%)"), "the four load-time asks")
  assert(W.items["controls.displays"].props.click_script:match("; sketchybar%-x %-%-set controls popup%.drawing=off$"))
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

test("U.hover keeps one popup open across a pill's items, and pins on a click", function()
  local W = S.load()
  local U = package.loaded.util
  local a = sbar.add("item", "t.a", { position = "left" })
  local b = sbar.add("item", "t.b", { position = "left" })
  local opened = 0
  U.hover(a, { a, b }, { pin = true, on_open = function() opened = opened + 1 end })
  local function shown() return W.items["t.a"].props.popup and W.items["t.a"].props.popup.drawing end
  W.fire("mouse.entered", nil, "t.a")
  eq(shown(), true, "open on enter")
  W.fire("mouse.exited", nil, "t.a")
  W.fire("mouse.entered", nil, "t.b")
  W.advance(1)
  eq(shown(), true, "still open moving to the next item")
  W.fire("mouse.exited", nil, "t.b")
  W.advance(1)
  eq(shown(), false, "closed after leaving")
  W.fire("mouse.clicked", nil, "t.a")
  W.advance(1)
  eq(shown(), true, "pinned by a click")
  W.fire("mouse.exited.global", nil, "t.a")
  eq(shown(), false, "closed by a click outside")
  eq(opened, 3, "on_open runs")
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

S.done()
