-- A small stand-in for the WoW client, enough to run MatrixRainUI offline:
-- frames with levels, scale, anchors resolved to screen rectangles,
-- textures and font strings that remember what was set on them, and a call
-- counter for the cost numbers.
local W = { calls = 0, frames = {}, screenW = 1920, screenH = 1080, combat = false, time = 0 }

local function count() W.calls = W.calls + 1 end

local Region = {}
Region.__index = Region
function Region:GetObjectType() return self.kind end
function Region:GetName() return self.name end
function Region:SetParent(p) count(); self._parent = p end
function Region:GetParent() return self._parent end
function Region:Show() count(); self._shown = true; if self.onShow then self:onShow() end end
function Region:Hide() count(); local was = self:IsVisible(); self._shown = false; if was and self.onHide then self:onHide() end end
function Region:IsShown() return self._shown end
function Region:IsVisible()
  local f = self
  while f do
    if not f._shown then return false end
    f = f._parent
  end
  return true
end
function Region:SetAlpha(a) count(); self._alpha = a end
function Region:GetAlpha() return self._alpha end
function Region:GetEffectiveAlpha()
  local a, f = 1, self
  while f do a = a * (f._alpha or 1); f = f._parent end
  return a
end
function Region:SetSize(w, h) count(); self._w, self._h = w, h end
function Region:SetWidth(w) self._w = w end
function Region:SetHeight(h) self._h = h end
function Region:ClearAllPoints()
  count()
  local pts = self._points
  if pts then for k in pairs(pts) do pts[k] = nil end end
end
function Region:SetPoint(point, rel, relPoint, x, y)
  count()
  self._points = self._points or {}
  local p = self._points[point]
  if not p then p = {}; self._points[point] = p end
  p[1], p[2], p[3], p[4] = rel, relPoint, x or 0, y or 0
end
function Region:SetAllPoints(rel) count(); self._points = { ALL = { rel } } end
function Region:GetEffectiveScale()
  local s, f = 1, self
  while f do s = s * (f._scale or 1); f = f._parent end
  return s
end
function Region:SetScale(s) self._scale = s end
-- Screen rectangle in this region's own units (left, bottom, right, top).
function Region:rect()
  local pts = self._points or {}
  if pts.ALL then
    local rel = pts.ALL[1]
    local l, b, r, t = rel:rect()
    local k = rel:GetEffectiveScale() / self:GetEffectiveScale()
    return l * k, b * k, r * k, t * k
  end
  local tl = pts.TOPLEFT
  if tl then
    local rel = tl[1]
    local l, b, r, t = rel:rect()
    local k = rel:GetEffectiveScale() / self:GetEffectiveScale()
    local left, top = l * k + tl[3], t * k + tl[4]
    return left, top - (self._h or 0), left + (self._w or 0), top
  end
  if self._box then return self._box[1], self._box[2], self._box[3], self._box[4] end
  return 0, 0, self._w or 0, self._h or 0
end
function Region:GetLeft() local l = self:rect(); return l end
function Region:GetBottom() local _, b = self:rect(); return b end
function Region:GetRight() local _, _, r = self:rect(); return r end
function Region:GetTop() local _, _, _, t = self:rect(); return t end
function Region:GetWidth() local l, _, r = self:rect(); return r - l end
function Region:GetHeight() local _, b, _, t = self:rect(); return t - b end

local Texture = setmetatable({}, { __index = Region })
Texture.__index = Texture
function Texture:SetTexture(path, wrapH, wrapV, filter) count(); self._file = path; self._filter = filter end
function Texture:SetColorTexture(r, g, b, a) count(); self._file = nil; self._solid = { r, g, b, a } end
function Texture:SetTexCoord(a, b, c, d) count(); local uv = self._uv or {}; self._uv = uv; uv[1], uv[2], uv[3], uv[4] = a, b, c, d end
function Texture:SetVertexColor(r, g, b) count(); local c = self._color or {}; self._color = c; c[1], c[2], c[3] = r, g, b end
function Texture:SetDrawLayer(layer, sub) count(); self._layer, self._sublevel = layer, sub or 0 end
function Texture:GetDrawLayer() return self._layer, self._sublevel end
function Texture:GetBlendMode() return self._blend or "BLEND" end

