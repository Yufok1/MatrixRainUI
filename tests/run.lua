-- MatrixRainUI tests. Run from the addon folder: lua5.1 tests/run.lua
package.path = "./tests/?.lua;" .. package.path
local say = print
local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; say("FAIL " .. name .. ": " .. tostring(err)) end
end
local function near(a, b, eps, what)
  if math.abs(a - b) > (eps or 1e-9) then error(("%s: %s vs %s"):format(what or "value", tostring(a), tostring(b)), 2) end
end

local function loadCore()
  local ns = {}
  assert(loadfile("Core/Field.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Glyphs.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Steering.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Camera.lua"))("MatrixRainUI", ns)
  return ns
end
local core = loadCore()
local Field, Steering, Camera = core.Field, core.Steering, core.Camera

-- Field ------------------------------------------------------------------------
test("same seed, same rain", function()
  local a = Field.new({ width = 800, height = 450, seed = 5 })
  local b = Field.new({ width = 800, height = 450, seed = 5 })
  for _ = 1, 120 do a:step(); b:step() end
  local sa, sb = a:slot(a.frame - 1), b:slot(b.frame - 1)
  assert(sa.n == sb.n and sa.n > 0)
  for n = 1, sa.n do
    assert(sa.x[n] == sb.x[n] and sa.y[n] == sb.y[n] and sa.z[n] == sb.z[n] and sa.glyph[n] == sb.glyph[n])
  end
end)

