-- MatrixRainUI inputs: what the player presses, for steering, Auto's idle
-- clock and the rain's reactions. Everything here only listens:
--  * hooksecurefunc after Blizzard's own movement, jump and action calls,
--    so no secure code is touched;
--  * one keyboard frame that passes every key on to the game. It is only
--    turned on where the client can pass keys on and says it does, so a key
--    can never be swallowed;
--  * the spellcast-sent event.
local _, ns = ...
ns = ns or {}

local Safe = ns.Safe
local Inputs = {}
ns.Inputs = Inputs

-- Binding actions to steering keys.
local MOVES = {
  MOVEFORWARD = "forward", MOVEBACKWARD = "back", STRAFELEFT = "left", STRAFERIGHT = "right",
  TURNLEFT = "turnleft", TURNRIGHT = "turnright", MOVEANDSTEER = "forward",
}
Inputs.MOVES = MOVES
local HOOKS = {
  MoveForwardStart = { "forward", true }, MoveForwardStop = { "forward", false },
  MoveBackwardStart = { "back", true }, MoveBackwardStop = { "back", false },
  StrafeLeftStart = { "left", true }, StrafeLeftStop = { "left", false },
  StrafeRightStart = { "right", true }, StrafeRightStop = { "right", false },
  TurnLeftStart = { "turnleft", true }, TurnLeftStop = { "turnleft", false },
  TurnRightStart = { "turnright", true }, TurnRightStop = { "turnright", false },
  -- both mouse buttons: run forward while steering with the mouse
  MoveAndSteerStart = { "forward", true }, MoveAndSteerStop = { "forward", false },
}
Inputs.HOOKS = HOOKS

-- handler: { move(key, down), jump(), action(name), cast() }
function Inputs.attach(handler)
  Inputs.handler = handler
  local report = { hooks = 0, keyboard = false }
  if hooksecurefunc then
    for name, what in pairs(HOOKS) do
      if type(_G[name]) == "function" then
        hooksecurefunc(name, function() handler.move(what[1], what[2]) end)
        report.hooks = report.hooks + 1
      end
    end
    -- autorun has no key held, but it is the player running forward
    local AUTORUN = { ToggleAutoRun = "toggle", StartAutoRun = true, StopAutoRun = false }
    for name, how in pairs(AUTORUN) do
      if type(_G[name]) == "function" then hooksecurefunc(name, function() handler.autorun(how) end) end
    end
    if type(_G.JumpOrAscendStart) == "function" then
      hooksecurefunc("JumpOrAscendStart", function() handler.jump("hook") end)
      report.jump = true
    end
    if type(_G.UseAction) == "function" then
      hooksecurefunc("UseAction", function(slot)
        slot = Safe.number(slot)
        handler.action(slot and ("ACTION" .. slot) or "ACTION", "hook")
      end)
      report.action = true
    end
  end
  report.keyboard = Inputs.keyboard(handler)
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("UNIT_SPELLCAST_SENT")
  ev:SetScript("OnEvent", function(_, _, unit) if Safe.string(unit) == "player" then handler.cast() end end)
  Inputs.report = report
  return report
end

-- A frame that hears every key and passes it on. Only if the client can
-- pass keys on (SetPropagateKeyboardInput) and confirms it does.
function Inputs.keyboard(handler)
  local f = CreateFrame("Frame", nil, UIParent)
  if not (f.SetPropagateKeyboardInput and f.GetPropagateKeyboardInput and f.EnableKeyboard and GetBindingAction) then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  local ok = pcall(f.SetPropagateKeyboardInput, f, true)
  if not ok or not f:GetPropagateKeyboardInput() then return false end
  f:EnableKeyboard(true)
  local held = {}
  f:SetScript("OnKeyDown", function(_, key)
    local action = Safe.string(Safe.string(key) and GetBindingAction(key, true))
    if not action or action == "" then return end
    held[key] = action
    if MOVES[action] then handler.move(MOVES[action], true, "key")
    elseif action == "JUMP" then handler.jump("key")
    else handler.action(action, "key") end
  end)
  f:SetScript("OnKeyUp", function(_, key)
    local action = held[key]
    held[key] = nil
    if action and MOVES[action] then handler.move(MOVES[action], false, "key") end
  end)
  f:Show()
  Inputs.frame = f
  return true
end

return Inputs
