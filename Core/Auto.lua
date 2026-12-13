-- MatrixRainUI Auto: Matrix Rain Omni's Auto scenes (rain-auto-scenes.js)
-- in plain Lua. Every interval one family of settings changes, never the
-- same family twice in a row, through the same connected routes the
-- reference takes (a reversal goes sideways first, flat goes through a
-- planar direction, two patterns meet at Classic). Numbers glide over
-- 3-4 seconds with the reference's ease. With Cloud allowed, the rain
-- spends 12 seconds as rain and 5 as Cloud, by turns.
--
-- Auto only changes the live look. The player's own settings are kept, and
-- the look glides back to them when Auto lets go.
local _, ns = ...
ns = ns or {}

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local Auto = {}
Auto.__index = Auto
ns.Auto = Auto

Auto.INTERVAL = 12          -- seconds between scene changes (the reference default)
Auto.STEP_GAP = 3.6         -- seconds between the steps of one route
Auto.GLIDE = { 3, 4 }       -- seconds a number takes to glide
Auto.RETURN = 2             -- seconds to glide back to the player's settings
Auto.RAIN_TIME, Auto.CLOUD_TIME = 12, 5
Auto.SIZES = { 14, 16, 18, 20 }
Auto.BUDGET, Auto.BUDGET_FLAT = 6000, 10000
Auto.FAMILIES = { "direction", "direction", "flow", "camera", "depth", "palette", "pace", "density", "size",
  "characters", "pattern", "tails", "reverse" }
Auto.NUMBERS = { font = true, density = true, speed = true, hueShift = true }

-- The reference's ease: t^3 (t (6t - 15) + 10).
function Auto.ease(t)
  if t <= 0 then return 0 elseif t >= 1 then return 1 end
  return t * t * t * (t * (6 * t - 15) + 10)
end

local PLANAR = { down = true, up = true, left = true, right = true }
local OPPOSITE = { down = "up", up = "down", left = "right", right = "left", toward = "away", away = "toward" }
local PERP = { down = { "right", "left" }, up = { "left", "right" }, left = { "down", "up" }, right = { "up", "down" },
  toward = { "right", "down" }, away = { "left", "up" } }

-- host: get(key) and set(key, value, organic) on the live look, base(key)
-- for the player's own setting, random() and sources() (streams on).
function Auto.new(host)
  return setmetatable({ host = host, active = false, timer = 0, queue = {}, glides = {}, last = nil,
    phase = "rain", phaseTime = 0, cloud = false }, Auto)
end