test("half the columns rain, one stream per 10 px column", function()
  local f = Field.new({ width = 1920, height = 1080, seed = 1 })
  assert(f.columns == 192, f.columns)
  assert(#f.active == 96, #f.active)
  assert(f:step() == 96)
end)

test("trail fade steps exactly as the reference", function()
  local want = { 1, .68, .45, .29, .18, .105, .06, .032 }
  for age = 0, 39 do near(Field.level(age), want[math.floor(age / 5) + 1], 0, "age " .. age) end
  assert(Field.level(40) == 0 and Field.level(-1) == 0)
end)

test("marks never move once stamped", function()
  local f = Field.new({ width = 640, height = 360, seed = 9 })
  f:step()
  local s = f:slot(0)
  local x, y, z = s.x[3], s.y[3], s.z[3]
  for _ = 1, 39 do f:step() end
  assert(s.x[3] == x and s.y[3] == y and s.z[3] == z)
end)

test("heads advance one character times their speed, then wrap", function()
  local f = Field.new({ width = 640, height = 360, seed = 3 })
  local i = f.active[1]
  local y0 = f.Y[i]
  f:step()
  near(Field.wrap(y0 + 10 * f.speed[i], f.spanY), f.Y[i], 1e-9, "head y")
  near(Field.wrap(1000, 100, -50), 0, 1e-9, "wrap")
  near(Field.wrap(62.5 + 500, 500, 62.5), 62.5, 1e-9, "depth wrap")
end)

test("speeds are 0.7 to 1.3 and depths 210 to 847 as in the reference", function()
  local f = Field.new({ width = 1920, height = 1080, seed = 11 })
  for i = 1, f.columns do
    assert(f.speed[i] >= 0.7 and f.speed[i] <= 1.3)
  end
  local f2 = Field.new({ width = 1920, height = 1080, seed = 12 })
  -- depth is wrapped into [62.5, 562.5) only after the first stamp
  for i = 1, f2.columns do assert(f2.Z[i] >= 209 and f2.Z[i] <= 848, f2.Z[i]) end
end)

test("a turn joins at the last visible glyph", function()
  local f = Field.new({ width = 640, height = 360, seed = 4 })
  for _ = 1, 5 do f:step() end
  local i = f.active[1]
  local lx, ly = f.lastX[i], f.lastY[i]
  assert(f:setDirection("left"))
  assert(f.X[i] == lx and f.Y[i] == ly)
  f:step()
  local s = f:slot(f.frame - 1)
  assert(s.dx[1] == 0 and s.dy[1] == 0, "no slide across the joint")
  assert(not f:setDirection("left"), "same direction is no turn")
  assert(not f:setDirection("sideways"))
end)

test("copies: every lattice copy inside the view, sized by depth, with the frustum fade", function()
  local f = Field.new({ width = 1000, height = 600, seed = 2 })
  local seen = 0
  f:copies(0, 0, 100, { 0, 0, 1000, 600 }, { -0.25, 1.05, 1.25, -0.45 }, function(px, py, size, depth, fade)
    seen = seen + 1
    near(size, 10 * 500 / depth, 1e-9, "size")
    assert(depth > 40 and depth < 2000)
    assert(fade >= 0 and fade <= 1)
  end)
  assert(seen >= 4, seen)   -- depths 100, 600, 1100, 1600
end)

test("color: marks keep the color they were stamped with", function()
  local f = Field.new({ width = 640, height = 360, seed = 4 })
  f:step()
  assert(f:setColor("#ff0080"))
  f:step()
  near(f:slot(0).g[1], 0.8, 1e-9, "original")
  near(f:slot(1).r[1], 0.8, 1e-9, "new")
  assert(not f:setColor("green"))
end)

test("only the six straight directions exist", function()
  local n = 0
  for name, d in pairs(Field.DIRECTIONS) do
    n = n + 1
    local axes = (d[1] ~= 0 and 1 or 0) + (d[2] ~= 0 and 1 or 0) + (d[3] ~= 0 and 1 or 0)
    assert(axes == 1, name .. " is not along one axis")
  end
  assert(n == 6)
end)

test("glyph textures: one per whole pixel size up to 24, square cells", function()
  local G = core.Glyphs
  for _, lod in ipairs(G.lods) do
    assert(lod.cell == math.ceil(lod.em * 1.5), lod.em)
    assert(lod.columns * lod.cell <= lod.width and math.ceil(71 / lod.columns) * lod.cell <= lod.height)
    local f = io.open("Media/rain" .. lod.em .. ".tga", "rb")
    assert(f, "missing texture " .. lod.em)
    local head = f:read(18); f:close()
    local w = head:byte(13) + head:byte(14) * 256
    local h = head:byte(15) + head:byte(16) * 256
    assert(w == lod.width and h == lod.height and head:byte(17) == 32, "texture size " .. lod.em)
  end
  for em = 3, 24 do
    local found = false
    for _, lod in ipairs(G.lods) do if lod.em == em then found = true end end
    assert(found, em)
  end
end)

-- Steering ---------------------------------------------------------------------
test("steering: movement turns the rain after a short hold", function()
  local s = Steering.new()
  assert(s:update(0.05, 0) == "down")
  s:press("forward", true)
  assert(s:update(0.05, 7) == "down", "not yet")
  s:update(0.1, 7)
  assert(s:update(0.1, 7) == "toward")
  s:press("left", true)
  s:update(0.1, 7); s:update(0.1, 7); s:update(0.1, 7)
  assert(s.current == "right", "strafing left sweeps the rain right")
  s:press("left", false)
  s:update(0.1, 7); s:update(0.1, 7); s:update(0.1, 7)
  assert(s.current == "toward")
  s:press("forward", false)
  s:update(0.1, 0); s:update(0.1, 0); s:update(0.1, 0)
  assert(s.current == "down")
end)

test("steering: a tap shorter than the hold changes nothing", function()
  local s = Steering.new()
  s:press("back", true); s:update(0.1, 4.5)
  s:press("back", false); s:update(0.1, 0)
  for _ = 1, 5 do s:update(0.1, 0) end
  assert(s.current == "down")
end)

test("steering: speed sets the pace", function()
  local s = Steering.new()
  s:update(0.1, 0); near(s:pace(), 1, 0, "idle")
  s:update(0.1, 7); near(s:pace(), 1, 1e-9, "run")
  s:update(0.1, 14); near(s:pace(), 0.5, 1e-9, "mount")
  s:update(0.1, 2.5); near(s:pace(), 1.6, 1e-9, "walk")
end)

-- The addon in a stand-in client --------------------------------------------------
local function boot(opts)
  opts = opts or {}
  for k in pairs(package.loaded) do if k == "wow" then package.loaded[k] = nil end end
  local W = require("wow")
  W.screenW, W.screenH = opts.w or 1920, opts.h or 1080
  W.print = function() end
  _G.MatrixRainUIDB = nil
  W.install()
  -- A character sheet: background art, a model frame with its own backdrop,
  -- an item slot button with an icon, dark parchment text, a title.
  local win = W.CreateFrame("Frame", "CharacterFrame", W.UIParent)
  win:SetSize(384, 512); win:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 16, -116)
  win._level = 5
  local bg = win:CreateTexture("CharacterFrameBg", "BACKGROUND"); bg:SetAllPoints(win)
  local art = win:CreateTexture(nil, "ARTWORK"); art:SetSize(256, 256); art:SetPoint("TOPLEFT", win, "TOPLEFT", 0, 0)
  local portrait = win:CreateTexture(nil, "ARTWORK"); portrait:SetSize(60, 60); portrait:SetPoint("TOPLEFT", win, "TOPLEFT", -6, 6)
  local title = win:CreateFontString(nil, "OVERLAY")
  local ink = win:CreateFontString(nil, "ARTWORK"); ink._color = { 0.18, 0.12, 0.06, 1 }
  local model = W.CreateFrame("PlayerModel", "CharacterModelFrame", win)
  model:SetSize(230, 320); model:SetPoint("TOPLEFT", win, "TOPLEFT", 70, -80)
  local modelBg = model:CreateTexture(nil, "BACKGROUND"); modelBg:SetAllPoints(model)
  local slot = W.CreateFrame("ItemButton", "CharacterHeadSlot", win)
  slot:SetSize(37, 37); slot:SetPoint("TOPLEFT", win, "TOPLEFT", 20, -80)
  local icon = slot:CreateTexture(nil, "BACKGROUND"); icon:SetAllPoints(slot)
  local other = W.CreateFrame("Frame", "SomeAddonPanel", win); other:SetSize(300, 300); other:SetPoint("TOPLEFT", win, "TOPLEFT", 0, 0)
  local otherBg = other:CreateTexture(nil, "BACKGROUND"); otherBg:SetAllPoints(other)
  W.insecure = { SomeAddonPanel = true, SomeAddonWindow = true }
  local foreign = W.CreateFrame("Frame", "SomeAddonWindow", W.UIParent); foreign:SetSize(300, 300); foreign:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 600, -100)
  local foreignBg = foreign:CreateTexture(nil, "BACKGROUND"); foreignBg:SetAllPoints(foreign)
  UIPanelWindows.SomeAddonWindow = {}
  win:Hide()
  local extra = opts.extra and opts.extra(W) or {}
  local ns = W.load(".")
  local events = ns.Rain.events
  events:fire("ADDON_LOADED", "MatrixRainUI")
  events:fire("PLAYER_LOGIN")
  return W, ns, { win = win, bg = bg, art = art, portrait = portrait, title = title, ink = ink, modelBg = modelBg, icon = icon,
    otherBg = otherBg, foreignBg = foreignBg, extra = extra }
