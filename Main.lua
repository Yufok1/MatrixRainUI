-- MatrixRainUI: Matrix Rain Omni's rain behind Blizzard's menus and windows.
local ADDON, ns = ...
ns = ns or {}

local Field, Steering, Panel, Windows, Movement, Camera = ns.Field, ns.Steering, ns.Panel, ns.Windows, ns.Movement, ns.Camera

local Rain = { panels = {}, byWindow = {}, visible = {}, nVisible = 0 }
ns.Rain = Rain

Rain.DEFAULTS = { enabled = true, color = "#00ff41", strength = 100, camera = "fixed" }
-- Matrix Rain Omni's viewpoints. Fixed is its default.
Rain.CAMERAS = { { "fixed", "Fixed" }, { "corkscrew", "Corkscrew" }, { "gyroscope", "Gyroscope" }, { "showcase", "Showcase" } }
-- While the camera turns every glyph moves every frame. This is how much
-- work all open windows share per frame (marks looked at + 3 per glyph
-- drawn); past it the faintest far specks are left out first.
Rain.ORBIT_WORK = 6000
Rain.ORBIT_INTERVAL = 0       -- seconds between camera redraws (0 = every frame)
-- The colors Matrix Rain Omni offers: its default and its seven swatches.
Rain.COLORS = {
  { "#00ff41", "Original" }, { "#ff0000", "Red" }, { "#ff8000", "Orange" }, { "#ffff00", "Yellow" },
  { "#00ff00", "Bright green" }, { "#0080ff", "Blue" }, { "#8000ff", "Purple" }, { "#ff0080", "Pink" },
}
Rain.WARM_STEPS = 60          -- steps run at once the first time, so the rain is already falling
Rain.MAX_CATCHUP = 4          -- as the reference clock
Rain.GAP_RESET = 0.25
Rain.RESCAN = 0.5             -- seconds between background checks on open windows
Rain.DISCOVER = 2             -- seconds between looks for newly loaded windows

local function say(msg) print("|cff00ff41MatrixRainUI|r: " .. msg) end
Rain.say = say

function Rain:get(key)
  local db = MatrixRainUIDB
  local v = db and db[key]
  if v == nil then return self.DEFAULTS[key] end
  return v
end

function Rain:set(key, value)
  MatrixRainUIDB = MatrixRainUIDB or {}
  MatrixRainUIDB[key] = value
  self:apply()
end

-- Field size: screen pixels, counted the way a browser counts them on a
-- 1080-line screen, so a window covers the same share of the rain at any
-- resolution.
function Rain:screenSize()
  local w, h
  if GetPhysicalScreenSize then w, h = GetPhysicalScreenSize() end
  if not (w and h and w > 0 and h > 0) then
    local sw, sh = GetScreenWidth and GetScreenWidth() or 1024, GetScreenHeight and GetScreenHeight() or 768
    h = 1080
    w = h * sw / sh
  end
  local ratio = h > 1080 and h / 1080 or 1
  return math.floor(w / ratio + 0.5), math.floor(h / ratio + 0.5), ratio
end

