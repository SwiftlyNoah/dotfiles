-- app-menus.lua's tests, under plain Lua 5.4 (`lua home/.hammerspoon/app-menus.test.lua`; the
-- flake's lint check runs it): how menu items, as the Accessibility API lists them, become the rows
-- the bar draws. The items here are Finder's and WezTerm's, as read on macOS 27.
local here = arg[0]:match("^(.*)/") or "."
local M = dofile(here .. "/app-menus.lua")

local failed, passed = 0, 0
local function test(name, body)
  local ok, err = pcall(body)
  if ok then
    passed = passed + 1
    print("ok    " .. name)
  else
    failed = failed + 1
    print("FAIL  " .. name .. "\n  " .. tostring(err))
  end
end

local function same(a, b, what)
  local function show(t) return type(t) == "table" and "{" .. table.concat(t, ", ") .. "}" or tostring(t) end
  if show(a) ~= show(b) then error((what or "") .. ": got " .. show(a) .. ", wanted " .. show(b), 2) end
end

-- Items as { title, char, mods, extra fields }.
local function items(list)
  local out = {}
  for i, it in ipairs(list) do
    out[i] = { title = it[1], char = it[2], mods = it[3] or 0, enabled = it.enabled ~= false, mark = it.mark,
      glyph = it.glyph, submenu = it.submenu, path = "4." .. i }
  end
  return out
end

