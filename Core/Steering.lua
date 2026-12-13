-- MatrixRainUI steering: turns the player's movement into the rain's
-- direction and pace. Plain Lua; UI/Movement.lua feeds it from the game.
--
-- The reference rain flows in one of six directions. Here the world's flow
-- past the player picks it: running forward makes the rain come toward you,
-- backing up sends it away, strafing or turning sweeps it sideways, and
-- standing still lets it fall. Speed sets the pace of the steps.
local _, ns = ...
ns = ns or {}

local Steering = {}
Steering.__index = Steering
ns.Steering = Steering

Steering.HOLD = 0.17      -- seconds a new direction must last before the rain turns
Steering.RUN = 7          -- run speed, yards per second
Steering.FASTEST = 0.5    -- shortest step, as a share of the reference step
Steering.SLOWEST = 1.6    -- longest step (walking)

function Steering.new()
  return setmetatable({ keys = {}, order = 0, current = "down", wanted = "down", since = 0, speed = 0 }, Steering)
end

-- key: forward, back, left, right (strafe), turnleft, turnright
function Steering:press(key, down)
  if down then
    self.order = self.order + 1
    self.keys[key] = self.order
  else
    self.keys[key] = nil
  end
end

function Steering:clear()
  for k in pairs(self.keys) do self.keys[k] = nil end
end

local FLOW = { forward = "toward", autorun = "toward", back = "away", left = "right", right = "left", turnleft = "right", turnright = "left",
  mouseturnleft = "right", mouseturnright = "left" }

-- Movement keys come first: the most recently pressed of forward, back and
-- the strafes wins, so turning (keys or mouse) while running never pulls
-- the rain sideways. Turns count only while no movement key is held. With
-- nothing pressed but the character still moving (autorun, click to move,
-- a taxi), the rain comes toward you.
local MOVE = { forward = true, autorun = true, back = true, left = true, right = true }
function Steering:want()
  local best, latest, turn, turnAt = nil, -1, nil, -1
  for key, order in pairs(self.keys) do
    if MOVE[key] then
      if order > latest then best, latest = key, order end
    elseif FLOW[key] and order > turnAt then
      turn, turnAt = key, order
    end
  end
  if best then return FLOW[best] end
  if self.speed > 0.1 then return "toward" end
  if turn then return FLOW[turn] end
  return "down"
end

-- Is a movement key (not a turn) held?
function Steering:moving()
  for key in pairs(self.keys) do if MOVE[key] then return true end end
  return false
end

-- Advance by dt seconds; returns the direction to show.
function Steering:update(dt, speed)
  self.speed = speed or 0
  local wanted = self:want()
  if wanted ~= self.wanted then
    self.wanted, self.since = wanted, 0
  else
    self.since = self.since + dt
  end
  if self.wanted ~= self.current and self.since >= Steering.HOLD then
    self.current = self.wanted
  end
  return self.current
end

-- Step length as a share of the reference 35 ms step.
function Steering:pace()
  local s = self.speed
  if s <= 0.1 then return 1 end
  local share = Steering.RUN / s
  if share < Steering.FASTEST then share = Steering.FASTEST end
  if share > Steering.SLOWEST then share = Steering.SLOWEST end
  return share
end

return Steering
