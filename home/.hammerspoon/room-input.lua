-- The room from the mouse and Caps Lock: what each press means, with no Hammerspoon in it, so
-- room-input.test.lua runs it under plain Lua. init.lua feeds it the events and runs what it asks
-- for with `noah room` (its `act`).
--
--   The mouse's side buttons    forward steps to the next scene, back to the one before
--                               (`noah room scene next` and `prev`). A press waits COMBO seconds
--                               for the other button: both together start the rainbow wave
--                               (`noah room effect rainbow`) and step nothing.
--   Caps Lock twice             within DOUBLE_TAP seconds: the rainbow wave. Two toggles cancel,
--                               so Caps Lock ends as it was (`capsToggled` says what to restore,
--                               in case a toggle was lost).
--   Caps Lock twice, then party typed: the party burst in place of the wave (`noah room effect
--                               party`: about 5 s, then the room as it was). The p must come
--                               within FIRST_LETTER seconds (else the wave starts), the whole word
--                               within WORD_WINDOW. Any other key starts the wave at once.
--
-- Nothing typed is kept beyond the few letters of the word while it is being typed, and only
-- after a double tap: the buffer is dropped as soon as it matches or doesn't.
local M = {
  COMBO = 0.15,
  DOUBLE_TAP = 0.4,
  FIRST_LETTER = 1.2,
  WORD_WINDOW = 3,
  WORD = "party",
}

-- `opts`: now() in seconds; after(seconds, fn), returning something with :stop(); and
-- act(kind, what): ("scene", "next" | "prev") or ("effect", "rainbow" | "party").
function M.new(opts)
  local self = { now = opts.now, after = opts.after, act = opts.act }

  -- The mouse.

  -- `direction`: "next" (forward) or "prev" (back), on the button's press.
  function self.button(direction)
    local t, pending = self.now(), self.pending
    if pending and pending.direction ~= direction and t - pending.at <= M.COMBO then
      pending.timer:stop()
      self.pending = nil
      self.act("effect", "rainbow")
      return
    end
    -- An earlier press still waiting for its pair is a step of its own.
    if pending then
      pending.timer:stop()
      self.pending = nil
      self.act("scene", pending.direction)
    end
    local press = { direction = direction, at = t }
    press.timer = self.after(M.COMBO, function()
      if self.pending ~= press then return end
      self.pending = nil
      self.act("scene", direction)
    end)
    self.pending = press
  end

  -- Caps Lock.

  -- One toggle, `on` its state after it. Returns the state Caps Lock should end in when this
  -- toggle completes a double tap (the state before the first), else nil.
  function self.capsToggled(on)
    local t = self.now()
    local first = self.firstTap
    if first and t - first.at <= M.DOUBLE_TAP then
      self.firstTap = nil
      self.arm()
      return first.before
    end
    self.firstTap = { at = t, before = not on }
    return nil
  end

  function self.arm()
    self.disarm()
    local armed = { typed = "", at = self.now() }
    armed.timer = self.after(M.FIRST_LETTER, function() self.fire(armed) end)
    self.armed = armed
  end

  function self.disarm()
    if self.armed then self.armed.timer:stop() end
    self.armed = nil
  end

  -- The wave, unless `armed` has been settled already.
  function self.fire(armed)
    if self.armed ~= armed then return end
    self.disarm()
    self.act("effect", "rainbow")
  end

  -- Whether a key typed now matters at all (cheap, for every key the tap sees).
  function self.listening() return self.armed ~= nil end

  -- A key typed while armed: `char` the lowercase letter it types, or nil for any other key.
  function self.key(char)
    local armed = self.armed
    if not armed then return end
    local typed = armed.typed .. (char or "")
    if char == nil or #char ~= 1 or M.WORD:sub(1, #typed) ~= typed then
      self.fire(armed)
      return
    end
    if typed == M.WORD then
      self.disarm()
      self.act("effect", "party")
      return
    end
    armed.typed = typed
    if #typed == 1 then
      -- The p came in time: the rest of the word has what's left of the whole window.
      armed.timer:stop()
      armed.timer = self.after(math.max(0, M.WORD_WINDOW - (self.now() - armed.at)), function() self.fire(armed) end)
    end
  end

  return self
end

return M
