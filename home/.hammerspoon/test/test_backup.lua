-- Time Machine's progress in the menu bar and the bar (BackupItem in init.lua): tmutil is asked
-- every 15 seconds only while a backup runs; the rest of the time notifyutil waits for backupd's
-- progress notification, and a look every 10 minutes is the backstop.
local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
package.path = here .. "?.lua;" .. package.path
local S = require("stub")
local test, eq = S.test, S.eq

-- What tmutil status -X says, read into a table.
local IDLE = { Running = false }
local function running(fields)
  local status = { Running = true, BackupPhase = "Copying", DestinationMountPoint = "/Volumes/Backup Disk",
    Progress = { Percent = 0.17, TimeRemaining = 4 * 3600 + 42 * 60, bytes = 12e9, totalBytes = 300e9 } }
  for k, v in pairs(fields or {}) do status[k] = v end
  return status
end
local function waiters(W) return W.running("notifyutil") end
local function tmutils(W) return W.started.tmutil or 0 end
local function backupTriggers(W, from)
  local out = {}
  for i = (from or 0) + 1, #W.tasks do
    local t = W.tasks[i]
    if t.name == "sketchybar" and t.args[2] == "noah_backup" then out[#out + 1] = t.args[3] end
  end
  return out
end
-- backupd posts its first progress note: the waiter hears it and exits.
local function progress(W)
  local w = waiters(W)
  assert(#w == 1, "one waiter, found " .. #w)
  w[1]:finish(0, "com.apple.backupd.progress\n")
  W.settle()
end

test("with no backup running, nothing polls: one waiter for backupd's progress note", function()
  local W = S.load()
  eq(tmutils(W), 1, "asked once at load")
  local w = waiters(W)
  eq(#w, 1, "one waiter")
  eq(w[1].path, "/usr/bin/notifyutil", "notifyutil")
  eq(table.concat(w[1].args, " "), "-1 com.apple.backupd.progress", "waits for one progress note")
  eq(W.menubar.shown, false, "no menu bar item")
  local m = W.mark()
  W.advance(3600)
  eq(W.since(m).tasks.tmutil, 6, "tmutil every 10 minutes, as a backstop")
  eq(W.started.notifyutil, 1, "the same waiter all hour")
end)

test("a backup that starts shows at once, and is looked at every 15 seconds while it runs", function()
  local W = S.load()
  W.advance(100)
  W.backup = running()
  local from = #W.tasks
  progress(W)
  eq(W.menubar.shown, true, "in the menu bar")
  eq(W.menubar.title, "Backup 17% · 4h 42m left", "its title")
  eq(table.concat(backupTriggers(W, from), " | "), "TITLE=Backup 17% · 4h 42m left", "and in the bar")
  eq(#waiters(W), 0, "no waiter while it runs")
  local m = W.mark()
  W.backup = running({ Progress = { Percent = 0.5, TimeRemaining = 600 } })
  W.advance(60)
  eq(W.since(m).tasks.tmutil, 4, "tmutil every 15 seconds")
  eq(W.menubar.title, "Backup 50% · 10m left", "the title follows")
end)

test("a backup that ends is gone within 15 seconds, and the wait starts again", function()
  local W = S.load()
  W.backup = running()
  progress(W)
  W.advance(30)
  W.backup = IDLE
  local from = #W.tasks
  W.advance(15)
  eq(W.menubar.shown, false, "gone from the menu bar")
  eq(table.concat(backupTriggers(W, from), " | "), "TITLE=", "and from the bar")
  eq(#waiters(W), 1, "waiting again")
  local m = W.mark()
  W.advance(300)
  eq(W.since(m).tasks.tmutil, nil, "no tmutil while it waits")
end)

test("progress notes with no backup running ask tmutil at most every 15 seconds", function()
  local W = S.load()
  local m = W.mark()
  -- backupd posting twice a second while tmutil says nothing runs.
  for _ = 1, 120 do
    if #waiters(W) == 1 then progress(W) end
    W.advance(0.5)
  end
  eq(W.since(m).tasks.tmutil, 4, "four times in the minute")
  eq(W.menubar.shown, false, "nothing shown")
end)

test("a progress note Hammerspoon can't hear (a renamed notification) still shows within 10 minutes", function()
  local W = S.load()
  W.advance(30)
  W.backup = running()
  W.advance(570)
  eq(W.menubar.shown, true, "the backstop found it")
  local m = W.mark()
  W.advance(60)
  eq(W.since(m).tasks.tmutil, 4, "then every 15 seconds")
end)

test("a backup running when Hammerspoon loads shows at once", function()
  local W = S.load({ backup = running({ BackupPhase = "ThinningPreBackup", Progress = {} }) })
  eq(W.menubar.shown, true, "shown")
  eq(W.menubar.title, "Backup", "no percent or time yet")
  eq(W.menubar.menu[1].title, "Time Machine: Thinning Pre Backup", "the phase, in words")
  eq(#waiters(W), 0, "no waiter")
end)

test("the menu: phase, how much is copied, where to, and Time Machine's settings", function()
  local W = S.load({ backup = running() })
  local titles = {}
  for _, item in ipairs(W.menubar.menu) do titles[#titles + 1] = item.title end
  eq(table.concat(titles, " | "),
    "Time Machine: Copying | 12 GB of 300 GB copied | To /Volumes/Backup Disk | - | Time Machine Settings…", "the menu")
end)

S.done()