-- Field pixels per unit of a frame with this effective scale (768 units
-- span the screen's height at scale 1).
function Rain:pixelsPerUnit(effectiveScale)
  return effectiveScale * self.field.height / 768
end

function Rain:ensureField()
  local w, h, ratio = self:screenSize()
  self.ratio = ratio   -- screen pixels per field pixel
  if not self.field then
    self.field = Field.new({ width = w, height = h, seed = math.floor((GetTime and GetTime() or os.time()) * 1000) })
    self.steering = Steering.new()
    self.camera = Camera.new("fixed")
    self.field:setColor(self:get("color"))
  elseif self.field.width ~= w or self.field.height ~= h then
    self.field:resize(w, h)
    self.warmed = false
  end
  if not self.warmed then
    for _ = 1, self.WARM_STEPS do self.field:step() end
    self.warmed = true
  end
end

function Rain:apply()
  if not self.field then return end
  self.field:setColor(self:get("color"))
  local mode = self:get("camera")
  if not Camera.RATE[mode] then mode = "fixed" end
  if self.camera:setMode(mode) then
    for p in pairs(self.visible) do p:rebuild() end
  end
  self.strength = math.max(0.1, math.min(1, (self:get("strength") or 100) / 100))
  local on = self:get("enabled")
  if not on then
    for _, p in ipairs(self.panels) do
      p:clear()
      p.frame:Hide()
    end
    Windows.restore()
    self:stopDriver()
  else
    for _, p in ipairs(self.panels) do
      p.frame:Show()
      if p.window:IsVisible() then self:onWindowShown(p) end
    end
    for _, p in ipairs(self.panels) do p:fade(self.field.frame - 1, self.strength) end
  end
end

-- Windows ---------------------------------------------------------------------
function Rain:onWindowShown(p)
  if not self:get("enabled") then return end
  local leave = MatrixRainUIDB and MatrixRainUIDB.leave
  if Windows.fullScreen(p.window) or (leave and leave[p.window.mruiName or ""]) then
    -- a screen-sized window is a scene (barber shop, character customizing):
    -- no backdrop, no rain, its art left alone
    p.frame:Hide()
    Windows.release(p.window)
    return
  end
  p.frame:Show()
  self:ensureField()
  if not self.visible[p] then
    self.visible[p] = true
    self.nVisible = self.nVisible + 1
  end
  p.counts = Windows.blacken(p.window, p.frame)
  p:rebuild()
  p:setQuiet(p.counts.texts)
  self:soon()
  p:fade(self.field.frame - 1, self.strength)
  self:startDriver()
end

function Rain:onWindowHidden(p)
  if self.visible[p] then
    self.visible[p] = nil
    self.nVisible = self.nVisible - 1
  end
  p:clear()
  if self.nVisible <= 0 then
    self.nVisible = 0
    self:stopDriver()
  end
end

function Rain:attach(window)
  if self.byWindow[window] then return end
  if InCombatLockdown and InCombatLockdown() then
    self.pendingDiscover = true
    return
  end
  local p = Panel.new(self, window)
  p.frame.mruiOwn = true
  self.byWindow[window] = p
  self.panels[#self.panels + 1] = p
  window:HookScript("OnShow", function() self:onWindowShown(p) end)
  window:HookScript("OnHide", function() self:onWindowHidden(p) end)
  if not self:get("enabled") then p.frame:Hide() end
  if window:IsVisible() then self:onWindowShown(p) end
end

function Rain:discover()
  if InCombatLockdown and InCombatLockdown() then
    self.pendingDiscover = true
    return
  end
  self.pendingDiscover = false
  for _, window in ipairs(Windows.candidates()) do self:attach(window) end
end

-- Clock (rain-animation-clock.js): whole steps of the reference delay, at
-- most four to catch up, and a fresh start after a long gap.
function Rain:stepOnce()
  local field = self.field
  field:setDirection(self.steering.current)
  local before = field.frame - 1
  field:step()
  local newest = field.frame - 1
  if self.camera:moving() then self.steps = (self.steps or 0) + 1; return end
  for p in pairs(self.visible) do
    p:settle(before)
    p:retire(newest - Field.LIFE)
    p:fill(newest, true)
    p:fade(newest, self.strength)
  end
  self.steps = (self.steps or 0) + 1
end

function Rain:onUpdate(elapsed)
  local started = debugprofilestop and debugprofilestop()
  local speed = Movement.sample(elapsed)
  self.steering:update(elapsed, speed)
  local delay = math.max(0.004, Field.STEP_MS / 1000 * self.steering:pace())
  if self.clock == nil or elapsed > self.GAP_RESET then
    self.clock = delay
  else
    self.clock = self.clock + elapsed
  end
  local count = 0
  while self.clock >= delay and count < self.MAX_CATCHUP do
    self:stepOnce()
    self.clock = self.clock - delay
    count = count + 1
  end
  if self.clock >= delay then self.clock = self.clock % delay end
  local phase = self.clock / delay
  local newest = self.field.frame - 1
  self.rescan = (self.rescan or 0) + elapsed
  local rescan = self.rescan >= self.RESCAN
  if self.quick and self.quick > 0 then
    self.quick = self.quick - elapsed
    self.quickAt = (self.quickAt or 0) + elapsed
    if self.quickAt >= 0.05 then rescan = true end
  end
  if rescan then self.rescan = 0; self.quickAt = 0 end
  local orbit = false
  if self.camera:moving() then
    local R = self.camera:advance(elapsed)
    self.orbitClock = (self.orbitClock or 0) + elapsed
    if self.orbitClock >= self.ORBIT_INTERVAL or count > 0 then
      self.orbitClock = 0
      orbit = R
    end
  end
  for p in pairs(self.visible) do
    if orbit then
      p:measure()
      p.backlogN = 0
      p:orbit(newest, phase, orbit, self.ORBIT_WORK / math.max(1, self.nVisible))
    elseif not self.camera:moving() then
      if p:measure() then p:rebuild() end
      if p.backlogN > 0 then p:drainBacklog(newest); p:fade(newest, self.strength) end
      p:slide(newest, phase)
    end
    if rescan then
      p.counts = Windows.blacken(p.window, p.frame)
      p:setQuiet(p.counts.texts)
    end
  end
  if started then
    local ms = debugprofilestop() - started
    self.cost = (self.cost or ms) * 0.95 + ms * 0.05
  end
end

function Rain:startDriver()
  if not self.driver then
    self.driver = CreateFrame("Frame")
    self.driver:SetScript("OnUpdate", function(_, elapsed) self:onUpdate(elapsed) end)
  end
  self.clock = nil
  self.driver:Show()
end

-- Blizzard fills quest, gossip and book text just after a window shows:
-- look again every 50 ms for a moment, so dark ink is lightened at once.
Rain.QUICK = 0.4
function Rain:soon()
  self.quick = self.QUICK
  self.quickAt = 0
end
Rain.TEXT_EVENTS = { "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING", "QUEST_LOG_UPDATE",
  "GOSSIP_SHOW", "ITEM_TEXT_BEGIN", "ITEM_TEXT_READY", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MERCHANT_SHOW",
  "MERCHANT_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE", "TABARD_CANSAVE_CHANGED", "PETITION_SHOW" }

function Rain:stopDriver()
  if self.driver then self.driver:Hide() end
end

-- Slash command ---------------------------------------------------------------
function Rain:colorByName(text)
  text = (text or ""):lower()
  for _, c in ipairs(self.COLORS) do
    if c[2]:lower() == text or c[1] == text or c[1] == "#" .. text then return c[1] end
  end
end

function Rain:cameraByName(text)
  text = (text or ""):lower()
  for _, c in ipairs(self.CAMERAS) do
    if c[1] == text then return c[1] end
  end
end

function Rain:probe()
  say(("screen %dx%d field pixels, %d columns, %d on"):format(self.field.width, self.field.height, self.field.columns, #self.field.active))
  say(("movement hooks %d, facing %s, speed %s, clip %s"):format(self.hooks or 0, GetPlayerFacing and tostring(GetPlayerFacing() ~= nil) or "no",
    GetUnitSpeed and "yes" or "no", self.panels[1] and tostring(self.panels[1].frame.SetClipsChildren ~= nil) or "?"))
  local any = false
  for _, p in ipairs(self.panels) do
    if p.window:IsVisible() then
      any = true
      local c = p.counts or { textures = 0, text = 0 }
      say(("%s: strata %s level %d, rain level %d/%d, %d copies, %d backgrounds hidden, %d texts lightened"):format(
        p.window.mruiName or "?", p.window:GetFrameStrata(), p.window:GetFrameLevel(), p.frame:GetFrameLevel(),
        p.cohorts[0]:GetFrameLevel(), p.live, c.textures, c.text))
    end
  end
  if not any then say(("%d windows found; open one and probe again"):format(#self.panels)) end
end

function Rain:slash(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "on" or cmd == "off" then
    self:set("enabled", cmd == "on")
    say("rain " .. cmd)
  elseif cmd == "strength" and tonumber(rest) then
    self:set("strength", math.max(10, math.min(100, math.floor(tonumber(rest)))))
    say(("strength %d%%"):format(self:get("strength")))
  elseif cmd == "color" and self:colorByName(rest) then
    self:set("color", self:colorByName(rest))
    say("color " .. self:get("color"))
  elseif cmd == "camera" and self:cameraByName(rest) then
    self:set("camera", self:cameraByName(rest))
    say("camera " .. self:get("camera"))
  elseif cmd == "reset" then
    MatrixRainUIDB = {}
    self:apply()
    say("settings reset")
  elseif cmd == "probe" then
    self:ensureField()
    self:probe()
  elseif cmd == "text" then
    local any = false
    for p in pairs(self.visible) do
      any = true
      local seen = Windows.inspect(p.window)
      say(("%s: %d lines of text, %d lightened, %d calm areas behind text%s"):format(p.window.mruiName or "?", seen.shown, seen.fixed,
        p.quiet and p.quiet.n or 0, #seen.dark > 0 and (", still dark: " .. table.concat(seen.dark, ", ")) or ", none still dark"))
    end
    if not any then say("open a quest, gossip or other window and try again") end
  elseif cmd == "art" then
    local any = false
    for p in pairs(self.visible) do
      any = true
      local names = Windows.hiddenIn(p.window)
      say(("%s: %d pieces of art hidden%s"):format(p.window.mruiName or "?", #names,
        #names > 0 and (": " .. table.concat(names, ", ", 1, math.min(#names, 12)) .. (#names > 12 and ", ..." or "")) or ""))
    end
    if not any then say("open a window and try again") end
  elseif cmd == "leave" then
    -- leave a window as Blizzard drew it: /mrui leave (open windows) or /mrui leave <name>
    MatrixRainUIDB.leave = MatrixRainUIDB.leave or {}
    local names = {}
    if rest ~= "" then names[1] = rest else for p in pairs(self.visible) do names[#names + 1] = p.window.mruiName end end
    if #names == 0 then
      local list = {}
      for name in pairs(MatrixRainUIDB.leave) do list[#list + 1] = name end
      say(#list > 0 and ("left alone: " .. table.concat(list, ", ") .. ". /mrui leave <name> again to bring the rain back") or "open a window first, or /mrui leave <window name>")
    end
    for _, name in ipairs(names) do
      local on = not MatrixRainUIDB.leave[name]
      MatrixRainUIDB.leave[name] = on or nil
      local p = _G[name] and self.byWindow[_G[name]]
      if p then
        if on then
          self:onWindowHidden(p); p.frame:Hide(); Windows.release(p.window)
        elseif p.window:IsVisible() then
          self:onWindowShown(p)
        end
      end
      say(name .. (on and " left as Blizzard draws it" or " gets the rain again"))
    end
  elseif cmd == "stats" then
    local live = 0
    for p in pairs(self.visible) do live = live + p.live end
    say(("%d glyph copies on screen, %d textures made, %.2f ms a frame"):format(live, Panel.stats(), self.cost or 0))
  elseif cmd == "options" or cmd == "" then
    if ns.OpenOptions then ns.OpenOptions() end
    say("/mrui on | off | strength 10-100 | color original/red/orange/yellow/bright green/blue/purple/pink | camera fixed/corkscrew/gyroscope/showcase | reset | probe | stats | text | art | leave")
  else
    say("/mrui on | off | strength 10-100 | color <name> | camera <name> | reset | probe | stats | text | art | leave")
  end
end

-- Events ----------------------------------------------------------------------
Rain.textEvent = {}
for _, event in ipairs(Rain.TEXT_EVENTS) do Rain.textEvent[event] = true end

local events = CreateFrame("Frame")
Rain.events = events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("UI_SCALE_CHANGED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
for _, event in ipairs(Rain.TEXT_EVENTS) do pcall(events.RegisterEvent, events, event) end
events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    MatrixRainUIDB = MatrixRainUIDB or {}
  elseif event == "PLAYER_LOGIN" then
    Rain:ensureField()
    Rain.hooks = Movement.attach(Rain.steering)
    Rain:apply()
    Rain:discover()
    if ns.BuildOptions then ns.BuildOptions() end
    local timer = 0
    events:SetScript("OnUpdate", function(_, elapsed)
      timer = timer + elapsed
      if timer >= Rain.DISCOVER then
        timer = 0
        if Rain.pendingDiscover then Rain:discover() end
      end
    end)
  elseif event == "ADDON_LOADED" then
    if Rain.field then Rain:discover() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if Rain.pendingDiscover then Rain:discover() end
  elseif Rain.textEvent[event] then
    if Rain.nVisible > 0 then Rain:soon() end
  elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
    if Rain.field then
      Rain:ensureField()
      for p in pairs(Rain.visible) do p:rebuild() end
    end
  end
end)

SLASH_MATRIXRAINUI1 = "/mrui"
SlashCmdList.MATRIXRAINUI = function(msg) Rain:slash(msg) end

return Rain
