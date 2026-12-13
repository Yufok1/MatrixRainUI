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

local Field, Glyphs = ns.Field, ns.Glyphs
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
-- what all of them would at full depth.
function Panel:prune(far)
  for _, c in ipairs(self.list) do
    if c.n > 0 and #c.textures == c.n then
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
        if self.ring - life > 2 then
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

function Panel:destroy()
  self:clear()
  self.frame:Hide()
end

return Panel