local FontString = setmetatable({}, { __index = Region })
FontString.__index = FontString
function FontString:SetTextColor(r, g, b, a) count(); self._color = { r, g, b, a or 1 } end
function FontString:GetTextColor() local c = self._color; return c[1], c[2], c[3], c[4] end
function FontString:SetText(text) count(); self._text = text end
function FontString:GetText() return self._text end
function FontString:SetFormattedText(fmt, ...) count(); self._text = fmt:format(...) end
function FontString:GetNumLines() return self._lines or 1 end
function FontString:SetFontObject(font) count(); self._font = font; if font and font._color then self._color = { unpack(font._color) } end end
function FontString:SetShadowOffset(x, y) self._shadow = self._shadow or { 0, 0, 0, 0, 0, 0 }; self._shadow[1], self._shadow[2] = x, y end
function FontString:GetShadowOffset() local s = self._shadow or {}; return s[1] or 0, s[2] or 0 end
function FontString:SetShadowColor(r, g, b, a) self._shadow = self._shadow or { 0, 0, 0, 0, 0, 0 }; local s = self._shadow; s[3], s[4], s[5], s[6] = r, g, b, a end
function FontString:GetShadowColor() local s = self._shadow or {}; return s[3] or 0, s[4] or 0, s[5] or 0, s[6] or 0 end