local function texts(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.kind == "separator" and "--" or r.text end
  return out
end

test("shortcuts read as a menu shows them, modifiers in macOS's order", function()
  same(M.shortcut("C", 0), "⌘C")
  same(M.shortcut("Z", 1), "⇧⌘Z")
  same(M.shortcut("F", 5), "⌃⇧⌘F")
  same(M.shortcut("U", 13), "⌃⇧U", "no command key")
  same(M.shortcut("D", 24), " D", "the globe key, no command key")
  same(M.shortcut("🌐", 8), " ", "the globe key alone, named by the app (Emoji & Symbols)")
  same(M.shortcut(" ", 13, 9), "⌃⇧Space", "a glyph wins over the character")
  same(M.shortcut(nil, 0, 23), "⌘⌫")
  same(M.shortcut("e", 2), "⌥⌘E", "letters in capitals")
  same(M.shortcut(nil, 0), "", "none")
  same(M.shortcut("", 8), "", "none, no command key")
end)

test("alternates, which show only while ⌥ is held, are left out", function()
  local rows = M.rows(items({
    { "Copy", "C", 0 }, { "Copy “Desktop” as Pathname", "C", 2 }, { "Copy as Link", "C", 6 },
    { "Paste", "V", 0 }, { "Move Item Here", "V", 2 }, { "Paste Item Exactly", "V", 3 },
    { "Select All", "A", 0 }, { "Deselect All", "A", 2 },
  }))
  same(texts(rows), { "Copy", "Paste", "Select All" })
end)

test("items without a key: ⌥ makes an alternate, another plain item stays", function()
  local rows = M.rows(items({
    { "Sort By", nil, 8, submenu = {} }, { "Clean Up", nil, 8 }, { "Clean Up Selection", nil, 10 },
    { "Clean Up By", nil, 0, submenu = {} },
  }))
  same(texts(rows), { "Sort By", "Clean Up", "Clean Up By" })
end)

test("items of their own stay: ⇧ or ⌃ on the same key is another command", function()
  local rows = M.rows(items({
    { "New Finder Window", "N", 0 }, { "New Folder", "N", 1 }, { "New Folder with Selection", "N", 4 },
  }))
  same(texts(rows), { "New Finder Window", "New Folder", "New Folder with Selection" })
end)

test("the same title again is a hidden twin (Finder's three Ejects)", function()
  same(texts(M.rows(items({ { "Eject", "E", 0 }, { "Eject", "E", 4 }, { "Eject", "E", 2 }, { "Print", "P", 0 } }))),
    { "Eject", "Print" })
end)

test("separators: never at either end, never two in a row", function()
  local rows = M.rows(items({ { "" }, { "Undo", "Z" }, { "" }, { "" }, { "Cut", "X" }, { "" } }))
  same(texts(rows), { "Undo", "--", "Cut" })
end)

test("a row: kind, check marks, disabled, its path and group, and no shortcut on a submenu", function()
  local rows = M.rows(items({
    { "as List", "2", 0, mark = "✓", enabled = false },
    { "Writing Tools", nil, 0, submenu = {} },
    { "", nil, 0, submenu = {} }, -- a custom view, such as Finder's tags
  }), "4")
  same(#rows, 2)
  same(rows[1].kind, "item")
  same(rows[1].mark, "check")
  same(rows[1].enabled, false)
  same(rows[1].shortcut, "⌘2")
  same(rows[1].path, "4.1")
  same(rows[1].group, "4")
  same(rows[2].kind, "group")
  same(rows[2].shortcut, "")
end)

test("rows encode as fields and lines the bar splits, with no separator inside a title", function()
  local text = M.encode({ { kind = "item", text = "Tab\there\nnext", enabled = true, mark = "check", shortcut = "⌘T",
    path = "3.1", group = "" } })
  same(text, table.concat({ "item", "Tab here next", "1", "check", "⌘T", "3.1", "" }, M.FIELD))
  same(M.encode({}), "")
end)

test("titles: the Apple menu and untitled items left out, each with its place", function()
  local t = M.titles({ "Apple", "Finder", "File", "", "Edit" })
  same(#t, 3)
  same(t[1].index, 2)
  same(t[1].title, "Finder")
  same(t[3].index, 5)
  same(M.split("4.12.3"), { 4, 12, 3 })
end)

-- A Hammerspoon of its own for M.start: one app whose menu bar has the Apple menu and three menus,
-- timers that run when the test says, and every Accessibility read counted.
local function fake()
  local F = { reads = {}, now = 0, timers = {}, sent = {}, front = 100 }
  local function el(t) t.setTimeout = function() end return t end
  local function menu(index)
    return el({ kind = "menu", index = index })
  end
  local function attr(self, name)
    if self.kind == "app" then return el({ kind = "bar" }) end
    if self.kind == "bar" and name == "AXChildren" then
      local out = {}
      for i, title in ipairs({ "Apple", "Notes", "File", "Edit" }) do out[i] = el({ kind = "top", index = i, title = title }) end
      return out
    end
    if self.kind == "top" and name == "AXTitle" then return self.title end
    if self.kind == "top" and name == "AXChildren" then return { menu(self.index) } end
    if self.kind == "menu" and name == "AXChildren" then
      F.reads[#F.reads + 1] = self.index
      -- File's one item is a submenu (menu 31) with an item of its own.
      local sub = self.index == 3 and { menu(31) } or nil
      return { el({ kind = "item", allAttributeValues = function()
        return { AXTitle = "Item " .. self.index, AXChildren = sub }
      end }) }
    end
  end
  local mt = { __index = { attributeValue = attr } }
  local function wrap(t) return setmetatable(t, mt) end
  local plain = el
  el = function(t) return wrap(plain(t)) end
  local function later(seconds, fn)
    local t = { at = F.now + seconds, fn = fn }
    F.timers[#F.timers + 1] = t
    return t
  end
  F.run = function(seconds)
    local stop = F.now + seconds
    while true do
      table.sort(F.timers, function(a, b) return a.at < b.at end)
      local t = F.timers[1]
      if not t or t.at > stop then break end
      table.remove(F.timers, 1)
      F.now = t.at
      t.fn()
    end
    F.now = stop
  end
  hs = {
    axuielement = { applicationElementForPID = function() return el({ kind = "app" }) end },
    application = {
      frontmostApplication = function() return { pid = function() return F.front end, name = function() return "Notes" end } end,
      applicationForPID = function() return true end,
      watcher = { activated = 1, new = function(fn) F.activate = function() fn(nil, 1) end return { start = function(w) return w end } end },
    },
    screen = { primaryScreen = function() return { fullFrame = function() return { w = 3440 } end } end },
    timer = {
      doAfter = later,
      doEvery = function() return {} end,
      delayed = { new = function(seconds, fn)
        local d = {}
        function d.start() if d.t then d.t.at = math.huge end d.t = later(seconds, fn) end
        return d
      end },
    },
  }
  return F
end

test("an app in front a moment has its menus read ahead; a quick switch reads none", function()
  local F = fake()
  M.start(function(args) F.sent[#F.sent + 1] = args end)
  F.run(M.AHEAD / 2)
  same(#F.reads, 0, "nothing read before AHEAD")
  F.activate()
  F.run(M.AHEAD / 2)
  same(#F.reads, 0, "a switch restarts the wait")
  F.run(M.AHEAD)
  same(F.reads, { 2, 3, 31, 4 }, "then every menu, one per run (File with its submenu)")
  F.activate()
  F.run(M.AHEAD * 2)
  same(#F.reads, 4, "and once: they are read again only as their popups open")
end)

test("a menu comes with its submenus read, so the bar opens one at once", function()
  local F = fake()
  local A = M.start(function(args) F.sent[#F.sent + 1] = args end)
  A.want(F.front, 3)
  local rows
  for _, args in ipairs(F.sent) do
    if args[2] == "noah_app_menu" and args[4] == "INDEX=3" then rows = args[5] end
  end
  assert(rows and rows:find("Item 3", 1, true), "the menu's own row")
  assert(rows:find("Item 31", 1, true), "and its submenu's, before the bar opens it")
end)

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