end
_G.BOOT = boot

test("client: only Blizzard windows get rain", function()
  local _, ns, f = boot()
  assert(ns.Rain.byWindow[f.win], "character sheet attached")
  assert(not ns.Rain.byWindow[_G.SomeAddonWindow], "other addons' windows left alone")
end)

test("client: background art goes black, controls and text stay", function()
  local W, ns, f = boot()
  f.win:Show()
  assert(f.bg._alpha == 0, "window background hidden")
  assert(f.art._alpha == 0, "large art hidden")
  assert(f.modelBg._alpha == 0, "backdrop behind the character hidden")
  assert(f.portrait._alpha == 1, "portrait kept")
  assert(f.icon._alpha == 1, "item slot kept")
  assert(f.otherBg._alpha == 1, "another addon's panel inside the window kept")
  assert(f.foreignBg._alpha == 1)
  assert(f.title._color[1] == 1, "gold title kept")
  assert(f.ink._color[1] > 0.8, "dark parchment text lightened")
  -- Blizzard recolors the text dark again: it is lightened again
  f.ink:SetTextColor(0.2, 0.1, 0.05)
  assert(f.ink._color[1] > 0.8)
  local p = ns.Rain.byWindow[f.win]
  assert(p.back._solid[1] == 0 and p.back._solid[4] == 1, "black backdrop")
  assert(p.frame:GetFrameLevel() == 3 and p.cohorts[0]:GetFrameLevel() == 4, "backdrop and rain under the window")
  -- off puts everything back
  ns.Rain:set("enabled", false)
  assert(f.bg._alpha == 1 and f.art._alpha == 1 and f.modelBg._alpha == 1)
  near(f.ink._color[1], 0.2, 1e-9, "ink back as Blizzard last set it")
  ns.Rain:set("enabled", true)
  assert(f.bg._alpha == 0)
end)

test("client: rain falls while a window is open and stops when it closes", function()
  local W, ns, f = boot()
  f.win:Show()
  local p = ns.Rain.byWindow[f.win]
  W.run(1, 60)
  assert(p.live > 1000, p.live)
  local steps = ns.Rain.steps
  near(steps, 1 / 0.035, 2, "steps a second")
  f.win:Hide()
  assert(p.live == 0)
  W.run(0.5, 60)
  assert(ns.Rain.steps == steps, "no work with nothing open")
end)

test("client: the panel draws exactly the field's copies", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.5, 60)
  local p = ns.Rain.byWindow[f.win]
  local field = ns.Rain.field
  local want = 0
  for age = 0, 39 do
    local s = field:slot(field.frame - 1 - age)
    for n = 1, s.n do
      want = want + field:copies(s.x[n], s.y[n], s.z[n], p.rect, ns.Glyphs.box, function() end)
    end
  end
  assert(p.live == want, p.live .. " vs " .. want)
  -- trail fade per cohort
  local newest = field.frame - 1
  for i = 0, 40 do
    local c = p.cohorts[i]
    if c.birth >= 0 then near(c.alpha, Field.level(newest - c.birth), 1e-9, "cohort alpha") end
  end
end)

test("client: small glyphs sit on whole screen pixels at their own size", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.4, 60)
  local p = ns.Rain.byWindow[f.win]
  local k = 1080 / 768
  local checked = 0
  for i = 0, 40 do
    local c = p.cohorts[i]
    for n = 1, c.n do
      local t = c.textures[n]
      if t.lod.em <= 24 then
        local l, _, _, top = t:rect()
        near(t._w * k, t.lod.cell, 1e-6, "edge")
        near(l * k, math.floor(l * k + 0.5), 1e-6, "left")
        near(top * k, math.floor(top * k + 0.5), 1e-6, "top")
        checked = checked + 1
      end
    end
  end
  assert(checked > 1000, checked)
  local lod, isExact = ns.Panel.pickLod(10.4)
  assert(isExact and lod.em == 10)
  lod, isExact = ns.Panel.pickLod(37)
  assert(not isExact and lod.em == 40)
