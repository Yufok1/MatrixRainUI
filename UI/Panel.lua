-- MatrixRainUI panel: draws the shared rain field behind one game window.
--
-- Every glyph mark in the reference stays where it was stamped and only
-- fades, so each on-screen copy here is one texture, placed once at birth.
-- Textures are grouped by birth step under 41 "cohort" frames; a cohort's
-- frame alpha is the trail fade for its age, so a whole step's worth of
-- glyphs dims with one SetAlpha. Only the newest cohort moves, sliding from
-- the previous stamp as the reference's smooth motion does.
local _, ns = ...
ns = ns or {}

local Field, Glyphs, Camera = ns.Field, ns.Glyphs, ns.Camera
local floor, ceil = math.floor, math.ceil

local Panel = {}
Panel.__index = Panel
ns.Panel = Panel

local RING = Field.LIFE + 1
local BOX = Glyphs.box                       -- left, top, right, bottom in em (y up)
local BACKFILL_PER_FRAME = 4000              -- copies placed per frame when a window opens

-- Textures live in the cohort frame they were made on and are reused there
-- step after step, so placing a glyph usually costs three client calls
-- (texture coordinates, size, position). Anything that did not change since
-- the texture's last use is not set again. Draw order among glyphs does not
-- matter: one color blended over itself gives the same result in any order.
local created = 0
function Panel.stats() return created end

-- Level of detail. Glyphs up to 24 screen pixels use the texture made for
-- their exact whole-pixel size and sit on whole pixels, so each pixel shows
-- what the reference shader computes for it: crisp, no blur. Larger glyphs
-- use the next texture up, scaled down a little.
local LODS = Glyphs.lods
local exact, EXACT_MAX = {}, 0
for i, lod in ipairs(LODS) do
  lod.index = i
  if i == 1 or lod.em == LODS[i - 1].em + 1 then
    exact[lod.em] = lod
    EXACT_MAX = lod.em
  end
