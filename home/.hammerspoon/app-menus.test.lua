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
  same(M.shortcut("D", 24), "🌐D", "the globe key, no command key")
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

print(passed .. " passed, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
