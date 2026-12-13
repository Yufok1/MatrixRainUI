-- MatrixRainUI camera: Matrix Rain Omni's animated viewpoints
-- (rain-camera-motion.js, rain-camera.js). The rain stays fixed in its
-- world; the camera turns around the point 500 units ahead of it. Glyphs
-- stay upright and flat to the screen: only where they land, their font
-- size and their fade change with depth.
local _, ns = ...
ns = ns or {}

local sin, cos, floor, ceil, abs = math.sin, math.cos, math.floor, math.ceil, math.abs

local Camera = {}
Camera.__index = Camera
ns.Camera = Camera

Camera.MODES = { "fixed", "showcase", "corkscrew", "gyroscope" }
-- The suite's default motion speed (25%) times each mode's phase rate.
Camera.RATE = { fixed = 0, showcase = 0.25 * 10, corkscrew = 0.25 * 3, gyroscope = 0.25 * 1 }

-- angles(mode, seconds) from rain-camera-motion.js, radians.
function Camera.angles(mode, t)
  local yaw, pitch, roll = 0, 0, 0
  if mode == "showcase" then
    yaw = t * .085; pitch = .22 * sin(t * .057)
  elseif mode == "corkscrew" then
    yaw = t * .16; pitch = .38 * sin(t * .14); roll = t * .22
  elseif mode == "gyroscope" then
    yaw = t * .47 + .3 * sin(t * .31)
    pitch = t * .37 + .28 * sin(t * .23); roll = t * .59
  end
  return yaw, pitch, roll
end

-- rotation(yaw, pitch, roll) rows, as rain-camera-motion.js builds them.
function Camera.rotation(yaw, pitch, roll, out)
  out = out or {}
  local cy, sy, cp, sp, cr, sr = cos(yaw), sin(yaw), cos(pitch), sin(pitch), cos(roll), sin(roll)
  local x1, x2, x3 = cy, 0, -sy
  local y1, y2, y3 = -sp * sy, cp, -sp * cy
  out[1], out[2], out[3] = cr * x1 + sr * y1, cr * x2 + sr * y2, cr * x3 + sr * y3
  out[4], out[5], out[6] = -sr * x1 + cr * y1, -sr * x2 + cr * y2, -sr * x3 + cr * y3
  out[7], out[8], out[9] = cp * sy, sp, cp * cy
  return out
end

function Camera.new(mode)
  local self = setmetatable({ mode = mode or "fixed", time = 0, R = Camera.rotation(0, 0, 0) }, Camera)
  return self
end

function Camera:setMode(mode)
  if not Camera.RATE[mode] or mode == self.mode then return false end
  self.mode, self.time = mode, 0
  Camera.rotation(0, 0, 0, self.R)
  return true
end

function Camera:moving() return self.mode ~= "fixed" end

-- Advance the path; a gap over 250 ms counts as no time (rain-camera.js).
function Camera:advance(dt)
  if self.mode == "fixed" then return self.R end
  if dt > 0.25 then dt = 0 elseif dt > 0.1 then dt = 0.1 end
  self.time = self.time + dt * Camera.RATE[self.mode]
  local yaw, pitch, roll = Camera.angles(self.mode, self.time)
  return Camera.rotation(yaw, pitch, roll, self.R)
end

-- What a screen rectangle can see under rotation R. rect = field pixels
-- {left, top, right, bottom}; box = glyph box in em {left, top, right,
-- bottom} (y up); font = glyph size in world units. A copy at view-space v
-- is on screen when plane[p] . v + plane[p].d >= 0 for all six planes
-- (left, right, top, bottom, near, far): the same test as the per-glyph one,
-- written so whole blocks of space can be tested at once.
-- cx, cy: the window's view center (field pixels), the field's by default.
function Camera.planes(field, rect, box, font, near, far, out, cx, cy)
  out = out or { {}, {}, {}, {}, {}, {} }
  local F = 500
  cx, cy = cx or field.cx, cy or field.cy
  local l, t, r, b = rect[1] - cx, rect[2] - cy, rect[3] - cx, rect[4] - cy
  local function set(p, a, bb, c, d) p[1], p[2], p[3], p.d = a, bb, c, d end
  set(out[1], F, 0, -l, box[3] * font * F)     -- right edge of glyph >= left
  set(out[2], -F, 0, r, -box[1] * font * F)    -- left edge of glyph <= right
  set(out[3], 0, -F, b, box[2] * font * F)     -- top of glyph <= bottom
  set(out[4], 0, F, -t, -box[4] * font * F)    -- bottom of glyph >= top
  set(out[5], 0, 0, 1, -near)
  set(out[6], 0, 0, -1, far)
  return out
