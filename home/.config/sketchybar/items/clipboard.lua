-- Clipboard: Maccy's history, in Lilac Moon. A clipboard on the bar; hover for the last few copies
-- (a line of each text, images, links and files marked, how long ago); click one to copy it again,
-- ⌥-click to copy and paste it into the app in front, as Maccy's own list does. The last row opens
-- Maccy's full list (⌃⌘V) to search everything.
--
-- Maccy keeps its history in SQLite inside its sandbox container, which macOS shields from other
-- apps: SketchyBar is refused, Hammerspoon (with Full Disk Access) may read it. So Hammerspoon
-- reads it, read-only, as the popup is about to open (about 30 ms): Maccy's own one-line title
-- of each copy, never its contents, and nothing at all of the text while private (⌃⌥H, a shared
-- screen), when the rows say only what kind each copy is. A click has Hammerspoon put that copy's
-- stored contents, every type Maccy kept, back on the pasteboard (Maccy then moves it to the top,
-- as when it's chosen in Maccy), and press ⌘V for a paste. Nothing of a copy is ever written to a
-- file or a log; the titles live only in this process's memory and the popup's labels, and are
-- dropped as private mode comes on. Nothing runs while the popup stays shut.
-- Maccy's own menu bar icon is hidden (home.nix, menubar-hidden).
local L = require("lilac")
local U = require("util")
local M = require("menus")
local P = require("items.privacy")

local C = {}

local G = {
  clipboard = "\u{F0A38}", -- clipboard-text-outline
  text = "\u{F09A8}",
  image = "\u{F0976}",
  link = "\u{F0337}",
  file = "\u{F0214}",
  gone = "\u{F0976}",
  pin = "\u{F0403}",
  search = "\u{F0349}",
  hidden = L.glyph.hidden,
}
C.glyph = G

local ITEMS = 10 -- copies listed
local ROWS = ITEMS + 4 -- and a note, a divider, Maccy's list, the hint
local CHARS = 34 -- a preview's characters; the age follows in a column of its own
-- The rows are one width (L.fit), at least this: a full line of preview and its age, so the
-- popup keeps its size whatever the copies are.
local WIDTH = 352

local STORE = U.home .. "/Library/Containers/org.p0deje.Maccy/Data/Library/Application Support/Maccy/Storage.sqlite"
C.STORE = STORE
local EPOCH = 978307200 -- Core Data's 2001-01-01, in Unix seconds

-- MARK: Reading

-- The query Hammerspoon runs: per copy its id, when it was last copied (Unix), pinned, every
-- type it lists, the types it still holds contents for, and (only when titles is true) Maccy's
-- title, its first 160 characters with tabs and line breaks as spaces.
function C.read_lua(titles, limit)
  local title = titles
    and "replace(replace(replace(substr(coalesce(i.ZTITLE, ''), 1, 160), char(9), ' '), char(10), ' '), char(13), ' ')"
    or "''"
  local sql = "select i.Z_PK, i.ZLASTCOPIEDAT, coalesce(i.ZPIN, ''), "
    .. "coalesce(group_concat(c.ZTYPE, ' '), ''), "
    .. "coalesce(group_concat(case when length(c.ZVALUE) > 0 then c.ZTYPE end, ' '), ''), " .. title .. " "
    .. "from ZHISTORYITEM i left join ZHISTORYITEMCONTENT c on c.ZITEM = i.Z_PK "
    .. "group by i.Z_PK order by i.ZLASTCOPIEDAT desc limit " .. math.floor(limit)
  return string.format([[
local db = hs.sqlite3.open(%q, hs.sqlite3.OPEN_READONLY)
if not db then return "X" end
db:busy_timeout(200)
local out = {}
for id, at, pin, kinds, kept, title in db:urows(%q) do
  out[#out + 1] = table.concat({ id, math.floor((at or 0) + %d), pin ~= "" and 1 or 0, kinds, kept, title }, "\t")
end
db:close()
return #out == 0 and "none" or table.concat(out, "\n")]], STORE, sql, EPOCH)
end

-- Puts copy `id` back on the pasteboard, every type it holds, and with paste presses ⌘V after.
function C.copy_lua(id, paste)
  return string.format([[
local db = hs.sqlite3.open(%q, hs.sqlite3.OPEN_READONLY)
if not db then return "X" end
db:busy_timeout(200)
local data, n = {}, 0
for kind, value in db:urows("select ZTYPE, ZVALUE from ZHISTORYITEMCONTENT where ZITEM = %d") do
  if value and #value > 0 and kind ~= "com.apple.is-remote-clipboard" then data[kind], n = value, n + 1 end
end
db:close()
if n == 0 then return "empty" end
if not hs.pasteboard.writeAllData(data) then return "X" end
%s
return "ok"]], STORE, math.floor(id),
    paste and 'hs.timer.doAfter(0.08, function() hs.eventtap.keyStroke({ "cmd" }, "v", 0) end)' or "")
end

-- Hammerspoon's CLI, its input closed: with an open one it waits to read more from it.
local function hs(lua) return U.hs(lua) .. " </dev/null" end

local IMAGE = { ["public.png"] = true, ["public.tiff"] = true, ["public.jpeg"] = true, ["public.heic"] = true }

local function words(s)
  local set = {}
  for w in tostring(s or ""):gmatch("%S+") do set[w] = true end
  return set
end

-- What a copy is, from its types and title: text, link, file, image, or gone (an image Maccy
-- listed but didn't keep, so there's nothing to copy back).
function C.kind(kinds, kept, title)
  local all, held = words(kinds), words(kept)
  local text = held["public.utf8-plain-text"] or held["public.utf16-external-plain-text"] or held["public.text"]
  if held["public.file-url"] then return "file" end
  local image = false
  for t in pairs(held) do if IMAGE[t] then image = true end end
  if image and not text then return "image" end
  if not next(held) and next(all) then return "gone" end
  if held["public.url"] or (title or ""):match("^%s*https?://%S+%s*$") then return "link" end
  return "text"
end

-- Hammerspoon's answer as a list of { id, at, pinned, kind, title }; nil and why when it has none.
function C.parse(out)
  out = tostring(out or "")
  if out:match("^none") then return {} end
  if out == "" or out:match("^X") then return nil, "unread" end
  local list = {}
  for line in out:gmatch("[^\n]+") do
    local id, at, pin, kinds, kept, title = line:match("^(%d+)\t(%-?%d+)\t([01])\t([^\t]*)\t([^\t]*)\t?(.*)$")
    if id then
      title = (title or ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
      list[#list + 1] = { id = tonumber(id), at = tonumber(at), pinned = pin == "1",
                          kind = C.kind(kinds, kept, title), title = title }
    end
  end
  if #list == 0 then return nil, "unread" end
  return list
end

local NAMES = { text = "Text", link = "Link", file = "File", image = "Image", gone = "Image, not kept" }

-- A row's text: the preview cut to CHARS and padded, then how long ago (or, while private, the
-- kind alone and how long ago).
function C.line(entry, private, now)
  local name = NAMES[entry.kind]
  local text
  if private or entry.title == "" then
    text = name
  elseif entry.kind == "file" then
    text = entry.title:match("([^/]+)/?$") or entry.title
  else
    text = entry.title
  end
  text = U.cut(text, CHARS)
  local pad = CHARS + 1 - (utf8.len(text) or #text)
  local age = U.ago((now or os.time()) - (entry.at or 0))
  return text .. string.rep(" ", math.max(1, pad)) .. string.format("%4s", age)
end

-- MARK: Drawing

local clip = sbar.add("item", "clipboard", L.pill_item({
  position = "right",
  icon = { string = G.clipboard, color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "right", height = L.row.cell },
}))

-- The last read: entries (nil until read), why it failed, and when.
local state = { entries = nil, why = nil, at = nil, reading = false, private_read = nil }
C.state = state
local slots, list, clears, under = {}, {}, {}, {}
local function acts(r) return r ~= nil and (r.id ~= nil or r.maccy == true) end

local function rows()
  local out = {}
  local function add(r) out[#out + 1] = r end
  local private = P.private()
  if state.entries == nil then
    add({ kind = "note", text = state.why == "unread" and "Hammerspoon can't read Maccy's history" or "Reading Maccy…" })
  elseif #state.entries == 0 then
    add({ kind = "note", text = "Nothing copied yet" })
  else
    for i = 1, math.min(ITEMS, #state.entries) do
      local e = state.entries[i]
      add({ icon = e.pinned and G.pin or G[e.kind], text = C.line(e, private), id = e.kind ~= "gone" and e.id or nil,
            quiet = e.kind == "gone" })
    end
    if private then add({ kind = "note", icon = G.hidden, text = "Previews hidden while private" }) end
  end
  add({ kind = "divider" })
  add({ icon = G.search, text = "Search all in Maccy  ⌃⌘V", maccy = true })
  add({ kind = "note", text = "Click copies" .. L.sep .. "⌥-click pastes" })
  return out
end

local function render()
  list = rows()
  local props = {}
  for i = 1, ROWS do
    local r = list[i]
    if r and r.kind == "divider" then
      props[i] = { drawing = true, divider = true }
    elseif r then
      local p = L.row_props(r.kind == "note" and "note" or "row")
      p.drawing = true
      p.icon.string = r.icon or ""
      -- SketchyBar counts an icon's padding inside its width: the column starts after the inset.
      p.icon.width = L.row.inset + L.row.icon
      p.icon.drawing = true
      p.icon.color = L.c(acts(r) and "iris" or "muted")
      p.label.string = r.text
      if r.quiet or r.kind == "note" then p.label.color = L.c("muted") end
      -- A row that acts keeps the highlight L.hover_row gave it; any other has none.
      -- Lit only under the pointer (a slot that was a divider has its line's background on).
      p.background.color = (acts(r) and under[i] == true) and L.highlight_color or L.clear
      props[i] = p
    end
  end
  local shown = {}
  for i = 1, ROWS do if props[i] then shown[#shown + 1] = props[i] end end
  L.fit(shown, WIDTH)
  for i = 1, ROWS do slots[i]:set(props[i] or { drawing = false }) end
end
C.render = render

local function read()
  if state.reading then return end
  state.reading = true
  local private = P.private()
  sbar.exec(hs(C.read_lua(not private, ITEMS)), function(out)
    state.reading = false
    local entries, why = C.parse(out)
    -- Private mode came on while it read: what came back may hold titles, so it's dropped.
    if not private and P.private() then
      for _, e in ipairs(entries or {}) do e.title = "" end
    end
    state.entries, state.why, state.at = entries, why, os.time()
    render()
  end)
end
C.read = read

for i = 1, ROWS do
  local slot = sbar.add("item", "clipboard.row." .. i, {
    position = "popup." .. clip.name,
    drawing = false,
  })
  slot:subscribe("mouse.clicked", function(env)
    local r = list[i]
    if not r then return end
    if r.maccy then
      M.close()
      sbar.exec(hs('hs.eventtap.keyStroke({ "ctrl", "cmd" }, "v", 0)'))
    elseif r.id then
      M.close()
      sbar.exec(hs(C.copy_lua(r.id, env.MODIFIER == "alt")))
    end
  end)
  slot:subscribe("mouse.entered", function() under[i] = true end)
  slot:subscribe("mouse.exited", function() under[i] = nil end)
  clears[i] = L.hover_row(slot, function() return acts(list[i]) end)
  slots[i] = slot
end

-- The read starts as the pointer lands on the pill, before the hover intent opens the popup, so
-- the rows are mostly in by the time it shows; opening reads again only if that's old.
clip:subscribe("mouse.entered", function()
  if not M.is_open(clip.name) then read() end
end)
local lit = L.interactive(clip, { clip })
U.hover(clip, { clip }, {
  pin = true,
  on_open = function()
    lit.open(true)
    render()
    if not state.at or os.time() - state.at > 1 then read() end
  end,
  on_close = function()
    lit.open(false)
    for _, clear in ipairs(clears) do clear() end
    under = {}
  end,
})

-- Private mode on: the titles go from memory as well as from the rows. Off again: one read for
-- them, so the next hover opens on the list as it will stay, with no row changing under the pointer.
local was
P.watch(function(on)
  if on then
    for _, e in ipairs(state.entries or {}) do e.title = "" end
  end
  render()
  if was ~= nil and was ~= on and not on then read() end
  was = on
end)

-- One read as the bar starts, so even the first hover opens on the list, not on "Reading…" and
-- a popup that grows as the rows come in.
read()

return C
