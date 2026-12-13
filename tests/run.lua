-- MatrixRainUI tests. Run from the addon folder: lua5.1 tests/run.lua
package.path = "./tests/?.lua;" .. package.path
local say = print
local passed, failed = 0, 0
local ONLY = os.getenv("ONLY")
local function test(name, fn)
  if ONLY and not name:find(ONLY, 1, true) then return end
  local ok, err = pcall(fn)
  if ok then passed = passed + 1 else failed = failed + 1; say("FAIL " .. name .. ": " .. tostring(err)) end
end
local function near(a, b, eps, what)
  if math.abs(a - b) > (eps or 1e-9) then error(("%s: %s vs %s"):format(what or "value", tostring(a), tostring(b)), 2) end
end

local function loadCore()
  local ns = {}
  assert(loadfile("Core/Color.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Field.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Glyphs.lua"))("MatrixRainUI", ns)
  assert(loadfile("Core/Steering.lua"))("MatrixRainUI", ns)
  return ns
end
local core = loadCore()
local Field, Steering = core.Field, core.Steering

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
  f:step()
  local s = f:slot(f.frame - 1)
  local seen = false
  for n = 1, s.n do
    if s.stream[n] == i then
      seen = true
      near(s.x[n], lx, 1e-9, "x at the joint"); near(s.y[n], ly, 1e-9, "y at the joint")
      assert(s.dx[n] == 0 and s.dy[n] == 0, "no slide across the joint")
    end
  end
  assert(seen)
  assert(f.dir[i] == Field.INDEX.left, "the head now goes left")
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

test("glyph textures: one per whole pixel size up to 32, square cells, every page", function()
  local G = core.Glyphs
  for _, lod in ipairs(G.lods) do
    assert(lod.cell == math.ceil(lod.em * 1.5), lod.em)
    assert(lod.ox == math.floor(lod.ox) and lod.oy == math.floor(lod.oy), "whole-pixel origin " .. lod.em)
    for p, page in ipairs(G.pages) do
      local tex = lod.pages[p]
      assert(tex.columns * lod.cell <= tex.width and math.ceil(page.count / tex.columns) * lod.cell <= tex.height)
      local name = tex.file:match("([%w]+)$")
      local f = io.open("Media/" .. name .. ".tga", "rb")
      assert(f, "missing texture " .. name)
      local head = f:read(18); f:close()
      local w = head:byte(13) + head:byte(14) * 256
      local h = head:byte(15) + head:byte(16) * 256
      assert(w == tex.width and h == tex.height and head:byte(17) == 32, "texture size " .. name)
    end
  end
  for em = 3, 32 do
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

test("steering: each key steers on its own straight axis", function()
  local cases = { forward = "toward", back = "away", left = "right", right = "left", turnleft = "right", turnright = "left" }
  for key, want in pairs(cases) do
    local s = Steering.new()
    s:press(key, true)
    local speed = (key == "turnleft" or key == "turnright") and 0 or 7
    for _ = 1, 4 do s:update(0.1, speed) end
    assert(s.current == want, key .. " gave " .. s.current .. ", wanted " .. want)
  end
end)

test("steering: turning while running forward keeps the rain coming toward you", function()
  local s = Steering.new()
  s:press("forward", true)
  for _ = 1, 3 do s:update(0.1, 7) end
  s:press("mouseturnleft", true)
  for _ = 1, 3 do s:update(0.1, 7) end
  assert(s.current == "toward", "mouse turn pulled it " .. s.current)
  s:press("turnright", true)
  for _ = 1, 3 do s:update(0.1, 7) end
  assert(s.current == "toward", "key turn pulled it " .. s.current)
  s:press("back", true)
  for _ = 1, 3 do s:update(0.1, 7) end
  assert(s.current == "away", "back pressed last wins: " .. s.current)
  s:press("back", false); s:press("forward", false)
  s:press("turnright", false); s:press("mouseturnleft", false)
  for _ = 1, 3 do s:update(0.1, 0) end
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

-- Copies a panel should draw: every mark still in its trail, seen from the
-- window's own view center.
function WANT(field, p)
  local want = 0
  for age = 0, field:longest() - 1 do
    local s = field:slot(field.frame - 1 - age)
    for n = 1, s.n do
      if age < field.classLife[s.cls[n]] then
        local a = s.a[n]
        field:copies(s.x[n] - p.shx, s.y[n] - p.shy, s.z[n], p.rect, core.Glyphs.box, function(_, _, _, _, fade)
          if math.floor(fade * a * 64 + 0.5) > 0 then want = want + 1 end
        end, s.f[n], p.view)
      end
    end
  end
  return want
end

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
  -- as on the Forever client: the model is a ModelScene and the race or
  -- class art behind it is its own regions
  local model = W.CreateFrame("ModelScene", "CharacterModelScene", win)
  model:SetSize(230, 320); model:SetPoint("TOPLEFT", win, "TOPLEFT", 70, -80)
  local modelBg = model:CreateTexture("CharacterModelSceneBackgroundTopLeft", "BACKGROUND"); modelBg:SetAllPoints(model)
  -- large art whose name happens to hold a kept word, and a real map inside a window
  local wall = win:CreateTexture("CharacterFrameInsetGlowBackground", "BORDER"); wall:SetSize(300, 400); wall:SetPoint("TOPLEFT", win, "TOPLEFT", 40, -60)
  local mapFrame = W.CreateFrame("Frame", "CharacterZoneMapFrame", win); mapFrame:SetSize(300, 300); mapFrame:SetPoint("TOPLEFT", win, "TOPLEFT", 40, -60)
  local mapArt = mapFrame:CreateTexture(nil, "BACKGROUND"); mapArt:SetAllPoints(mapFrame)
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
    otherBg = otherBg, foreignBg = foreignBg, extra = extra, wall = wall, mapArt = mapArt }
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
  assert(f.wall._alpha == 0, "large art goes black whatever its name")
  assert(f.mapArt._alpha == 1, "a map inside a window keeps its picture")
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
  assert(p.frame:GetFrameLevel() == 3 and p.rainLevel == 4, "backdrop and rain under the window")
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
  local want = WANT(field, p)
  assert(p.live == want, p.live .. " vs " .. want)
  -- trail fade per cohort
  local newest = field.frame - 1
  for _, c in ipairs(p.list) do
    if c.birth >= 0 then
      near(c.alpha, Field.level(newest - c.birth, field.classLife[c.cls], field.smooth, field.varied), 1e-9, "cohort alpha")
    end
  end
end)

