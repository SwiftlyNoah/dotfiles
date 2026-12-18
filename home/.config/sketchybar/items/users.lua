-- The user switcher: Control Center's user menu, in Lilac Moon. A small person on the bar; hover for
-- this Mac's people, each with their account picture, this account checked and the others marked
-- when they're signed in; a click on one switches to them (Fast User Switching, every session kept
-- running): Hammerspoon presses their name in Control Center's own user menu (BarUsers.switch in
-- home/.hammerspoon/init.lua), so macOS shows their login, not this account's; the login window
-- and the Users & Groups settings below. Noah's Mac lists the people (apps/noahs-mac, Users.swift):
-- the rows arrive as `noah_users` (users.json, in the moon's row format, the pictures as round
-- PNGs in the bar's cache), drawn at once from the last list as the bar starts and refreshed in the
-- background (noahsmac://users) at most every half minute as it opens; every other row's link goes
-- back to Noah's Mac. No password passes through here: macOS asks, as it always does.
-- Other people stay off a shared screen: private mode numbers them and leaves their pictures out.
local L = require("lilac")
local U = require("util")
local M = require("menus")
local P = require("items.privacy")

local FILE = U.home .. "/Library/Application Support/Noah's Mac/users.json"
local ROWS = 10
-- A picture's size in points. SketchyBar draws any image 32 pt tall at scale 1, whatever its
-- pixels (Noah's Mac draws them at 36, twice this, for Retina); centered on the glyphs' column.
local PICTURE = 18
local PICTURE_IMAGE = { drawing = true, scale = PICTURE / 32, padding_left = 10 }
local G = { person = "\u{F0004}", check = "\u{F012C}", login = "\u{F0342}", settings = "\u{F0493}" }

sbar.add("event", "noah_users")

local users = sbar.add("item", "users", L.pill_item({
  position = "right",
  icon = { string = G.person, color = L.c("iris"), padding_right = L.inset },
  label = { drawing = false },
  popup = { align = "right", height = L.row.cell },
}))

local rows, slots, hovered = nil, {}, nil

local function clickable(r) return r and r.kind == "item" and r.enabled ~= false and r.link ~= nil end

-- The rows' props, every one as wide as the widest (L.fit), so the highlight spans the popup.
local function render()
  local list = rows or { { kind = "info", text = "Asking Noah's Mac…" } }
  local person, shown = 0, {}
  for i = 1, ROWS do
    local r = list[i]
    if r then
      local opts = {
        drawing = true,
        icon = { drawing = true, string = "", color = L.c("muted"), background = { drawing = false },
                 width = 30, padding_left = L.row.inset - L.join, padding_right = 0 },
        label = { string = r.text, font = L.fonts.row, color = L.c("text"), padding_left = L.join },
        -- Drawn always, clear but under the pointer: it holds the row's height (L.clear).
        background = { drawing = true, height = L.row.height, corner_radius = L.row.corner_radius,
                       color = i == hovered and clickable(r) and L.highlight_color or L.clear },
      }
      if r.kind == "section" then
        opts.background.height = 28
        opts.icon.drawing = false
        opts.label.font, opts.label.color, opts.label.padding_left = L.fonts.head, L.c("subtle"), L.row.inset - L.join
      elseif r.kind == "info" then
        opts.label.color = L.c("subtle")
        opts.background.height = 22
      elseif r.kind == "separator" then
        opts.divider = true
      else
        local someone = r.checked or (r.link or ""):match("switch%-user") ~= nil
        if someone then person = person + 1 end
        local text = someone and P.text(r.text, r.checked and "This account" or ("Account " .. person)) or r.text
        -- "This account · this account" says it twice: while private the name already says it.
        if r.subtitle and not (r.checked and P.private()) then text = text .. L.sep .. r.subtitle end
        opts.label.string = text
        -- The account's picture in place of the glyph; others' only while nothing is shared.
        if someone and r.image and (r.checked or not P.private()) then
          opts.icon.string = ""
          local image = { string = r.image }
          for k, v in pairs(PICTURE_IMAGE) do image[k] = v end
          opts.icon.background = { drawing = true, color = 0x00000000, image = image }
          -- This account keeps its check, after its name, as a checked scene does in the moon's menu.
          if r.checked then opts.label.string, opts.label.color = text .. "  " .. G.check, L.c("bright") end
        elseif r.checked then
          opts.icon.string, opts.icon.color, opts.label.color = G.check, L.c("foam"), L.c("bright")
        elseif someone then
          opts.icon.string = G.person
          opts.icon.color = r.subtitle and L.c("foam") or L.c("muted")
        else
          opts.icon.string = (r.link or ""):match("login%-window") and G.login or G.settings
          opts.label.color = L.c("subtle")
        end
      end
      shown[i] = opts
    end
  end
  local fitted = {}
  for i = 1, ROWS do
    if shown[i] then fitted[#fitted + 1] = shown[i] end
  end
  L.fit(fitted)
  for i = 1, ROWS do slots[i]:set(shown[i] or { drawing = false }) end
end

-- Takes slot i's hover highlight off, whatever row it shows now: the row under the pointer can
-- change (a new list arrives) and stop being one that highlights. A separator's background is
-- its line, so it keeps it.
local function unhover(i)
  local r = (rows or {})[i]
  if not (r and r.kind == "separator") then slots[i]:set({ background = { color = L.clear } }) end
end

local function load()
  U.read_rows(FILE, function(list)
    if list then rows = list end
    render()
  end)
end

for i = 1, ROWS do
  local slot = sbar.add("item", "users.row." .. i, {
    position = "popup." .. users.name,
    drawing = false,
    icon = { width = 30, padding_left = L.row.inset - L.join, padding_right = 0, font = L.text(13.0) },
    label = { padding_right = 0 },
  })
  slot:subscribe("mouse.clicked", function()
    local r = rows and rows[i]
    if not clickable(r) then return end
    if r.link:match("^noahsmac://switch%-user") then
      -- Straight to them through Control Center; without Hammerspoon, Noah's Mac's login window.
      sbar.exec(U.hs(string.format("BarUsers.switch(%q)", r.text)) .. " || " .. U.open(r.link))
    else
      sbar.exec(U.open(r.link))
    end
    M.close()
  end)
  slot:subscribe("mouse.entered", function()
    L.in_popup()
    -- One row lit at a time, even when the last row's exit was skipped.
    if hovered and hovered ~= i then unhover(hovered) end
    hovered = i
    if clickable(rows and rows[i]) then slot:set({ background = { color = L.highlight_color } }) end
  end)
  slot:subscribe("mouse.exited", function()
    if hovered == i then hovered = nil end
    unhover(i)
  end)
  slots[i] = slot
end

-- A popup can close under the pointer with no mouse.exited, so closing takes the highlight off.
local asked
local lit = L.interactive(users, { users })
U.hover(users, { users }, {
  pin = true,
  -- The list shows at once; Noah's Mac checks it again in the background, at most every 30 s.
  on_open = function()
    lit.open(true)
    if asked and os.time() - asked < 30 then return end
    asked = os.time()
    sbar.exec(U.open("noahsmac://users"))
  end,
  on_close = function()
    lit.open(false)
    if hovered then unhover(hovered) end
    hovered = nil
  end,
})
users:subscribe("noah_users", load)
P.watch(render)
load()
