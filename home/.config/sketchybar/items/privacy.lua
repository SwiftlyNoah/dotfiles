-- Private mode: while the screen is shared, recorded or mirrored (a projector), or after ⌃⌥H,
-- the pills that show my life (the now line, concerns) collapse to counts and times. Hammerspoon
-- watches for those and sends `noah_privacy` with ON=1 or ON=0 and WHY. Until it has said
-- anything the bar stays private: it fails closed.
local L = require("lilac")

local P = { on = true, why = "waiting for Hammerspoon", listeners = {} }

function P.private() return P.on end

-- fn(on) runs now and on every change.
function P.watch(fn)
  P.listeners[#P.listeners + 1] = fn
  fn(P.on)
end

sbar.add("event", "noah_privacy")

local badge = sbar.add("item", "privacy", {
  position = "left",
  drawing = true,
  icon = { string = L.glyph.hidden, color = L.c("muted"), padding_left = 8, padding_right = 8 },
  label = { drawing = false },
  background = { drawing = false },
})

local function set(on, why)
  P.on, P.why = on, why or ""
  badge:set({ drawing = on })
  for _, fn in ipairs(P.listeners) do fn(on) end
end

badge:subscribe("noah_privacy", function(env)
  set(env.ON == "1", env.WHY)
end)

-- Ask Hammerspoon for the state now (it also sends it whenever it changes).
sbar.exec("/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs -q -c 'BarPrivacy.push(true)' 2>/dev/null")

set(true, P.why)
package.loaded["items.privacy"] = P
return P