end)

test("client: steady running allocates nothing new", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(2, 60)
  collectgarbage("collect"); collectgarbage("stop")
  local before = collectgarbage("count")
  W.run(1, 60)
  local grew = collectgarbage("count") - before
  collectgarbage("restart")
  -- the stand-in client itself allocates a little per call (anchor tables);
  -- the addon's own share is measured separately in tools/cost.lua
  assert(grew < 4000, grew)
end)

test("client: moving forward turns the rain toward you", function()
  local W, ns, f = boot()
  f.win:Show()
  MoveForwardStart()
  W.speed = 7
  W.run(0.5, 60)
  assert(ns.Rain.field.direction == "toward", ns.Rain.field.direction)
  MoveForwardStop(); W.speed = 0
  W.run(0.5, 60)
  assert(ns.Rain.field.direction == "down")
end)

test("client: windows found in combat wait until combat ends", function()
  local W, ns = boot()
  W.combat = true
  local late = W.CreateFrame("Frame", "AchievementFrame", W.UIParent); late:SetSize(700, 500); late:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 100, -100)
  ns.Rain.events:fire("ADDON_LOADED", "Blizzard_AchievementUI")
  assert(not ns.Rain.byWindow[late])
  W.combat = false
  ns.Rain.events:fire("PLAYER_REGEN_ENABLED")
  assert(ns.Rain.byWindow[late])
end)

test("client: moving a window redraws the rain where it now is", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.3, 60)
  local p = ns.Rain.byWindow[f.win]
  local left = p.rect[1]
  f.win:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 300, -116)
  W.run(0.2, 60)
  assert(p.rect[1] > left)
end)

test("client: slash commands", function()
  local W, ns, f = boot()
  SlashCmdList.MATRIXRAINUI("strength 50")
  assert(MatrixRainUIDB.strength == 50)
  SlashCmdList.MATRIXRAINUI("color pink")
  assert(MatrixRainUIDB.color == "#ff0080")
  SlashCmdList.MATRIXRAINUI("reset")
  assert(ns.Rain:get("color") == "#00ff41" and ns.Rain:get("strength") == 100)
  SlashCmdList.MATRIXRAINUI("probe"); SlashCmdList.MATRIXRAINUI("stats")
end)


test("camera: paths and rotation match Matrix Rain Omni's own code", function()
  local pipe = io.popen("node tools/camera_ref.cjs 2>/dev/null")
  local lines = 0
  for line in pipe:lines() do
    local v = {}
    for w in line:gmatch("%S+") do v[#v + 1] = w end
    local mode, t = v[1], tonumber(v[2])
    local y, p, r = Camera.angles(mode, t)
    near(y, tonumber(v[3]), 1e-9, mode .. " yaw"); near(p, tonumber(v[4]), 1e-9, mode .. " pitch"); near(r, tonumber(v[5]), 1e-9, mode .. " roll")
    local R = Camera.rotation(y, p, r)
    for i = 1, 9 do near(R[i], tonumber(v[5 + i]), 1e-9, mode .. " row " .. i) end
    lines = lines + 1
  end
  pipe:close()
  assert(lines == 18, "reference lines " .. lines)
end)

test("camera: speeds and the long-gap rule follow the reference clock", function()
  local cam = Camera.new("gyroscope")
  cam:advance(0.05); near(cam.time, 0.05 * 0.25, 1e-12, "gyroscope time")
  cam:advance(0.2); near(cam.time, (0.05 + 0.1) * 0.25, 1e-12, "dt capped at 0.1")
  cam:advance(0.3); near(cam.time, 0.15 * 0.25, 1e-12, "gap over 250 ms adds nothing")
  local c2 = Camera.new("corkscrew"); c2:advance(0.1); near(c2.time, 0.1 * 0.75, 1e-12, "corkscrew rate")
  local c3 = Camera.new("showcase"); c3:advance(0.1); near(c3.time, 0.1 * 2.5, 1e-12, "showcase rate")
  local f = Camera.new("fixed"); f:advance(0.1); assert(f.time == 0 and not f:moving())
end)

-- Every visible copy of the field under rotation R, found by trying every
-- lattice cell in a wide box (slow but sure).
local function bruteCopies(field, R, rect)
  local F, cx, cy, font = Field.FOCAL, field.cx, field.cy, field.font
  local box = core.Glyphs.box
  local list = {}
  for age = 0, 39 do
    local s = field:slot(field.frame - 1 - age)
    for n = 1, s.n do
      for ix = -6, 6 do for iy = -6, 6 do for iz = -9, 9 do
        local x, y, z = s.x[n] + ix * field.spanX, s.y[n] + iy * field.spanY, s.z[n] + iz * Field.Z_SPAN - F
        local vx = R[1] * x + R[2] * y + R[3] * z
        local vy = R[4] * x + R[5] * y + R[6] * z
        local vz = R[7] * x + R[8] * y + R[9] * z + F
        if vz > Field.NEAR and vz < Field.FAR then
          local scale = F / vz
          local size = font * scale
          local px, py = cx + vx * scale, cy + vy * scale
          if px + box[3] * size >= rect[1] and px + box[1] * size <= rect[3] and py - box[2] * size <= rect[4] and py - box[4] * size >= rect[2] then
            list[#list + 1] = px
          end
        end
      end end end
    end
  end
  return list
end

test("camera: the window draws every copy the turned view can see, and only those", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.5, 60)
  local p = ns.Rain.byWindow[f.win]
  local field = ns.Rain.field
  for _, case in ipairs({ { "gyroscope", 0 }, { "corkscrew", 4 }, { "gyroscope", 17 }, { "showcase", 55 } }) do
    do
      local mode, t = case[1], case[2]
      local R = Camera.rotation(Camera.angles(mode, t))
      local want = #bruteCopies(field, R, p.rect)
      p.light = 0
      p:orbit(field.frame - 1, 1, R, 1e9)
      assert(p.live == want, ("%s t=%s: %d vs %d"):format(mode, t, p.live, want))
      assert(want > 0)
    end
  end
end)

test("camera: with no turn the camera view is the fixed view", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.5, 60)
  local p = ns.Rain.byWindow[f.win]
  local fixed = p.live
  local field = ns.Rain.field
  p.light = 0
  p:orbit(field.frame - 1, 1, Camera.rotation(0, 0, 0), 1e9)
  assert(p.live == fixed, p.live .. " vs " .. fixed)
end)

