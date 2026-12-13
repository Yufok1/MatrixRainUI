-- Cost of the rain in the stand-in client: copies on screen, client calls
-- and memory per second, for a few window sizes (UI units at scale 1).
package.path = "./tests/?.lua;" .. package.path
local say = print
local mode = arg[1] or "fixed"
local cap = tonumber(arg[2])
local interval = tonumber(arg[3])
local sizes = { { "character sheet", 384, 512 }, { "spellbook", 540, 540 }, { "bag", 180, 240 }, { "settings", 940, 700 } }
for _, sz in ipairs(sizes) do
  package.loaded.wow = nil
  local W = require("wow")
  W.print = function() end
  W.install()
  local win = W.CreateFrame("Frame", "CharacterFrame", W.UIParent)
  win:SetSize(sz[2], sz[3]); win:SetPoint("TOPLEFT", W.UIParent, "TOPLEFT", 200, -100); win._level = 5
  win:Hide()
  local ns = W.load(".")
  ns.Rain.events:fire("ADDON_LOADED", "MatrixRainUI")
  ns.Rain.events:fire("PLAYER_LOGIN")
  SlashCmdList.MATRIXRAINUI("camera " .. mode)
  if os.getenv("AUTO") ~= "1" then SlashCmdList.MATRIXRAINUI("auto off") end
  if cap then ns.Rain.ORBIT_WORK = cap end
  if interval then ns.Rain.ORBIT_INTERVAL = interval end
  win:Show()
  W.run(tonumber(os.getenv("WARM") or 8), 60)
  collectgarbage("collect")
  local mem0, calls0, t0 = collectgarbage("count"), W.calls, os.clock()
  collectgarbage("stop")
  local SAMPLE = tonumber(os.getenv("SAMPLE") or 2)
  W.run(SAMPLE, 60)
  local mem = (collectgarbage("count") - mem0) / SAMPLE
  collectgarbage("restart")
  local p = ns.Rain.byWindow[win]
  local made = ns.Panel.stats()
  say(("%-10s %-16s %4dx%-4d live %6d  textures made %6d  client calls/s %7d  KB/s %6.1f  lua ms/frame %.2f"):format(
    mode, sz[1], sz[2], sz[3], p.live, made, (W.calls - calls0) / SAMPLE, mem, (os.clock() - t0) * 1000 / (60 * SAMPLE)))
end
