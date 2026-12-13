-- MatrixRainUI core: the rain field, in plain Lua 5.1 (no WoW API calls).
--
-- This follows Matrix Rain Omni (Yufok1/Matrix-Rain-HTML-Background, 9b00bc8):
-- one stream per 10 px column, a share of the columns on, character steps
-- on the animation clock, per-stream speed 0.7-1.3, the 3D camera's
-- repeating world lattice, and trails that never move. On top of the default
-- view it carries the suite's flows (Single, Counterflow, Crossflow) with
-- their perpendicular detours, staggered turns and forks, Reverse, the five
-- patterns, the character sets, varied trail lengths and the smooth fade,
-- and Cloud. Units are screen pixels, like the browser's CSS pixels.
local _, ns = ...
ns = ns or {}

local floor, ceil, min, max, sqrt, sin, cos = math.floor, math.ceil, math.min, math.max, math.sqrt, math.sin, math.cos
local function palette() return ns.Color end

local Field = {}
Field.__index = Field
ns.Field = Field

-- Reference constants (matrix-rain-utility-suite.html, rain-camera.js,
-- rain-camera-gpu.js, trails/rain-trail-lengths.js, rain-all-directions.js).
Field.FOCAL = 500             -- rainFocalLength
Field.NEAR, Field.FAR = 40, 2000
Field.Z_MIN, Field.Z_SPAN = 500 / 8, 500   -- lattice depth cell
Field.PAD = 160               -- lattice cell = viewport + 160
Field.COLUMN = 10             -- fixed column pitch
Field.FONT = 10               -- default character size
Field.STEP_MS = 35            -- default speed
Field.DENSITY = 50            -- percent of columns on
Field.LIFE = 40               -- trail length in steps (uniform trails)
Field.MAX_LIFE = 160          -- longest varied trail
Field.RING = Field.MAX_LIFE + 1
Field.LEVELS = { 1, .68, .45, .29, .18, .105, .06, .032 }
Field.DETOUR = 6              -- steps a reversing stream spends going sideways
Field.FORK = 10               -- steps an old branch keeps going after a staggered turn
Field.FLARES = 96             -- extra heads input reactions can start at once