end

-- The lattice cells whose box meets the view, each with its view-space
-- shift (R * offset) in o[1..3] and its cell indices in o[4..6]. Same idea
-- as rain-camera.js prepareView, on the window's own part of the screen.
-- shx, shy: how far the window's view center is from the field's; every
-- cell is moved back by that much, so glyphs at the focal depth keep their
-- screen place.
function Camera.tiles(R, field, planes, near, far, out, shx, shy)
  shx, shy = shx or 0, shy or 0
  local F = 500
  local sx, sy, sz = field.spanX, field.spanY, 500
  local zMin = 500 / 8
  -- frustum corners in view space -> world bounds (pivot-relative, +F on z)
  local minx, miny, minz, maxx, maxy, maxz = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
  local L, Rt, T, B = planes[1], planes[2], planes[3], planes[4]
  for zi = 1, 2 do
    local z = zi == 1 and near or far
    -- x range from the left/right planes, y from top/bottom, at depth z
    local x0 = (-L[3] * z - L.d) / L[1]
    local x1 = (-Rt[3] * z - Rt.d) / Rt[1]
    local y1 = (-T[3] * z - T.d) / T[2]
    local y0 = (-B[3] * z - B.d) / B[2]
    for xi = 1, 2 do
      for yi = 1, 2 do
        local x, y, dz = xi == 1 and x0 or x1, yi == 1 and y0 or y1, z - F
        local wx = R[1] * x + R[4] * y + R[7] * dz
        local wy = R[2] * x + R[5] * y + R[8] * dz
        local wz = R[3] * x + R[6] * y + R[9] * dz + F
        if wx < minx then minx = wx end; if wx > maxx then maxx = wx end
        if wy < miny then miny = wy end; if wy > maxy then maxy = wy end
        if wz < minz then minz = wz end; if wz > maxz then maxz = wz end
      end
    end
  end
  out.minx, out.miny, out.minz, out.maxx, out.maxy, out.maxz = minx, miny, minz, maxx, maxy, maxz
  local bz = zMin + sz / 2
  local x0, x1 = ceil((minx + shx - sx / 2) / sx), floor((maxx + shx + sx / 2) / sx)
  local y0, y1 = ceil((miny + shy - sy / 2) / sy), floor((maxy + shy + sy / 2) / sy)
  local z0, z1 = ceil((minz - bz - sz / 2) / sz), floor((maxz - bz + sz / 2) / sz)
  local hx, hy, hz = sx / 2, sy / 2, sz / 2
  local n = 0
  for ix = x0, x1 do
    for iy = y0, y1 do
      for iz = z0, z1 do
        local ox, oy, oz = ix * sx - shx, iy * sy - shy, iz * sz
        local cz = bz + oz - F
        local vx = R[1] * ox + R[2] * oy + R[3] * cz
        local vy = R[4] * ox + R[5] * oy + R[6] * cz
        local vz = R[7] * ox + R[8] * oy + R[9] * cz + F
        local inside = true
        for p = 1, 6 do
          local P = planes[p]
          local a, bb, c = P[1], P[2], P[3]
          local ext = abs(a * R[1] + bb * R[4] + c * R[7]) * hx + abs(a * R[2] + bb * R[5] + c * R[8]) * hy + abs(a * R[3] + bb * R[6] + c * R[9]) * hz
          if a * vx + bb * vy + c * vz + P.d + ext < 0 then inside = false; break end
        end
        if inside then
          n = n + 1
          local o = out[n] or {}
          out[n] = o
          o[1] = R[1] * ox + R[2] * oy + R[3] * oz
          o[2] = R[4] * ox + R[5] * oy + R[6] * oz
          o[3] = R[7] * ox + R[8] * oy + R[9] * oz
          o[4], o[5], o[6] = ix, iy, iz
          o[7], o[8], o[9] = ox, oy, oz
        end
      end
    end
  end
  return n
end

return Camera
