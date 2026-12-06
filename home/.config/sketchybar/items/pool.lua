-- The Claude pool: the account this Mac's sessions are on and how much of its 5-hour window is
-- spent, in the status line's colors (foam, then gold, then rose as it fills). Its name shows,
-- in gold, only once the sessions have moved to a teammate's. Sessions waiting at a dialog show
-- as a gold count. A click opens the Noah's Pool app (and closes this popup); hover for
-- every lane's room.
--
-- Noah's Pool sends `noah_pool` whenever a value changes (claude-pool docs/menubar.md, "A bar in
-- place of the menu bar"): ACCOUNT, PCT, MOVED, STATE, SESSIONS, NEEDS, RESETS. Until an app
-- with that hook is installed (or if it stops), the pill reads `claude-pool room --json` itself.
local L = require("lilac")
local U = require("util")

local POOL = U.quote(U.home .. "/.local/bin/claude-pool")
local QUERY = [[
  ["S", .account, .pct, (.room // 0), (.resets // 0)],
  (.lanes[]? | ["L", .account, .pct, (.room // 0), (if .usable then "1" else "0" end), (.resets // 0)])
  | @tsv
]]

sbar.add("event", "noah_pool")

local pool = sbar.add("item", "pool", {
  position = "right",
  update_freq = 60,
  updates = true,
  icon = { string = L.glyph.star, color = L.c("foam"), padding_left = 12, padding_right = 5 },
  label = { string = "…", font = L.text(12.5, "Medium"), padding_right = 12 },
  background = L.pill,
  padding_left = L.gap,
  padding_right = L.gap,
  popup = { align = "right" },
})

local ROWS = 9
local rows = {}
for i = 1, ROWS do
  rows[i] = sbar.add("item", "pool.row." .. i, {
    position = "popup." .. pool.name,
    drawing = false,
    icon = { font = L.text(12.0, "Medium"), color = L.c("text"), width = 110, padding_left = 14 },
    label = { font = L.text(12.0, "Regular"), color = L.c("subtle"), padding_right = 14 },
    background = { height = 22 },
  })
end

local function fill(pct)
  if pct >= 85 then return "rose" elseif pct >= 60 then return "gold" end
  return "foam"
end

-- What the pill says, from either source.
local function show(s)
  if not s.pct then
    pool:set({ drawing = true, icon = { color = L.c("muted") }, label = { string = "?", color = L.c("muted") } })
    return
  end
  local text = (s.moved and (s.account .. " ") or "") .. s.pct .. "%"
  local color = s.moved and L.c("gold") or L.c("text")
  if s.state == "switching" then text, color = "moving…", L.c("gold") end
  if s.state == "full" and s.resets then text = "full · back " .. U.clock(s.resets) end
  if (s.needs or 0) > 0 then text = text .. "  " .. s.needs .. " waiting" end
  pool:set({
    drawing = true,
    icon = { color = L.c(s.state == "full" and "rose" or fill(s.pct)) },
    label = { string = text, color = (s.needs or 0) > 0 and L.c("gold") or color },
  })
end

local last_event = 0

pool:subscribe("noah_pool", function(env)
  last_event = os.time()
  show({
    account = env.ACCOUNT,
    pct = tonumber(env.PCT),
    moved = env.MOVED == "1",
    state = env.STATE,
    needs = tonumber(env.NEEDS) or 0,
    resets = tonumber(env.RESETS),
  })
end)

-- The backstop: only while no event has come for three minutes.
pool:subscribe({ "routine", "forced", "system_woke" }, function()
  if os.time() - last_event < 180 then return end
  sbar.exec(POOL .. " room --json 2>/dev/null | jq -r " .. U.quote(QUERY), function(out)
    for _, f in ipairs(U.rows(out)) do
      if f[1] == "S" then
        show({ account = f[2], pct = tonumber(f[3]), moved = f[2] ~= "login" })
        return
      end
    end
  end)
end)

-- The hover: every lane's room, read when it opens.
local function lanes()
  sbar.exec(POOL .. " room --json 2>/dev/null | jq -r " .. U.quote(QUERY), function(out)
    local list, me = {}, nil
    for _, f in ipairs(U.rows(out)) do
      if f[1] == "S" then
        me = { account = f[2], pct = tonumber(f[3]) or 0 }
      elseif f[1] == "L" then
        list[#list + 1] = { account = f[2], pct = tonumber(f[3]) or 0, usable = f[5] == "1",
                            resets = tonumber(f[6]) or 0 }
      end
    end
    if not me then return end
    table.sort(list, function(a, b) return a.pct < b.pct end)
    rows[1]:set({ drawing = true, icon = { string = me.account == "login" and "mine" or me.account },
                  label = { string = me.pct .. "% of the 5-hour window" } })
    for i = 2, ROWS do
      local l = list[i - 1]
      rows[i]:set(l and {
        drawing = true,
        icon = { string = l.account, color = l.usable and L.c("text") or L.c("muted") },
        label = { string = l.usable and (l.pct .. "%") or ("full, back at " .. U.clock(l.resets)) },
      } or { drawing = false })
    end
  end)
end

-- A click opens the Noah's Pool app (noahspool://open) and closes this popup, which stays
-- closed until the pointer leaves, so the two never show at once.
local clicked = false
pool:subscribe("mouse.clicked", function()
  clicked = true
  pool:set({ popup = { drawing = false } })
  sbar.exec(U.cmd("open 'noahspool://open'"))
end)
pool:subscribe("mouse.entered", function()
  if clicked then return end
  lanes()
  pool:set({ popup = { drawing = true } })
end)
pool:subscribe({ "mouse.exited", "mouse.exited.global" }, function()
  clicked = false
  pool:set({ popup = { drawing = false } })
end)

-- Ask Noah's Pool for its state now; an older app ignores this and the backstop answers.
sbar.exec(U.cmd("open -g 'noahspool://pool' 2>/dev/null"))
