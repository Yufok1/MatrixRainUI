-- MatrixRainUI colors: Matrix Rain Omni's swatches, its eleven palettes and
-- its five pattern renderers' colors, in plain Lua (no WoW API calls).
--
-- Palettes (rain-audio-color.js) are a pair of inks a few degrees apart:
-- colorA = hsl(hue - 4, sat, L + 1.5), colorB = hsl(hue + 4, sat - 3, L - 1.5).
-- Each stream is born with a golden-ratio mix of the two. In the suite music
-- moves the hue around each palette's span; here a slow drift does instead.
local _, ns = ...
ns = ns or {}

local floor, sin, abs, min, max = math.floor, math.sin, math.abs, math.min, math.max

local Color = {}
ns.Color = Color

Color.GOLDEN = 0.618033988749895

-- The suite's default color and its seven swatches.
Color.SWATCHES = {
  { "#00ff41", "Original" }, { "#ff0000", "Red" }, { "#ff8000", "Orange" }, { "#ffff00", "Yellow" },
  { "#00ff00", "Bright green" }, { "#0080ff", "Blue" }, { "#8000ff", "Purple" }, { "#ff0080", "Pink" },
}

-- name, label, base hue, half span (rain-audio-color.js) and the preset's
-- saturation floor, lightest and darkest brightness (setColorPreset).
Color.PALETTES = {
  { "default", "Default", 160, 110, 65, 36, 64 },
  { "neon", "Neon", 135, 95, 75, 40, 68 },
  { "prism", "Prism", 240, 144, 65, 36, 64 },
  { "pastel", "Pastel", 285, 96, 50, 46, 72 },
  { "hyperneon", "Hyperneon", 280, 144, 80, 44, 70 },
  { "aurora", "Aurora", 195, 108, 60, 38, 66 },
  { "bassstorm", "Bass storm", 35, 86, 85, 42, 72 },
  { "crystal", "Crystal", 205, 84, 70, 48, 74 },
  { "vaporwave", "Vaporwave", 292, 78, 55, 50, 78 },
  { "inferno", "Inferno", 20, 56, 75, 45, 70 },
  { "zen", "Zen", 158, 96, 45, 52, 80 },
}
Color.PALETTE = {}
for _, p in ipairs(Color.PALETTES) do
  Color.PALETTE[p[1]] = { name = p[1], label = p[2], hue = p[3], span = p[4], satFloor = p[5], low = p[6], high = p[7] }
end
-- inkLightness: brightness * .6, at most 48.
function Color.inkLightness(value) return max(0, min(48, value * 0.6)) end

Color.PATTERNS = { { "classic", "Classic" }, { "rainbow", "Rainbow" }, { "pentad", "Pentad" },
  { "chaos", "Chaos" }, { "harmonic", "Harmonic" } }
Color.RAINBOW = { "#ff0000", "#ff8000", "#ffff00", "#00ff00", "#0080ff", "#8000ff", "#ff0080" }
Color.PENTAD = { "#ff0000", "#00ff00", "#0000ff", "#ffff00", "#ff00ff" }

function Color.hex(text)
  local r, g, b = (text or ""):match("^#?(%x%x)(%x%x)(%x%x)$")
  if not r then return nil end
  return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

-- hsl in degrees and percent, as CSS.
local function hue(p, q, t)
  if t < 0 then t = t + 1 elseif t > 1 then t = t - 1 end
  if t < 1 / 6 then return p + (q - p) * 6 * t end
  if t < 1 / 2 then return q end
  if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
  return p
end
function Color.hsl(h, s, l)
  h = (h % 360) / 360
  s, l = max(0, min(100, s)) / 100, max(0, min(100, l)) / 100
  if s == 0 then return l, l, l end
  local q = l < 0.5 and l * (1 + s) or l + s - l * s
  local p = 2 * l - q
  return hue(p, q, h + 1 / 3), hue(p, q, h), hue(p, q, h - 1 / 3)
end

function Color.toHsl(r, g, b)
  local hi, lo = max(r, g, b), min(r, g, b)
  local l = (hi + lo) / 2
  if hi == lo then return 0, 0, l * 100 end
  local d = hi - lo
  local s = l > 0.5 and d / (2 - hi - lo) or d / (hi + lo)
  local h
  if hi == r then h = (g - b) / d + (g < b and 6 or 0)
  elseif hi == g then h = (b - r) / d + 2
  else h = (r - g) / d + 4 end
  return h * 60, s * 100, l * 100
end

-- The two inks of a palette at a hue, saturation and lightness.
function Color.inks(hue, sat, light, satFloor, out)
  out = out or {}
  out[1], out[2], out[3] = Color.hsl(hue - 4, sat, min(48, light + 1.5))
  out[4], out[5], out[6] = Color.hsl(hue + 4, max(satFloor or 0, sat - 3), max(0, light - 1.5))
  return out
end

-- Pattern color for column i (1-based) at time t (ms); nil = the ink.
local rainbow, pentad = {}, {}
for k, h in ipairs(Color.RAINBOW) do rainbow[k] = { Color.hex(h) } end
for k, h in ipairs(Color.PENTAD) do pentad[k] = { Color.hex(h) } end
function Color.pattern(pattern, i, t)
  local c = i - 1
  if pattern == "rainbow" then
    local k = rainbow[floor((c + t / 100) % 7) + 1]
    return k[1], k[2], k[3]
  elseif pattern == "pentad" then
    local k = pentad[c % 5 + 1]
    return k[1], k[2], k[3]
  elseif pattern == "chaos" then
    return Color.hsl((t + c * 50) % 360, 100, 50)
  elseif pattern == "harmonic" then
    return Color.hsl(120 + sin(t / 2000 + c * 0.05) * 60, 100, 50)
  end
end

-- A stable hue for an input (key name, action slot): golden-ratio steps.
function Color.hueFor(text)
  local h = 0
  text = tostring(text or "")
  for k = 1, #text do h = (h * 31 + text:byte(k)) % 1000003 end
  return (h * Color.GOLDEN % 1) * 360
end

return Color