function Auto:pick(list)
  return list[floor(self.host.random() * #list) + 1]
end

-- Rain load the reference allows: sources x trail life x (font/14)^2 x 1.12.
function Auto:fits(font, density)
  local h = self.host
  local sources = h.sources(density or h.get("density"))
  local life = h.get("trails") == "varied" and h.get("tmax") or 40
  local work = sources * life * ((font or h.get("font")) / 14) ^ 2 * 1.12
  return work <= (h.get("view") == "flat" and Auto.BUDGET_FLAT or Auto.BUDGET)
end

function Auto:glide(key, to, seconds)
  local from = self.host.get(key)
  if from == to then return end
  self.glides[key] = { from = from, to = to, t = 0, d = seconds or (Auto.GLIDE[1] + self.host.random() * (Auto.GLIDE[2] - Auto.GLIDE[1])) }
end

-- Steps of the route for one family; each step is { key, value }.
function Auto:route(family)
  local h = self.host
  local r = h.random
  local steps = {}
  local function add(key, value) steps[#steps + 1] = { key, value } end
  local dir = h.get("direction")
  if dir == "follow" then dir = h.current() end
  local flat = h.get("view") == "flat"
  if family == "direction" then
    local choices = {}
    for _, d in ipairs({ "down", "right", "up", "left", "toward", "away" }) do
      if d ~= dir and (not flat or PLANAR[d]) then choices[#choices + 1] = d end
    end
    local target = self:pick(choices)
    if target == OPPOSITE[dir] then add("direction", self:pick(PERP[dir])) end
    add("direction", target)
  elseif family == "flow" then
    local flow = h.get("flow")
    local target = self:pick(flow == "single" and { "counterflow", "crossflow" } or flow == "counterflow" and { "single", "crossflow" } or { "single", "counterflow" })
    if (flow == "single" and target == "crossflow") or (flow == "crossflow" and target == "single") then add("flow", "counterflow") end
    add("flow", target)
  elseif family == "camera" then
    if flat then return self:route("depth") end
    local cam = h.get("camera")
    local choices = {}
    for _, c in ipairs({ "fixed", "showcase", "corkscrew", "gyroscope" }) do if c ~= cam then choices[#choices + 1] = c end end
    if cam ~= "fixed" then add("camera", "fixed") end
    local target = self:pick(choices)
    if target ~= "fixed" then add("camera", target) end
  elseif family == "depth" then
    if flat then
      add("view", "3d")
    else
      if not PLANAR[dir] then add("direction", self:pick({ "down", "right", "up", "left" })) end
      if h.get("camera") ~= "fixed" then add("camera", "fixed") end
      add("view", "flat")
    end
  elseif family == "palette" then
    if r() < 0.3 then
      local list = {}
      for _, p in ipairs(ns.Color.PALETTES) do if p[1] ~= h.get("palette") then list[#list + 1] = p[1] end end
      add("palette", self:pick(list))
    else
      local turn = (r() < 0.5 and 24 or 40) * (r() < 0.5 and -1 or 1)
      add("hueShift", (h.get("hueShift") or 0) + turn)
    end
  elseif family == "pace" then
    local s = h.get("speed")
    add("speed", max(30, min(80, s + (r() < 0.5 and -10 or 10))))
  elseif family == "density" then
    local d = h.get("density")
    local lo, hi = 24, 42
    if h.get("flow") == "crossflow" then lo, hi = 20, 32 end
    if flat then hi = 58 + floor(r() * 21) end
    local target = max(lo, min(hi, d + (r() < 0.5 and -12 or 12)))
    if self:fits(nil, target) then add("density", target) end
  elseif family == "size" then
    local f = h.get("font")
    local choices = {}
    for _, s in ipairs(Auto.SIZES) do
      if abs(s - f) >= 2 and self:fits(s) then choices[#choices + 1] = s end
    end
    if #choices > 0 then add("font", self:pick(choices)) end
  elseif family == "characters" then
    local c = h.get("chars")
    local choices = {}
    for _, s in ipairs({ "katakana", "matrix", "binary", "hex", "symbols" }) do if s ~= c then choices[#choices + 1] = s end end
    add("chars", self:pick(choices))
  elseif family == "pattern" then
    local p = h.get("pattern")
    local choices = {}
    for _, s in ipairs({ "classic", "rainbow", "pentad", "chaos", "harmonic" }) do if s ~= p then choices[#choices + 1] = s end end
    local target = self:pick(choices)
    if p ~= "classic" and target ~= "classic" then add("pattern", "classic") end
    add("pattern", target)
  elseif family == "tails" then
    local x = r()
    if x < 0.3 then
      add("fade", h.get("fade") == "smooth" and "stepped" or "smooth")
    elseif h.get("trails") ~= "varied" then
      add("tmin", 24 + floor(r() * 17)); add("tmax", 40 + floor(r() * 25)); add("trails", "varied")
    elseif x < 0.6 then
      add("trails", "even")
    else
      add("tmin", max(24, min(40, h.get("tmin") + floor(r() * 17) - 8)))
      add("tmax", max(40, min(64, h.get("tmax") + floor(r() * 25) - 12)))
    end
  elseif family == "reverse" then
    local perp = PERP[dir]
    if perp and (not flat or PLANAR[perp[1]]) then add("direction", perp[1]) end
    add("reverse", not h.get("reverse"))
  end
  return steps
end

function Auto:scene()
  local family
  for _ = 1, 8 do
    family = self:pick(Auto.FAMILIES)
    if family ~= self.last then break end
  end
  self.last = family
  local steps = self:route(family)
  for k = 1, #steps do self.queue[#self.queue + 1] = steps[k] end
  self.gap = Auto.STEP_GAP   -- the first step at once
  return family
end

function Auto:apply(step)
  local key, value = step[1], step[2]
  if Auto.NUMBERS[key] then self:glide(key, value) else self.host.set(key, value, true) end
end

function Auto:start(cloud)
  if self.active then self.cloud = cloud; return end
  self.active, self.timer, self.gap, self.cloud = true, Auto.INTERVAL * 0.5, 0, cloud
  self.phase, self.phaseTime = "rain", 0
  for k in pairs(self.glides) do self.glides[k] = nil end
end

-- Let go: Cloud returns, numbers glide back, everything else goes back to
-- the player's setting with the reference's staggered turns.
function Auto:stop()
  if not self.active then return end
  self.active = false
  for k = #self.queue, 1, -1 do self.queue[k] = nil end
  if self.phase == "cloud" then self.host.cloud(false) end
  self.phase = "rain"
  for _, key in ipairs(self.host.KEYS) do
    local base = self.host.base(key)
    if Auto.NUMBERS[key] then self:glide(key, base, Auto.RETURN)
    elseif self.host.get(key) ~= base then self.host.set(key, base, true) end
  end
end

-- Advance by dt seconds.
function Auto:update(dt)
  -- glides run whether or not Auto is on (they also carry the way back)
  for key, g in pairs(self.glides) do
    g.t = g.t + dt
    local e = Auto.ease(g.t / g.d)
    local v = g.from + (g.to - g.from) * e
    if key ~= "hueShift" then v = floor(v + 0.5) end
    self.host.set(key, v, true)
    if g.t >= g.d then
      self.host.set(key, g.to, true)
      self.glides[key] = nil
    end
  end
  if not self.active then return end
  -- rain and Cloud by turns
  self.phaseTime = self.phaseTime + dt
  if self.phase == "rain" and self.cloud and self.phaseTime >= Auto.RAIN_TIME then
    self.phase, self.phaseTime = "cloud", 0
    self.host.cloud(true)
  elseif self.phase == "cloud" and (self.phaseTime >= Auto.CLOUD_TIME or not self.cloud) then
    self.phase, self.phaseTime = "rain", 0
    self.host.cloud(false)
  end
  -- queued steps of a route, each after the last has settled
  if #self.queue > 0 then
    self.gap = (self.gap or 0) + dt
    if self.gap >= Auto.STEP_GAP then
      self:apply(table.remove(self.queue, 1))
      self.gap = 0
    end
    return
  end
  self.timer = self.timer + dt
  if self.timer >= (self.interval or Auto.INTERVAL) and next(self.glides) == nil then
    self.timer = 0
    self:scene()
  end
end

return Auto