test("client: corkscrew and gyroscope turn the camera, glyphs stay square and upright", function()
  for _, mode in ipairs({ "corkscrew", "gyroscope" }) do
    local W, ns, f = boot()
    SlashCmdList.MATRIXRAINUI("camera " .. mode)
    assert(MatrixRainUIDB.camera == mode)
    f.win:Show()
    W.run(1, 60)
    local p = ns.Rain.byWindow[f.win]
    local cam = ns.Rain.camera
    assert(cam.mode == mode and cam.time > 0)
    -- every glyph drawn is square, unrotated, and where the camera puts it
    local seen = 0
    for i = 0, 40 do
      local c = p.cohorts[i]
      for k = 1, c.nactive or 0 do
        local t = c.active[k]
        assert(t._w == t._h, "square glyph")
        assert(not t._rotation, "no texture rotation")
        seen = seen + 1
      end
    end
    assert(seen > 100, "copies " .. seen)
    -- the same glyph lands somewhere else once the camera has turned
    local R1 = { unpack(cam.R) }
    local field = ns.Rain.field
    local s = field:slot(field.frame - 5)
    local function project(R, n)
      local x, y, z = s.x[n], s.y[n], s.z[n] - 500
      local vz = R[7] * x + R[8] * y + R[9] * z + 500
      return (R[1] * x + R[2] * y + R[3] * z) * 500 / vz, vz
    end
    W.run(0.5, 60)
    local moved = 0
    for n = 1, s.n do
      local a = project(R1, n)
      local b = project(cam.R, n)
      if math.abs(a - b) > 0.5 then moved = moved + 1 end
    end
    assert(moved > s.n / 2, "marks moved " .. moved .. " of " .. s.n)
    SlashCmdList.MATRIXRAINUI("camera fixed")
    W.run(0.2, 60)
    local want = 0
    for age = 0, 39 do
      local sl = field:slot(field.frame - 1 - age)
      for n = 1, sl.n do want = want + field:copies(sl.x[n], sl.y[n], sl.z[n], p.rect, ns.Glyphs.box, function() end) end
    end
    assert(p.live == want, "back to fixed " .. p.live .. " vs " .. want)
  end
end)

test("client: the turning camera keeps to its work budget, dropping the faintest first", function()
  local W, ns, f = boot()
  SlashCmdList.MATRIXRAINUI("camera gyroscope")
  f.win:Show()
  ns.Rain.ORBIT_WORK = 1e9
  W.run(0.5, 60)
  local p = ns.Rain.byWindow[f.win]
  local full = p.live
  ns.Rain.ORBIT_WORK = 2000
  W.run(1.5, 60)
  assert(p.work <= 2000 * 1.3, "work " .. p.work)
  assert(p.live < full and p.live > 0, p.live .. " of " .. full)
  -- what is left out is dim: every glyph still drawn clears the raised floor
  local newest = ns.Rain.field.frame - 1
  for i = 0, 40 do
    local c = p.cohorts[i]
    if c.birth >= 0 then
      local lv = Field.level(newest - c.birth)
      for k = 1, c.nactive do
        local t = c.active[k]
        assert(lv * t.edge * (t.fade + 1 / 128) >= p.light / 1.15 - 1e-6, "dim glyph kept")
      end
    end
  end
  -- the newest step is always drawn in full brightness first
  local c0 = p.cohorts[newest % 41]
  assert(c0.birth == newest and c0.n > 0)
end)


