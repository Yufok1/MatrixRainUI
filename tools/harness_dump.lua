-- Run MatrixRainUI in the stand-in client and dump what it draws, frame by
-- frame: every visible glyph texture as it would reach the screen.
-- usage: lua5.1 tools/harness_dump.lua outprefix fps frames warmSeconds name:x:y:w:h ...
--   (window rectangles in UI units from the screen's top-left, 768 units tall)
-- Each frame file: "x y edge alpha u0 u1 v0 v1 page r g b nearest" in screen pixels, y down.
package.path = "./tests/?.lua;" .. package.path
local prefix, fps, frames, warm = arg[1], tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4])
local W = require("wow")
W.print = function() end
W.screenW, W.screenH = 1920, 1080
W.install()
W.time = tonumber(os.getenv("MRUI_SEED") or "0")
local wins = {}
for i = 5, #arg do
  local name, x, y, w, h = arg[i]:match("^(%w+):([%d.]+):([%d.]+):([%d.]+):([%d.]+)$")
  local win = W.CreateFrame("Frame", name, W.UIParent)
  win:SetSize(tonumber(w), tonumber(h)); win:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", tonumber(x), -tonumber(y)); win._level = 5
  win:Hide()
  wins[#wins + 1] = win
end
-- MRUI_TEXT="Window:x:y:w:h:lines;..." puts text (dark parchment ink) in a
-- window, in UI units from its top-left, for the calm-behind-text previews.
for spec in (os.getenv("MRUI_TEXT") or ""):gmatch("[^;]+") do
  local name, x, y, w, h, lines = spec:match("^(%w+):([%d.]+):([%d.]+):([%d.]+):([%d.]+):(%d+)$")
  local win = _G[name]
  local fs = win:CreateFontString(nil, "ARTWORK")
  fs:SetSize(tonumber(w), tonumber(h)); fs:SetPoint("TOPLEFT", win, "TOPLEFT", tonumber(x), -tonumber(y))
  fs._color = { 0.18, 0.12, 0.06, 1 }; fs._lines = tonumber(lines); fs:SetText("text")
end
local ns = W.load(".")
ns.Rain.events:fire("ADDON_LOADED", "MatrixRainUI")
ns.Rain.events:fire("PLAYER_LOGIN")
-- MRUI_CAMERA=corkscrew|gyroscope|showcase and MRUI_CAMTIME=camera seconds
if os.getenv("MRUI_CAMERA") then SlashCmdList.MATRIXRAINUI("camera " .. os.getenv("MRUI_CAMERA")) end
-- MRUI_CMDS="palette aurora;flow crossflow" runs /mrui commands first
for cmd in (os.getenv("MRUI_CMDS") or ""):gmatch("[^;]+") do SlashCmdList.MATRIXRAINUI(cmd) end
if os.getenv("MRUI_WORK") then ns.Rain.ORBIT_WORK = tonumber(os.getenv("MRUI_WORK")) end
for _, w in ipairs(wins) do w:Show() end
W.run(warm, fps)
local k = 1080 / 768
local camTime = tonumber(os.getenv("MRUI_CAMTIME") or "")
for f = 1, frames do
  if camTime then
    -- hold the camera on the reference's path at camTime + f/fps (gyroscope rate etc.)
    local cam = ns.Rain.camera
    cam.time = camTime + (f - 1) / fps * ns.Camera.RATE[cam.mode] - 1 / fps * ns.Camera.RATE[cam.mode]
  end
  W.run(1 / fps, fps)
  local out = {}
  for _, win in ipairs(wins) do
    local p = ns.Rain.byWindow[win]
    for _, c in ipairs(p.list) do
      local ca = c.alpha
      if ca and ca > 0 then
        local list, count = c.textures, c.used
        if c.byKey then list, count = c.active, c.nactive end
        for n = 1, count do
          local t = list[n]
          if t._shown then
            local l, _, _, top = t:rect()
            local s = t:GetEffectiveScale() * k
            -- page: rainN = N, asciiN = 1000 + N; last column 1 = drawn without filtering
            local kind, em = (t._file or ""):match("(%a+)(%d+)$")
            local page = (kind == "ascii" and 1000 or 0) + tonumber(em)
            out[#out + 1] = string.format("%.3f %.3f %.4f %.5f %.6f %.6f %.6f %.6f %d %.5f %.5f %.5f %d",
              l * s, 1080 - top * s, t._w * s, t:GetEffectiveAlpha(), t._uv[1], t._uv[2], t._uv[3], t._uv[4], page,
              t._color[1], t._color[2], t._color[3], t._filter == "NEAREST" and 1 or 0)
          end
        end
      end
    end
  end
  local fh = io.open(("%s%03d.txt"):format(prefix, f), "w")
  fh:write(table.concat(out, "\n"), "\n")
  fh:close()
end
