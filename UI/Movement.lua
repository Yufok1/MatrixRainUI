-- MatrixRainUI movement: tells Steering what the player is doing.
-- Uses only hooks that run after Blizzard's own movement bindings, plus
-- GetUnitSpeed and GetPlayerFacing where the client offers them.
local _, ns = ...
ns = ns or {}

local Safe = ns.Safe
local Movement = {}
ns.Movement = Movement

local KEYS = {
  MoveForwardStart = { "forward", true }, MoveForwardStop = { "forward", false },
  MoveBackwardStart = { "back", true }, MoveBackwardStop = { "back", false },
  StrafeLeftStart = { "left", true }, StrafeLeftStop = { "left", false },
  StrafeRightStart = { "right", true }, StrafeRightStop = { "right", false },
  TurnLeftStart = { "turnleft", true }, TurnLeftStop = { "turnleft", false },
  TurnRightStart = { "turnright", true }, TurnRightStop = { "turnright", false },
}
Movement.KEYS = KEYS
Movement.TURN_RATE = 1.2   -- radians per second of mouse turning that counts as a turn

function Movement.attach(steering)
  Movement.steering = steering
  if not hooksecurefunc then return 0 end
  local n = 0
  for name, what in pairs(KEYS) do
    if type(_G[name]) == "function" then
      hooksecurefunc(name, function() steering:press(what[1], what[2]) end)
      n = n + 1
    end
  end
  return n
end

local lastFacing, mouseTurn

-- Forget the last facing (the rain stopped while no window was open), so
-- the first frame back doesn't read the whole time away as one fast turn.
function Movement.reset()
  if mouseTurn and Movement.steering then Movement.steering:press("mouse" .. mouseTurn, false) end
  lastFacing, mouseTurn = nil, nil
end

-- Called every frame; returns the player's speed in yards per second.
function Movement.sample(dt)
  local steering = Movement.steering
  -- The client may hide speed and facing (secret values). Without speed
  -- the movement keys still steer; without facing mouse turns are left out.
  local speed = Safe.call(GetUnitSpeed, "player")
  if not speed then
    local moving = IsPlayerMoving and select(2, pcall(IsPlayerMoving))
    moving = Safe.plain(moving)
    if moving == true or (moving == nil and steering and steering:moving()) then
      speed = steering and steering.RUN or 7
    else
      speed = 0
    end
  end
  -- autorun can end without a call we hear (a click to move, a taxi):
  -- once the game says the player is standing, it is over
  if steering and steering.keys.autorun then
    local known = Safe.call(GetUnitSpeed, "player")
    if known == nil then known = Safe.plain(IsPlayerMoving and select(2, pcall(IsPlayerMoving))) end
    if known == 0 or known == false then
      Movement.still = (Movement.still or 0) + dt
      if Movement.still > 0.5 then steering:press("autorun", false) end
    else
      Movement.still = 0
    end
  end
  local facing = Safe.call(GetPlayerFacing)
  if facing and lastFacing and dt > 0 then
    local delta = (facing - lastFacing + math.pi) % (2 * math.pi) - math.pi
    local rate = delta / dt
    local want = (rate > Movement.TURN_RATE and "turnleft") or (rate < -Movement.TURN_RATE and "turnright") or nil
    if want ~= mouseTurn then
      if mouseTurn then steering:press("mouse" .. mouseTurn, false) end
      if want then steering:press("mouse" .. want, true) end
      mouseTurn = want
    end
  elseif mouseTurn then
    -- No facing to compare (inside some instances the client hides it):
    -- let go of the turn rather than leave the rain stuck sideways.
    steering:press("mouse" .. mouseTurn, false)
    mouseTurn = nil
  end
  lastFacing = facing
  return speed
end

return Movement