end
local EXACT_MIN = LODS[1].em
local function pickLod(size)
  local em = floor(size + 0.5)
  if em <= EXACT_MAX then
    if em < EXACT_MIN then em = EXACT_MIN end
    return exact[em], true
  end
  for i = 1, #LODS do
    if LODS[i].em >= size then return LODS[i], false end
  end
  return LODS[#LODS], false
end
Panel.pickLod = pickLod

-- Texture coordinates for glyph g in a level of detail.
local coords = {}
for i, lod in ipairs(LODS) do
  coords[i] = {}
  local cu, cv = lod.cell / lod.width, lod.cell / lod.height
  for g = 1, Glyphs.count do
    local col, row = (g - 1) % lod.columns, floor((g - 1) / lod.columns)
    coords[i][g] = { col * cu, (col + 1) * cu, row * cv, (row + 1) * cv }
  end
end

-- Panel -----------------------------------------------------------------------
-- rain: the shared state (field, color, strength, unitsPerPixel lookup)
function Panel.new(rain, window)
  local self = setmetatable({ rain = rain, window = window, cohorts = {}, live = 0, backlog = {}, backlogN = 0 }, Panel)
  local frame = CreateFrame("Frame", nil, window)
  frame:SetAllPoints(window)
  if frame.SetClipsChildren then frame:SetClipsChildren(true) end
  local back = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  back:SetAllPoints(frame)
  back:SetColorTexture(0, 0, 0, 1)
  self.frame, self.back = frame, back
  for i = 0, RING - 1 do
    local c = CreateFrame("Frame", nil, frame)
    c:SetAllPoints(frame)
    c.textures, c.n, c.used, c.birth, c.alpha = {}, 0, 0, -1, -1
    self.cohorts[i] = c
  end
  self.rect = { 0, 0, 0, 0 }
  self:levels()
  return self
end

-- Black backdrop under the rain, rain under everything the window draws:
-- backdrop two levels below the window, glyphs one below. A window with too
-- low a level shares its level with the glyphs (only its hidden background
-- art and its own title text sit there).
function Panel:levels()
  local level = self.window:GetFrameLevel()
  if level == self.windowLevel then return end
  self.windowLevel = level
  local back = level >= 2 and level - 2 or 0
  local rain = level >= 1 and level - 1 or 0
  if rain <= back then rain = back + 1 end
  self.frame:SetFrameLevel(back)
  for i = 0, RING - 1 do self.cohorts[i]:SetFrameLevel(rain) end
end

-- Field pixels covered by the panel, and field pixels per panel unit.
function Panel:measure()
  self:levels()
  local f = self.frame
  local left, top, right, bottom = f:GetLeft(), f:GetTop(), f:GetRight(), f:GetBottom()
  if not (left and top and right and bottom) then return false end
  local k = self.rain:pixelsPerUnit(f:GetEffectiveScale())
  local H = self.rain.field.height
  local r = self.rect
  local changed = self.k ~= k or r[1] ~= left * k or r[2] ~= H - top * k or r[3] ~= right * k or r[4] ~= H - bottom * k
  self.k = k
  r[1], r[2], r[3], r[4] = left * k, H - top * k, right * k, H - bottom * k
  return changed
end

-- Hide a cohort's textures (window closed or moved).
function Panel:clearCohort(c)
  local list = c.textures
  for i = 1, c.used do list[i]:Hide() end
  if c.byKey then
    for i = 1, c.made or 0 do list[i]:Hide() end
    c.byKey, c.active, c.spare, c.free, c.nfree, c.key = nil, nil, nil, nil, 0, nil
  end
  self.live = self.live - c.n
  c.n, c.used, c.birth = 0, 0, -1
end

function Panel:clear()
  for i = 0, RING - 1 do self:clearCohort(self.cohorts[i]) end
  self.backlogN = 0
end

-- Put texture t where a glyph of `size` field pixels with its baseline
-- origin at px,py (field pixels, y down) belongs: on whole screen pixels.
local function position(self, c, t, px, py, size)
  local ratio, k, rect = self.rain.ratio, self.k, self.rect
  local unit = k * ratio                          -- screen pixels per panel unit
  local lod, isExact = pickLod(size * ratio)
  local edge, left, top
  if isExact then
    local em = lod.em
    edge = lod.cell
    left = floor(px * ratio + BOX[1] * em + 0.5)
    top = floor(py * ratio - BOX[2] * em + 0.5)
  else
    local s = size * ratio
    edge = s * lod.cell / lod.em
    left = floor(px * ratio + BOX[1] * s + 0.5)
    top = floor(py * ratio - BOX[2] * s + 0.5)
  end
  local cell = edge
  edge = edge / unit
  if t.edge ~= edge then
    t:SetSize(edge, edge)
    t.edge = edge
  end
  t.sx, t.sy, t.sw = left, top, cell
  local ox, oy = (left - rect[1] * ratio) / unit, -(top - rect[2] * ratio) / unit
  if t.ox ~= ox or t.oy ~= oy then
    t:SetPoint("TOPLEFT", c, "TOPLEFT", ox, oy)
    t.ox, t.oy = ox, oy
  end
  return lod
end

-- Behind text the rain is kept dim (Panel:setQuiet): a glyph whose middle
-- falls inside one of the panel's quiet boxes (screen pixels) shows at DIM.
Panel.DIM = 0.22
local function quietAt(self, t)
  local q = self.quiet
  if not q or q.n == 0 then return 1 end
  local x, y = t.sx + t.sw * 0.5, t.sy + t.sw * 0.5
  for i = 1, q.n do
    local b = q[i]
    if x >= b[1] and x <= b[3] and y >= b[2] and y <= b[4] then return Panel.DIM end
  end
  return 1
end

local function setFade(self, t, fade)
  t.base = fade
  local q = self.quiet
  local a = fade
  if q and q.n > 0 then a = fade * quietAt(self, t) end
  if t.fade ~= a then
    t:SetAlpha(a)
    t.fade = a
  end
end

-- Place copy number n of cohort c.
local function place(self, c, n, px, py, size, depth, fade, glyph, r, g, b)
  local t = c.textures[n]
  if not t then
    t = c:CreateTexture(nil, "ARTWORK")
    created = created + 1
    c.textures[n] = t
    t:ClearAllPoints()
  end
  local lod = position(self, c, t, px, py, size)
  if t.lod ~= lod then
    t:SetTexture(lod.file)
    t.lod = lod
  end
  local uv = coords[lod.index][glyph]
  if t.uv ~= uv then
    t:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
    t.uv = uv
  end
  t.glyph = glyph
  if t.r ~= r or t.g ~= g or t.b ~= b then
    t:SetVertexColor(r, g, b)
    t.r, t.g, t.b = r, g, b
  end
  setFade(self, t, fade)
  if n > c.used then t:Show() end
  return t
end

-- Draw every copy of the marks born at `birth` that touch this panel.
-- One visitor for all marks, fed through upvalues, so filling allocates nothing.
local cur, curC, curGlyph, curR, curG, curB, curDX, curDY, curDZ, curNewest, curCount
local curF, curCX, curCY
local function visit(px, py, size, depth, fade)
  curCount = curCount + 1
  local t = place(cur, curC, curCount, px, py, size, depth, fade, curGlyph, curR, curG, curB)
  if curNewest then
    local scale = curF / depth
    t.vx, t.vy, t.vz = (px - curCX) / scale, (py - curCY) / scale, depth
    t.dx, t.dy, t.dz = curDX, curDY, curDZ
  else
    t.vz = nil
  end
end

function Panel:fill(birth, newest)
  local field = self.rain.field
  local s = field:slot(birth)
  local c = self.cohorts[birth % RING]
  self.live = self.live - c.n
  c.birth = birth
  cur, curC, curNewest, curCount = self, c, newest, 0
  curF, curCX, curCY = Field.FOCAL, field.cx, field.cy
  local rect = self.rect
  for n = 1, s.n do
    curGlyph, curR, curG, curB = s.glyph[n], s.r[n], s.g[n], s.b[n]
    curDX, curDY, curDZ = s.dx[n], s.dy[n], s.dz[n]
    field:copies(s.x[n], s.y[n], s.z[n], rect, BOX, visit)
  end
  cur, curC = nil, nil
  -- textures left over from this cohort's last use
  local list = c.textures
  for i = curCount + 1, c.used do list[i]:Hide() end
  if curCount > c.used or curCount < c.used then c.used = curCount end
  c.n = curCount
  self.live = self.live + curCount
  return curCount
end

-- Slide the newest cohort: drawn at location - delta * (1 - phase).
function Panel:slide(birth, phase)
  local c = self.cohorts[birth % RING]
  if c.birth ~= birth then return end
  local field = self.rain.field
  local F, cx, cy, font = Field.FOCAL, field.cx, field.cy, field.font
  local back = 1 - phase
  for i = 1, c.n do
    local t = c.textures[i]
    if t.vz then
      local depth = t.vz - t.dz * back
      if depth > Field.NEAR then
        local scale = F / depth
        local lod = position(self, c, t, cx + (t.vx - t.dx * back) * scale, cy + (t.vy - t.dy * back) * scale, font * scale)
        if t.lod ~= lod then
          t:SetTexture(lod.file)
          t.lod = lod
          local uv = coords[lod.index][t.glyph]
          t:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
          t.uv = uv
        end
        setFade(self, t, t.base or 1)
      end
    end
  end
end

-- Text boxes the rain stays dim behind: `texts` are font strings (and
-- SimpleHTML frames) from Windows.blacken. Each becomes a box in screen
-- pixels, padded a little; boxes that touch are joined, so a block of
-- lines gets one calm area. Glyphs already drawn are updated at once.
Panel.QUIET_PAD = 6
local function sameBoxes(a, b)
  if a.n ~= b.n then return false end
  for i = 1, a.n do
    local x, y = a[i], b[i]
    for k = 1, 4 do if x[k] ~= y[k] then return false end end
  end
  return true
end

function Panel:setQuiet(texts)
  local rain = self.rain
  local ratio, H = rain.ratio, rain.field.height
  local pad = self.QUIET_PAD * ratio
  local boxes = { n = 0 }
  for i = 1, texts and #texts or 0 do
    local fs = texts[i]
    local l, t, r, b = fs:GetLeft(), fs:GetTop(), fs:GetRight(), fs:GetBottom()
    if l and t and r and b and r > l and t > b then
      local k = rain:pixelsPerUnit(fs:GetEffectiveScale()) * ratio
      boxes.n = boxes.n + 1
      boxes[boxes.n] = { floor(l * k - pad), floor(H * ratio - t * k - pad), ceil(r * k + pad), ceil(H * ratio - b * k + pad) }
    end
  end
  -- join boxes that touch or overlap until none do
  local joined = true
  while joined do
    joined = false
    for i = 1, boxes.n do
      local a = boxes[i]
      for j = boxes.n, i + 1, -1 do
        local b = boxes[j]
        if a[1] <= b[3] and b[1] <= a[3] and a[2] <= b[4] and b[2] <= a[4] then
          a[1], a[2] = math.min(a[1], b[1]), math.min(a[2], b[2])
          a[3], a[4] = math.max(a[3], b[3]), math.max(a[4], b[4])
          table.remove(boxes, j)
          boxes.n = boxes.n - 1
          joined = true
        end
      end
    end
  end
  local old = self.quiet or { n = 0 }
  if sameBoxes(old, boxes) then return false end
  self.quiet = boxes
  for i = 0, RING - 1 do
    local c = self.cohorts[i]
    local list = c.textures
    for n = 1, math.max(c.used, c.made or 0) do
      local t = list[n]
      if t and t.sx then setFade(self, t, t.base or 1) end
    end
  end
  return true
end

-- A step's glyphs are gone once they are LIFE steps old. Their textures stay
-- shown but invisible (cohort alpha 0) until the next step reuses them.
function Panel:retire(birth)
  local c = self.cohorts[birth % RING]
  if c.birth == birth then
    self.live = self.live - c.n
    c.n, c.birth = 0, -1
    if c.alpha ~= 0 then c.alpha = 0; c:SetAlpha(0) end
  end
end

-- Settle the cohort that just stopped being the newest at its stamp.
function Panel:settle(birth)
  local c = self.cohorts[birth % RING]
  if c.birth ~= birth then return end
  self:slide(birth, 1)
  for i = 1, c.n do c.textures[i].vz = nil end
end

-- Trail fade: one alpha per cohort.
function Panel:fade(newestBirth, strength)
  for i = 0, RING - 1 do
    local c = self.cohorts[i]
    local a = 0
    if c.birth >= 0 then a = Field.level(newestBirth - c.birth) * strength end
    if a ~= c.alpha then
      c.alpha = a
      c:SetAlpha(a)
    end
  end
end

-- Rebuild from the field's history (window opened, moved or resized).
-- Newest first, so the bright heads appear at once and the dim tails follow.
function Panel:rebuild()
  self:clear()
  self:measure()
  local field = self.rain.field
  local newest = field.frame - 1
  local n = 0
  for age = 0, Field.LIFE - 1 do
    local birth = newest - age
    if birth >= 0 then
      n = n + 1
      self.backlog[n] = birth
    end
  end
  self.backlogN, self.backlogAt = n, 1
end

function Panel:drainBacklog(newest)
  local budget = BACKFILL_PER_FRAME
  while self.backlogN > 0 and self.backlogAt <= self.backlogN and budget > 0 do
    local birth = self.backlog[self.backlogAt]
    self.backlogAt = self.backlogAt + 1
    if newest - birth < Field.LIFE then
      budget = budget - self:fill(birth, birth == newest)
    end
  end
  if self.backlogAt > self.backlogN then self.backlogN = 0 end
end

-- Camera views (Corkscrew, Gyroscope, Showcase): the rain stays where it is
-- in its world and the camera turns around the point 500 units ahead, so
-- every copy lands somewhere new each redraw. Glyphs stay upright and flat
-- to the screen; depth changes only their position, font size and fade.
-- Cohorts are drawn newest first; once `cap` copies are placed the older,
-- dimmer cohorts are left out of that redraw.
local FADE_IN, FADE_OUT = Field.NEAR, Field.FAR - 300
local function frustum(depth)
  if depth >= FADE_IN + 40 then
    if depth <= FADE_OUT then return 1 end
    local b = (depth - FADE_OUT) / 300
    if b > 1 then return 0 end
    return 1 - b * b * (3 - 2 * b)
  end
  local a = (depth - FADE_IN) / 40
  if a < 0 then return 0 end
  return a * a * (3 - 2 * a)
end

-- In a camera view each copy keeps its own texture from redraw to redraw
-- (keyed by its mark and lattice cell), so a redraw usually costs one
-- position call per copy that crossed a screen pixel, and nothing else.
local function camTexture(self, c, key)
  local t = c.byKey[key]
  if t then return t, false end
  if c.nfree > 0 then
    t = c.free[c.nfree]
    c.free[c.nfree] = nil
    c.nfree = c.nfree - 1
  else
    c.made = (c.made or 0) + 1
    t = c.textures[c.made]
    if not t then
      t = c:CreateTexture(nil, "ARTWORK")
      created = created + 1
      c.textures[c.made] = t
      t:ClearAllPoints()
    end
    t:Hide()
    t.hidden, t.stamp = true, nil
  end
  c.byKey[key] = t
  t.key = key
  return t, true
end

local function camPlace(self, c, t, px, py, size, fade, glyph, r, g, b, stamp)
  local lod = position(self, c, t, px, py, size)
  if t.lod ~= lod then
    t:SetTexture(lod.file)
    t.lod = lod
  end
  local uv = coords[lod.index][glyph]
  if t.uv ~= uv then
    t:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
    t.uv = uv
  end
  t.glyph = glyph
  if t.r ~= r or t.g ~= g or t.b ~= b then
    t:SetVertexColor(r, g, b)
    t.r, t.g, t.b = r, g, b
  end
  setFade(self, t, fade)
  if t.stamp == nil or t.hidden then t:Show(); t.hidden = false end
  t.stamp = stamp
end

-- Lattice cell id for a key: cells span at most +-15 in x and y, +-15 in z.
local function cellId(o) return (o[4] + 16) * 1024 + (o[5] + 16) * 32 + (o[6] + 16) end

-- Copies dimmer than this (trail level x depth fade x size in screen
-- pixels) are left out while the camera turns: by count they are most of
-- the far specks, by light about 3%. The floor rises if a window would
-- still need more than `cap` copies, and sinks back when it can.
local LIGHT = 0.5

local orbitCohort = {}       -- birth -> cohort, for this redraw
local levelOf = {}
local planes = { {}, {}, {}, {}, {}, {} }
local nw = { {}, {}, {}, {}, {}, {} }
local reach = {}

function Panel:orbit(newest, phase, R, cap)
  local field = self.rain.field
  local ratio = self.rain.ratio
  local tiles = self.tiles
  if not tiles then tiles = {}; self.tiles = tiles end
  local rect = self.rect
  local F, cx0, cy0, font, NEAR, FAR = Field.FOCAL, field.cx, field.cy, field.font, Field.NEAR, Field.FAR
  Camera.planes(field, rect, BOX, font, NEAR, FAR, planes)
  local grids = field:grid()
  local grid = grids
  local R1, R2, R3, R4, R5, R6, R7, R8, R9 = R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9]
  local bl, bt, br, bb = BOX[1], BOX[2], BOX[3], BOX[4]
  local rl, rt, rr, rb = rect[1], rect[2], rect[3], rect[4]
  local back = 1 - phase
  local light = (self.light or LIGHT) / ratio
  self.orbitStamp = (self.orbitStamp or 0) + 1
  local stamp = self.orbitStamp

  -- Cohorts: who holds which birth this redraw.
  for age = 0, RING - 1 do
    local birth = newest - age
    local c = self.cohorts[birth % RING]
    if not c.byKey then
      -- first camera redraw on this cohort: drop what fixed drawing left
      local list = c.textures
      for i = 1, c.used do list[i]:Hide() end
      c.made, c.used = c.used, 0
      for i = 1, c.made do list[i].hidden = true; list[i].stamp = nil end
      c.byKey, c.free, c.nfree = {}, {}, 0
      for i = c.made, 1, -1 do c.nfree = c.nfree + 1; c.free[c.nfree] = list[i] end
      c.active, c.spare, c.nactive = {}, {}, 0
    end
    local drawn = birth >= 0 and age < Field.LIFE
    if c.birth ~= birth or not drawn then
      local act = c.active
      for i = 1, c.nactive do
        local t = act[i]
        act[i] = nil
        c.byKey[t.key] = nil
        if not t.hidden then t:Hide(); t.hidden = true end
        c.nfree = c.nfree + 1
        c.free[c.nfree] = t
      end
      c.nactive = 0
      self.live = self.live - c.n
      c.n = 0
      c.birth = drawn and birth or -1
    end
    c.count = 0
    if drawn then
      orbitCohort[birth] = c
      levelOf[birth] = Field.level(age)
    end
  end

  -- World-space planes (pivot-relative coordinates, +F on z) so blocks of
  -- the grid can be tested with a few adds per plane: first 2x2x2 blocks,
  -- then the buckets inside the blocks that pass.
  local gx, gy, gz = grid.nx, grid.ny, grid.nz
  local pad = font * 1.3          -- the newest glyphs slide up to one step
  local fx, fy, fz = grid.dx / 2 + pad, grid.dy / 2 + pad, grid.dz / 2 + pad
  local kx, ky, kz = grid.dx + pad, grid.dy + pad, grid.dz + pad
  for p = 1, 6 do
    local P, W = planes[p], nw[p]
    local a, b, c = P[1], P[2], P[3]
    local wx, wy, wz = a * R1 + b * R4 + c * R7, a * R2 + b * R5 + c * R8, a * R3 + b * R6 + c * R9
    W[1], W[2], W[3] = wx, wy, wz
    local ax, ay, az = wx < 0 and -wx or wx, wy < 0 and -wy or wy, wz < 0 and -wz or wz
    W.d = P.d + c * F - wz * F + wx * grid.x0 + wy * grid.y0 + wz * grid.z0
    W.fine = ax * fx + ay * fy + az * fz
    W.block = ax * kx + ay * ky + az * kz
    W.sx, W.sy, W.sz = wx * grid.dx, wy * grid.dy, wz * grid.dz
  end
  local W1, W2, W3, W4, W5, W6 = nw[1], nw[2], nw[3], nw[4], nw[5], nw[6]
  local a1, a2, a3, a4, a5, a6 = W1.sx, W2.sx, W3.sx, W4.sx, W5.sx, W6.sx
  local c1, c2, c3, c4, c5, c6 = W1.sy, W2.sy, W3.sy, W4.sy, W5.sy, W6.sy
  local e1, e2, e3, e4, e5, e6 = W1.sz, W2.sz, W3.sz, W4.sz, W5.sz, W6.sz
  local slots = field.slots
  local ringN = field.life + 1

  local examined = 0
  -- How far each trail stage can reach and still clear the light floor.
  local farthest = NEAR
  for st = 1, 8 do
    local r = FAR
    if light > 0 then
      local d = Field.LEVELS[st] * font * F / light
      if d < r then r = d end
    end
    reach[st] = r
    if r > farthest then farthest = r end
  end
  local P6 = planes[6]
  P6.d = farthest
  local d6 = W6.d - FAR                       -- plane 6 without its far term
  local tn = farthest > NEAR and Camera.tiles(R, field, planes, NEAR, farthest, tiles) or 0
  local gpad = font * 1.3
  local f1, f2, f3, f4, f5, f6 = W1.fine, W2.fine, W3.fine, W4.fine, W5.fine, W6.fine
  for k = 1, tn do
    local o = tiles[k]
    local ox, oy, oz = o[1], o[2], o[3]
    local id = cellId(o)
    local tx, ty, tz = o[7], o[8], o[9]
    local b1 = W1[1] * tx + W1[2] * ty + W1[3] * tz + W1.d + f1 + 0.5 * a1
    local b2 = W2[1] * tx + W2[2] * ty + W2[3] * tz + W2.d + f2 + 0.5 * a2
    local b3 = W3[1] * tx + W3[2] * ty + W3[3] * tz + W3.d + f3 + 0.5 * a3
    local b4 = W4[1] * tx + W4[2] * ty + W4[3] * tz + W4.d + f4 + 0.5 * a4
    local b5 = W5[1] * tx + W5[2] * ty + W5[3] * tz + W5.d + f5 + 0.5 * a5
    local b6 = W6[1] * tx + W6[2] * ty + W6[3] * tz + d6 + f6 + 0.5 * a6
    -- only the part of the grid inside the view's world bounds
    local xlo = floor((tiles.minx - gpad - tx - grid.x0) / grid.dx)
    local xhi = floor((tiles.maxx + gpad - tx - grid.x0) / grid.dx)
    local ylo = floor((tiles.miny - gpad - ty - grid.y0) / grid.dy)
    local yhi = floor((tiles.maxy + gpad - ty - grid.y0) / grid.dy)
    local zlo = floor((tiles.minz - gpad - tz - grid.z0) / grid.dz)
    local zhi = floor((tiles.maxz + gpad - tz - grid.z0) / grid.dz)
    if xlo < 0 then xlo = 0 end; if xhi > gx - 1 then xhi = gx - 1 end
    if ylo < 0 then ylo = 0 end; if yhi > gy - 1 then yhi = gy - 1 end
    if zlo < 0 then zlo = 0 end; if zhi > gz - 1 then zhi = gz - 1 end
    -- Each plane is linear in the bucket indices, so in every row of
    -- buckets along x the ones in view form one interval.
    for bz = zlo, zhi do
      local zz = bz + 0.5
      for by = ylo, yhi do
        local yy = by + 0.5
        local lo, hi = xlo, xhi
        local v
        v = b1 + yy * c1 + zz * e1
        if a1 > 0 then local m = ceil(-v / a1); if m > lo then lo = m end elseif a1 < 0 then local m = floor(-v / a1); if m < hi then hi = m end elseif v < 0 then hi = -1 end
        v = b2 + yy * c2 + zz * e2
        if a2 > 0 then local m = ceil(-v / a2); if m > lo then lo = m end elseif a2 < 0 then local m = floor(-v / a2); if m < hi then hi = m end elseif v < 0 then hi = -1 end
        v = b3 + yy * c3 + zz * e3
        if a3 > 0 then local m = ceil(-v / a3); if m > lo then lo = m end elseif a3 < 0 then local m = floor(-v / a3); if m < hi then hi = m end elseif v < 0 then hi = -1 end
        v = b4 + yy * c4 + zz * e4
        if a4 > 0 then local m = ceil(-v / a4); if m > lo then lo = m end elseif a4 < 0 then local m = floor(-v / a4); if m < hi then hi = m end elseif v < 0 then hi = -1 end
        v = b5 + yy * c5 + zz * e5
        if a5 > 0 then local m = ceil(-v / a5); if m > lo then lo = m end elseif a5 < 0 then local m = floor(-v / a5); if m < hi then hi = m end elseif v < 0 then hi = -1 end
        if lo <= hi then
          local v6 = b6 + yy * c6 + zz * e6
          local row = (bz * gy + by) * gx + 1
          -- stages reach less far as they dim, so once one is out of
          -- view here the dimmer ones are too
          local inv = a6 ~= 0 and 1 / a6 or 0
          local lastReach, slo, shi = -1, lo, hi
          for st = 1, 8 do
            local r = reach[st]
            if r ~= lastReach then
              lastReach, slo, shi = r, lo, hi
              local w = v6 + r
              if a6 > 0 then local m = ceil(-w * inv); if m > slo then slo = m end elseif a6 < 0 then local m = floor(-w * inv); if m < shi then shi = m end elseif w < 0 then shi = -1 end
            end
            if slo > shi then break end
            do
              local stageGrid = grids[st]
              for bx = slo, shi do
                local bucket = stageGrid[row + bx]
                if bucket.count > 0 then
                local births, ns = bucket.birth, bucket.n
                  examined = examined + bucket.count
                  for i = 1, bucket.count do
                    local birth, n = births[i], ns[i]
                    local s = slots[birth % ringN]
                    local x, y, z = s.x[n], s.y[n], s.z[n] - F
                    if birth == newest then x, y, z = x - s.dx[n] * back, y - s.dy[n] * back, z - s.dz[n] * back end
                    local vz = R7 * x + R8 * y + R9 * z + F + oz
                    if vz > NEAR and vz < FAR and levelOf[birth] * font * F >= light * vz then
                      local scale = F / vz
                      local size = font * scale
                      local px = cx0 + (R1 * x + R2 * y + R3 * z + ox) * scale
                      if px + br * size >= rl and px + bl * size <= rr then
                        local py = cy0 + (R4 * x + R5 * y + R6 * z + oy) * scale
                        if py - bt * size <= rb and py - bb * size >= rt then
                          local fade = frustum(vz)
                          if levelOf[birth] * fade * size >= light then
                            local c = orbitCohort[birth]
                            local count = c.count + 1
                            c.count = count
                            local t = camTexture(self, c, n * 32768 + id)
                            camPlace(self, c, t, px, py, size, floor(fade * 64 + 0.5) / 64, s.glyph[n], s.r[n], s.g[n], s.b[n], stamp)
                            c.spare[count] = t
                          end
                        end
                      end
                    end
                  end


                end
              end
            end
          end
        end
      end
    end
  end
  self.examined = examined

  local total = 0
  -- Finish each cohort: copies that left the view go back to the pool.
  for age = 0, Field.LIFE - 1 do
    local birth = newest - age
    if birth < 0 then break end
    local c = orbitCohort[birth]
    local act = c.active
    for i = 1, c.nactive do
      local t = act[i]
      act[i] = nil
      if t.stamp ~= stamp then
        c.byKey[t.key] = nil
        if not t.hidden then t:Hide(); t.hidden = true end
        c.nfree = c.nfree + 1
        c.free[c.nfree] = t
      end
    end
    local count = c.count
    c.active, c.spare, c.nactive = c.spare, act, count
    self.live = self.live - c.n + count
    c.n = count
    total = total + count
    local a = levelOf[birth] * self.rain.strength
    if c.alpha ~= a then c.alpha = a; c:SetAlpha(a) end
    orbitCohort[birth], levelOf[birth] = nil, nil
  end
  -- Keep the work within `cap` (marks looked at + 3 per copy drawn) by
  -- raising the light floor; ease it back when there is room.
  local work = examined + 3 * total
  self.work = work
  local floorNow = self.light or LIGHT
  if work > cap then
    self.light = floorNow * 1.15
  elseif floorNow > LIGHT and work < cap * 0.75 then
    self.light = math.max(LIGHT, floorNow / 1.15)
  end
  return total
end
Panel.LIGHT = LIGHT

function Panel:destroy()
  self:clear()
  self.frame:Hide()
end

return Panel
