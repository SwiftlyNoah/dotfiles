-- Every popup on the bar opens and closes here, so they all behave as one menu bar:
--   hover    a pill's popup opens as the pointer rests on it (after OPEN, so a sweep across the
--            bar opens nothing), and closes LEAVE after the pointer leaves, unless it reached the
--            popup first, so crossing the gap down to it never closes it.
--   handoff  with one open, moving onto another pill swaps them at once, with no close and reopen
--            between (the next shows in the very frame the last one leaves), and a popup opened by
--            a click hands its click on: the system menu bar's feel.
--   inside   once the pointer is in a popup it stays open over the popup's empty corners too, and
--            closes when the pointer reaches a pill of no popup (after NEUTRAL) or leaves the bar
--            and every popup (after AWAY, so a slow crossing of the gap doesn't count). Rows are
--            only as wide as their text, so a right-aligned popup is mostly empty under its pill:
--            the pointer leaving the pill straight into the popup's window counts as inside.
--   click    pins a hovered popup open (a menu's own pill: the moon, Controls, the Studio); a
--            second click closes it until the pointer leaves and comes back. A row that does
--            something closes its popup through M.close().
--   quiet    a popup whose quiet() says so opens only on a click, or handed on from one a click
--            opened (the app menus while the screen is shared: a sweep of the pointer shows nothing).
-- Only one popup is ever open. The state machine (M.machine) knows nothing of SketchyBar, so the
-- tests drive it with a clock of their own; M.hover and M.row connect it to the items.
local M = {}
local L = require("lilac")

-- The delays are Lilac Moon's motion tokens (lilac.lua, M.motion.delay).
local delay = L.motion.delay
M.timing = { open = delay.intent, leave = delay.leave, neutral = delay.neutral, away = delay.away,
             swap = delay.swap }

-- show(name, on) draws or hides name's popup; later(seconds, fn) runs fn after a while.
function M.machine(show, later)
  local m = { menus = {}, open = nil, pinned = false, engaged = false, over = nil, held = nil, outside = false,
              left = nil }
  -- Each event takes a ticket; a delayed close runs only if no event came after the one that
  -- asked for it, so a pointer that came back in time keeps the popup.
  local ticket = 0
  local function take()
    ticket = ticket + 1
    return ticket
  end

  local function close()
    local name = m.open
    if not name then return end
    m.open, m.pinned, m.engaged = nil, false, false
    show(name, false)
    local spec = m.menus[name]
    if spec.on_close then spec.on_close() end
  end

  -- A handoff draws the next popup and hides the last in the same message, so SketchyBar (patched,
  -- patches/sketchybar-staged-frames.patch) shows one in the very frame the other leaves. With a
  -- SWAP above 0 the last hides that much later instead, for a SketchyBar that shows a reshaped
  -- popup a frame or two late. Their hooks run in order, the last one's on_close before the next
  -- one's on_open, and the last one stays hidden if it opened again meanwhile.
  local function open(name, pinned)
    local last
    if m.open ~= name then
      last = m.open
      if last then
        m.open, m.pinned, m.engaged = nil, false, false
        local spec = m.menus[last]
        if spec.on_close then spec.on_close() end
      end
      m.open, m.engaged = name, false
      local spec = m.menus[name]
      if spec.on_open then spec.on_open() end
    end
    m.pinned = pinned
    show(name, true)
    if last and M.timing.swap <= 0 then
      show(last, false)
    elseif last then
      later(M.timing.swap, function()
        if m.open ~= last then show(last, false) end
      end)
    end
  end

  -- Closes the popup open now after `seconds`, if nothing else happened meanwhile and it's still
  -- neither pinned nor under the pointer.
  local function close_later(seconds)
    local mine, name = take(), m.open
    later(seconds, function()
      if ticket == mine and m.open == name and not m.pinned and m.over ~= name then close() end
    end)
  end

  function m.add(name, spec)
    m.menus[name] = spec or {}
  end

  -- The pointer came onto one of name's pills ("pill") or popup rows ("row").
  function m.enter(name, part)
    take()
    m.over, m.outside, m.left = name, false, nil
    if part == "row" then
      if m.open == name then m.engaged = true end
      return
    end
    if m.held == name then return end
    local spec = m.menus[name]
    if spec.quiet and spec.quiet() and m.open ~= name and not (m.open and m.pinned) then
      -- Like a pill of no popup, but a click here still opens it.
      if m.open and not m.pinned then close_later(M.timing.neutral) end
      return
    end
    if m.open == name then
      -- Back on the pill: leaving it again closes, unless the pointer goes down into the popup.
      m.engaged = false
      show(name, true)
      return
    end
    if m.open then
      open(name, m.pinned)
      return
    end
    later(M.timing.open, function()
      if m.over == name and not m.open and m.held ~= name then open(name, false) end
    end)
  end

  function m.leave(name, part)
    if m.over == name then m.over = nil end
    -- Off the open popup's pill: if the pointer's next stop is a window (back()), it's the popup's.
    -- Not after away(), whose mouse.exited to every item says nothing about where it went.
    if part ~= "row" and m.open == name and not m.outside then m.left = name end
    if part ~= "row" and m.held == name then m.held = nil end
    if m.open == name and not m.pinned and not m.engaged then
      close_later(M.timing.leave)
    else
      take()
    end
  end

  -- The pointer is on a pill with no popup of its own.
  function m.neutral()
    m.over, m.outside, m.left = nil, false, nil
    m.held = nil
    if m.open and not m.pinned then
      close_later(M.timing.neutral)
    else
      take()
    end
  end

  -- The pointer left the bar and every popup (mouse.exited.global).
  function m.away()
    m.over, m.outside, m.held, m.left = nil, true, nil, nil
    take()
    if not m.open then return end
    -- Not by ticket: SketchyBar sends every item a mouse.exited right after this.
    later(M.timing.away, function()
      if m.outside then close() end
    end)
  end

  -- The pointer is back on the bar or a popup (mouse.entered.global): an item's enter follows, or
  -- the pointer is on a popup's edge, where it counts as reaching the popup if a row follows soon.
  function m.back()
    m.outside = false
    -- Straight from the open popup's pill into a window: the bar's other windows are its pills,
    -- so this is the popup, wherever in it the pointer is, on a row or not.
    if m.open and m.left == m.open then
      m.left, m.engaged = nil, true
      take()
      return
    end
    if m.open and not m.pinned and not m.engaged and m.over ~= m.open then
      close_later(M.timing.leave)
    else
      take()
    end
  end

  -- A click on one of name's pills, for a popup that pins.
  function m.click(name)
    take()
    m.over, m.left = name, nil
    if m.open == name and m.pinned then
      close()
      m.held = name
    else
      m.held = nil
      open(name, true)
    end
  end

  -- Closes whichever popup is open: a row did what it says, or the pill went away.
  function m.close()
    take()
    m.over, m.left = nil, nil
    close()
  end

  function m.is_open(name) return m.open == name end

  return m
end

-- The bar's own machine, drawing through SketchyBar. Every item file shares it (require caches it).
-- Popups rehearsing now (name -> the y_offset to put back): one the pointer opens meanwhile comes
-- back where it belongs at once.
M.rehearsing = {}
local bar = M.machine(function(name, on)
  local y = on and M.rehearsing[name]
  if y then
    M.rehearsing[name] = nil
    sbar.set(name, { popup = { y_offset = y } })
  end
  sbar.set(name, { popup = { drawing = on } })
end,
  function(seconds, fn) sbar.delay(seconds, fn) end)
M.bar = bar
local claimed = {}

-- The global events reach every item that subscribes; the machine takes them once per event, and
-- a second time is harmless, so each popup's pill subscribes.
local function globals(item)
  item:subscribe("mouse.exited.global", function() bar.away() end)
  item:subscribe("mouse.entered.global", function() bar.back() end)
end

-- One popup for a pill of one or more items (the first is the one whose popup it is). opts.pin
-- makes a click pin it; on_open runs as it opens (to refresh what it shows), on_close as it closes.
function M.hover(owner, items, opts)
  opts = opts or {}
  bar.add(owner.name, { on_open = opts.on_open, on_close = opts.on_close, quiet = opts.quiet,
                        rehearse = opts.rehearse })
  for _, item in ipairs(items) do
    claimed[item.name] = true
    item:subscribe("mouse.entered", function() bar.enter(owner.name, "pill") end)
    item:subscribe("mouse.exited", function() bar.leave(owner.name, "pill") end)
    if opts.pin then item:subscribe("mouse.clicked", function() bar.click(owner.name) end) end
  end
  globals(owner)
end

-- A row of owner's popup (by name): the pointer on it is the pointer in the popup. A row that
-- moves to another popup says so through M.move.
local owners = {}
function M.row(owner, item)
  if claimed[item.name] then return end
  claimed[item.name] = true
  owners[item.name] = owner
  item:subscribe("mouse.entered", function() bar.enter(owners[item.name], "row") end)
  item:subscribe("mouse.exited", function() bar.leave(owners[item.name], "row") end)
end
function M.move(item, owner) owners[item.name] = owner end

-- The bar's other pills: the pointer on one of them closes a hovered popup (items/init.lua passes
-- every item on the band, once they all exist).
function M.neutral(items)
  for _, item in ipairs(items) do
    if not claimed[item.name] then
      claimed[item.name] = true
      item:subscribe("mouse.entered", function() bar.neutral() end)
    end
  end
end

-- MARK: Rehearsal
-- A popup's first open after SketchyBar starts took 200 to 400 ms, later ones 80 to 110 (with the
-- 80 ms intent): the first time each row's window takes its size, SkyLight reloads the window's
-- backing store, one round trip to the window server per window, on SketchyBar's main thread
-- (sampled). So once the bar has loaded, every popup opens once far below the screens, where
-- nobody sees it, and closes again: its windows take their sizes there, and its first real open
-- is as quick as any other. opts.rehearse false: not rehearsed (an app menu title, whose rows are
-- lent as it opens); a table { before = fn, after = fn }: before() fills the popup for its
-- rehearsal and after() empties it (the app's name, which rehearses every pool of app menu rows).
M.OFFSCREEN = 20000
M.REHEARSAL = 0.5 -- seconds each rehearsal stays drawn

-- set(name, props) and later(seconds, fn) as for the machine; y_of(name) is the popup's
-- y_offset to put back.
function M.rehearse(m, set, later, y_of)
  local shown = {}
  local names = {}
  for name, spec in pairs(m.menus) do
    if spec.rehearse ~= false then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    if not m.is_open(name) then
      shown[#shown + 1] = name
      M.rehearsing[name] = y_of(name)
      local hooks = m.menus[name].rehearse
      if type(hooks) == "table" and hooks.before then hooks.before() end
      set(name, { popup = { y_offset = M.OFFSCREEN, drawing = true } })
    end
  end
  later(M.REHEARSAL, function()
    for _, name in ipairs(shown) do
      -- Hidden first, then moved back, so it never shows for a frame where it belongs. One the
      -- pointer opened meanwhile is back already (the machine's show).
      local y = M.rehearsing[name]
      if y then
        M.rehearsing[name] = nil
        if not m.is_open(name) then set(name, { popup = { drawing = false } }) end
        set(name, { popup = { y_offset = y } })
      end
      local hooks = m.menus[name].rehearse
      if type(hooks) == "table" and hooks.after then hooks.after() end
    end
  end)
end

-- The bar's rehearsal (items/init.lua runs it once every item exists).
function M.rehearse_bar()
  M.rehearse(bar, function(name, props) sbar.set(name, props) end,
    function(seconds, fn) sbar.delay(seconds, fn) end,
    function(name)
      local ok, q = pcall(sbar.query, name)
      local y = ok and type(q) == "table" and q.popup and tonumber(q.popup.y_offset) or nil
      -- Off screen already is never home: a config run again over the items of one cut short
      -- mid rehearsal (a reload) would read it as home, and every popup would open out of sight.
      if not y or y >= M.OFFSCREEN / 2 then y = 6 end
      return y
    end)
end

function M.close() bar.close() end
function M.is_open(name) return bar.is_open(name) end

return M
