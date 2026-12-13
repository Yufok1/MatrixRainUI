-- MatrixRainUI core: the rain field, in plain Lua 5.1 (no WoW API calls).
--
-- This follows Matrix Rain Omni (Yufok1/Matrix-Rain-HTML-Background, 9b00bc8)
-- in its default view: one stream per 10 px column, half the columns on,
-- 35 ms character steps, per-stream speed 0.7-1.3, the 3D camera's fixed view
-- with its repeating world lattice, and 40-step trails that never move.
-- Units are screen pixels, like the browser's CSS pixels.
local _, ns = ...
ns = ns or {}

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local Field = {}
Field.__index = Field
ns.Field = Field

-- Reference constants (matrix-rain-utility-suite.html, rain-camera.js,
-- rain-camera-gpu.js, trails/rain-trail-lengths.js).
Field.FOCAL = 500             -- rainFocalLength
Field.NEAR, Field.FAR = 40, 2000
Field.Z_MIN, Field.Z_SPAN = 500 / 8, 500   -- lattice depth cell
Field.PAD = 160               -- lattice cell = viewport + 160
Field.COLUMN = 10             -- fixed column pitch
Field.FONT = 10               -- default character size
Field.STEP_MS = 35            -- default speed
Field.DENSITY = 50            -- percent of columns on
Field.LIFE = 40               -- trail length in steps
Field.LEVELS = { 1, .68, .45, .29, .18, .105, .06, .032 }
Field.DIRECTIONS = { down = { 0, 1, 0 }, up = { 0, -1, 0 }, right = { 1, 0, 0 },
  left = { -1, 0, 0 }, away = { 0, 0, 1 }, toward = { 0, 0, -1 } }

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

-- Fade for a glyph of a given age (0 = newest), stepped as in the reference.
function Field.level(age, life)
  life = life or Field.LIFE
  if age >= life or age < 0 then return 0 end
  local stage = floor(age / life * 8) + 1
  return Field.LEVELS[stage > 8 and 8 or stage]
end

function Field.new(opts)
  opts = opts or {}
  local self = setmetatable({}, Field)
  self.glyphCount = opts.glyphCount or 71
  self.random = rng(opts.seed or 20261213)
  self.density = opts.density or Field.DENSITY
  self.font = opts.font or Field.FONT
  self.life = Field.LIFE
  self.direction = "down"
  -- Glyph color as drawn (reference #00ff41 at the canvas's 80% opacity over
  -- black); each mark keeps the color it was stamped with.
  self.r, self.g, self.b = 0, 0.8, 0.8 * 65 / 255
  self.frame = 0
  -- Marks by birth frame: ring of LIFE+1 slots, each a set of flat arrays
  -- sized to the stream count, so stepping allocates nothing.
  self.slots = {}
  for i = 0, self.life do
    self.slots[i] = { n = 0, stream = {}, x = {}, y = {}, z = {}, glyph = {}, dx = {}, dy = {}, dz = {}, r = {}, g = {}, b = {} }
  end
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
  self.X, self.Y, self.Z, self.speed = self.X or {}, self.Y or {}, self.Z or {}, self.speed or {}
  self.lastX, self.lastY, self.lastZ, self.stamped = self.lastX or {}, self.lastY or {}, self.lastZ or {}, self.stamped or {}
  self.PX, self.PY, self.PZ = self.PX or {}, self.PY or {}, self.PZ or {}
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
  end
  for i = columns + 1, #self.X do self.X[i], self.Y[i], self.Z[i], self.speed[i] = nil, nil, nil, nil end
  -- Stable shuffled column order; density turns on the first n of it.
  local order = {}
  for i = 1, columns do order[i] = i end
  for i = columns, 2, -1 do
    local j = floor(r() * i) + 1
    order[i], order[j] = order[j], order[i]
  end
  self.order = order
  self:setDensity(self.density)
  for i = 0, self.life do self.slots[i].n = 0 end
  self.resized = (self.resized or 0) + 1
end

-- Color from a "#rrggbb" string, as the reference's color picker gives it.
function Field:setColor(hex)
  local r, g, b = hex:match("^#?(%x%x)(%x%x)(%x%x)$")
  if not r then return false end
  self.r, self.g, self.b = tonumber(r, 16) / 255 * 0.8, tonumber(g, 16) / 255 * 0.8, tonumber(b, 16) / 255 * 0.8
  return true
end

function Field:setDensity(percent)
  self.density = percent
  local active = max(1, floor(self.columns * percent / 100 + 0.5))
  self.active = {}
  for k = 1, active do self.active[k] = self.order[k] end
  table.sort(self.active)
end

-- A turn discards the step that was not yet drawn: the last visible glyph
-- becomes the joint (prepareRainMotion).
function Field:setDirection(direction)
  if not Field.DIRECTIONS[direction] or direction == self.direction then return false end
  self.direction = direction
  for i = 1, self.columns do
    if self.stamped[i] then
      self.X[i], self.Y[i], self.Z[i] = self.lastX[i], self.lastY[i], self.lastZ[i]
      self.PX[i], self.PY[i], self.PZ[i] = 0, 0, 0
    end
  end
  return true
