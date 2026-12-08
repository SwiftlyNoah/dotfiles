-- Writes the fixture home (test/fixtures/home, all invented) into a folder, with every
-- "@+25m@" or "@-2h@" turned into that time from now, as an ISO time with the local offset the way
-- noah-os writes them. Run as `lua fixture.lua <folder> [<now, epoch seconds>]`, or require it.
local F = {}

local here = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"

F.files = { "me/_system/today.json", "me/_system/freshness.json", "studio/latest.json" }

-- Every title, name and place in the fixtures: what private mode must never show.
F.private = {
  "Renew the bike locker lease", "Email the front desk", "Return the library atlas", "Water the fern",
  "Intro to Tidepools", "Signals of the Sea", "Kite club picnic", "Essay on lighthouses", "Harbor Math",
  "Tidepools midterm", "Hall Two", "Room Ten", "North Lawn", "Lantern sync failed twice",
  "Tide feed is 3 days stale", "wren", "juniper", "tidecalc", "kiteview",
}

local function iso(t)
  local z = os.date("%z", t)
  return os.date("%Y-%m-%dT%H:%M:%S", t) .. z:sub(1, 3) .. ":" .. z:sub(4)
end

function F.write(dest, now)
  for _, rel in ipairs(F.files) do
    local src = assert(io.open(here .. "fixtures/home/" .. rel))
    local text = src:read("a"):gsub("@([+-]%d+)([mh])@", function(n, unit)
      return iso(now + tonumber(n) * (unit == "h" and 3600 or 60))
    end)
    src:close()
    local path = dest .. "/" .. rel
    assert(os.execute("mkdir -p '" .. path:match("^(.*)/") .. "'"))
    local out = assert(io.open(path, "w"))
    out:write(text)
    out:close()
  end
end

if arg and arg[0] and arg[0]:match("fixture%.lua$") then
  F.write(assert(arg[1], "usage: lua fixture.lua <folder> [<now>]"), tonumber(arg[2]) or os.time())
end

return F
