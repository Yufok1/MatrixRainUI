-- MatrixRainUI share codes: Matrix Rain Omni's "MR17." codes
-- (rain-settings-codec.js), in plain Lua. A code is "MR" + version + "." +
-- base64url of the settings as JSON. Codes made here open in the suite, and
-- the suite's codes (MR16 and MR17) open here: the settings the addon has
-- are taken, the rest (audio, media, glow and the like) are kept in the
-- code but have nothing to drive in the game.
local _, ns = ...
ns = ns or {}

local floor, byte, char, concat = math.floor, string.byte, string.char, table.concat

local Codec = {}
ns.Codec = Codec

-- base64url ---------------------------------------------------------------------
local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local DECODE = {}
for i = 1, 64 do DECODE[ALPHA:sub(i, i)] = i - 1 end

function Codec.b64encode(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = byte(s, i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local q = { floor(n / 262144) % 64, floor(n / 4096) % 64, floor(n / 64) % 64, n % 64 }
    local keep = c and 4 or (b and 3 or 2)
    for k = 1, keep do out[#out + 1] = ALPHA:sub(q[k] + 1, q[k] + 1) end
  end
  return concat(out)
end

function Codec.b64decode(s)
  if #s % 4 == 1 or s:find("[^%w%-_]") then return nil end
  local out = {}
  for i = 1, #s, 4 do
    local n, count = 0, 0
    for k = i, i + 3 do
      local ch = s:sub(k, k)
      if ch ~= "" then n = n * 64 + DECODE[ch]; count = count + 1 else n = n * 64 end
    end
    local bytes = { floor(n / 65536) % 256, floor(n / 256) % 256, n % 256 }
    for k = 1, count - 1 do out[#out + 1] = char(bytes[k]) end
  end
  return concat(out)
end

-- JSON ----------------------------------------------------------------------------
-- Objects keep a key order (t.__order) so codes read the way the suite writes them.
local function encode(v, out)
  local kind = type(v)
  if kind == "table" then
    if v.__order then
      out[#out + 1] = "{"
      for k, key in ipairs(v.__order) do
        if k > 1 then out[#out + 1] = "," end
        out[#out + 1] = ("%q"):format(key):gsub("\\\n", "\\n")
        out[#out + 1] = ":"
        encode(v[key], out)
      end
      out[#out + 1] = "}"
    else
      out[#out + 1] = "["
      for k = 1, #v do if k > 1 then out[#out + 1] = "," end; encode(v[k], out) end
      out[#out + 1] = "]"
    end
  elseif kind == "string" then
    out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c)
      local map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
      return map[c] or ("\\u%04x"):format(byte(c))
    end) .. '"'
  elseif kind == "number" then
    if v == floor(v) and v > -1e15 and v < 1e15 then out[#out + 1] = ("%d"):format(v) else out[#out + 1] = ("%.10g"):format(v) end
  elseif kind == "boolean" then
    out[#out + 1] = v and "true" or "false"
  else
    out[#out + 1] = "null"
  end
end
function Codec.json(v) local out = {}; encode(v, out); return concat(out) end

local function obj(...)
  local t, order = {}, {}
  local args = { ... }
  for i = 1, #args, 2 do order[#order + 1] = args[i]; t[args[i]] = args[i + 1] end
  t.__order = order
  return t
end
Codec.obj = obj

local function utf8(cp)
  if cp < 0x80 then return char(cp) end
  if cp < 0x800 then return char(0xC0 + floor(cp / 64), 0x80 + cp % 64) end
  return char(0xE0 + floor(cp / 4096), 0x80 + floor(cp / 64) % 64, 0x80 + cp % 64)
end

function Codec.parse(s)
  local pos = 1
  local function ws() pos = s:find("[^ \t\r\n]", pos) or #s + 1 end
  local value
  local function str()
    local out = {}
    pos = pos + 1
    while true do
      local c = s:sub(pos, pos)
      if c == "" then error("unterminated string") end
      if c == '"' then pos = pos + 1; break end
      if c == "\\" then
        local e = s:sub(pos + 1, pos + 1)
        local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
        if e == "u" then
          local cp = tonumber(s:sub(pos + 2, pos + 5), 16)
          if not cp then error("bad escape") end
          out[#out + 1] = utf8(cp); pos = pos + 6
        elseif map[e] then out[#out + 1] = map[e]; pos = pos + 2
        else error("bad escape") end
      else
        out[#out + 1] = c; pos = pos + 1
      end
    end
    return concat(out)
  end
  function value()
    ws()
    local c = s:sub(pos, pos)
    if c == "{" then
      local t, order = {}, {}
      pos = pos + 1; ws()
      if s:sub(pos, pos) == "}" then pos = pos + 1; t.__order = order; return t end
      while true do
        ws()
        if s:sub(pos, pos) ~= '"' then error("expected key") end
        local key = str(); ws()
        if s:sub(pos, pos) ~= ":" then error("expected :") end
        pos = pos + 1
        t[key] = value(); order[#order + 1] = key
        ws()
        local d = s:sub(pos, pos); pos = pos + 1
        if d == "}" then break elseif d ~= "," then error("expected ,") end
      end
      t.__order = order
      return t
    elseif c == "[" then
      local t = {}
      pos = pos + 1; ws()
      if s:sub(pos, pos) == "]" then pos = pos + 1; return t end
      while true do
        t[#t + 1] = value(); ws()
        local d = s:sub(pos, pos); pos = pos + 1
        if d == "]" then break elseif d ~= "," then error("expected ,") end
      end
      return t
    elseif c == '"' then return str()
    elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
      if not num or num == "" then error("unexpected " .. c) end
      pos = pos + #num
      return tonumber(num)
    end
  end
  local ok, result = pcall(function()
    local v = value(); ws()
    if pos <= #s then error("trailing data") end
    return v
  end)
  if ok then return result end
  return nil, result
end

-- Settings <-> code -----------------------------------------------------------------
local FLOW_OUT = { single = "directed", counterflow = "counterflow", crossflow = "crossflow" }
local FLOW_IN = { directed = "single", counterflow = "counterflow", crossflow = "crossflow" }
local SETS = { katakana = true, matrix = true, binary = true, hex = true, symbols = true, custom = true }
local PATTERNS = { classic = true, rainbow = true, pentad = true, chaos = true, harmonic = true }
local DIRS = { down = true, up = true, left = true, right = true, toward = true, away = true }
local CAMS = { fixed = true, showcase = true, corkscrew = true, gyroscope = true }
local DRIFT_OUT = { off = 100, gentle = 200, lively = 350, wild = 500 }

local function clampInt(v, lo, hi, fallback)
  if type(v) ~= "number" then return fallback end
  v = floor(v + 0.5)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

-- get(key): the addon's setting. Returns the code.
function Codec.export(get, name)
  local Color = ns.Color
  local palette = get("palette")
  local P = Color and Color.PALETTE[palette ~= "single" and palette or "zen"] or { satFloor = 45, low = 52, high = 80, name = "zen" }
  local dir = get("direction")
  if not DIRS[dir] then dir = "down" end
  local secondary = get("color")
  local settings = obj(
    "v", 17, "name", (name or ""):sub(1, 60), "auto", obj("interval", get("autoInterval"), "program", obj(
      "order", "random",
      "appearances", obj("rain", obj("enabled", true, "min", 12, "max", 12), "cloud", obj("enabled", get("cloud") and true or false, "min", 5, "max", 5)),
      "camera", obj("change", true, "allowed", obj("flat", true, "fixed", true, "showcase", true, "corkscrew", true, "gyroscope", true)),
      "flow", obj("change", true, "allowed", obj("directed", true, "counterflow", true, "crossflow", true)),
      "characters", obj("change", true, "allowed", obj("katakana", true, "matrix", true, "binary", true, "hex", true, "symbols", true, "custom", false)),
      "direction", obj("change", true, "allowed", obj("down", true, "right", true, "up", true, "left", true, "toward", true, "away", true)),
      "size", obj("change", true, "min", 14, "max", 20), "density", obj("change", true, "min", 20, "max", 78),
      "speed", obj("change", true, "min", 21, "max", 71), "colors", true, "trails", true, "clarity", true)),
    "rain", obj("pattern", get("pattern"), "speed", clampInt(get("speed"), 1, 100, 66), "intensity", 70,
      "density", clampInt(get("density"), 1, 100, 50), "fontSize", clampInt(get("font"), 1, 100, 10),
      "primary", get("color"), "secondary", secondary, "characterSet", get("chars"),
      "customCharacters", (get("custom") or ""):sub(1, 512), "direction", dir, "reverse", get("reverse") and true or false,
      "flow", FLOW_OUT[get("flow")] or "directed"),
    "audio", obj("preset", P.name, "beatTurns", false, "fluctuation", DRIFT_OUT[get("drift")] or 100, "hueReact", 60,
      "saturationGain", 60, "brightnessDepth", 80, "spread", 0.8, "trebleHueRange", 16, "saturationFloor", P.satFloor,
      "brightnessMin", P.low, "brightnessMax", P.high),
    "camera", obj("enabled", get("view") ~= "flat", "mode", get("camera"), "yaw", 0, "pitch", 0, "roll", 0,
      "speeds", obj("showcase", 25, "corkscrew", 25, "gyroscope", 25), "continuous", false),
    "render", obj("quality", "balanced", "sharp", true, "smooth", get("smoothHeads") and true or false, "glow", 15, "contrast", 100),
    "trails", obj("enabled", get("trails") == "varied", "stepped", get("fade") ~= "smooth",
      "minimum", clampInt(get("tmin"), 12, 160, 12), "maximum", clampInt(get("tmax"), 12, 160, 100)),
    "media", obj("influence", 100, "exposure", 100, "contrast", 100, "gamma", 100, "characters", "shading", "dotDensity", 50))
  if settings.trails.minimum > settings.trails.maximum then settings.trails.maximum = settings.trails.minimum end
  if settings.rain.characterSet == "custom" and settings.rain.customCharacters:gsub("%s", "") == "" then settings.rain.characterSet = "katakana" end
  return "MR17." .. Codec.b64encode(Codec.json(settings))
end

-- Returns a table of addon settings from a suite code, or nil and a reason.
function Codec.import(code)
  if type(code) ~= "string" or #code > 24000 then return nil, "That code is too long." end
  code = code:gsub("[%s]", "")
  local v, payload = code:match("^MR(%d+)%.(.+)$")
  v = tonumber(v)
  if not v then return nil, "That isn't a Matrix Rain code." end
  if v < 10 then return nil, "That code is from an older version of the suite. Save it again there first." end
  local text = Codec.b64decode(payload)
  if not text then return nil, "That code is damaged." end
  local s = Codec.parse(text)
  if type(s) ~= "table" or s.v ~= v then return nil, "That code is damaged." end
  local out = {}
  local r, a, c, tr = s.rain or {}, s.audio or {}, s.camera or {}, s.trails or {}
  if PATTERNS[r.pattern] then out.pattern = r.pattern end
  out.speed = clampInt(r.speed, 1, 100, nil)
  out.density = clampInt(r.density, 1, 100, nil)
  out.font = clampInt(r.fontSize, 4, 40, nil)
  if type(r.primary) == "string" and r.primary:match("^#%x%x%x%x%x%x$") then out.color = r.primary:lower() end
  if SETS[r.characterSet] then out.chars = r.characterSet end
  if type(r.customCharacters) == "string" then out.custom = r.customCharacters:sub(1, 512) end
  if DIRS[r.direction] then out.direction = r.direction end
  if type(r.reverse) == "boolean" then out.reverse = r.reverse end
  out.flow = FLOW_IN[r.flow] or (v >= 11 and nil or "single")
  if ns.Color and ns.Color.PALETTE[a.preset] then out.palette = a.preset end
  if type(a.fluctuation) == "number" then
    out.drift = a.fluctuation >= 425 and "wild" or a.fluctuation >= 275 and "lively" or a.fluctuation >= 150 and "gentle" or "off"
  end
  if type(c.enabled) == "boolean" then out.view = c.enabled and "3d" or "flat" end
  if CAMS[c.mode] then out.camera = c.mode end
  if type(tr.enabled) == "boolean" then out.trails = tr.enabled and "varied" or "even" end
  if type(tr.stepped) == "boolean" then out.fade = tr.stepped and "stepped" or "smooth" end
  out.tmin = clampInt(tr.minimum, 12, 160, nil)
  out.tmax = clampInt(tr.maximum, 12, 160, nil)
  if s.render and type(s.render.smooth) == "boolean" then out.smoothHeads = s.render.smooth end
  if s.auto and type(s.auto.interval) == "number" then out.autoInterval = math.max(1, math.min(60, floor(s.auto.interval + 0.5))) end
  local pr = s.auto and s.auto.program
  if pr and pr.appearances and pr.appearances.cloud and type(pr.appearances.cloud.enabled) == "boolean" then out.cloud = pr.appearances.cloud.enabled end
  if out.view == "flat" and (out.direction == "toward" or out.direction == "away") then out.direction = "down" end
  return out, type(s.name) == "string" and s.name or ""
end

return Codec
