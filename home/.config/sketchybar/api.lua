-- SbarLua as every item here uses it, with two differences (sketchybarrc installs this first):
--   subscribe  adds up. SbarLua keeps one function per item and event, the last one subscribed, so
--              a second subscribe silently replaced the first: a popup row's own hover highlight
--              replaced menus.lua's "the pointer is in the popup", and the moon's and the user
--              switcher's popups closed under the pointer. Here every function runs, in order.
--   set        sends only what changed. Each item's properties are remembered as they were last
--              sent, and a set that changes nothing isn't sent at all. A repeated set isn't free:
--              a label's width "dynamic" goes through SketchyBar's animator again (a row blinks
--              for a frame), and every message wakes the bar. "toggle" and the properties
--              SketchyBar changes by itself are always sent: a slider's knob (dragged) and a
--              popup's drawing (hiding the bar closes every popup).
-- A font goes as one value (SbarLua joins it into "family:style:size"), never in parts.
-- A background's color (or clip) turns it on in SketchyBar, and SbarLua sends a table's keys in no
-- set order, so "drawing = false" sent with a color could come first and lose: it is sent again
-- after, on its own.
local M = {}

local ALWAYS = { ["slider.percentage"] = true, ["popup.drawing"] = true }

-- What in props differs from seen (path -> value), recording it; nil when nothing does.
local function changes(seen, props, prefix)
  local out
  for k, v in pairs(props) do
    local path = prefix and (prefix .. "." .. tostring(k)) or tostring(k)
    local keep
    if type(v) == "table" and k ~= "font" then
      keep = changes(seen, v, path)
    else
      local value = type(v) == "table" and table.concat({ tostring(v.family), tostring(v.style), tostring(v.size) }, ":") or v
      if v == "toggle" or ALWAYS[path] or seen[path] ~= value then
        keep = v
        if v == "toggle" then seen[path] = nil else seen[path] = value end
      end
    end
    if keep ~= nil then
      out = out or {}
      out[k] = keep
    end
  end
  return out
end

-- The backgrounds in props that are off but would be turned on by their color, as props to send
-- after; nil when there are none.
local function offs(props)
  local out
  for k, v in pairs(props) do
    if type(v) == "table" and k ~= "font" then
      local sub
      if k == "background" and v.drawing == false and (v.color ~= nil or v.clip ~= nil) then
        sub = { drawing = false }
      else
        sub = offs(v)
      end
      if sub then
        out = out or {}
        out[k] = sub
      end
    end
  end
  return out
end
M.offs = offs

function M.install(sbar)
  local seen = {}
  local function memo(name)
    seen[name] = seen[name] or {}
    return seen[name]
  end

  local set = sbar.set
  sbar.set = function(name, props)
    local diff = changes(memo(name), props or {})
    if not diff then return end
    local result = set(name, diff)
    local off = offs(diff)
    if off then set(name, off) end
    return result
  end

  local remove = sbar.remove
  sbar.remove = function(name, ...)
    seen[name] = nil
    return remove(name, ...)
  end

  local add = sbar.add
  sbar.add = function(kind, name, ...)
    local item = add(kind, name, ...)
    if type(item) ~= "table" then return item end
    local count = select("#", ...)
    local props = count > 0 and select(count, ...) or nil
    seen[name] = {}
    local item_set, item_subscribe = item.set, item.subscribe
    if type(props) == "table" then
      changes(seen[name], props)
      local off = offs(props)
      if off then item_set(item, off) end
    end

    function item.set(self, p)
      local diff = changes(memo(self.name), p or {})
      if not diff then return end
      local result = item_set(self, diff)
      local off = offs(diff)
      if off then item_set(self, off) end
      return result
    end

    local handlers = {}
    function item.subscribe(self, events, fn)
      for _, event in ipairs(type(events) == "table" and events or { events }) do
        local list = handlers[event]
        if not list then
          list = {}
          handlers[event] = list
          item_subscribe(self, event, function(env)
            for _, f in ipairs(list) do f(env) end
          end)
        end
        list[#list + 1] = fn
      end
      return self
    end
    return item
  end
end

return M
