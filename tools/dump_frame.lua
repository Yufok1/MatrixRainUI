-- Dump every visible glyph copy of one field frame: x y size alpha glyph
-- usage: lua5.1 tools/dump_frame.lua W H steps [phase] > out.txt
local ns = {}
assert(loadfile("Core/Field.lua"))("MatrixRainUI", ns)
local F = ns.Field
local W, H, steps = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3]) or 80
local phase = tonumber(arg[4]) or 1
local f = F.new({ width = W, height = H, seed = tonumber(arg[5]) or 20261213 })
for i = 1, steps do f:step() end
local rect = { 0, 0, W, H }
local bounds = { -0.25, 1.05, 1.25, -0.45 }
local out = {}
for age = 0, f.life - 1 do
  local s = f:slot(f.frame - 1 - age)
  local level = F.level(age)
  for n = 1, s.n do
    local g = s.glyph[n]
    local dx, dy = s.dx[n], s.dy[n]
    f:copies(s.x[n], s.y[n], s.z[n], rect, bounds, function(px, py, size, depth, fade)
      if age == 0 then
        local k = (1 - phase) * F.FOCAL / depth
        px, py = px - dx * k, py - dy * k
      end
      out[#out + 1] = string.format("%.2f %.2f %.3f %.4f %d %.1f", px, py, size, level * fade, g, depth)
    end)
  end
end
io.write(table.concat(out, "\n"), "\n")