end

function Field:slot(frame) return self.slots[frame % (self.life + 1)] end

-- One character step: every active stream stamps a glyph at its head, then
-- the head advances one character (scaled by the stream's speed).
function Field:step()
  local frame = self.frame
  local s = self:slot(frame)
  local d = Field.DIRECTIONS[self.direction]
  local ux, uy, uz = d[1], d[2], d[3]
  local r, count, font = self.random, self.glyphCount, self.font
  local sx, sy, ZMIN, ZSPAN = self.spanX, self.spanY, Field.Z_MIN, Field.Z_SPAN
  local X, Y, Z, PX, PY, PZ = self.X, self.Y, self.Z, self.PX, self.PY, self.PZ
  local n = 0
  local active = self.active
  for k = 1, #active do
    local i = active[k]
    local x, y, z = X[i], Y[i], Z[i]
    n = n + 1
    s.stream[n] = i
    s.x[n] = wrap(x, sx)
    s.y[n] = wrap(y, sy)
    s.z[n] = wrap(z, ZSPAN, ZMIN)
    s.glyph[n] = floor(r() * count) + 1
    s.r[n], s.g[n], s.b[n] = self.r, self.g, self.b
    -- The newest glyph slides in from the previous stamp (smooth motion).
    if self.stamped[i] then s.dx[n], s.dy[n], s.dz[n] = PX[i], PY[i], PZ[i]
    else s.dx[n], s.dy[n], s.dz[n] = 0, 0, 0 end
    self.lastX[i], self.lastY[i], self.lastZ[i], self.stamped[i] = x, y, z, true
    local step = font * self.speed[i]
    PX[i], PY[i], PZ[i] = ux * step, uy * step, uz * step
    -- Heads stay inside one lattice cell so numbers stay small; marks are
    -- wrapped into the lattice anyway, so this changes nothing on screen.
    X[i] = wrap(x + PX[i], sx)
    Y[i] = wrap(y + PY[i], sy)
    Z[i] = wrap(z + PZ[i], ZSPAN, ZMIN)
  end
  s.n = n
  self.frame = frame + 1
  return n
end

-- Live marks sorted by trail stage (the 8 fade levels) and into a grid
-- over one lattice cell, rebuilt once per step, so a turning camera can skip
-- whole blocks of the cell it cannot see, and look less far for dim stages.
-- g[stage][b] holds birth[i], n[i] for i = 1..count.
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
  local life = self.life
  for age = 0, life - 1 do
    local birth = self.frame - 1 - age
    if birth < 0 then break end
    local stage = g[floor(age / life * 8) + 1]
    local s = self:slot(birth)
    local X, Y, Z = s.x, s.y, s.z
    for n = 1, s.n do
      local bx = floor((X[n] - g.x0) / g.dx); if bx < 0 then bx = 0 elseif bx >= GX then bx = GX - 1 end
      local by = floor((Y[n] - g.y0) / g.dy); if by < 0 then by = 0 elseif by >= GY then by = GY - 1 end
      local bz = floor((Z[n] - g.z0) / g.dz); if bz < 0 then bz = 0 elseif bz >= GZ then bz = GZ - 1 end
      local cell = stage[(bz * GY + by) * GX + bx + 1]
      local c = cell.count + 1
      cell.count = c
      cell.birth[c], cell.n[c] = birth, n
    end
  end
  return g
end

-- Visit every on-screen copy of one mark that touches a screen rectangle.
-- rect = { left, top, right, bottom } in field pixels, y down. bounds =
-- glyph box in em units { left, top, right, bottom } (y up, like font metrics).
-- visit(sx, sy, size, depth, frustumAlpha) gets the glyph's baseline origin.
function Field:copies(x, y, z, rect, bounds, visit)
  local F, near, far = Field.FOCAL, Field.NEAR, Field.FAR
  local cx, cy, spanX, spanY = self.cx, self.cy, self.spanX, self.spanY
  local font = self.font
  local bl, bt, br, bb = bounds[1], bounds[2], bounds[3], bounds[4]
  local rl, rt, rr, rb = rect[1], rect[2], rect[3], rect[4]
  local visited = 0
  for iz = ceil((near - z) / Field.Z_SPAN), floor((far - z) / Field.Z_SPAN) do
    local depth = z + iz * Field.Z_SPAN
    if depth > near and depth < far then
      local scale = F / depth
      local size = font * scale
      -- frustum fade (rain-camera-gpu.js): smoothstep(near, near+40) * (1 - smoothstep(far-300, far))
      local a = (depth - near) / 40
      a = a < 0 and 0 or (a > 1 and 1 or a)
      local fade = a * a * (3 - 2 * a)
      local b = (depth - (far - 300)) / 300
      b = b < 0 and 0 or (b > 1 and 1 or b)
      fade = fade * (1 - b * b * (3 - 2 * b))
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

return Field
