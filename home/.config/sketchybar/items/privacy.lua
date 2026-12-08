-- Private mode: while the screen is shared, recorded or mirrored (a projector), or after ⌃⌥H,
-- the pills that show my life collapse to counts and times. Hammerspoon watches for those and
-- sends `noah_privacy` with ON=1 or ON=0 and WHY. Until it has said anything the bar stays
-- private: it fails closed, and it keeps asking until Hammerspoon answers.
local U = require("util")

local P = { on = true, why = "waiting for Hammerspoon", heard = false, listeners = {} }

function P.private() return P.on end

-- What an item shows: real, or while private the fallback (nothing without one).
function P.text(real, fallback)
  if P.on then return fallback or "" end
  return real
end

-- fn(on) runs now and on every change.
function P.watch(fn)
  P.listeners[#P.listeners + 1] = fn
  fn(P.on)
end

sbar.add("event", "noah_privacy")

-- An invisible item, only to hear the event; the now pill shows private mode (items/now.lua).
local listener = sbar.add("item", "privacy", { drawing = false, updates = true })
listener:subscribe("noah_privacy", function(env)
  P.on, P.why, P.heard = env.ON ~= "0", env.WHY or "", true
  for _, fn in ipairs(P.listeners) do fn(P.on) end
end)

-- Ask Hammerspoon for the state (it also sends it whenever it changes).
U.until_heard(U.hs("BarPrivacy.push(true)"), function() return P.heard end)

return P
