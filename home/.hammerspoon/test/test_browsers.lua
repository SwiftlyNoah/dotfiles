-- The shared browsers stay hidden until I open one (KeepHidden and FocusWatcher in init.lua):
-- what hides one that showed itself, how soon, what leaves alone one I picked, and what it
-- costs while nothing happens.
local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
package.path = here .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

-- A world with my Chrome and two shared ones (main and work), all hidden, running for an hour,
-- and the 20 seconds after Hammerspoon's load gone by.
local function world(fields)
  local mine = S.chrome("personal", { hidden = false, launchedAt = S.now - 3600 })
  local main = S.chrome("main", { launchedAt = S.now - 3600 })
  local work = S.chrome("work", { launchedAt = S.now - 3600 })
  for k, v in pairs(fields or {}) do main[k] = v end
  local W = S.load({ apps = { mine, main, work } })
  W.advance(21)
  return W, main, work, mine
end
local function visible(W, id)
  return W.home .. "/.local/share/agent-browser" .. (id == "main" and "" or "-" .. id) .. "/visible"
end
local function open(W, id) assert(io.open(visible(W, id), "w")):close() end
local function isOpen(W, id) return io.open(visible(W, id)) ~= nil end

test("each shared Chrome is watched for being shown and for a new window; mine is not", function()
  local W, main, work, mine = world()
  eq(W.listening(main), 1, "main watched")
  eq(W.listening(work), 1, "work watched")
  eq(W.listening(mine), 0, "my Chrome isn't")
  local events = W.uiWatchers[#W.uiWatchers].events
  eq(table.concat(events, ","), "AXApplicationShown,AXWindowCreated", "the events")
end)

test("one that shows itself is hidden again half a second later", function()
  local W, main = world()
  main.hidden = false
  W.axEvent(main, "AXApplicationShown")
  W.advance(0.4)
  eq(main.hidden, false, "not yet")
  W.advance(0.1)
  eq(main.hidden, true, "hidden at half a second")
  eq(main.hides, 1, "hidden once")
end)

test("one that opens a window is hidden again too, and a burst of events is one look", function()
  local W, main, work = world()
  main.hidden, work.hidden = false, false
  local m = W.mark()
  for _ = 1, 5 do
    W.axEvent(main, "AXWindowCreated")
    W.advance(0.05)
  end
  W.axEvent(work, "AXApplicationShown")
  W.advance(1)
  eq(main.hidden and work.hidden, true, "both hidden")
  eq(main.hides, 1, "main hidden once")
  -- One look asks each shared Chrome once whether it is hidden.
  eq(W.since(m).ax, 2, "one look for the burst")
end)

test("one I opened stays where it is", function()
  local W, main = world()
  open(W, "main")
  main.hidden = false
  W.axEvent(main, "AXApplicationShown")
  W.advance(2)
  eq(main.hidden, false, "left showing")
end)

test("one I pick from the Dock or with ⌘Tab is opened, not hidden", function()
  local W, main = world()
  -- macOS shows it, then tells the app watcher it is active, a moment apart.
  main.hidden = false
  W.axEvent(main, "AXApplicationShown")
  W.advance(0.05)
  W.appEvent("unhidden", main)
  W.appEvent("activated", main)
  W.advance(2)
  eq(main.hidden, false, "left showing")
  eq(isOpen(W, "main"), true, "marked opened")
  -- Hiding it is closing it.
  main.hidden = true
  W.appEvent("hidden", main)
  eq(isOpen(W, "main"), false, "hidden is closed")
end)

test("the app watcher's unhidden, when macOS sends it, hides one I haven't opened", function()
  local W, main = world()
  main.hidden = false
  W.appEvent("unhidden", main)
  W.advance(0.5)
  eq(main.hidden, true, "hidden")
end)

test("a shared Chrome that starts is looked at every second for 20 seconds, then only on events", function()
  local W = world()
  local new = S.chrome("lab", { hidden = false })
  W.launch(new)
  eq(W.listening(new), 1, "watched from its launch")
  W.advance(1)
  eq(new.hidden, true, "hidden within a second of its launch")
  -- Chrome restores a window, showing itself, and tells nobody.
  W.advance(3.5)
  new.hidden = false
  W.advance(1)
  eq(new.hidden, true, "the second's look hides it")
  W.advance(16)
  eq(W.G.KeepHidden:running(), false, "the look stops once it has settled")
end)

test("a watcher started before Chrome could hear is started again once it has settled", function()
  local W = world()
  local new = S.chrome("lab", { hidden = false })
  W.launch(new)
  -- Accessibility wasn't up yet: the first watcher hears nothing.
  for _, w in ipairs(W.uiWatchers) do
    if w.app == new then w.deaf = true w.on = false end
  end
  W.advance(21)
  eq(W.listening(new), 1, "watched again")
  new.hidden = false
  W.axEvent(new, "AXWindowCreated")
  W.advance(0.5)
  eq(new.hidden, true, "the new watcher hides it")
end)

test("a shared Chrome that quits is forgotten, and a restart of it is watched as new", function()
  local W, main = world()
  W.quit(main)
  eq(W.G.ShownWatchers[main.pid], nil, "its watcher let go")
  W.advance(21)
  local again = S.chrome("main", { hidden = false })
  W.launch(again)
  eq(W.listening(again), 1, "the new one watched")
end)

test("one showing at Hammerspoon's load is hidden at once; my Chrome is never hidden", function()
  local mine = S.chrome("personal", { hidden = false })
  local main = S.chrome("main", { hidden = false })
  local W = S.load({ apps = { mine, main } })
  W.advance(1)
  eq(main.hidden, true, "hidden in the first second")
  W.axEvent(mine, "AXApplicationShown")
  W.advance(60)
  eq(mine.hidden, false, "mine left alone")
  eq(mine.hides, nil, "mine never hidden")
end)

test("opening and closing one through the hs tool (agent-browser-mode)", function()
  local W, main = world()
  eq(W.G.AgentBrowsers.show("main"), true, "shown")
  eq(main.hidden, false, "unhidden")
  W.axEvent(main, "AXApplicationShown")
  W.advance(1)
  eq(main.hidden, false, "stays shown")
  eq(W.G.AgentBrowsers.hide("main"), true, "hidden")
  eq(main.hidden, true, "hidden")
  eq(isOpen(W, "main"), false, "closed")
  eq(W.G.AgentBrowsers.show("absent"), false, "a browser that isn't running")
end)

test("while nothing happens: no look every second, and no question to Chrome but HideTimer's", function()
  local W = world()
  local m = W.mark()
  W.advance(600)
  local r = W.since(m)
  -- HideTimer asks each hidden shared Chrome once every 30 seconds: 2 Chromes, 20 times.
  eq(r.ax, 40, "accessibility questions in 10 minutes")
  eq(W.G.KeepHidden:running(), false, "KeepHidden stopped")
end)

S.done()