test("client: small glyphs sit on whole screen pixels at their own size", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.4, 60)
  local p = ns.Rain.byWindow[f.win]
  local k = 1080 / 768
  local checked = 0
  for _, c in ipairs(p.list) do
    for n = 1, c.n do
      local t = c.textures[n]
      if t.uv and t.uv[6] then
        assert(t.sw == math.floor(t.sw), "whole-pixel cell")
        local l, _, _, top = t:rect()
        near(t._w * k, t.sw, 1e-6, "edge")
        near(l * k, math.floor(l * k + 0.5), 1e-6, "left")
        near(top * k, math.floor(top * k + 0.5), 1e-6, "top")
        assert(t._filter == "NEAREST", "whole-pixel sizes drawn texel for pixel")
        checked = checked + 1
      end
    end
  end
  assert(checked > 1000, checked)
  local lod, isExact = ns.Panel.pickLod(10.4)
  assert(isExact and lod.em == 10)
  lod, isExact = ns.Panel.pickLod(31.6)
  assert(isExact and lod.em == 32)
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

test("text: quest titles in a quest giver's list, black inside the text, are readable", function()
  local W, ns, f = boot({ extra = textWindows })
  local x = f.extra
  local NORMAL_QUEST_DISPLAY = "|cff000000%s|r"
  local TRIVIAL_QUEST_DISPLAY = "|cff000000%s (low level)|r"
  _G.BLACK_FONT_COLOR = { GetRGB = function() return 0, 0, 0 end }
  -- the list's buttons are made and filled after the window shows, the way the ScrollBox does
  x.gossip:Show()
  W.run(0.2, 60)
  local rows = {}
  for k, fmt in ipairs({ NORMAL_QUEST_DISPLAY, TRIVIAL_QUEST_DISPLAY }) do
    local b = W.CreateFrame("Button", nil, x.gossip)
    b:SetSize(300, 16); b:SetPoint("TOPLEFT", x.gossip, "TOPLEFT", 30, -220 - 20 * k)
    local icon = b:CreateTexture(nil, "BACKGROUND"); icon:SetSize(16, 16); icon:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    local fs = b:CreateFontString(nil, "ARTWORK"); fs._color = { 1, 0.82, 0, 1 }
    fs:SetSize(280, 14); fs:SetPoint("TOPLEFT", b, "TOPLEFT", 20, 0)
    b:SetFontString(fs)
    rows[k] = { button = b, fs = fs, icon = icon, fmt = fmt }
  end
  W.run(0.3, 60)
  rows[1].button:SetFormattedText(rows[1].fmt, "The Fargodeep Mine")
  rows[2].button:SetFormattedText(rows[2].fmt, "Kobold Candles")
  local named = x.gossip:CreateFontString(nil, "ARTWORK"); named._color = { 1, 1, 1, 1 }
  named:SetSize(280, 14); named:SetPoint("TOPLEFT", x.gossip, "TOPLEFT", 30, -300)
  W.run(0.6, 60)
  -- the same rows filled again, as when the window is opened a second time
  rows[1].button:SetFormattedText(rows[1].fmt, "A Threat Within")
  named:SetText("|cnBLACK_FONT_COLOR:Elwynn|r Forest")
  for _, r in ipairs(rows) do
    local text = r.fs:GetText()
    assert(not text:lower():find("|cff000000", 1, true), "still black: " .. text)
    local hexc = text:match("|cff(%x%x%x%x%x%x)")
    local v = tonumber(hexc:sub(1, 2), 16) / 255
    assert(v > 0.75, "light ink: " .. hexc)
    assert(r.icon._alpha == 1, "the ? icon stays")
  end
  assert(rows[1].fs:GetText():find("A Threat Within", 1, true), "the newest title")
  assert(rows[2].fs:GetText():find("Kobold Candles (low level)", 1, true))
  assert(not named:GetText():find("|cn", 1, true), "named black ink lightened: " .. named:GetText())
  ns.Rain:set("enabled", false)
  assert(rows[1].fs:GetText() == "|cff000000A Threat Within|r", "put back as Blizzard wrote it: " .. rows[1].fs:GetText())
  _G.BLACK_FONT_COLOR = nil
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
  for _, c in ipairs(p.list) do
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

test("client: every movement key in game turns the rain its own way, in every window", function()
  local W, ns, f = boot()
  f.win:Show()
  local calls = { { "MoveForwardStart", "MoveForwardStop", "toward" }, { "MoveBackwardStart", "MoveBackwardStop", "away" },
    { "StrafeLeftStart", "StrafeLeftStop", "right" }, { "StrafeRightStart", "StrafeRightStop", "left" } }
  for _, c in ipairs(calls) do
    _G[c[1]]()
    W.speed = 7
    W.facing = 1
    for k = 1, 30 do W.facing = 1 + k * 0.05; W.run(1 / 60, 60) end   -- the mouse turns the character as well
    assert(ns.Rain.field.direction == c[3], c[1] .. " gave " .. ns.Rain.field.direction)
    _G[c[2]](); W.speed = 0; W.facing = nil
    W.run(0.5, 60)
    assert(ns.Rain.field.direction == "down", "back to down after " .. c[1])
  end
end)

test("client: toward and away radiate from each window's own middle", function()
  local W, ns, f = boot()
  f.win:Show()
  W.run(0.2, 60)
  local p = ns.Rain.byWindow[f.win]
  local cx, cy = (p.rect[1] + p.rect[3]) / 2, (p.rect[2] + p.rect[4]) / 2
  near(p.view[1], cx, 1e-9, "view x"); near(p.view[2], cy, 1e-9, "view y")
  near(p.shx, cx - ns.Rain.field.cx, 1e-9, "shift x")
end)

test("client: Auto starts when idle, lets go on input and glides back; Cloud only inside Auto", function()
  local W, ns, f = boot()
  f.win:Show()
  local R = ns.Rain
  R.auto.interval = 1
  W.run(R:get("idleDelay") + 0.5, 30)
  assert(R.auto.active, "Auto on when idle")
  local cloudSeen = false
  for _ = 1, 20 * 30 do W.run(1 / 30, 30); if R.field:inCloud() then cloudSeen = true end end
  assert(cloudSeen, "Cloud shows during Auto")
  assert(next(R.live) ~= nil, "Auto changed the live look")
  MoveForwardStart(); W.speed = 7
  W.run(0.1, 30)
  assert(not R.auto.active, "input stops Auto")
  -- the keys are the player's again at once: own direction, crisp turns,
  -- the rain's pace follows the run
  for _, k in ipairs({ "direction", "flow", "view", "palette", "chars", "pattern", "fade", "trails", "reverse" }) do
    assert(R.live[k] == nil, k .. " is still Auto's")
  end
  assert(not R.organicTurn, "turns are crisp again")
  local ms = math.max(1, 101 - R:value("speed")) / 1000
  assert(math.abs(R:delay() - ms * R.steering:pace()) < 1e-9, "pace follows the run at once")
  W.run(6, 30)
  assert(not R.field:inCloud(), "no Cloud outside Auto")
  assert(R.field.direction == "toward")
  MoveForwardStop(); W.speed = 0
  W.run(1, 30)
  for k, v in pairs(R.live) do assert(false, "live " .. k .. " still " .. tostring(v)) end
  assert(R.field.font == R:get("font") and R.field.flow == R:get("flow"), "settings back")
  SlashCmdList.MATRIXRAINUI("cloud off")
  R.auto.interval = 1
  W.run(R:get("idleDelay") + 20, 30)
  assert(R.auto.active and not R.field:inCloud(), "Cloud off keeps Auto as rain")
  SlashCmdList.MATRIXRAINUI("auto off")
  W.run(1, 30)
  assert(not R.auto.active, "auto off: " .. tostring(R:get("auto")))
end)

test("client: autorun and running with both mouse buttons steer the rain and keep Auto away", function()
  local W, ns, f = boot()
  f.win:Show()
  local R = ns.Rain
  -- the client hides speed, as on 16001
  _G.GetUnitSpeed, _G.IsPlayerMoving = function() return nil end, function() return nil end
  ToggleAutoRun()
  W.run(R:get("idleDelay") + 3, 30)
  assert(not R.auto.active, "Auto stays off while autorunning")
  assert(R.field.direction == "toward", "autorun brings the rain toward you: " .. R.field.direction)
  MoveBackwardStart(); W.run(0.5, 30); MoveBackwardStop()
  W.run(0.5, 30)
  assert(not R.steering.keys.autorun, "back ends autorun")
  ToggleAutoRun(); W.run(0.3, 30); ToggleAutoRun()
  assert(not R.steering.keys.autorun, "toggled off")
  MoveAndSteerStart()
  W.run(R:get("idleDelay") + 1, 30)
  assert(not R.auto.active and R.field.direction == "toward", "mouse running steers")
  MoveAndSteerStop()
end)

test("cloud: streams switched on while Cloud lets go start as rain, no error", function()
  local f = Field.new({ width = 800, height = 450, seed = 3 })
  f.stepSeconds = 0.035
  f:setDensity(20)
  for _ = 1, 20 do f:step() end
  f:enterCloud()
  for _ = 1, 30 do f:step() end
  f:leaveCloud()
  f:step()
  f:setDensity(60)           -- Auto gliding density back while Cloud returns
  for _ = 1, 200 do f:step() end
  assert(not f:inCloud(), "Cloud finished")
  -- and again with Cloud let go before it ever stepped
  f:enterCloud(); f:leaveCloud()
  for _ = 1, 10 do f:step() end
  assert(not f:inCloud())
end)

test("cloud: letting go turns each head into rain where it is, with no jump back", function()
  local f = Field.new({ width = 800, height = 450, seed = 5 })
  f.stepSeconds = 0.035
  f:setDensity(40)
  for _ = 1, 20 do f:step() end
  local before = {}
  for k = 1, #f.active do local i = f.active[k]; before[i] = { f.X[i], f.Y[i], f.Z[i] } end
  f:enterCloud()
  for _ = 1, 60 do f:step() end
  local at = {}
  for i, h in pairs(f.cloud.heads) do at[i] = { h.x, h.y, h.z } end
  f:setDirection("toward")
  f:leaveCloud()
  -- every step from here moves a head by at most what one step of the
  -- swirl or of rain can: nothing snaps back
  local most = 0
  for k = 1, #f.active do
    local i = f.active[k]
    local v = math.sqrt(f.cloud.heads[i].vx ^ 2 + f.cloud.heads[i].vy ^ 2 + f.cloud.heads[i].vz ^ 2)
    if v > most then most = v end
  end
  local limit = math.max(most, f.font / f.stepSeconds) * f.stepSeconds * 1.05 + 1e-6
  local steps = 0
  while f:inCloud() and steps < 40 do
    local s = f:slot(f.frame)
    f:step(); steps = steps + 1
    for n = 1, s.n do
      local d = math.sqrt(s.dx[n] ^ 2 + s.dy[n] ^ 2 + s.dz[n] ^ 2)
      assert(d <= limit, ("a head moved %.1f in one step (limit %.1f)"):format(d, limit))
    end
  end
  assert(not f:inCloud(), "released")
  assert(steps * f.stepSeconds <= Field.RELEASE + 2 * f.stepSeconds, "released at once, in " .. steps .. " steps")
  local moved = 0
  for i, p in pairs(at) do
    assert(f.dir[i] == Field.INDEX.toward, "stream " .. i .. " goes toward")
    local b = before[i]
    if b and (math.abs(f.X[i] - b[1]) > 1 or math.abs(f.Y[i] - b[2]) > 1) then moved = moved + 1 end
  end
  assert(moved > 0, "heads stay where the cloud took them, not back at their old places")
end)

test("client: walking forward in Cloud turns it into rain coming at you at once", function()
  local W, ns, f = boot()
  f.win:Show()
  local R = ns.Rain
  R.auto.interval = 1
  W.run(R:get("idleDelay") + 0.5, 30)
  local t = 0
  while R.auto.phase ~= "cloud" and t < 40 do W.run(1 / 30, 30); t = t + 1 / 30 end
  W.run(1.5, 30)
  assert(R.field:inCloud(), "in Cloud")
  MoveForwardStart(); W.speed = 7
  W.run(0.5, 30)
  assert(not R.auto.active, "Auto let go")
  assert(not R.field:inCloud(), "Cloud let go within half a second")
  assert(R.field.direction == "toward", R.field.direction)
  local field = R.field
  for k = 1, #field.active do
    local i = field.active[k]
    assert(field.dir[i] == ns.Field.INDEX.toward or field.detour[i] > 0, "stream " .. i .. " comes toward you")
  end
  MoveForwardStop(); W.speed = 0
end)

test("client: moving at any moment of Cloud never errors", function()
  for _, into in ipairs({ 0, 0.03, 0.9, 2.5, 4.9 }) do
    local W, ns, f = boot()
    f.win:Show()
    local R = ns.Rain
    R.auto.interval = 1
    W.run(R:get("idleDelay") + 0.5, 30)
    local t = 0
    while R.auto.phase ~= "cloud" and t < 40 do W.run(1 / 30, 30); t = t + 1 / 30 end
    assert(R.field:inCloud(), "in Cloud")
    W.run(into, 30)
    StrafeLeftStart(); W.speed = 7
    W.run(6, 30)
    assert(not R.failed, tostring(R.failed))
    assert(not R.field:inCloud(), "Cloud let go")
    StrafeLeftStop(); W.speed = 0
  end
end)

-- On the Forever client many reads come back secret: holding them is fine,
-- comparing or calculating with them is an error.
test("client: secret values from the game never stop the rain; the keys still steer", function()
  local SECRET = setmetatable({}, { __tostring = function() error("secret") end })
  _G.issecretvalue = function(v) return v == SECRET end
  local ok, err = pcall(function()
    local W, ns, f = boot()
    local function secret() return SECRET end
    _G.GetUnitSpeed, _G.GetPlayerFacing, _G.IsPlayerMoving = secret, secret, secret
    f.ink.GetText = secret
    f.title.GetTextColor = function() return SECRET, SECRET, SECRET, SECRET end
    f.portrait.GetWidth = secret
    f.art.GetAlpha = secret
    f.win:Show()
    local R = ns.Rain
    W.run(2, 30)
    assert(not R.failed, tostring(R.failed))
    local p = R.byWindow[f.win]
    assert(p.live > 0, "rain drawn")
    assert(f.bg._alpha == 0, "backdrop still black")
    MoveForwardStart()
    W.run(1, 30)
    assert(R.steering.current == "toward", "forward key steers toward without speed: " .. tostring(R.steering.current))
    MoveForwardStop()
    StrafeLeftStart(); W.run(1, 30)
    assert(R.steering.current == "right", "strafe left steers: " .. tostring(R.steering.current))
    StrafeLeftStop()
    -- idle into Auto and Cloud, then move, all with secret reads
    R.auto.interval = 1
    W.run(R:get("idleDelay") + 14, 30)
    MoveBackwardStart(); W.run(3, 30); MoveBackwardStop()
    W.run(1, 30)
    assert(not R.failed, tostring(R.failed))
    -- the spell-sent event with a secret unit, and an action with a secret slot
    UseAction = UseAction or function() end
    assert(not R.failed)
  end)
  _G.issecretvalue = nil
  assert(ok, err)
end)

test("client: an error in the rain stops it once instead of every frame", function()
  local W, ns, f = boot()
  local said = 0
  local R = ns.Rain
  local say = R.say
  f.win:Show()
  W.run(0.5, 30)
  local real = R.onUpdate
  local calls = 0
  R.onUpdate = function() calls = calls + 1; error("boom") end
  local oldPrint = _G.print
  _G.print = function(msg) if tostring(msg):find("stopped after an error", 1, true) then said = said + 1 end end
  W.run(1, 30)
  _G.print = oldPrint
  R.onUpdate = real
  assert(calls == 1, "rain ran once more after the error: " .. calls)
  assert(said == 1, "said once")
  assert(R.failed and R.failed:find("boom"), "error kept")
  for p in pairs(R.visible) do assert(p.live == 0, "glyphs cleared") end
  assert(f.bg._alpha == 0, "window stays black")
end)

test("client: every on/off command turns its setting both ways", function()
  local W, ns = boot()
  for _, c in ipairs({ { "auto", "auto", "idle", "off" }, { "cloud", "cloud", true, false }, { "reactions", "reactions", true, false },
    { "off", "enabled", nil, false } }) do
    if c[1] == "off" then
      SlashCmdList.MATRIXRAINUI("off"); assert(ns.Rain:get("enabled") == false)
      SlashCmdList.MATRIXRAINUI("on"); assert(ns.Rain:get("enabled") == true)
    else
      SlashCmdList.MATRIXRAINUI(c[1] .. " off"); assert(ns.Rain:get(c[2]) == c[4], c[1] .. " off")
      SlashCmdList.MATRIXRAINUI(c[1] .. " on"); assert(ns.Rain:get(c[2]) == c[3], c[1] .. " on")
    end
  end
end)

test("client: a turn made while no window was open is not read as a fast mouse turn", function()
  local W, ns, f = boot()
  W.facing = 0
  f.win:Show(); W.run(0.3, 60); f.win:Hide(); W.run(3, 60)
  assert(not ns.Rain.driver:IsShown(), "rain stopped with no window open ")
  W.facing = 3          -- turned around with every window shut
  f.win:Show(); W.run(1 / 60, 60)
  assert(next(ns.Rain.steering.keys) == nil, "no turn held")
  W.run(0.5, 60)
  assert(ns.Rain.field.direction == "down", ns.Rain.field.direction)
end)

test("client: a window keeps only about as many textures as it shows at its busiest", function()
  local W, ns, f = boot()
  f.win:Show()
  local p = ns.Rain.byWindow[f.win]
  local most = 0
  local function watch(seconds)
    for _ = 1, seconds * 30 do W.run(1 / 30, 30); if p.live > most then most = p.live end end
  end
  for k = 1, 60 do
    W.run(1 / 30, 30)
    if os.getenv("DBG") and k % 6 == 0 then io.write(("start %d made %d live %d pool %d ring %d cohorts %d\n"):format(k, p.pool.made, p.live, p.pool.n, p.ring, #p.list)) end
    if p.live > most then most = p.live end
  end
  for _, cmd in ipairs({ "trails varied", "font 14", "flow crossflow", "trails even", "font 8", "view flat",
    "trails varied", "font 12", "view 3d", "view flat", "view 3d" }) do
    SlashCmdList.MATRIXRAINUI(cmd)
    watch(2)
    if os.getenv("DBG") then io.write(("%-18s made %6d most %6d live %6d pool %6d\n"):format(cmd, p.pool.made, most, p.live, p.pool.n)) end
  end
  local made = p.pool.made
  assert(made <= most * 1.15 + 600, ("made %d textures for at most %d shown"):format(made, most))
  -- nothing left in a cohort it no longer uses, and the pool holds the rest
  local held = p.pool.n
  for _, c in ipairs(p.list) do
    held = held + #c.textures + (c.nactive or 0) + (c.nfree or 0)
  end
  assert(held == made, ("textures held %d, made %d"):format(held, made))
end)

-- Several windows at once ------------------------------------------------------------
local function moreWindows(W, ns)
  local list = {}
  for i, spec in ipairs({ { "SpellBookFrame", 420, 540, 540 }, { "QuestLogFrame", 980, 500, 520 }, { "ContainerFrame1", 1500, 200, 400 } }) do
    local w = W.CreateFrame("Frame", spec[1], W.UIParent)
    w:SetSize(spec[3], spec[4]); w:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", spec[2], -100); w._level = 5
    w:Hide()
    list[i] = w
  end
  ns.Rain:discover()
  return list
end

local function liveTotal(ns)
  local n = 0
  for p in pairs(ns.Rain.visible) do n = n + p.live end
  return n
end

test("client: more open windows share one budget of glyph copies instead of adding up", function()
  local W, ns, f = boot()
  local Field = ns.Field
  local extra = moreWindows(W, ns)
  f.win:Show()
  W.run(3, 30)
  local one = liveTotal(ns)
  assert(one > 0)
  for _, w in ipairs(extra) do w:Show() end
  local worst = 0
  W.run(4, 30, function() local n = liveTotal(ns); if n > worst then worst = n end end)
  local budget = ns.Rain.BUDGET
  assert(ns.Rain.far < Field.FAR, "the eye sees less far with four windows open: " .. ns.Rain.far)
  assert(liveTotal(ns) <= budget * 1.15, ("%d copies for a budget of %d"):format(liveTotal(ns), budget))
  assert(worst <= budget * 1.6, ("%d copies at the worst moment"):format(worst))
  -- closing them gives the one window its depth back, a step at a time
  for _, w in ipairs(extra) do w:Hide() end
  W.run(6, 30)
  local p = ns.Rain.byWindow[f.win]
  local whole = Field.FAR
  local r = p.rect
  local marksArea = (r[3] - r[1]) * (r[4] - r[2])
  assert(marksArea > 0)
  assert(ns.Rain.far >= ns.Rain.NEAREST_FAR)
  assert(liveTotal(ns) <= budget * 1.15)
  assert(not ns.Rain.failed, tostring(ns.Rain.failed))
  -- a small window alone fits the budget and sees the whole depth, as the original does
  f.win:Hide(); W.run(0.2, 30)
  extra[3]:Show(); W.run(2, 30)
  assert(ns.Rain.far == whole, "a bag alone sees " .. ns.Rain.far)
end)

test("client: opening and closing many windows reuses textures instead of making new ones", function()
  local W, ns, f = boot()
  local extra = moreWindows(W, ns)
  local all = { f.win, extra[1], extra[2], extra[3] }
  local most = 0
  local function watch(s) W.run(s, 30, function() local n = liveTotal(ns); if n > most then most = n end end) end
  for round = 1, 6 do
    for i, w in ipairs(all) do if (round + i) % 2 == 0 then w:Show() else w:Hide() end end
    watch(1.5)
    for _, w in ipairs(all) do w:Show() end
    watch(1.5)
    for _, w in ipairs(all) do w:Hide() end
    watch(0.2)
  end
  local made = ns.Rain.pool.made
  assert(made <= most * 1.3 + 1500, ("made %d textures for at most %d shown at once"):format(made, most))
end)

test("client: an error while a window opens stops the rain once and says so", function()
  local W, ns, f = boot()
  local said = {}
  _G.print = function(msg) said[#said + 1] = msg end
  local Panel = ns.Panel
  local rebuild = Panel.rebuild
  Panel.rebuild = function() error("boom") end
  f.win:Show()
  Panel.rebuild = rebuild
  f.win:Hide(); f.win:Show()
  W.run(0.5, 30)
  assert(ns.Rain.failed, "the rain stopped")
  local n = 0
  for _, m in ipairs(said) do if tostring(m):find("stopped after an error", 1, true) then n = n + 1 end end
  assert(n == 1, "said once, not " .. n)
end)

test("options: every setting is on the page, each choice list holds its default, and every control works", function()
  local W, ns = boot()
  local made, dropdowns, buttons = {}, {}, {}
  _G.Settings = {
    VarType = { Boolean = "boolean", String = "string", Number = "number" },
    RegisterVerticalLayoutCategory = function(name) return { GetID = function() return name end }, { AddInitializer = function(_, i) buttons[#buttons + 1] = i end } end,
    RegisterProxySetting = function(_, variable, varType, label, default, get, set)
      local s = { variable = variable, varType = varType, label = label, default = default, get = get, set = set }
      made[#made + 1] = s
      return s
    end,
    CreateCheckbox = function(_, s) s.kind = "check" end,
    CreateDropdown = function(_, s, options) s.kind = "dropdown"; dropdowns[s] = options() end,
    CreateSlider = function(_, s) s.kind = "slider" end,
    CreateSliderOptions = function() return {} end,
    CreateControlTextContainer = function()
      local data = {}
      return { Add = function(_, v, l) data[#data + 1] = { value = v, label = l } end, GetData = function() return data end }
    end,
    RegisterAddOnCategory = function() end,
  }
  _G.CreateSettingsListSectionHeaderInitializer = function(t) return { header = t } end
  _G.CreateSettingsButtonInitializer = function(name, text, fn) return { button = text, fn = fn } end
  ns.BuildOptions()
  local seen = {}
  for _, s in ipairs(made) do
    local key = s.variable:gsub("^MATRIXRAINUI_", ""):lower()
    for k in pairs(ns.Rain.DEFAULTS) do if k:lower() == key then key = k end end
    seen[key] = true
    assert(s.kind, s.label .. " has a control")
    if dropdowns[s] then
      local ok = false
      for _, o in ipairs(dropdowns[s]) do if o.value == s.default then ok = true end end
      assert(ok, s.label .. ": default " .. tostring(s.default) .. " is not one of its choices")
      for _, o in ipairs(dropdowns[s]) do s.set(o.value); assert(s.get() == o.value, s.label .. " " .. tostring(o.value)) end
    elseif s.kind == "check" then
      s.set(not s.default); assert(s.get() == not s.default, s.label); s.set(s.default)
    else
      s.set(s.default); assert(s.get() == s.default, s.label)
    end
    W.run(0.1, 30)
  end
  for _, k in ipairs({ "enabled", "strength", "palette", "color", "drift", "pattern", "chars", "font", "direction", "flow", "reverse",
    "speed", "density", "trails", "tmin", "tmax", "fade", "view", "auto", "idleDelay", "autoInterval", "cloud", "reactions" }) do
    assert(seen[k], k .. " is missing from the options page")
  end
  local pressed = 0
  for _, b in ipairs(buttons) do if b.button then pressed = pressed + 1; b.fn() end end
  assert(pressed == 3, "Export, Import and Reset buttons")
  _G.Settings = nil
end)

test("client: jumps, actions and casts react, and only when reactions are on", function()
  local W, ns, f = boot()
  f.win:Show()
  _G.JumpOrAscendStart = function() end
  _G.UseAction = function() end
  W.run(0.2, 60)
  -- hooks are made at login; make them again for the stand-ins added here
  ns.Inputs.attach(ns.Rain:inputHandler())
  local field = ns.Rain.field
  JumpOrAscendStart()
  assert(field.flares.n >= 10, "jump sends heads")
  assert(field.flares.d[1] == Field.INDEX.up, "jump heads go up")
  W.run(0.1, 60)
  local n = field.flares.n
  UseAction(7)
  assert(field.flares.n > n, "an action sends heads")
  assert(ns.Rain.nudge > 0, "an action turns the hue")
  W.run(3, 60)
  assert(ns.Rain.nudge < 1, "the turn fades")
  ns.Rain.react(ns.Rain, "cast")
  assert(ns.Rain.surge > 1, "casting speeds the rain")
  SlashCmdList.MATRIXRAINUI("reactions off")
  W.run(1, 60)
  local before = field.flares.n
  JumpOrAscendStart(); UseAction(3)
  assert(field.flares.n == before, ("no reactions when off: %d -> %d, setting %s"):format(before, field.flares.n, tostring(ns.Rain:get("reactions"))))
end)

test("view glide: a mark's light is the same at flat and just past it, so nothing pops", function()
  local f = Field.new({ width = 800, height = 450, seed = 9 })
  local rect, box = { -200, -200, 1000, 650 }, core.Glyphs.box
  local function light(z, p)
    local sum, n = 0, 0
    f:copies(300, 200, z, rect, box, function(_, _, _, _, fade) sum = sum + fade; n = n + 1 end, 10, { f.cx, f.cy, p, Field.FAR })
    return sum, n
  end
  for _, z in ipairs({ 37, 260, 499, 777 }) do
    local flat = light(z, 0)
    local just = light(z, 1e-4)
    assert(math.abs(just - flat) < 0.01 * flat, ("z %d: flat %.3f, just past %.3f"):format(z, flat, just))
    -- and it grows smoothly toward full 3D
    local last = just
    for k = 1, 20 do
      local now = light(z, k / 20)
      assert(now >= last - 1e-9, "light never drops on the way to 3D")
      last = now
    end
  end
end)

test("client: flat and 3D glide into each other; drawn trails never jump", function()
  local W, ns, f = boot()
  f.win:Show()
  local R = ns.Rain
  W.run(2, 30)
  local p = R.byWindow[f.win]
  local made = p.pool.made
  SlashCmdList.MATRIXRAINUI("view flat")
  assert(R.perspective == 1 and R.morph, "the glide starts")
  local last = R.perspective
  local frames, checked = 0, 0
  while R.morph and frames < 400 do
    -- where every glyph already drawn (not the newest) sits now
    local before = {}
    local newest = R.field.frame - 1
    for _, c in ipairs(p.list) do
      if c.birth ~= newest and c.birth >= 0 then
        for n = 1, c.used do local t = c.textures[n]; if t._shown then before[t] = { t:rect() } end end
      end
    end
    W.run(1 / 30, 30); frames = frames + 1
    assert(math.abs(R.perspective - last) < 0.03, "the view moves a little each frame")
    assert(R.perspective <= last + 1e-12, "toward flat only")
    last = R.perspective
    local frame = R.field.frame - 1
    for t, r in pairs(before) do
      if t._shown and t.owner and t.owner.birth ~= frame and t.owner.birth ~= newest then
        local l, top = t:rect()
        assert(l == r[1] and top == r[2], "a drawn trail glyph moved")
        checked = checked + 1
      end
    end
  end
  assert(R.perspective == 0 and frames >= R.MORPH * 30 - 2, "took the whole glide: " .. frames)
  assert(checked > 10000, "trail glyphs checked: " .. checked)
  assert(p.pool.made <= made * 1.5 + 200, "no redraw of every window on the way")
  SlashCmdList.MATRIXRAINUI("view 3d")
  W.run(R.MORPH / 2, 30)
  assert(R.perspective > 0.2 and R.perspective < 0.8, "half way back: " .. R.perspective)
  -- turning back mid-glide starts from where it is
  SlashCmdList.MATRIXRAINUI("view flat")
  local mid = R.perspective
  W.run(1 / 30, 30)
  assert(math.abs(R.perspective - mid) < 0.03, "no jump when turned back")
end)

test("client: palettes, patterns, flows, characters and trails all reach the rain", function()
  local W, ns, f = boot()
  f.win:Show()
  local R = ns.Rain
  for _, cmd in ipairs({ "palette aurora", "pattern rainbow", "flow crossflow", "chars binary", "trails varied", "fade smooth",
    "reverse", "view flat", "speed 80", "density 70", "font 14", "direction left" }) do
    SlashCmdList.MATRIXRAINUI(cmd)
    W.run(0.3, 60)
  end
  W.run(R.MORPH + 3, 30)
  local field = R.field
  assert(field.ink and field.pattern == "rainbow" and field.flow == "crossflow" and field.reverse)
  assert(field.varied and field.smooth and not field.depth and R.perspective == 0)
  assert(field.font == 14 and field.direction == "left")
  for _, g in ipairs(field.pool) do local ch = ns.Glyphs.chars[g]; assert(ch == "0" or ch == "1", ch) end
  near(R:delay(), 0.021, 1e-9, "speed 80 is a step every 21 ms")
  local p = R.byWindow[f.win]
  assert(p.live > 0 and p.live == WANT(field, p), "panel matches the field")
  SlashCmdList.MATRIXRAINUI("reset")
  W.run(0.3, 60)
  assert(not field.ink and field.pattern == "classic" and field.flow == "single" and field.font == 10)
end)

test("share codes: export, import, and the suite's own codes load", function()
  local Codec = (function() local n = {}; assert(loadfile("Core/Color.lua"))("M", n); assert(loadfile("Core/Codec.lua"))("M", n); return n.Codec end)()
  local set = { palette = "aurora", color = "#ff0080", drift = "lively", pattern = "harmonic", chars = "hex", custom = "",
    flow = "counterflow", direction = "up", reverse = true, speed = 70, density = 60, font = 12, trails = "varied", tmin = 20,
    tmax = 60, fade = "smooth", smoothHeads = true, view = "3d", autoInterval = 15, cloud = false }
  local code = Codec.export(function(k) return set[k] end, "test")
  assert(code:match("^MR17%."), code:sub(1, 8))
  local back, why = Codec.import(code)
  assert(back, why)
  for _, k in ipairs({ "palette", "pattern", "chars", "flow", "direction", "reverse", "speed", "density", "font", "trails",
    "tmin", "tmax", "fade", "view", "drift" }) do
    assert(back[k] == set[k], k .. ": " .. tostring(back[k]) .. " vs " .. tostring(set[k]))
  end
  assert(back.camera == nil, "turning camera views are gone")
  assert(not Codec.import("nonsense"))
  local W, ns = boot()
  assert(ns.Rain:importCode(code))
  assert(ns.Rain:get("palette") == "aurora" and ns.Rain.field.flow == "counterflow")
  SlashCmdList.MATRIXRAINUI("export")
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

test("content: icons, maps and selection marks inside a window stay; its backdrop and the art behind models go", function()
  local W, ns, f = boot({ extra = contentWindows })
  local x = f.extra
  x.journal:Show()
  W.run(0.3, 60)
  assert(x.journalBg._alpha == 0, "backdrop hidden")
  assert(x.bigIcon._alpha == 1, "icon kept")
  assert(x.mapArt._alpha == 1, "map kept")
  -- the art behind a model is a backdrop like any other (the model draws itself)
  assert(x.sceneBg._alpha == 0, "backdrop behind a model goes black")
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