local Frame = setmetatable({}, { __index = Region })
Frame.__index = Frame
function Frame:CreateTexture(name, layer, _, sub)
  count()
  local t = setmetatable({ kind = "Texture", name = name, _parent = self, _shown = true, _alpha = 1, _layer = layer or "ARTWORK", _sublevel = sub or 0 }, Texture)
  self.regions[#self.regions + 1] = t
  return t
end
function Frame:CreateFontString(name, layer)
  local f = setmetatable({ kind = "FontString", name = name, _parent = self, _shown = true, _alpha = 1, _layer = layer or "ARTWORK", _color = { 1, .82, 0, 1 } }, FontString)
  self.regions[#self.regions + 1] = f
  return f
end
function Frame:GetRegions()
  local out = {}
  for _, r in ipairs(self.regions) do if r._parent == self then out[#out + 1] = r end end
  return (table.unpack or unpack)(out)
end
function Frame:GetChildren()
  local out = {}
  for _, f in ipairs(W.frames) do if f._parent == self then out[#out + 1] = f end end
  return unpack(out)
end
-- SimpleHTML: one color per text type.
function Frame:SetTextColor(kind, r, g, b, a)
  if type(kind) ~= "string" then kind, r, g, b, a = "P", kind, r, g, b end
  self._html = self._html or {}; self._html[kind] = { r, g, b, a or 1 }
end
function Frame:GetTextColor(kind)
  local c = (self._html or {})[kind or "P"]
  if c then return c[1], c[2], c[3], c[4] end
  return 1, 1, 1, 1
end
function Frame:SetShadowOffset() end
function Frame:SetShadowColor() end
function Frame:GetText() return self._text end
-- Buttons fill their label inside the client, not through the label's own methods.
function Frame:SetFontString(fs) self._fs = fs end
function Frame:GetFontString() return self._fs end
function Frame:SetText(text) count(); if self._fs then self._fs._text = text end; self._text = text end
function Frame:SetFormattedText(fmt, ...) self:SetText(fmt:format(...)) end
function Frame:SetFrameLevel(l) count(); self._level = l end
function Frame:GetFrameLevel() return self._level end
function Frame:GetFrameStrata() local f = self; while f do if f._strata then return f._strata end f = f._parent end return "MEDIUM" end
function Frame:SetFrameStrata(s) self._strata = s end
function Frame:SetClipsChildren(on) self._clips = on end
function Frame:SetScript(event, fn) self.scripts[event] = fn end
function Frame:HookScript(event, fn)
  local old = self.scripts[event]
  self.scripts[event] = function(...) if old then old(...) end fn(...) end
  if event == "OnShow" then self.onShow = function(s) s.scripts.OnShow(s) end end
  if event == "OnHide" then self.onHide = function(s) s.scripts.OnHide(s) end end
end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:fire(event, ...) if self.events[event] and self.scripts.OnEvent then self.scripts.OnEvent(self, event, ...) end end

W.named = {}
function W.CreateFrame(kind, name, parent)
  count()
  local f = setmetatable({ kind = kind or "Frame", name = name, _parent = parent, _shown = true, _alpha = 1, regions = {}, scripts = {}, events = {},
    _level = parent and (parent._level or 0) + 1 or 0 }, Frame)
  W.frames[#W.frames + 1] = f
  if name then _G[name] = f; W.named[name] = true end
  return f
end

-- Install the stand-in as globals.
function W.install()
  -- every test starts clean: no frames or stand-ins left over from the last one
  for name in pairs(_G.__wowNamed or {}) do _G[name] = nil end
  _G.JumpOrAscendStart, _G.UseAction = nil, nil
  W.named = {}
  _G.__wowNamed = W.named
  W.UIParent = W.CreateFrame("Frame", "UIParent")
  W.UIParent._box = { 0, 0, 768 * W.screenW / W.screenH, 768 }
  _G.CreateFrame = W.CreateFrame
  _G.GetPhysicalScreenSize = function() return W.screenW, W.screenH end
  _G.GetScreenWidth = function() return 768 * W.screenW / W.screenH end
  _G.GetScreenHeight = function() return 768 end
  _G.GetTime = function() return W.time end
  _G.InCombatLockdown = function() return W.combat end
  _G.issecurevariable = function(name) return not (W.insecure and W.insecure[name]) end
  _G.hooksecurefunc = function(a, b, c)
    if type(a) == "table" then
      local old = a[b]
      a[b] = function(...) local r = { old(...) }; c(...); return unpack(r) end
    else
      local old = _G[a]
      _G[a] = function(...) old(...); b(...) end
    end
  end
  _G.debugprofilestop = function() return os.clock() * 1000 end
  _G.GetUnitSpeed = function() return W.speed or 0 end
  _G.GetPlayerFacing = function() return W.facing end
  _G.SlashCmdList = {}
  _G.UIPanelWindows = {}
  _G.print = W.print or print
  for _, name in ipairs({ "MoveForwardStart", "MoveForwardStop", "MoveBackwardStart", "MoveBackwardStop",
    "StrafeLeftStart", "StrafeLeftStop", "StrafeRightStart", "StrafeRightStop", "TurnLeftStart", "TurnLeftStop",
    "TurnRightStart", "TurnRightStop", "MoveAndSteerStart", "MoveAndSteerStop", "ToggleAutoRun", "StartAutoRun",
    "StopAutoRun" }) do _G[name] = function() end end
end

-- Load the addon's files in TOC order into one namespace.
function W.load(dir)
  local ns = {}
  for line in io.lines(dir .. "/MatrixRainUI.toc") do
    if line:match("%.lua$") then
      local path = dir .. "/" .. line:gsub("\\", "/")
      assert(loadfile(path))("MatrixRainUI", ns)
    end
  end
  return ns
end

-- Run the client for `seconds` at `fps`.
function W.run(seconds, fps, onFrame)
  local dt = 1 / fps
  for _ = 1, math.floor(seconds * fps + 0.5) do
    W.time = W.time + dt
    for _, f in ipairs(W.frames) do
      if f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f, dt) end
    end
    if onFrame then onFrame() end
  end
end

return W