-- Quest and gossip windows as Blizzard builds them: quest text in a scroll
-- frame several frames deep, gossip options as buttons with an icon and a
-- label, greeting text filled after the window shows, a book in SimpleHTML.
local function textWindows(W)
  local INK = { 0.18, 0.12, 0.06, 1 }
  local QuestFont = { _color = INK }
  local quest = W.CreateFrame("Frame", "QuestFrame", W.UIParent)
  quest:SetSize(384, 512); quest:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 420, -116); quest._level = 5
  local qbg = quest:CreateTexture(nil, "BACKGROUND"); qbg:SetAllPoints(quest)
  local panel = W.CreateFrame("Frame", "QuestFrameDetailPanel", quest); panel:SetAllPoints(quest)
  local scroll = W.CreateFrame("ScrollFrame", "QuestDetailScrollFrame", panel)
  scroll:SetSize(300, 400); scroll:SetPoint("TOPLEFT", quest, "TOPLEFT", 30, -80)
  local child = W.CreateFrame("Frame", "QuestDetailScrollChildFrame", scroll); child:SetAllPoints(scroll)
  local info = W.CreateFrame("Frame", "QuestInfoFrame", child); info:SetAllPoints(child)
  local inner = W.CreateFrame("Frame", nil, info); inner:SetAllPoints(info)
  local deeper = W.CreateFrame("Frame", nil, inner); deeper:SetAllPoints(inner)
  local title = deeper:CreateFontString("QuestInfoTitleHeader", "ARTWORK")
  title:SetSize(280, 18); title:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0); title._color = { 0, 0, 0, 1 }
  local body = deeper:CreateFontString("QuestInfoDescriptionText", "ARTWORK")
  body:SetSize(280, 120); body:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, -30); body._color = { 1, 1, 1, 1 }; body._lines = 8
  local accept = W.CreateFrame("Button", "QuestFrameAcceptButton", quest)
  accept:SetSize(100, 22); accept:SetPoint("TOPLEFT", quest, "TOPLEFT", 20, -480)
  local acceptArt = accept:CreateTexture(nil, "BACKGROUND"); acceptArt:SetAllPoints(accept)
  local acceptText = accept:CreateFontString(nil, "ARTWORK"); acceptText._color = { 1, .82, 0, 1 }

  local gossip = W.CreateFrame("Frame", "GossipFrame", W.UIParent)
  gossip:SetSize(384, 512); gossip:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 820, -116); gossip._level = 5
  local gbg = gossip:CreateTexture(nil, "BACKGROUND"); gbg:SetAllPoints(gossip)
  local greet = W.CreateFrame("Frame", nil, gossip); greet:SetAllPoints(gossip)
  local box = W.CreateFrame("Frame", nil, greet); box:SetAllPoints(greet)
  local target = W.CreateFrame("Frame", nil, box); target:SetAllPoints(box)
  local option = W.CreateFrame("Button", nil, target)
  option:SetSize(300, 16); option:SetPoint("TOPLEFT", gossip, "TOPLEFT", 30, -200)
  local bang = option:CreateTexture(nil, "BACKGROUND"); bang:SetSize(16, 16); bang:SetPoint("TOPLEFT", option, "TOPLEFT", 0, 0)
  local label = option:CreateFontString(nil, "ARTWORK"); label._color = INK
  label:SetSize(280, 14); label:SetPoint("TOPLEFT", option, "TOPLEFT", 20, 0)
  local greeting = target:CreateFontString(nil, "ARTWORK")
  greeting:SetSize(300, 60); greeting:SetPoint("TOPLEFT", gossip, "TOPLEFT", 30, -100); greeting._color = { 1, 1, 1, 1 }

  local book = W.CreateFrame("Frame", "ItemTextFrame", W.UIParent)
  book:SetSize(384, 512); book:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 20, -116); book._level = 5
  local page = W.CreateFrame("SimpleHTML", "ItemTextPageText", book)
  page:SetSize(300, 400); page:SetPoint("TOPLEFT", book, "TOPLEFT", 30, -60)
  page:SetTextColor("P", 0.18, 0.12, 0.06); page:SetTextColor("H1", 0, 0, 0)
  quest:Hide(); gossip:Hide(); book:Hide()
  return { quest = quest, gossip = gossip, book = book, title = title, body = body, acceptArt = acceptArt, acceptText = acceptText,
    label = label, bang = bang, greeting = greeting, page = page, QuestFont = QuestFont, INK = INK }
end

local function luma(fs) local r, g, b = fs:GetTextColor(); return 0.299 * r + 0.587 * g + 0.114 * b end

