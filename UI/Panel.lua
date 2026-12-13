-- MatrixRainUI panel: draws the shared rain field behind one game window.
--
-- Every glyph mark in the reference stays where it was stamped and only
-- fades, so each on-screen copy here is one texture, placed once at birth.
-- Textures are grouped by birth step and trail-length class under "cohort"
-- frames; a cohort's frame alpha is the trail fade for its age, so a whole
-- step's worth of glyphs dims with one SetAlpha. Only the newest cohorts
-- move, sliding from the previous stamp as the reference's smooth motion does.
--
-- Each window looks at the rain from its own center: the vanishing point of
-- toward and away sits in the middle of the window, so forward reads as
-- coming at you in every window, not as sliding off to one side. Glyphs at
-- the focal depth keep their screen place, so neighbouring windows still
-- line up there.
local _, ns = ...
ns = ns or {}
local Safe = ns.Safe

local Field, Glyphs, Camera = ns.Field, ns.Glyphs, ns.Camera
local floor, ceil = math.floor, math.ceil

local Panel = {}
Panel.__index = Panel
ns.Panel = Panel

local RING = Field.RING
local BOX = Glyphs.box                       -- left, top, right, bottom in em (y up)
local BACKFILL_PER_FRAME = 4000              -- copies placed per frame when a window opens

local created = 0
function Panel.stats() return created end

-- Level of detail. Glyphs up to 32 screen pixels use the texture made for
-- their exact whole-pixel size: FreeType's pixel-fitted rendering, put on
-- whole screen pixels and sampled without filtering, so every screen pixel
-- shows exactly one rendered pixel and nothing is blurred. Larger glyphs use
-- the next texture up, scaled down a little.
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

