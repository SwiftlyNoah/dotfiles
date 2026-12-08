-- noah_pool events as Noah's Pool sends them (claude-pool docs/menubar.md), all invented: my own
-- account is "otter", the teammates are "wren" and "juniper". 1770755400 is 3:30 PM New York by
-- the stub's clock (test/stub.lua), an hour from its now.
local mine = {
  ACCOUNT = "otter", PCT = "37", MOVED = "0", STATE = "normal", SESSIONS = "3", NEEDS = "0",
  RESETS = "1770755400", ALERTS = "0", LIMITED = "0",
}

local function with(over)
  local e = {}
  for k, v in pairs(mine) do e[k] = v end
  for k, v in pairs(over) do e[k] = v ~= false and v or nil end
  return e
end

return {
  names = { "otter", "wren", "juniper" },
  mine = mine,
  moved = with({ ACCOUNT = "wren", PCT = "62", MOVED = "1", SESSIONS = "4", NEEDS = "1" }),
  switching = with({ ACCOUNT = "juniper", PCT = "12", MOVED = "1", STATE = "switching" }),
  winding = with({ ACCOUNT = "wren", PCT = "91", MOVED = "1", STATE = "winding_down" }),
  full = with({ PCT = "100", STATE = "full" }),
  limited = with({ ACCOUNT = "wren", PCT = "48", MOVED = "1", ALERTS = "2", LIMITED = "1" }),
  -- From a Noah's Pool too old to send ALERTS and LIMITED, and one that hasn't read the lane yet.
  old = with({ ALERTS = false, LIMITED = false }),
  unread = with({ PCT = "", RESETS = "" }),
  -- A lane whose token is dead: full, with no window to read.
  dead = with({ PCT = "", RESETS = "", STATE = "full" }),
}