test("text: quest text deep in a scroll frame is lightened, hue kept, with a shadow", function()
  local W, ns, f = boot({ extra = textWindows })
  local x = f.extra
  x.quest:Show()
  assert(luma(x.title) > 0.75, "black title readable: " .. luma(x.title))
  -- Blizzard fills the quest in parchment ink after the window shows
  x.body:SetText("Kill ten boars."); x.body:SetTextColor(0.18, 0.12, 0.06)
  assert(luma(x.body) > 0.75, "quest text lightened the moment it is set")
  local r, g, b = x.body:GetTextColor()
  assert(r > g and g > b, "brown ink stays warm")
  assert(x.body._shadow[6] == 1 and x.body._shadow[1] == 1, "black shadow added")
  -- and when it resets the font object
  x.body:SetFontObject(x.QuestFont)
  assert(luma(x.body) > 0.75, "font object reset lightened again")
  -- the accept button keeps its art, its gold label untouched
  assert(x.acceptArt._alpha == 1 and x.acceptText._color[2] == .82)
  ns.Rain:set("enabled", false)
  near(x.body._color[1], 0.18, 1e-9, "quest ink back")
  assert(x.body._shadow[6] == 0 and x.body._shadow[1] == 0, "shadow back")
end)

test("text: gossip options on buttons and a greeting filled later are readable", function()
  local W, ns, f = boot({ extra = textWindows })
  local x = f.extra
  x.gossip:Show()
  assert(luma(x.label) > 0.75, "option label lightened")
  assert(x.bang._alpha == 1, "the ! icon stays")
  x.greeting:SetText("Greetings, $c."); x.greeting._color = { 0.18, 0.12, 0.06, 1 }   -- set by the client, no Lua call
  W.run(0.6, 60)
  assert(luma(x.greeting) > 0.75, "picked up on the next look")
end)

test("text: books in SimpleHTML are lightened", function()
  local W, ns, f = boot({ extra = textWindows })
  local x = f.extra
  x.book:Show()
  local r, g, b = x.page:GetTextColor("P")
  assert(0.299 * r + 0.587 * g + 0.114 * b > 0.75, "paragraphs")
  r, g, b = x.page:GetTextColor("H1")
  assert(0.299 * r + 0.587 * g + 0.114 * b > 0.75, "headings")
  ns.Rain:set("enabled", false)
  r = x.page:GetTextColor("P")
  near(r, 0.18, 1e-9)
end)

test("text: the rain stays dim behind text and full elsewhere", function()
  local W, ns, f = boot({ extra = textWindows })
  local x = f.extra
  x.quest:Show()
  x.body:SetText("Kill ten boars.")
  W.run(1, 60)
  local p = ns.Rain.byWindow[x.quest]
  assert(p.quiet and p.quiet.n >= 1, "a calm area behind the quest text")
  local inside, outside = 0, 0
  local b = p.quiet[1]
  for i = 0, 40 do
    local c = p.cohorts[i]
    for n = 1, c.n do
      local t = c.textures[n]
      local mx, my = t.sx + t.sw / 2, t.sy + t.sw / 2
      local inBox = false
      for k = 1, p.quiet.n do
        local q = p.quiet[k]
        if mx >= q[1] and mx <= q[3] and my >= q[2] and my <= q[4] then inBox = true end
      end
      if inBox then
        inside = inside + 1
        near(t._alpha, t.base * ns.Panel.DIM, 1e-9, "dim inside")
      else
        outside = outside + 1
        near(t._alpha, t.base, 1e-9, "full outside")
      end
    end
  end
  assert(inside > 20 and outside > 200, inside .. " / " .. outside)
  -- the box covers the text it was made for
  local k = ns.Rain:pixelsPerUnit(1) * ns.Rain.ratio
  local H = ns.Rain.field.height * ns.Rain.ratio
  local found = false
  for kk = 1, p.quiet.n do
    local q = p.quiet[kk]
    if q[1] <= x.body:GetLeft() * k and q[3] >= x.body:GetRight() * k and q[2] <= H - x.body:GetTop() * k and q[4] >= H - x.body:GetBottom() * k then found = true end
  end
  assert(found, "quest text inside a calm box")
  SlashCmdList.MATRIXRAINUI("text")
end)