-- Texture file and coordinates for glyph g in a level of detail.
local coords = {}
for i, lod in ipairs(LODS) do
  coords[i] = {}
  for p, page in ipairs(Glyphs.pages) do
    local tex = lod.pages[p]
    local cu, cv = lod.cell / tex.width, lod.cell / tex.height
    for k = 0, page.count - 1 do
      local col, row = k % tex.columns, floor(k / tex.columns)
      coords[i][page.first + k] = { col * cu, (col + 1) * cu, row * cv, (row + 1) * cv, tex.file, i <= #LODS and exact[lod.em] == lod }
    end
  end
end
Panel.coords = coords

local function setGlyph(t, uv)
  if t.file ~= uv[5] then
    -- whole-pixel sizes are drawn texel for pixel, without filtering
    t:SetTexture(uv[5], "CLAMP", "CLAMP", uv[6] and "NEAREST" or "LINEAR")
    t.file = uv[5]
  end
  if t.uv ~= uv then
    t:SetTexCoord(uv[1], uv[2], uv[3], uv[4])
    t.uv = uv
  end
end

local function newTexture(c)
  local t = c:CreateTexture(nil, "ARTWORK")
  created = created + 1
  -- this addon puts every glyph on whole pixels itself
  if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
  if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
  t:ClearAllPoints()
  return t
end

-- One pool of spare textures shared by every window. WoW never frees a
-- texture, so a cohort gives back what it no longer needs and the next one
-- that grows, in any window, takes from here: the rain holds about as many
-- textures as all open windows show at their busiest, not that many per
-- window it has ever opened.
local function take(self, c)
  local pool = self.pool
  local n = pool.n
  if n == 0 then
    pool.made = pool.made + 1
    return newTexture(c)
  end
  local t = pool[n]
  pool[n] = nil
  pool.n = n - 1
  if t.owner ~= c then
    t:SetParent(c)
    t.owner = c
    t.ox, t.oy = nil, nil        -- anchor again, to its new cohort
  end
  return t
end

local function give(self, t)
  if t:IsShown() then t:Hide() end
  t.vz, t.stamp, t.key, t.hidden = nil, nil, nil, true
  local pool = self.pool
  local n = pool.n + 1
  pool.n = n
  pool[n] = t
end
Panel.SLACK = 16           -- spare textures a camera cohort keeps for the next redraw

-- Panel -----------------------------------------------------------------------
-- rain: the shared state (field, color, strength, unitsPerPixel lookup)
function Panel.new(rain, window)
  local self = setmetatable({ rain = rain, window = window, cohorts = {}, list = {}, live = 0, backlog = {}, backlogN = 0,
    pool = rain.pool or { n = 0, made = 0 } }, Panel)
  local frame = CreateFrame("Frame", nil, window)
  frame:SetAllPoints(window)
  if frame.SetClipsChildren then frame:SetClipsChildren(true) end
  local back = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  back:SetAllPoints(frame)
  back:SetColorTexture(0, 0, 0, 1)
  self.frame, self.back = frame, back
  for i = 0, RING - 1 do self.cohorts[i] = {} end
  self.ring = (rain.field and rain.field:longest() or Field.MAX_LIFE) + 1
  self.rect = { 0, 0, 0, 0 }
  self.view = { 0, 0, 1 }
  self.shx, self.shy = 0, 0
  self:levels()
  return self
end

-- The cohort frame for one ring slot and trail class, made when first used.
function Panel:cohort(slot, cls)
  local set = self.cohorts[slot]
  local c = set[cls]
  if c then return c end
  c = CreateFrame("Frame", nil, self.frame)
  c:SetAllPoints(self.frame)
  c.textures, c.n, c.used, c.birth, c.alpha, c.slot, c.cls, c.count = {}, 0, 0, -1, -1, slot, cls, 0
  if self.rainLevel then c:SetFrameLevel(self.rainLevel) end
  set[cls] = c
  self.list[#self.list + 1] = c
  return c
end

-- Black backdrop under the rain, rain under everything the window draws:
-- backdrop two levels below the window, glyphs one below. A window with too
-- low a level shares its level with the glyphs (only its hidden background
-- art and its own title text sit there).
function Panel:levels()
  local level = Safe.method(1, self.window, "GetFrameLevel") or self.windowLevel or 1
  if level == self.windowLevel then return end
  self.windowLevel = level
  local back = level >= 2 and level - 2 or 0
  local rain = level >= 1 and level - 1 or 0
  if rain <= back then rain = back + 1 end
  self.frame:SetFrameLevel(back)
  self.rainLevel = rain
  for _, c in ipairs(self.list) do c:SetFrameLevel(rain) end
end

-- Field pixels covered by the panel, field pixels per panel unit, and the
-- window's own view: its center, and how far that is from the field's.
function Panel:measure()
  self:levels()
  local f = self.frame
  local left, top, right, bottom = Safe.rect(f)
  local scale = Safe.method(1, f, "GetEffectiveScale")
  if not (left and top and right and bottom and scale) then return false end
  local field = self.rain.field
  local k = self.rain:pixelsPerUnit(scale)
  local H = field.height
  local r = self.rect
  local changed = self.k ~= k or r[1] ~= left * k or r[2] ~= H - top * k or r[3] ~= right * k or r[4] ~= H - bottom * k
  self.k = k
  r[1], r[2], r[3], r[4] = left * k, H - top * k, right * k, H - bottom * k
  local v = self.view
  v[1], v[2] = (r[1] + r[3]) / 2, (r[2] + r[4]) / 2
  self.shx, self.shy = v[1] - field.cx, v[2] - field.cy
  return changed
end

-- Hide a cohort's textures (window closed or moved).
function Panel:clearCohort(c)
  local list = c.textures
  for i = #list, 1, -1 do give(self, list[i]); list[i] = nil end
  if c.byKey then
    for i = 1, c.nactive do give(self, c.active[i]) end
    for i = 1, c.nfree do give(self, c.free[i]) end
    c.byKey, c.active, c.spare, c.free, c.nfree, c.nactive, c.key = nil, nil, nil, nil, 0, 0, nil
  end
  self.live = self.live - c.n
  c.n, c.used, c.birth = 0, 0, -1
end

function Panel:clear()
  for _, c in ipairs(self.list) do self:clearCohort(c) end
  self.backlogN = 0
end

-- Put texture t where a glyph of `size` field pixels with its baseline
-- origin at px,py (field pixels, y down) belongs. The origin goes on a whole
-- screen pixel, and so does the cell around it.
local function position(self, c, t, px, py, size)
  local ratio, k, rect = self.rain.ratio, self.k, self.rect
  local unit = k * ratio                          -- screen pixels per panel unit
  local lod, isExact = pickLod(size * ratio)
  local edge, left, top
  if isExact then
    edge = lod.cell
    left = floor(px * ratio + 0.5) - lod.ox
    top = floor(py * ratio + 0.5) - lod.oy
  else
    local s = size * ratio / lod.em
    edge = lod.cell * s
    left = floor(px * ratio - lod.ox * s + 0.5)
    top = floor(py * ratio - lod.oy * s + 0.5)
  end
  t.sx, t.sy, t.sw = left, top, edge
  edge = edge / unit
  if t.edge ~= edge then
    t:SetSize(edge, edge)
    t.edge = edge
  end
  local ox, oy = (left - rect[1] * ratio) / unit, -(top - rect[2] * ratio) / unit
  if t.ox ~= ox or t.oy ~= oy then
    t:SetPoint("TOPLEFT", c, "TOPLEFT", ox, oy)
    t.ox, t.oy = ox, oy
  end
  return lod
end
Panel.position = position

-- Behind text the rain is kept dim (Panel:setQuiet): a glyph whose middle
-- falls inside one of the panel's quiet boxes (screen pixels) shows at DIM.
Panel.DIM = 0.22
local function quietAt(q, t)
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
  if q and q.n > 0 then a = fade * quietAt(q, t) end
  if t.fade ~= a then
    t:SetAlpha(a)
    t.fade = a
  end
end

local function paint(self, t, glyph, lod, r, g, b, fade)
  setGlyph(t, coords[lod.index][glyph])
  t.glyph = glyph
  if t.r ~= r or t.g ~= g or t.b ~= b then
    t:SetVertexColor(r, g, b)
    t.r, t.g, t.b = r, g, b
  end
  setFade(self, t, fade)
end

-- Place copy number n of cohort c.
local function place(self, c, n, px, py, size, fade, glyph, r, g, b)
  local t = c.textures[n]
  if not t then
    t = take(self, c)
    t.owner = c
    c.textures[n] = t
  end
  paint(self, t, glyph, position(self, c, t, px, py, size), r, g, b, fade)
  if n > c.used then t:Show() end
  return t
end

-- Draw every copy of the marks born at `birth` that touch this panel.
-- One visitor for all marks, fed through upvalues, so filling allocates nothing.
local cur, curC, curGlyph, curR, curG, curB, curDX, curDY, curDZ, curNewest, curA, curP
local curF, curCX, curCY
local function visit(px, py, size, depth, fade)
  fade = floor(fade * curA * 64 + 0.5) / 64
  if fade <= 0 then return end            -- too faint to show: no texture
  local c = curC
  local count = c.count + 1
  c.count = count
  local t = place(cur, c, count, px, py, size, fade, curGlyph, curR, curG, curB)
  t.depth = depth
  if curNewest then
    local scale = curF / Field.project(depth, curP)
    t.vx, t.vy, t.vz = (px - curCX) / scale, (py - curCY) / scale, depth
    t.dx, t.dy, t.dz = curDX, curDY, curDZ
  else
    t.vz = nil
  end
end

function Panel:fill(birth, newest)
  local field = self.rain.field
  local s = field:slot(birth)
  local slot = birth % self.ring
  local set = self.cohorts[slot]
  for _, c in pairs(set) do
    self.live = self.live - c.n
    c.birth, c.count = birth, 0
  end
  cur, curNewest = self, newest
  local view = self.view
  view[3] = self.rain.perspective or 1
  view[4] = self.rain.far
  curF, curCX, curCY, curP = Field.FOCAL, view[1], view[2], view[3]
  local rect, shx, shy = self.rect, self.shx, self.shy
  local SX, SY, SZ, SG, SR, SGr, SB, SDX, SDY, SDZ, SF, SA, SC = s.x, s.y, s.z, s.glyph, s.r, s.g, s.b, s.dx, s.dy, s.dz, s.f, s.a, s.cls
  local age, lives = field.frame - 1 - birth, field.classLife
  for n = 1, s.n do
    local cls = SC[n]
    if age < lives[cls] then        -- marks whose trail already ended are not drawn
    local c = set[cls] or self:cohort(slot, cls)
    if c.birth ~= birth then c.birth, c.count = birth, 0 end
    curC = c
    curGlyph, curR, curG, curB = SG[n], SR[n], SGr[n], SB[n]
    curDX, curDY, curDZ, curA = SDX[n], SDY[n], SDZ[n], SA[n]
    field:copies(SX[n] - shx, SY[n] - shy, SZ[n], rect, BOX, visit, SF[n], view)
    end
  end
  cur, curC = nil, nil
  local total = 0
  for _, c in pairs(set) do
    -- textures left over from this cohort's last use
    local list, count = c.textures, c.count
    -- what this cohort no longer needs goes back to the window's pool
    for i = #list, count + 1, -1 do give(self, list[i]); list[i] = nil end
    c.used, c.n = count, count
    total = total + count
  end
  self.live = self.live + total
  return total
end

-- The eye now sees only as far as `far`: copies already drawn beyond it go
-- back to the pool at once, so opening more windows never briefly costs
-- what all of them would at full depth. (Camera views redraw every frame
-- and need no pruning.)
function Panel:prune(far)
  for _, c in ipairs(self.list) do
    if not c.byKey and c.n > 0 and #c.textures == c.n then
      local list, keep = c.textures, 0
      for i = 1, c.n do
        local t = list[i]
        if t.depth and t.depth >= far then
          give(self, t)
        else
          keep = keep + 1
          list[keep] = t
        end
      end
      for i = keep + 1, c.n do list[i] = nil end
      self.live = self.live - (c.n - keep)
      c.n, c.used, c.count = keep, keep, keep
    end
  end
end

-- Slide the newest cohorts: drawn at location - delta * (1 - phase).
function Panel:slide(birth, phase)
  local view = self.view
  local F, cx, cy, p = Field.FOCAL, view[1], view[2], view[3]
  local font = self.rain.field.font
  local back = 1 - phase
  for _, c in pairs(self.cohorts[birth % self.ring]) do
    if c.birth == birth then
      for i = 1, c.n do
        local t = c.textures[i]
        if t.vz then
          local depth = t.vz - t.dz * back
          if depth > Field.NEAR then
            local scale = F / Field.project(depth, p)
            local lod = position(self, c, t, cx + (t.vx - t.dx * back) * scale, cy + (t.vy - t.dy * back) * scale, font * scale)
            setGlyph(t, coords[lod.index][t.glyph])
            setFade(self, t, t.base or 1)
          end
        end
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
    local l, t, r, b = Safe.rect(fs)
    local scale = Safe.method(1, fs, "GetEffectiveScale")
    if l and t and r and b and scale and r > l and t > b then
      local k = rain:pixelsPerUnit(scale) * ratio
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
  for _, c in ipairs(self.list) do
    local list = c.textures
    for n = 1, #list do
      local t = list[n]
      if t.sx then setFade(self, t, t.base or 1) end
    end
    local act = c.active
    if act then
      for n = 1, c.nactive do
        local t = act[n]
        if t.sx then setFade(self, t, t.base or 1) end
      end
    end
  end
  return true
end

-- Settle the cohorts that just stopped being the newest at their stamps.
function Panel:settle(birth)
  self:slide(birth, 1)
  for _, c in pairs(self.cohorts[birth % self.ring]) do
    if c.birth == birth then
      for i = 1, c.n do c.textures[i].vz = nil end
    end
  end
end

-- Trail fade: one alpha per cohort, from its class's trail length. A cohort
-- past the end of its trail goes dark until its slot is used again.
function Panel:fade(newestBirth, strength)
  local field = self.rain.field
  local lives, smooth, varied = field.classLife, field.smooth, field.varied
  local level = Field.level
  for _, c in ipairs(self.list) do
    local a = 0
    if c.birth >= 0 then
      local age, life = newestBirth - c.birth, lives[c.cls]
      if age >= life then
        -- past the end of its trail: dark. Its slot comes round again in
        -- ring - life steps; if that is a while (a short trail among long
        -- ones), its textures go back to the pool for the cohorts that grow.
        self.live = self.live - c.n
        c.n, c.birth = 0, -1
        if not c.byKey and self.ring - life > 2 then
          local list = c.textures
          for i = #list, 1, -1 do give(self, list[i]); list[i] = nil end
          c.used = 0
        end
      else
        a = level(age, life, smooth, varied) * strength
      end
    end
    if a ~= c.alpha then
      c.alpha = a
      c:SetAlpha(a)
    end
  end
end

-- Rebuild from the field's history (window opened, moved or resized).
-- Newest first, so the bright heads appear at once and the dim tails follow.
-- Cohorts cycle through ring slots one longer than the longest trail, so a
-- window keeps only the textures its trails need.
function Panel:rebuild()
  self:clear()
  self.ring = self.rain.field:longest() + 1
  self:measure()
  local field = self.rain.field
  local newest = field.frame - 1
  local n = 0
  for age = 0, field:longest() - 1 do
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
  local longest = self.rain.field:longest()
  while self.backlogN > 0 and self.backlogAt <= self.backlogN and budget > 0 do
    local birth = self.backlog[self.backlogAt]
    self.backlogAt = self.backlogAt + 1
    if newest - birth < longest then
      budget = budget - self:fill(birth, birth == newest)
    end
  end
  if self.backlogAt > self.backlogN then self.backlogN = 0 end
end

-- Camera views (Corkscrew, Gyroscope, Showcase): the rain stays where it is
-- in its world and the camera turns around the point 500 units ahead, so
-- every copy lands somewhere new each redraw. Glyphs stay upright and flat
-- to the screen; depth changes only their position, font size and fade.
-- Once `cap` work is reached, dimmer copies are left out of the redraw.
local FADE_IN = Field.NEAR
local function frustum(depth, far)
  local FADE_OUT = far - 300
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
    t = take(self, c)
    t.owner = c
    if t:IsShown() then t:Hide() end
    t.hidden, t.stamp = true, nil
  end
  c.byKey[key] = t
  t.key = key
  return t, true
end

local function camPlace(self, c, t, px, py, size, fade, glyph, r, g, b, stamp)
  paint(self, t, glyph, position(self, c, t, px, py, size), r, g, b, fade)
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

-- A cohort's first camera redraw: drop what fixed drawing left.
local function camReady(c)
  if c.byKey then return end
  -- what fixed drawing left becomes this cohort's spares
  local list = c.textures
  c.byKey, c.free, c.nfree = {}, {}, 0
  for i = #list, 1, -1 do
    local t = list[i]
    list[i] = nil
    if t:IsShown() then t:Hide() end
    t.hidden, t.stamp = true, nil
    c.nfree = c.nfree + 1
    c.free[c.nfree] = t
  end
  c.used = 0
  c.active, c.spare, c.nactive = {}, {}, 0
end

local function camRelease(self, c)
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
end

local levelOf = {}           -- birth -> { [cls] = trail level } for this redraw
local planes = { {}, {}, {}, {}, {}, {} }
local nw = { {}, {}, {}, {}, {}, {} }
local reach = {}

function Panel:orbit(newest, phase, R, cap)
  local field = self.rain.field
  local ratio = self.rain.ratio
  local tiles = self.tiles
  if not tiles then tiles = {}; self.tiles = tiles end
  local rect, view = self.rect, self.view
  local F, cx0, cy0, font, NEAR, FAR = Field.FOCAL, view[1], view[2], field.font, Field.NEAR, self.rain.far or Field.FAR
  Camera.planes(field, rect, BOX, font, NEAR, FAR, planes, cx0, cy0)
  local grids = field:grid()
  local grid = grids
  local R1, R2, R3, R4, R5, R6, R7, R8, R9 = R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9]
  local bl, bt, br, bb = BOX[1], BOX[2], BOX[3], BOX[4]
  local rl, rt, rr, rb = rect[1], rect[2], rect[3], rect[4]
  local back = 1 - phase
  local light = (self.light or LIGHT) / ratio
  self.orbitStamp = (self.orbitStamp or 0) + 1
  local stamp = self.orbitStamp
  local lives, smooth, varied = field.classLife, field.smooth, field.varied
  local longest = field:longest()
  local strength = self.rain.strength
  local ring = self.ring

  -- Cohorts: who holds which birth this redraw.
  for age = 0, ring - 1 do
    local birth = newest - age
    local set = self.cohorts[birth % ring]
    local drawn = birth >= 0 and age < longest
    for _, c in pairs(set) do
      camReady(c)
      if c.birth ~= birth or not drawn or age >= lives[c.cls] then
        camRelease(self, c)
        c.birth = (drawn and age < lives[c.cls]) and birth or -1
      end
      c.count = 0
    end
    if drawn then
      local lv = levelOf[birth] or {}
      for k = 1, Field.CLASSES do lv[k] = Field.level(age, lives[k], smooth, varied) end
      levelOf[birth] = lv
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
  local ringN = field.ringN
  local cohorts = self.cohorts

  local examined = 0
  -- How far each trail stage can reach and still clear the light floor.
  local farthest = NEAR
  for st = 1, 8 do
    local r = FAR
    if light > 0 then
      local d = Field.stageMax(st, smooth) * font * F / light
      if d < r then r = d end
    end
    reach[st] = r
    if r > farthest then farthest = r end
  end
  local P6 = planes[6]
  P6.d = farthest
  local d6 = W6.d - FAR                       -- plane 6 without its far term
  local tn = farthest > NEAR and Camera.tiles(R, field, planes, NEAR, farthest, tiles, self.shx, self.shy) or 0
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
            local stageGrid = grids[st]
            for bx = slo, shi do
              local bucket = stageGrid[row + bx]
              if bucket.count > 0 then
                local births, ns = bucket.birth, bucket.n
                examined = examined + bucket.count
                for i = 1, bucket.count do
                  local birth, n = births[i], ns[i]
                  local lv = levelOf[birth]
                  if lv then
                    local s = slots[birth % ringN]
                    local cls = s.cls[n]
                    local level = lv[cls]
                    local mf = s.f[n]
                    local x, y, z = s.x[n], s.y[n], s.z[n] - F
                    if birth == newest then x, y, z = x - s.dx[n] * back, y - s.dy[n] * back, z - s.dz[n] * back end
                    local vz = R7 * x + R8 * y + R9 * z + F + oz
                    if vz > NEAR and vz < FAR and level * mf * F >= light * vz then
                      local scale = F / vz
                      local size = mf * scale
                      local px = cx0 + (R1 * x + R2 * y + R3 * z + ox) * scale
                      if px + br * size >= rl and px + bl * size <= rr then
                        local py = cy0 + (R4 * x + R5 * y + R6 * z + oy) * scale
                        if py - bt * size <= rb and py - bb * size >= rt then
                          local fade = frustum(vz, FAR)
                          local alpha = floor(fade * s.a[n] * 64 + 0.5) / 64
                          if alpha > 0 and level * fade * size >= light then
                            local c = cohorts[birth % ring][cls] or self:cohort(birth % ring, cls)
                            camReady(c)
                            c.birth = birth
                            local count = c.count + 1
                            c.count = count
                            local t = camTexture(self, c, n * 32768 + id)
                            camPlace(self, c, t, px, py, size, alpha, s.glyph[n], s.r[n], s.g[n], s.b[n], stamp)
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
  for age = 0, ring - 1 do
    local birth = newest - age
    for _, c in pairs(cohorts[birth % ring]) do
      if c.byKey then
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
        -- spares beyond a few go back to the window's pool
        local free = c.free
        while c.nfree > Panel.SLACK do
          give(self, free[c.nfree])
          free[c.nfree] = nil
          c.nfree = c.nfree - 1
        end
        self.live = self.live - c.n + count
        c.n = count
        total = total + count
        local lv = levelOf[birth]
        local a = (lv and c.birth == birth) and lv[c.cls] * strength or 0
        if c.alpha ~= a then c.alpha = a; c:SetAlpha(a) end
      end
    end
    levelOf[birth] = nil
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

-- Back from a camera view to fixed drawing: cohorts start clean.
function Panel:leaveOrbit()
  for _, c in ipairs(self.list) do
    if c.byKey then self:clearCohort(c) end
  end
end

function Panel:destroy()
  self:clear()
  self.frame:Hide()
end

return Panel