-- The six straight directions, by number: down up right left away toward.
Field.NAMES = { "down", "up", "right", "left", "away", "toward" }
Field.VEC = { { 0, 1, 0 }, { 0, -1, 0 }, { 1, 0, 0 }, { -1, 0, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
Field.OPPOSITE = { 2, 1, 4, 3, 6, 5 }
Field.INDEX = {}
Field.DIRECTIONS = {}
for k, name in ipairs(Field.NAMES) do Field.INDEX[name] = k; Field.DIRECTIONS[name] = Field.VEC[k] end
local VEC, OPP, INDEX = Field.VEC, Field.OPPOSITE, Field.INDEX
local PLANAR = { true, true, true, true, false, false }
Field.PLANAR = PLANAR

local function dirOf(x, y, z)
  if x > 0.5 then return 3 elseif x < -0.5 then return 4
  elseif y > 0.5 then return 1 elseif y < -0.5 then return 2
  elseif z > 0.5 then return 5 else return 6 end
end
Field.dirOf = dirOf

-- rotate(name, heading) from rain-all-directions.js: the turn that takes
-- "down" to `heading`, applied to direction `d`.
function Field.rotate(d, heading)
  local v = VEC[d]
  local x, y, z = v[1], v[2], v[3]
  if heading == 2 then x, y = -x, -y
  elseif heading == 4 then x, y = -y, x
  elseif heading == 3 then x, y = y, -x
  elseif heading == 5 then y, z = -z, y
  elseif heading == 6 then y, z = z, -y end
  return dirOf(x, y, z)
end
local rotate = Field.rotate

Field.FLOWS = { { "single", "Single" }, { "counterflow", "Counterflow" }, { "crossflow", "Crossflow" } }
local CROSS_DEPTH = { INDEX.down, INDEX.right, INDEX.away, INDEX.up, INDEX.left, INDEX.toward }
local CROSS_FLAT = { INDEX.down, INDEX.right, INDEX.up, INDEX.left }

-- Park-Miller generator, so tests can replay a field exactly.
local function rng(state)
  state = floor(state) % 2147483647
  if state <= 0 then state = 1 end
  return function()
    state = (state * 16807) % 2147483647
    return state / 2147483647
  end
end
Field.rng = rng

local function wrap(value, span, minimum)
  minimum = minimum or -span / 2
  return minimum + ((value - minimum) % span + span) % span
end
Field.wrap = wrap

-- 32-bit integer helpers for the reference's trail-length hash.
local TWO32 = 4294967296
local function xor32(a, b)
  local r, bitv = 0, 1
  for _ = 1, 32 do
    local x, y = a % 2, b % 2
    if x ~= y then r = r + bitv end
    a, b, bitv = (a - x) / 2, (b - y) / 2, bitv * 2
  end
  return r
end
local function mul32(a, b)
  local alo, ahi = a % 65536, floor(a / 65536)
  local lo = alo * b % TWO32
  return (lo + (ahi * b % 65536) * 65536) % TWO32
end
local function shr16(a) return floor(a / 65536) end
-- lengthFor(streamId): a stable length between minimum and maximum.
function Field.trailLength(id, minimum, maximum)
  local seed = (id + 1) % TWO32
  seed = mul32(xor32(seed, shr16(seed)), 0x45d9f3b)
  seed = mul32(xor32(seed, shr16(seed)), 0x45d9f3b)
  local fraction = xor32(seed, shr16(seed)) / TWO32
  return floor(minimum + fraction * (maximum - minimum) + 0.5)
end

-- Fade for a glyph of a given age (0 = newest) in a trail of `life` steps:
-- stepped as the reference's digital levels, or its smooth curves.
function Field.level(age, life, smooth, varied)
  life = life or Field.LIFE
  if age >= life or age < 0 then return 0 end
  if smooth then
    if not varied then return 0.88 ^ age end
    local p = age / life
    return math.exp(-4 * p) * (1 - p)
  end
  local stage = floor(age / life * 8) + 1
  return Field.LEVELS[stage > 8 and 8 or stage]
end
local level = Field.level

-- Brightest a stage (1..8 of a trail) can be, for culling far specks.
function Field.stageMax(stage, smooth)
  if not smooth then return Field.LEVELS[stage] end
  local p = (stage - 1) / 8
  return max(0.88 ^ ((stage - 1) * 5), math.exp(-4 * p) * (1 - p))
end

-- Character sets (getNextCharacter). Glyph numbers follow Core/Glyphs.lua.
Field.CHARSETS = {
  { "katakana", "Katakana" }, { "matrix", "Matrix" }, { "binary", "Binary" }, { "hex", "Hex" },
  { "symbols", "Symbols" }, { "custom", "Custom" },
}
Field.SET_TEXT = {
  matrix = "ABCDEFGHIJKLMNOPQRSTUVWXYZ123456789@#$%^&*()*&^%+-/~{[|`]}",
  binary = "01", hex = "0123456789ABCDEF", symbols = "@#$%^&*()_+-=[]{}|;:,.<>?",
}
Field.CUSTOM_FALLBACK = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

-- Glyph numbers for a set, in the set's own order and with its repeats (a
-- repeated character is drawn that much more often, as in the original).
function Field.pool(set, custom, glyphs)
  glyphs = glyphs or ns.Glyphs
  local list = {}
  if set == "katakana" or not glyphs or not glyphs.chars then
    for g = 1, 71 do list[g] = g end
    return list
  end
  local index = glyphs.index
  if not index then
    index = {}
    for g, ch in ipairs(glyphs.chars) do index[ch] = g end
    glyphs.index = index
  end
  local text = Field.SET_TEXT[set]
  if set == "custom" then
    text = (custom or ""):gsub("%s", "")
    if text == "" then text = Field.CUSTOM_FALLBACK end
  end
  text = text or Field.SET_TEXT.matrix
  for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    local g = index[ch] or index[ch:upper()]
    if g then list[#list + 1] = g end
  end
  if #list == 0 then for k = 1, 71 do list[k] = k end end
  return list
end

function Field.new(opts)
  opts = opts or {}
  local self = setmetatable({}, Field)
  self.random = rng(opts.seed or 20261213)
  self.density = opts.density or Field.DENSITY
  self.font = opts.font or Field.FONT
  self.life = Field.LIFE                       -- uniform trail length
  self.ringN = Field.RING
  self.heading = INDEX.down                    -- the conductor's direction
  self.planar = INDEX.down                     -- last planar heading (flat view)
  self.direction = "down"
  self.flow = "single"
  self.reverse = false
  self.depth = true                            -- false: flat view, planar only
  self.pattern = "classic"
  self.varied, self.tmin, self.tmax = false, 12, 100
  self.smooth = false                          -- smooth fade instead of steps
  self.time = 0                                -- ms, for the pattern colors
  self.stepSeconds = Field.STEP_MS / 1000
  self.pool = Field.pool("katakana")
  -- Glyph color as drawn (reference #00ff41 at the canvas's 80% opacity over
  -- black); each mark keeps the color it was stamped with.
  self.r, self.g, self.b = 0, 0.8, 0.8 * 65 / 255
  self.ink = nil                               -- palette: { aR, aG, aB, bR, bG, bB }
  self.frame = 0
  -- Marks by birth frame: a ring of RING slots, each a set of flat arrays,
  -- so stepping allocates nothing once warm.
  self.slots = {}
  for i = 0, self.ringN - 1 do
    self.slots[i] = { n = 0, maxLife = 0, stream = {}, x = {}, y = {}, z = {}, glyph = {}, dx = {}, dy = {}, dz = {},
      r = {}, g = {}, b = {}, f = {}, a = {}, life = {}, cls = {} }
  end
  self.flares = { n = 0, x = {}, y = {}, z = {}, d = {}, left = {}, r = {}, g = {}, b = {}, speed = {}, px = {}, py = {}, pz = {}, life = {}, cls = {} }
  self.lifeOf = {}
  self:setTrails(false, 12, 100)
  if opts.width and opts.height then self:resize(opts.width, opts.height) end
  return self
end

-- A new viewport starts a new lattice and new streams (ensureVolume +
-- initMatrixRain in the reference).
function Field:resize(width, height)
  width, height = floor(width), floor(height)
  self.width, self.height = width, height
  self.cx, self.cy = width / 2, height / 2
  self.spanX, self.spanY = width + Field.PAD, height + Field.PAD
  local columns = max(1, floor(width / Field.COLUMN))
  self.columns = columns
  local r, F, font = self.random, Field.FOCAL, self.font
  local names = { "X", "Y", "Z", "speed", "lastX", "lastY", "lastZ", "stamped", "PX", "PY", "PZ", "dir", "detour",
    "detourDir", "delay", "lifeOf", "rank", "forkLeft", "FX", "FY", "FZ", "forkDir" }
  for _, k in ipairs(names) do self[k] = self[k] or {} end
  for i = 1, columns do
    -- matrixDrops[i] = rand*height/font - rand*50 (in characters)
    local drop = r() * height / font - r() * 50
    self.speed[i] = 0.7 + r() * 0.6
    local depth = F / (0.25 * 32 ^ (0.25 + r() * 0.4))
    local scale = F / depth
    self.X[i] = ((i - 1) * Field.COLUMN - self.cx) / scale
    self.Y[i] = (drop * font - self.cy) / scale
    self.Z[i] = depth
    self.stamped[i] = false
    self.PX[i], self.PY[i], self.PZ[i] = 0, 0, 0
    self.dir[i] = self.heading
    self.detour[i], self.delay[i], self.forkLeft[i] = 0, nil, 0
  end
  for _, k in ipairs(names) do
    local t = self[k]
    for i = columns + 1, #t do t[i] = nil end
  end
  -- Stable shuffled column order; density turns on the first n of it, and a
  -- column's place in it is its rank for flows.
  local order = {}
  for i = 1, columns do order[i] = i end
  for i = columns, 2, -1 do
    local j = floor(r() * i) + 1
    order[i], order[j] = order[j], order[i]
  end
  self.order = order
  for k = 1, columns do self.rank[order[k]] = k - 1 end
  self:setTrails(self.varied, self.tmin, self.tmax)
  self:setDensity(self.density)
  for i = 0, self.ringN - 1 do self.slots[i].n = 0; self.slots[i].maxLife = 0 end
  self.flares.n = 0
  self.cloud = nil
  self.resized = (self.resized or 0) + 1
end

-- Color from a "#rrggbb" string, as the reference's color picker gives it.
function Field:setColor(hex)
  local r, g, b = hex:match("^#?(%x%x)(%x%x)(%x%x)$")
  if not r then return false end
  self.r, self.g, self.b = tonumber(r, 16) / 255 * 0.8, tonumber(g, 16) / 255 * 0.8, tonumber(b, 16) / 255 * 0.8
  self.ink = nil
  return true
end

-- Palette inks (Color.inks): each stream is born with its golden-ratio mix.
function Field:setInks(ink) self.ink = ink end

function Field:setDensity(percent)
  percent = max(1, min(100, percent))
  self.density = percent
  local active = max(1, floor(self.columns * percent / 100 + 0.5))
  self.active = self.active or {}
  local a = self.active
  for k = 1, active do a[k] = self.order[k] end
  for k = active + 1, #a do a[k] = nil end
  table.sort(a)
end

function Field:setFont(px) self.font = max(4, min(40, px)) end
function Field:setPattern(name) self.pattern = name end
function Field:setCharacters(set, custom) self.pool = Field.pool(set, custom) end

-- Varied trails: each stream keeps the reference's own hashed length, put
-- into one of 8 length classes between the minimum and maximum, so a game
-- window can fade a whole class of one step's glyphs with one alpha.
Field.CLASSES = 8
function Field:setTrails(varied, minimum, maximum)
  self.varied = not not varied
  self.tmin = max(12, min(Field.MAX_LIFE, floor(minimum or 12)))
  self.tmax = max(self.tmin, min(Field.MAX_LIFE, floor(maximum or 100)))
  local lives = self.classLife or {}
  self.classLife = lives
  self.clsOf = self.clsOf or {}
  if not self.varied then
    for k = 1, Field.CLASSES do lives[k] = Field.LIFE end
  else
    for k = 1, Field.CLASSES do
      lives[k] = floor(self.tmin + (k - 1) * (self.tmax - self.tmin) / (Field.CLASSES - 1) + 0.5)
    end
  end
  for i = 1, self.columns or 0 do
    local k = 1
    if self.varied and self.tmax > self.tmin then
      local length = Field.trailLength(i - 1, self.tmin, self.tmax)
      k = floor((length - self.tmin) / (self.tmax - self.tmin) * (Field.CLASSES - 1) + 0.5) + 1
    end
    self.clsOf[i] = k
    self.lifeOf[i] = lives[k]
  end
end
function Field:classOf(i) return self.clsOf[i] or 1 end
function Field:longest()
  local m = Field.LIFE
  for k = 1, Field.CLASSES do if (self.classLife[k] or 0) > m then m = self.classLife[k] end end
  return m
end
function Field:lifeFor(i) return self.lifeOf[i] or Field.LIFE end

-- Direction controls. A change of course is instant, unless `organic` (Auto)
-- asks for the reference's staggered turns with forks.
local function heads(self, organic)
  self.organic = organic or false
  self.changed = true
end
function Field:setDirection(direction, organic)
  local d = type(direction) == "number" and direction or INDEX[direction]
  if not d or d == self.heading then return false end
  self.heading = d
  if PLANAR[d] then self.planar = d end
  self.direction = Field.NAMES[d]
  heads(self, organic)
  return true
end
function Field:setFlow(flow, organic)
  if flow == "directed" then flow = "single" end
  if flow == self.flow then return false end
  self.flow = flow
  heads(self, organic)
  return true
end
function Field:setReverse(on, organic)
  on = not not on
  if on == self.reverse then return false end
  self.reverse = on
  heads(self, organic)
  return true
end
function Field:setDepth(on)
  on = not not on
  if on == self.depth then return false end
  self.depth = on
  heads(self, false)
  return true
end

-- The direction stream i is asked to go (rain-all-directions.js).
function Field:desired(i)
  local heading = self.heading
  if not self.depth and not PLANAR[heading] then heading = self.planar end
  local d = heading
  if self.flow == "counterflow" then
    if self.rank[i] % 2 == 1 then d = rotate(INDEX.up, heading) end
  elseif self.flow == "crossflow" then
    local list = self.depth and CROSS_DEPTH or CROSS_FLAT
    d = rotate(list[self.rank[i] % #list + 1], heading)
  end
  if not self.depth and not PLANAR[d] then d = heading end
  if self.reverse then d = OPP[d] end
  return d
end

-- Sideways choices for a reversing stream: the axes other than its own.
local function detourFor(self, i, d)
  local choices, n = self.choices or {}, 0
  self.choices = choices
  for k = 1, 6 do
    if k ~= d and k ~= OPP[d] and (self.depth or PLANAR[k]) then n = n + 1; choices[n] = k end
  end
  return choices[self.rank[i] % n + 1]
end

-- Head back at the last stamped glyph: the step not yet drawn is discarded.
local function joint(self, i)
  if self.stamped[i] then
    self.X[i], self.Y[i], self.Z[i] = self.lastX[i], self.lastY[i], self.lastZ[i]
    self.PX[i], self.PY[i], self.PZ[i] = 0, 0, 0
  end
end

local function turn(self, i, d, organic)
  local cur = self.dir[i]
  if organic and self.stamped[i] and self.forkLeft[i] == 0 then
    -- the old branch keeps going a little while, fading out
    self.FX[i], self.FY[i], self.FZ[i], self.forkDir[i], self.forkLeft[i] = self.X[i], self.Y[i], self.Z[i], cur, Field.FORK
  end
  joint(self, i)
  if d == OPP[cur] then
    self.detourDir[i] = detourFor(self, i, d)
    self.detour[i] = Field.DETOUR
    self.dir[i] = self.detourDir[i]
  else
    self.detour[i] = 0
    self.dir[i] = d
  end
end

-- planStep: decide stream i's direction for this step.
local function plan(self, i)
  local want = self:desired(i)
  if self.detour[i] > 0 then
    self.detour[i] = self.detour[i] - 1
    if self.detour[i] > 0 then return end
    if want == self.detourDir[i] then return end
    self.dir[i] = want == OPP[self.detourDir[i]] and want or want
    joint(self, i)
    return
  end
  if self.dir[i] == want then self.delay[i] = nil; return end
  if self.organic then
    local wait = self.delay[i]
    if wait == nil then
      wait = floor((self.rank[i] % 8) * 0.8 / self.speed[i] + 0.5)
    end
    if wait > 0 then self.delay[i] = wait - 1; return end
    self.delay[i] = nil
  end
  turn(self, i, want, self.organic)
end

-- Per-step speed of stream i under the current pattern (the reference's
-- pattern renderers each advance drops their own way).
local function paceOf(self, i)
  local p = self.pattern
  if p == "pentad" then return 0.5 + self.random() * 0.5
  elseif p == "chaos" then return 0.2 + self.random() * 1.5
  elseif p == "harmonic" then return 0.8 end
  return self.speed[i]
end

-- Cloud's flow field: the curl of three slow waves, so the heads swirl
-- without ever bunching up. Units: world units per second.
Field.CLOUD_SPEED = 360
local function cloudFlow(self, x, y, z, t)
  local k1, k2 = 6.2832 / self.spanY, 6.2832 / (self.spanX * 0.8)
  local a, b, c = t * 0.31, t * 0.23, t * 0.17
  -- A = (sin(k1 y + a) cos(k2 z), sin(k1 z + b) cos(k2 x), sin(k1 x + c) cos(k2 y))
  local s1, c1 = sin(k1 * y + a), cos(k1 * y + a)
  local s2, c2 = sin(k1 * z + b), cos(k1 * z + b)
  local s3, c3 = sin(k1 * x + c), cos(k1 * x + c)
  local cz, sz = cos(k2 * z), sin(k2 * z)
  local cx, sx = cos(k2 * x), sin(k2 * x)
  local cy, sy = cos(k2 * y), sin(k2 * y)
  -- curl A = (dAz/dy - dAy/dz, dAx/dz - dAz/dx, dAy/dx - dAx/dy)
  local vx = s3 * (-k2 * sy) - k1 * c2 * cx
  local vy = s1 * (-k2 * sz) - k1 * c3 * cy
  local vz = s2 * (-k2 * sx) - k1 * c1 * cz
  local scale = Field.CLOUD_SPEED / k1
  return vx * scale, vy * scale, vz * scale
end
Field.cloudFlow = cloudFlow

local function smoothstep(t)
  t = t < 0 and 0 or (t > 1 and 1 or t)
  return t * t * (3 - 2 * t)
end

-- Cloud (rain-cloud.js): the heads leave the lattice carrying their own
-- velocity, ease over 0.8 s into the swirl, and draw trails as they go;
-- their old rain trails fade untouched.
--
-- Letting go: each head keeps the place it has reached and turns, over
-- RELEASE seconds, from its swirl into plain rain going the way the rain
-- goes now (toward you if you walk forward). Nothing jumps back to where it
-- was: the heads carry on from where they are, and the swirl's trails fade
-- behind them as rain trails do.
Field.RELEASE = 0.35
function Field:enterCloud()
  if self.cloud then
    if self.cloud.returning then
      -- caught again while letting go: swirl on from where each head is
      self.cloud.returning = false
      self.cloud.age = 0
      for _, h in pairs(self.cloud.heads) do h.late = nil; h.ex, h.ey, h.ez = h.vx, h.vy, h.vz end
    end
    return false
  end
  local c = { age = 0, returning = false, heads = {} }
  local step = self.stepSeconds
  for k = 1, #self.active do
    local i = self.active[k]
    local v = VEC[self.dir[i]]
    local speed = self.font * self.speed[i] / step
    c.heads[i] = { x = self.X[i], y = self.Y[i], z = self.Z[i],
      vx = v[1] * speed, vy = v[2] * speed, vz = v[3] * speed, ex = v[1] * speed, ey = v[2] * speed, ez = v[3] * speed }
  end
  self.cloud = c
  return true
end

function Field:leaveCloud()
  local c = self.cloud
  if not c or c.returning then return false end
  c.returning = true
  c.back = 0
  c.length = Field.RELEASE
  for _, h in pairs(c.heads) do h.sx, h.sy, h.sz = h.vx, h.vy, h.vz end
  return true
end

local function cloudMove(self, i)
  local c = self.cloud
  local h = c.heads[i]
  if not h then
    local v = VEC[self.dir[i]]
    local speed = self.font * self.speed[i] / self.stepSeconds
    h = { x = self.X[i], y = self.Y[i], z = self.Z[i],
      vx = v[1] * speed, vy = v[2] * speed, vz = v[3] * speed, ex = v[1] * speed, ey = v[2] * speed, ez = v[3] * speed, late = c.age }
    c.heads[i] = h
  end
  local dt = self.stepSeconds
  local x, y, z = h.x, h.y, h.z
  if c.returning then
    -- from the swirl it had into rain going the way the rain goes now
    local m = smoothstep(min(1, (c.back + dt) / c.length))
    local want = VEC[self:desired(i)]
    local speed = self.font * paceOf(self, i) / dt
    local rx, ry, rz = want[1] * speed, want[2] * speed, want[3] * speed
    h.vx, h.vy, h.vz = h.sx + (rx - h.sx) * m, h.sy + (ry - h.sy) * m, h.sz + (rz - h.sz) * m
  else
    local age = c.age - (h.late or 0)
    local tx, ty, tz = cloudFlow(self, x, y, z, self.time / 1000)
    local s = sqrt(h.ex * h.ex + h.ey * h.ey + h.ez * h.ez)
    if s > 0 then
      local drift = Field.CLOUD_SPEED * 0.07 / s
      tx, ty, tz = tx + h.ex * drift, ty + h.ey * drift, tz + h.ez * drift
    end
    if age < 0.8 then
      local m = smoothstep(age / 0.8)
      h.vx, h.vy, h.vz = h.ex + (tx - h.ex) * m, h.ey + (ty - h.ey) * m, h.ez + (tz - h.ez) * m
    else
      local follow = 1 - math.exp(-dt * 9)
      h.vx, h.vy, h.vz = h.vx + (tx - h.vx) * follow, h.vy + (ty - h.vy) * follow, h.vz + (tz - h.vz) * follow
    end
  end
  h.x, h.y, h.z = x + h.vx * dt, y + h.vy * dt, z + h.vz * dt
  return x, y, z, h.x - x, h.y - y, h.z - z
end

-- Each head becomes a plain rain head where it is, going the way it was
-- released into; its last move is kept, so its next glyph slides on from
-- the last one.
local function finishCloud(self)
  local c = self.cloud
  local sx, sy, ZSPAN, ZMIN = self.spanX, self.spanY, Field.Z_SPAN, Field.Z_MIN
  for i, h in pairs(c.heads) do
    self.X[i], self.Y[i], self.Z[i] = wrap(h.x, sx), wrap(h.y, sy), wrap(h.z, ZSPAN, ZMIN)
    local d = self:desired(i)
    self.dir[i], self.detour[i], self.delay[i], self.forkLeft[i] = d, 0, nil, 0
  end
  self.cloud = nil
end

function Field:inCloud() return self.cloud ~= nil end

-- Input reactions: `n` extra heads, each its own short stream of `steps`
-- glyphs in color r, g, b (as drawn), going direction d.
function Field:flare(n, d, r, g, b, steps)
  local F, rand = self.flares, self.random
  for _ = 1, n do
    if F.n >= Field.FLARES then return end
    local k = F.n + 1
    F.n = k
    F.x[k] = (rand() - 0.5) * self.spanX
    F.y[k] = (rand() - 0.5) * self.spanY
    F.z[k] = Field.Z_MIN + rand() * Field.Z_SPAN
    F.d[k] = d or self.heading
    F.left[k] = steps or 14
    F.r[k], F.g[k], F.b[k] = r, g, b
    F.speed[k] = 0.7 + rand() * 0.6
    F.px[k], F.py[k], F.pz[k] = 0, 0, 0
    local cls = self.varied and floor(rand() * Field.CLASSES) + 1 or 1
    F.cls[k], F.life[k] = cls, self.classLife[cls]
  end
end

local FLARE_KEYS = { "x", "y", "z", "d", "left", "r", "g", "b", "speed", "px", "py", "pz", "life", "cls" }
function Field:slot(frame) return self.slots[frame % self.ringN] end

-- Color a stream is born with now.
local GOLDEN = 0.618033988749895
local function inkOf(self, i)
  local Color = palette()
  if self.pattern ~= "classic" and Color then
    local r, g, b = Color.pattern(self.pattern, i, self.time)
    if r then return r * 0.8, g * 0.8, b * 0.8 end
  end
  local ink = self.ink
  if ink then
    local t = (i * GOLDEN) % 1
    return (ink[1] + (ink[4] - ink[1]) * t) * 0.8, (ink[2] + (ink[5] - ink[2]) * t) * 0.8, (ink[3] + (ink[6] - ink[3]) * t) * 0.8
  end
  return self.r, self.g, self.b
end
Field.inkOf = inkOf

-- One character step: every active stream stamps a glyph at its head, then
-- the head advances one character (scaled by the stream's speed).
-- stamp() writes one glyph into the slot being filled (state set by step).
local Sn, Smax, Ss, Sr, Spool, Snp, Ssx, Ssy, Sfont = 0, 0
local function stamp(i, x, y, z, dx, dy, dz, cr, cg, cb, alpha, life, cls)
  local n = Sn + 1
  Sn = n
  local s = Ss
  s.stream[n] = i
  s.x[n] = wrap(x, Ssx)
  s.y[n] = wrap(y, Ssy)
  s.z[n] = wrap(z, Field.Z_SPAN, Field.Z_MIN)
  s.glyph[n] = Spool[floor(Sr() * Snp) + 1]
  s.r[n], s.g[n], s.b[n] = cr, cg, cb
  s.dx[n], s.dy[n], s.dz[n] = dx, dy, dz
  s.f[n], s.a[n], s.life[n], s.cls[n] = Sfont, alpha, life, cls
  if life > Smax then Smax = life end
end
function Field:step()
  local frame = self.frame
  local s = self:slot(frame)
  local r, pool, font = self.random, self.pool, self.font
  local npool = #pool
  local sx, sy, ZMIN, ZSPAN = self.spanX, self.spanY, Field.Z_MIN, Field.Z_SPAN
  local X, Y, Z, PX, PY, PZ = self.X, self.Y, self.Z, self.PX, self.PY, self.PZ
  local active = self.active
  local cloud = self.cloud
  if self.changed then
    -- a manual change applies at once: every head re-joins
    self.changed = false
    if not self.organic and not cloud then
      for k = 1, #active do
        local i = active[k]
        local want = self:desired(i)
        self.delay[i] = nil
        if self.detour[i] > 0 and want ~= self.detourDir[i] and want ~= OPP[self.detourDir[i]] then self.detour[i] = 0 end
        if self.dir[i] ~= want and self.detour[i] == 0 then turn(self, i, want, false) end
      end
    end
  end
  Sn, Smax, Ss, Sr, Spool, Snp, Ssx, Ssy, Sfont = 0, 0, s, r, pool, npool, sx, sy, font
  for k = 1, #active do
    local i = active[k]
    local cr, cg, cb = inkOf(self, i)
    local life, cls = self.lifeOf[i] or Field.LIFE, self.clsOf[i] or 1
    -- A stream switched on while Cloud is already letting go has no swirl
    -- to come back from: it starts as plain rain.
    if cloud and (cloud.heads[i] or not cloud.returning) then
      local x, y, z, dx, dy, dz = cloudMove(self, i)
      -- the newest glyph slides in from where the head last was
      stamp(i, x, y, z, PX[i], PY[i], PZ[i], cr, cg, cb, 1, life, cls)
      PX[i], PY[i], PZ[i] = dx, dy, dz
      self.lastX[i], self.lastY[i], self.lastZ[i], self.stamped[i] = x, y, z, true
    else
      plan(self, i)
      local x, y, z = X[i], Y[i], Z[i]
      if self.stamped[i] then stamp(i, x, y, z, PX[i], PY[i], PZ[i], cr, cg, cb, 1, life, cls)
      else stamp(i, x, y, z, 0, 0, 0, cr, cg, cb, 1, life, cls) end
      self.lastX[i], self.lastY[i], self.lastZ[i], self.stamped[i] = x, y, z, true
      local step = font * paceOf(self, i)
      local d = VEC[self.dir[i]]
      PX[i], PY[i], PZ[i] = d[1] * step, d[2] * step, d[3] * step
      -- Heads stay inside one lattice cell so numbers stay small; marks are
      -- wrapped into the lattice anyway, so this changes nothing on screen.
      X[i] = wrap(x + PX[i], sx)
      Y[i] = wrap(y + PY[i], sy)
      Z[i] = wrap(z + PZ[i], ZSPAN, ZMIN)
      -- a fork: the old branch, fading over its last steps
      local left = self.forkLeft[i]
      if left > 0 then
        local fd = VEC[self.forkDir[i]]
        local fx, fy, fz = self.FX[i], self.FY[i], self.FZ[i]
        stamp(i, fx, fy, fz, fd[1] * step, fd[2] * step, fd[3] * step, cr, cg, cb, min(1, ceil(left / 2) / 4), life, cls)
        self.FX[i], self.FY[i], self.FZ[i] = fx + fd[1] * step, fy + fd[2] * step, fz + fd[3] * step
        self.forkLeft[i] = left - 1
      end
    end
  end
  -- flares
  local F = self.flares
  local k = 1
  while k <= F.n do
    local step = font * F.speed[k]
    local d = VEC[F.d[k]]
    local x, y, z = F.x[k], F.y[k], F.z[k]
    stamp(0, x, y, z, F.px[k], F.py[k], F.pz[k], F.r[k], F.g[k], F.b[k], 1, F.life[k], F.cls[k])
    F.px[k], F.py[k], F.pz[k] = d[1] * step, d[2] * step, d[3] * step
    F.x[k], F.y[k], F.z[k] = x + F.px[k], y + F.py[k], z + F.pz[k]
    F.left[k] = F.left[k] - 1
    if F.left[k] <= 0 then
      local last = F.n
      for _, key in ipairs(FLARE_KEYS) do
        F[key][k] = F[key][last]; F[key][last] = nil
      end
      F.n = last - 1
    else
      k = k + 1
    end
  end
  local n = Sn
  s.n, s.maxLife = n, Smax
  Ss, Spool = nil, nil
  if cloud then
    cloud.age = cloud.age + self.stepSeconds
    if not cloud.dt0 then cloud.dt0 = self.stepSeconds end
    if cloud.returning then
      cloud.back = cloud.back + self.stepSeconds
      if cloud.back >= cloud.length then finishCloud(self) end
    end
  end
  self.frame = frame + 1
  return n
end

-- Live marks sorted by trail stage (the 8 fade stages of each mark's own
-- trail) and into a grid over one lattice cell, rebuilt once per step, so a
-- turning camera can skip whole blocks of the cell it cannot see, and look
-- less far for dim stages. g[stage][b] holds birth[i], n[i] for i = 1..count.
Field.GRID = { 24, 16, 8 }
function Field:grid()
  local g = self.cells
  if g and g.frame == self.frame and g.resized == self.resized then return g end
  local GX, GY, GZ = Field.GRID[1], Field.GRID[2], Field.GRID[3]
  local NB = GX * GY * GZ
  if not g then
    g = { nx = GX, ny = GY, nz = GZ }
    for st = 1, 8 do
      local stage = {}
      for b = 1, NB do stage[b] = { count = 0, birth = {}, n = {} } end
      g[st] = stage
    end
    self.cells = g
  end
  g.frame, g.resized = self.frame, self.resized
  local sx, sy, sz = self.spanX, self.spanY, Field.Z_SPAN
  g.dx, g.dy, g.dz = sx / GX, sy / GY, sz / GZ
  g.x0, g.y0, g.z0 = -sx / 2, -sy / 2, Field.Z_MIN
  for st = 1, 8 do
    local stage = g[st]
    for b = 1, NB do stage[b].count = 0 end
  end
  for age = 0, self.ringN - 2 do
    local birth = self.frame - 1 - age
    if birth < 0 then break end
    local s = self:slot(birth)
    if age < s.maxLife then
      local X, Y, Z, L = s.x, s.y, s.z, s.life
      for n = 1, s.n do
        local life = L[n]
        if age < life then
          local stage = g[floor(age / life * 8) + 1]
          local bx = floor((X[n] - g.x0) / g.dx); if bx < 0 then bx = 0 elseif bx >= GX then bx = GX - 1 end
          local by = floor((Y[n] - g.y0) / g.dy); if by < 0 then by = 0 elseif by >= GY then by = GY - 1 end
          local bz = floor((Z[n] - g.z0) / g.dz); if bz < 0 then bz = 0 elseif bz >= GZ then bz = GZ - 1 end
          local cell = stage[(bz * GY + by) * GX + bx + 1]
          local c = cell.count + 1
          cell.count = c
          cell.birth[c], cell.n[c] = birth, n
        end
      end
    end
  end
  return g
end

-- Projection depth for the flat <-> 3D morph (rain-camera.js
-- projectionDepth): F + (z - F) * perspective. At 0 every depth projects
-- like the focal plane: one flat sheet of uniform fonts.
function Field.project(z, p)
  if p == nil or p >= 1 then return z end
  return Field.FOCAL + (z - Field.FOCAL) * p
end

-- Visit every on-screen copy of one mark that touches a screen rectangle.
-- rect = { left, top, right, bottom } in field pixels, y down. bounds =
-- glyph box in em units { left, top, right, bottom } (y up, like font metrics).
-- view (optional) = { cx, cy, p, far }: the eye's screen center, the
-- morph's perspective and how far the eye sees (Field.FAR unless the rain
-- is sharing its work among many windows). visit(sx, sy, size, depth,
-- frustumAlpha) gets the glyph's baseline origin; depth is the mark's true
-- depth.
-- While the view glides between flat and 3D (0 < p < 1) every depth layer
-- but the one nearest focus fades in over the first LAYER_IN of the glide,
-- so at p = 0 it is exactly the flat sheet and nothing pops as it grows.
Field.LAYER_IN = 0.3
function Field:copies(x, y, z, rect, bounds, visit, font, view)
  local F, near, far = Field.FOCAL, Field.NEAR, Field.FAR
  local cx, cy, p = self.cx, self.cy, 1
  if view then cx, cy, p, far = view[1], view[2], view[3] or 1, view[4] or far end
  local spanX, spanY = self.spanX, self.spanY
  font = font or self.font
  local bl, bt, br, bb = bounds[1], bounds[2], bounds[3], bounds[4]
  local rl, rt, rr, rb = rect[1], rect[2], rect[3], rect[4]
  local visited = 0
  local iz0, iz1 = ceil((near - z) / Field.Z_SPAN), floor((far - z) / Field.Z_SPAN)
  -- the layer nearest focus: all there is of the rain when flat
  local izF = floor((F - z) / Field.Z_SPAN + 0.5)
  if izF < iz0 then izF = iz0 elseif izF > iz1 then izF = iz1 end
  local others = 1
  if p <= 0 then
    iz0, iz1 = izF, izF
  elseif p < Field.LAYER_IN then
    local u = p / Field.LAYER_IN
    others = u * u * (3 - 2 * u)
  end
  for iz = iz0, iz1 do
    local depth = z + iz * Field.Z_SPAN
    if depth > near and depth < far then
      local D = p >= 1 and depth or F + (depth - F) * p
      local scale = F / D
      local size = font * scale
      -- frustum fade (rain-camera-gpu.js): smoothstep(near, near+40) * (1 - smoothstep(far-300, far))
      local fade = 1
      if p > 0 then
        local a = (depth - near) / 40
        a = a < 0 and 0 or (a > 1 and 1 or a)
        fade = a * a * (3 - 2 * a)
        local b = (depth - (far - 300)) / 300
        b = b < 0 and 0 or (b > 1 and 1 or b)
        fade = fade * (1 - b * b * (3 - 2 * b))
        if iz ~= izF then fade = fade * others end
      end
      if fade > 0 then
        -- screen x = cx + (x + ix*spanX)*scale; glyph spans [x+bl*size, x+br*size]
        local ix0 = ceil(((rl - br * size - cx) / scale - x) / spanX)
        local ix1 = floor(((rr - bl * size - cx) / scale - x) / spanX)
        -- glyph spans y from y - bt*size (top) to y - bb*size (bottom)
        local iy0 = ceil(((rt + bb * size - cy) / scale - y) / spanY)
        local iy1 = floor(((rb + bt * size - cy) / scale - y) / spanY)
        for ix = ix0, ix1 do
          local px = cx + (x + ix * spanX) * scale
          for iy = iy0, iy1 do
            visited = visited + 1
            visit(px, cy + (y + iy * spanY) * scale, size, depth, fade)
          end
        end
      end
    end
  end
  return visited
end

-- About how many copies of one live mark land in each field pixel of a
-- window when the eye sees as far as `far` (perspective p). copies() draws
-- one layer per Z_SPAN of depth, and a layer at projected depth D is
-- tiled (D / FOCAL)^2 times as densely as the focal one, so the far
-- layers hold most of the copies.
function Field:copiesPerPixel(far, p)
  p = p or 1
  local F, near = Field.FOCAL, Field.NEAR
  local sum
  if p <= 0 then
    sum = Field.Z_SPAN                -- flat: one layer, at focus
  else
    sum = 0
    local steps = 48
    local dz = (far - near) / steps
    for i = 0, steps - 1 do
      local depth = near + (i + 0.5) * dz
      local D = p >= 1 and depth or F + (depth - F) * p
      sum = sum + (D / F) ^ 2 * dz
    end
  end
  return sum / (Field.Z_SPAN * self.spanX * self.spanY)
end

return Field