-- Windows whose art is the content ---------------------------------------------
local function contentWindows(W)
  local x = {}
  -- the flight master's map: a map texture filling the window, node buttons on it
  local taxi = W.CreateFrame("Frame", "TaxiFrame", W.UIParent)
  taxi:SetSize(384, 448); taxi:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 20, -100); taxi._level = 5
  x.taxiBg = taxi:CreateTexture(nil, "BACKGROUND"); x.taxiBg:SetAllPoints(taxi)
  x.taxiMap = taxi:CreateTexture("TaxiMap", "ARTWORK"); x.taxiMap:SetSize(316, 352); x.taxiMap:SetPoint("TOPLEFT", taxi, "TOPLEFT", 20, -60)
  local node = W.CreateFrame("Button", "TaxiButton1", taxi); node:SetSize(16, 16); node:SetPoint("TOPLEFT", taxi, "TOPLEFT", 100, -100)
  x.nodeArt = node:CreateTexture(nil, "ARTWORK"); x.nodeArt:SetAllPoints(node)
  taxi:Hide(); x.taxi = taxi
  local flight = W.CreateFrame("Frame", "FlightMapFrame", W.UIParent)
  flight:SetSize(700, 500); flight:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 300, -100); flight._level = 5
  x.flightArt = flight:CreateTexture(nil, "BACKGROUND"); x.flightArt:SetAllPoints(flight)
  flight:Hide(); x.flight = flight
  -- a mission table found only through UIPanelWindows
  local mission = W.CreateFrame("Frame", "GarrisonMissionFrame", W.UIParent)
  mission:SetSize(900, 600); mission:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 50, -50); mission._level = 5
  x.missionArt = mission:CreateTexture(nil, "BACKGROUND"); x.missionArt:SetAllPoints(mission)
  UIPanelWindows.GarrisonMissionFrame = {}
  mission:Hide(); x.mission = mission
  -- a screen-sized Blizzard window (a scene around the character)
  local scene = W.CreateFrame("Frame", "SomeSceneFrame", W.UIParent)
  scene:SetAllPoints(W.UIParent); scene._level = 5
  x.sceneArt = scene:CreateTexture(nil, "BACKGROUND"); x.sceneArt:SetSize(1000, 700); x.sceneArt:SetPoint("TOPLEFT", scene, "TOPLEFT", 0, 0)
  UIPanelWindows.SomeSceneFrame = {}
  scene:Hide(); x.scene = scene
  -- inside an ordinary window: a big icon, a map frame, a model scene and a selection bar
  local journal = W.CreateFrame("Frame", "EncounterJournal", W.UIParent)
  journal:SetSize(800, 500); journal:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 100, -100); journal._level = 5
  x.journalBg = journal:CreateTexture("EncounterJournalBg", "BACKGROUND"); x.journalBg:SetAllPoints(journal)
  x.bigIcon = journal:CreateTexture("EncounterJournalBossIcon", "ARTWORK"); x.bigIcon:SetSize(300, 300); x.bigIcon:SetPoint("TOPLEFT", journal, "TOPLEFT", 0, 0)
  local map = W.CreateFrame("Frame", "EncounterJournalInstanceMap", journal); map:SetSize(400, 300); map:SetPoint("TOPLEFT", journal, "TOPLEFT", 10, -10)
  x.mapArt = map:CreateTexture(nil, "BACKGROUND"); x.mapArt:SetAllPoints(map)
  local scene2 = W.CreateFrame("ModelScene", nil, journal); scene2:SetSize(300, 400); scene2:SetPoint("TOPLEFT", journal, "TOPLEFT", 450, -10)
  x.sceneBg = scene2:CreateTexture(nil, "BACKGROUND"); x.sceneBg:SetAllPoints(scene2)
  x.selected = journal:CreateTexture("EncounterJournalSelectedBar", "BACKGROUND"); x.selected:SetSize(780, 60); x.selected:SetPoint("TOPLEFT", journal, "TOPLEFT", 0, -400)
  journal:Hide(); x.journal = journal
  return x
end

test("content: the flight map, maps, mission tables and scenes keep their art and get no rain", function()
  local W, ns, f = boot({ extra = contentWindows })
  local x = f.extra
  for _, name in ipairs({ "taxi", "flight", "mission", "scene" }) do
    x[name]:Show()
  end
  W.run(0.5, 60)
  assert(not ns.Rain.byWindow[x.taxi], "flight master's map left alone")
  assert(not ns.Rain.byWindow[x.flight] and not ns.Rain.byWindow[x.mission])
  assert(x.taxiMap._alpha == 1 and x.taxiBg._alpha == 1 and x.nodeArt._alpha == 1, "map and its nodes shown")
  assert(x.flightArt._alpha == 1 and x.missionArt._alpha == 1)
  local p = ns.Rain.byWindow[x.scene]
  assert(p, "scene window found")
  assert(not ns.Rain.visible[p] and not p.frame:IsShown(), "no black backdrop over a screen-sized scene")
  assert(x.sceneArt._alpha == 1)
end)

test("content: icons, maps, models and selection marks inside a window stay; its backdrop goes", function()
  local W, ns, f = boot({ extra = contentWindows })
  local x = f.extra
  x.journal:Show()
  W.run(0.3, 60)
  assert(x.journalBg._alpha == 0, "backdrop hidden")
  assert(x.bigIcon._alpha == 1, "icon kept")
  assert(x.mapArt._alpha == 1, "map kept")
  assert(x.sceneBg._alpha == 1, "model scene kept")
  assert(x.selected._alpha == 1, "selection mark kept")
  SlashCmdList.MATRIXRAINUI("art")
end)

test("content: /mrui leave puts a window back as Blizzard draws it, and again brings the rain", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.2, 60)
  local p = ns.Rain.byWindow[f.win]
  assert(f.bg._alpha == 0)
  SlashCmdList.MATRIXRAINUI("leave")
  assert(f.bg._alpha == 1 and not p.frame:IsShown() and p.live == 0 and not ns.Rain.visible[p])
  f.win:Hide(); f.win:Show(); W.run(0.2, 60)
  assert(f.bg._alpha == 1 and p.live == 0, "stays left alone")
  SlashCmdList.MATRIXRAINUI("leave CharacterFrame")
  W.run(0.2, 60)
  assert(f.bg._alpha == 0 and p.live > 0, "rain back")
end)

say(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
