-- MatrixRainUI: Matrix Rain Omni's rain behind Blizzard's menus and windows.
local ADDON, ns = ...
ns = ns or {}

local Field, Steering, Panel, Windows, Movement, Camera = ns.Field, ns.Steering, ns.Panel, ns.Windows, ns.Movement, ns.Camera
local Color, Auto, Inputs, Codec = ns.Color, ns.Auto, ns.Inputs, ns.Codec
local Safe = ns.Safe
local floor, max, min, sin, exp, abs = math.floor, math.max, math.min, math.sin, math.exp, math.abs

local Rain = { panels = {}, byWindow = {}, visible = {}, nVisible = 0, live = {}, pool = { n = 0, made = 0 } }
ns.Rain = Rain

-- Settings. Rain look values are the suite's own defaults.
Rain.DEFAULTS = {
  enabled = true, strength = 100,
  palette = "single", color = "#00ff41", drift = "gentle", hueShift = 0,
  pattern = "classic", chars = "katakana", custom = "",
  flow = "single", direction = "follow", reverse = false,
  speed = 66, density = 50, font = 10,
  trails = "even", tmin = 12, tmax = 100, fade = "stepped", smoothHeads = true,
  camera = "fixed", view = "3d",
  auto = "idle", autoInterval = 12, cloud = true, idleDelay = 8,
  reactions = true,
}
-- What Auto may change on the live look (never the saved settings).
Rain.LOOK = { "direction", "flow", "camera", "view", "palette", "hueShift", "speed", "density", "font", "chars", "pattern",
  "fade", "trails", "tmin", "tmax", "reverse" }

Rain.CAMERAS = { { "fixed", "Fixed" }, { "corkscrew", "Corkscrew" }, { "gyroscope", "Gyroscope" }, { "showcase", "Showcase" } }
Rain.DIRECTIONS = { { "follow", "Follow my movement" }, { "down", "Down" }, { "up", "Up" }, { "left", "Left" }, { "right", "Right" },
  { "toward", "Toward me" }, { "away", "Away" } }
Rain.CHARSETS = { { "katakana", "Katakana" }, { "matrix", "Matrix" }, { "binary", "Binary" }, { "hex", "Hex" }, { "symbols", "Symbols" },
  { "custom", "Custom" } }
Rain.DRIFTS = { { "off", "Off" }, { "gentle", "Gentle" }, { "lively", "Lively" }, { "wild", "Wild" } }
Rain.DRIFT = { off = 0, gentle = 0.35, lively = 0.7, wild = 1 }
-- While the camera turns every glyph moves every frame. This is how much
-- work all open windows share per frame; past it the faintest far specks
-- are left out first.
Rain.ORBIT_WORK = 6000
-- Every glyph copy is a texture the game draws each frame and moves while
-- it is new, so the copies all open windows share are held near BUDGET:
-- when many windows are open, the eye sees less far into the rain. The far
-- layers are the smallest and dimmest and hold most of the copies, so they
-- go first, fading out at the nearer distance as they do at the far one.
Rain.BUDGET_DEFAULT = 10000
Rain.BUDGET = Rain.BUDGET_DEFAULT
Rain.NEAREST_FAR = 900     -- never closer than this (focus is at 500)
Rain.FAR_STEP = 150        -- how far the distance moves per look while nothing opens or closes
Rain.ORBIT_INTERVAL = 0
Rain.COLORS = {
  { "#00ff41", "Original" }, { "#ff0000", "Red" }, { "#ff8000", "Orange" }, { "#ffff00", "Yellow" },
  { "#00ff00", "Bright green" }, { "#0080ff", "Blue" }, { "#8000ff", "Purple" }, { "#ff0080", "Pink" },
}
Rain.WARM_STEPS = 60
Rain.MAX_CATCHUP = 4
Rain.GAP_RESET = 0.25
Rain.RESCAN = 0.5
Rain.DISCOVER = 2
-- Reactions to the player's own presses.
Rain.NUDGE = 18            -- degrees an action turns the hue, fading over NUDGE_TIME
Rain.NUDGE_TIME = 1.5
Rain.SURGE = 1.35          -- step speed while a spell is being sent, fading over SURGE_TIME
Rain.SURGE_TIME = 0.8
Rain.DEDUPE = 0.05         -- one press reaches us by hook and by key: count it once

local function say(msg) print("|cff00ff41MatrixRainUI|r: " .. msg) end
Rain.say = say

local function now() return Safe.call(GetTime) or 0 end

-- Saved setting.
function Rain:get(key)
  local db = MatrixRainUIDB
  local v = db and db[key]
  if v == nil then return self.DEFAULTS[key] end
  return v
end

-- The look on screen: Auto's live value if it has one, else the setting.
function Rain:value(key)
  local v = self.live[key]
  if v ~= nil then return v end
  return self:get(key)
end

function Rain:set(key, value)
  MatrixRainUIDB = MatrixRainUIDB or {}
  MatrixRainUIDB[key] = value
  self.live[key] = nil
  if key == "enabled" then self:apply() else self:applyKey(key, false); self:afterLook() end
end

-- Field size: screen pixels, counted the way a browser counts them on a
-- 1080-line screen, so a window covers the same share of the rain at any
-- resolution.
function Rain:screenSize()
  local w, h
  if GetPhysicalScreenSize then
    local ok, a, b = pcall(GetPhysicalScreenSize)
    if ok then w, h = Safe.number(a), Safe.number(b) end
  end
  if not (w and h and w > 0 and h > 0) then
    local sw, sh = Safe.call(GetScreenWidth) or 1024, Safe.call(GetScreenHeight) or 768
    if sw <= 0 or sh <= 0 then sw, sh = 1024, 768 end
    h = 1080
    w = h * sw / sh
  end
  local ratio = h > 1080 and h / 1080 or 1
  return floor(w / ratio + 0.5), floor(h / ratio + 0.5), ratio
end

function Rain:pixelsPerUnit(effectiveScale)
  return effectiveScale * self.field.height / 768
end

function Rain:ensureField()
  local w, h, ratio = self:screenSize()
  self.ratio = ratio
  if not self.field then
    self.field = Field.new({ width = w, height = h, seed = floor((Safe.call(GetTime) or os.time()) * 1000) })
    self.steering = Steering.new()
    Movement.steering = self.steering
    self.camera = Camera.new("fixed")
    self.auto = Auto.new(self:autoHost())
    for _, key in ipairs(self.LOOK) do self:applyKey(key, false) end
    for _, key in ipairs({ "color", "custom", "drift" }) do self:applyKey(key, false) end
    self:afterLook()
  elseif self.field.width ~= w or self.field.height ~= h then
    self.field:resize(w, h)
    self.warmed = false
  end
  if not self.warmed then
    self:paint(0)
    for _ = 1, self.WARM_STEPS do self.field:step() end
    self.warmed = true
  end
end

-- Look ------------------------------------------------------------------------
-- Push one look value into the field (organic: Auto's staggered turns).
function Rain:applyKey(key, organic)
  local field = self.field
  if not field then return end
  local v = self:value(key)
  if key == "flow" then field:setFlow(v, organic)
  elseif key == "reverse" then field:setReverse(v, organic)
  elseif key == "density" then field:setDensity(v)
  elseif key == "font" then field:setFont(v)
  elseif key == "chars" or key == "custom" then field:setCharacters(self:value("chars"), self:value("custom"))
  elseif key == "pattern" then field:setPattern(v)
  elseif key == "trails" or key == "tmin" or key == "tmax" then
    field:setTrails(self:value("trails") == "varied", self:value("tmin"), self:value("tmax"))
  elseif key == "fade" then field.smooth = v == "smooth"
  elseif key == "view" or key == "camera" then self.lookChanged = true
  elseif key == "direction" then self.organicTurn = organic
  end
end

-- After look changes: view and camera, which redraw every window.
function Rain:afterLook()
  if not self.field then return end
  local flat = self:value("view") == "flat"
  self.field:setDepth(not flat)
  self.perspective = flat and 0 or 1
  local mode = flat and "fixed" or self:value("camera")
  if not Camera.RATE[mode] then mode = "fixed" end
  local wasMoving = self.camera:moving()
  local changed = self.camera:setMode(mode)
  if changed or self.lookChanged then
    self.lookChanged = false
    for p in pairs(self.visible) do
      if wasMoving and not self.camera:moving() then p:leaveOrbit() end
      p:rebuild()
    end
  end
  self.strength = max(0.2, min(1, (self:get("strength") or 100) / 100))
  self.auto.interval = self:get("autoInterval")
end

-- Color for the step being stamped: the palette or the chosen color, turned
-- by Auto's hue shift and the player's presses, drifting slowly when the
-- palette allows (the suite's color fluctuation, without the music).
function Rain:paint(dt)
  local field = self.field
  self.clockTime = (self.clockTime or 0) + dt
  local t = self.clockTime
  self.nudge = (self.nudge or 0) * exp(-dt * 3 / self.NUDGE_TIME)
  local turn = (self:value("hueShift") or 0) + self.nudge
  local drift = self.DRIFT[self:get("drift")] or 0
  local name = self:value("palette")
  local P = Color.PALETTE[name]
  if P then
    local hue = P.hue + turn + P.span * drift * (0.6 * sin(t * 0.13) + 0.4 * sin(t * 0.047 + 1.7))
    local bright = P.low + (P.high - P.low) * (0.5 + 0.5 * sin(t * 0.21 + 0.5) * (drift > 0 and 1 or 0))
    local sat = max(P.satFloor, 100 - 15 * drift * (0.5 + 0.5 * sin(t * 0.09)))
    self.inks = Color.inks(hue, sat, Color.inkLightness(bright), P.satFloor, self.inks)
    field:setInks(self.inks)
  else
    local hex = self:get("color") or "#00ff41"
    if hex ~= self.hex then
      self.hex = hex
      self.hr, self.hg, self.hb = Color.hex(hex)
      if not self.hr then self.hr, self.hg, self.hb = 0, 1, 65 / 255 end
    end
    local r, g, b = self.hr, self.hg, self.hb
    local swing = 12 * drift * sin(t * 0.13)
    if abs(turn + swing) > 0.05 then
      local h, s, l = Color.toHsl(r, g, b)
      r, g, b = Color.hsl(h + turn + swing, s, l)
    end
    field.r, field.g, field.b, field.ink = r * 0.8, g * 0.8, b * 0.8, nil
  end
end

-- The direction the rain goes now. "follow" is the player's movement, in
-- screen terms: forward = toward you in every window, back = away, strafe
-- and turns sideways. While the camera turns, that screen direction is
-- carried into the rain's world on the axis closest to it.
local AXES = Field.VEC
function Rain:worldDirection(name)
  if not self.camera:moving() then return name end
  local R = self.camera.R
  local v = AXES[Field.INDEX[name]]
  -- R rows are the camera's axes in world space: world = R^T v
  local wx = R[1] * v[1] + R[4] * v[2] + R[7] * v[3]
  local wy = R[2] * v[1] + R[5] * v[2] + R[8] * v[3]
  local wz = R[3] * v[1] + R[6] * v[2] + R[9] * v[3]
  local best, score = nil, -2
  local hold = self.heldAxis
  for d = 1, 6 do
    local a = AXES[d]
    local s = a[1] * wx + a[2] * wy + a[3] * wz
    if d == hold then s = s + 0.2 end   -- no flicker between two near axes
    if s > score then best, score = d, s end
  end
  self.heldAxis = best
  return Field.NAMES[best]
end

function Rain:direction()
  local d = self:value("direction")
  if d == "follow" then
    d = self:worldDirection(self.steering.current)
  end
  return d
end

-- Auto -------------------------------------------------------------------------
function Rain:autoHost()
  local rain = self
  return {
    KEYS = self.LOOK,
    get = function(key) return rain:value(key) end,
    base = function(key) return rain:get(key) end,
    set = function(key, value, organic)
      rain.live[key] = value
      rain:applyKey(key, organic)
      if key == "view" or key == "camera" then rain:afterLook() end
    end,
    random = math.random,
    sources = function(density) return rain.field.columns * (density or rain:value("density")) / 100 end,
    current = function() return rain.steering.current end,
    cloud = function(on)
      if on then rain.field:enterCloud() else rain.field:leaveCloud() end
    end,
  }
end

-- Auto runs when the player leaves the game alone with a window open, and
-- lets go the moment they move or press anything. Cloud only ever shows
-- inside Auto.
function Rain:idle()
  local quiet = now() - (self.lastInput or -1e9)
  local still = (self.steering.speed or 0) <= 0.1 and next(self.steering.keys) == nil
  return still and quiet >= (self:get("idleDelay") or 8)
end

function Rain:updateAuto(dt)
  local auto = self.auto
  local want = self:get("auto") == "idle" and self:idle()
  if want and not auto.active then
    auto:start(self:get("cloud"))
  elseif not want and auto.active then
    auto:stop()
  end
  if auto.active then auto.cloud = self:get("cloud") end
  auto:update(dt)
  -- when Auto has let go and everything glided home, the live look is the settings again
  if not auto.active and next(auto.glides) == nil and next(self.live) then
    for k, v in pairs(self.live) do
      if v == self:get(k) then self.live[k] = nil end
    end
  end
end

-- Inputs -----------------------------------------------------------------------
function Rain:pressed()
  self.lastInput = now()
end

function Rain:react(kind, name)
  if not (self.field and self:get("reactions") and self.nVisible > 0) then return end
  local t = now()
  if t - (self.lastReaction or -1) < self.DEDUPE and kind == self.lastKind then return end
  self.lastReaction, self.lastKind = t, kind
  local field = self.field
  if kind == "jump" then
    local r, g, b = Field.inkOf(field, floor(field.time) % 997 + 1)
    field:flare(10, Field.INDEX.up, min(1, r * 1.25), min(1, g * 1.25), min(1, b * 1.25), 12)
    self.surge = max(self.surge or 1, 1.2)
  elseif kind == "action" then
    local r, g, b = Color.hsl(Color.hueFor(name), 90, 55)
    field:flare(6, field.heading, r * 0.8, g * 0.8, b * 0.8, 10)
    self.nudge = (self.nudge or 0) + self.NUDGE
  elseif kind == "cast" then
    self.surge = self.SURGE
  end
end

function Rain:inputHandler()
  local rain = self
  return {
    move = function(key, down)
      rain.steering:press(key, down)
      rain:pressed()
      if rain.steerLog then say(("%s %s (%s)"):format(key, down and "down" or "up", rain.steering:want())) end
    end,
    jump = function() rain:pressed(); rain:react("jump") end,
    action = function(name) rain:pressed(); rain:react("action", name) end,
    cast = function() rain:pressed(); rain:react("cast") end,
  }
end

-- Windows ---------------------------------------------------------------------
function Rain:apply()
  if not self.field then return end
  self:afterLook()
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

function Rain:onWindowShown(p)
  if not self:get("enabled") then return end
  local leave = MatrixRainUIDB and MatrixRainUIDB.leave
  if Windows.fullScreen(p.window) or (leave and leave[p.window.mruiName or ""]) then
    -- a screen-sized window is a scene (barber shop, character customizing),
    -- and a window named with /mrui leave stays as Blizzard draws it
    p.frame:Hide()
    Windows.release(p.window)
    return
  end
  p.frame:Show()
  self:ensureField()
  if self.nVisible == 0 then self:pressed() end   -- opening a window is input too
  if not self.visible[p] then
    self.visible[p] = true
    self.nVisible = self.nVisible + 1
  end
  p.counts = Windows.blacken(p.window, p.frame)
  p:measure()
  self:fitFar(true)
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
  self:fitFar(true)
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
  window:HookScript("OnShow", function() self:guard(self.onWindowShown, self, p) end)
  window:HookScript("OnHide", function() self:guard(self.onWindowHidden, self, p) end)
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

-- How far the eye sees: as far as the original (Field.FAR) when the open
-- windows' copies fit the budget, otherwise the farthest distance that fits.
-- `jump` moves straight there (a window opened or closed); otherwise it
-- moves a step at a time, so the far edge never jumps while you watch.
function Rain:fitFar(jump)
  local field = self.field
  if not field then return end
  local area = 0
  for p in pairs(self.visible) do
    local r = p.rect
    if r[3] > r[1] and r[4] > r[2] then area = area + (r[3] - r[1]) * (r[4] - r[2]) end
  end
  local marks, newest, lives = 0, field.frame - 1, field.classLife
  for age = 0, field:longest() - 1 do
    if newest - age < 0 then break end
    local s = field:slot(newest - age)
    local cls = s.cls
    for n = 1, s.n do if age < lives[cls[n]] then marks = marks + 1 end end
  end
  local p = self.perspective or 1
  local function estimate(far) return area * marks * field:copiesPerPixel(far, p) end
  local target = Field.FAR
  if area > 0 and marks > 0 and estimate(Field.FAR) > self.BUDGET then
    local lo, hi = self.NEAREST_FAR, Field.FAR
    for _ = 1, 12 do
      local mid = (lo + hi) / 2
      if estimate(mid) > self.BUDGET then hi = mid else lo = mid end
    end
    target = floor(lo)
  end
  local far = self.far or Field.FAR
  if not jump then
    if target > far + self.FAR_STEP then target = far + self.FAR_STEP
    elseif target < far - self.FAR_STEP then target = far - self.FAR_STEP end
  end
  if target < far then
    for q in pairs(self.visible) do q:prune(target) end
  end
  self.far = target
  self.estimate = estimate(target)
end

-- Clock (rain-animation-clock.js): whole steps of the step delay, at most
-- four to catch up, and a fresh start after a long gap. The delay is the
-- suite's speed setting (66 = 35 ms), set by the player's pace and quickened
-- while a spell is sent.
function Rain:stepOnce()
  local field = self.field
  field:setDirection(self:direction(), self.organicTurn)
  local before = field.frame - 1
  field:step()
  local newest = field.frame - 1
  self.steps = (self.steps or 0) + 1
  if self.camera:moving() then return end
  for p in pairs(self.visible) do
    p:settle(before)
    p:fill(newest, true)
    p:fade(newest, self.strength)
  end
end

function Rain:delay()
  local ms = max(1, 101 - (self:value("speed") or 66))
  local pace = self.live.direction == nil and self:value("direction") == "follow" and self.steering:pace() or 1
  return max(0.004, ms / 1000 * pace / (self.surge or 1))
end

function Rain:onUpdate(elapsed)
  local started = debugprofilestop and debugprofilestop()
  local field = self.field
  local speed = Movement.sample(elapsed)
  if speed > 0.1 then self:pressed() end
  self.steering:update(elapsed, speed)
  self:updateAuto(elapsed)
  if self.surge and self.surge > 1 then
    self.surge = 1 + (self.surge - 1) * exp(-elapsed * 3 / self.SURGE_TIME)
    if self.surge < 1.01 then self.surge = 1 end
  end
  self:paint(elapsed)
  field.time = field.time + elapsed * 1000
  local delay = self:delay()
  field.stepSeconds = delay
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
  local newest = field.frame - 1
  -- Each window is looked over again every RESCAN seconds, one window at a
  -- time, so several open windows never all do it in the same frame.
  self.rescan = (self.rescan or 0) + elapsed
  local rescan, one = false, nil
  if self.rescan >= self.RESCAN / max(1, self.nVisible) then
    self.rescan = 0
    one = self:nextToRescan()
  end
  self.fitClock = (self.fitClock or 0) + elapsed
  if self.fitClock >= self.RESCAN then self.fitClock = 0; self:fitFar(false) end
  if self.quick and self.quick > 0 then
    self.quick = self.quick - elapsed
    self.quickAt = (self.quickAt or 0) + elapsed
    if self.quickAt >= 0.05 then rescan = true; self.quickAt = 0 end
  end
  local orbit = false
  if self.camera:moving() then
    local R = self.camera:advance(elapsed)
    self.orbitClock = (self.orbitClock or 0) + elapsed
    if self.orbitClock >= self.ORBIT_INTERVAL or count > 0 or field:inCloud() then
      self.orbitClock = 0
      orbit = R
    end
  end
  local ring = field:longest() + 1
  for p in pairs(self.visible) do
    if p.ring ~= ring then
      if orbit then p:clear(); p.ring = ring else p:rebuild() end
    end
    if orbit then
      p:measure()
      p.backlogN = 0
      p:orbit(newest, phase, orbit, self.ORBIT_WORK / max(1, self.nVisible))
    elseif not self.camera:moving() then
      if p:measure() then p:rebuild() end
      if p.backlogN > 0 then p:drainBacklog(newest); p:fade(newest, self.strength) end
      p:slide(newest, phase)
    end
    if rescan or p == one then
      p.counts = Windows.blacken(p.window, p.frame)
      p:setQuiet(p.counts.texts)
    end
  end
  if started then
    local ms = debugprofilestop() - started
    self.cost = (self.cost or ms) * 0.95 + ms * 0.05
  end
end

-- A fault in the rain must never hold the game up or pass unseen: every
-- way the game calls into the rain (each frame, a window opening or
-- closing, an event, a key) goes through guard. The first error stops the
-- rain (the windows stay black) and says so once in chat.
local trace = debugstack or function() return "" end
local function traced(e) return tostring(e) .. "\n" .. trace(2) end
function Rain:guard(fn, ...)
  if self.failed then return end
  local n, args = select("#", ...), { ... }
  local ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, traced)
  if not ok then self:fail(err) end
end

-- The next open window to look over, in turn.
function Rain:nextToRescan()
  local panels, n = self.panels, #self.panels
  local at = self.rescanAt or 0
  for _ = 1, n do
    at = at % n + 1
    local p = panels[at]
    if self.visible[p] then
      self.rescanAt = at
      return p
    end
  end
  return nil
end

function Rain:startDriver()
  if not self.driver then
    self.driver = CreateFrame("Frame")
    self.driver:SetScript("OnUpdate", function(_, elapsed) self:guard(self.onUpdate, self, elapsed) end)
  end
  if self.failed then return end
  self.clock = nil
  Movement.reset()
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

function Rain:fail(err)
  if self.failed then return end
  self.failed = err
  if self.driver then self.driver:Hide() end
  for p in pairs(self.visible) do pcall(p.clear, p) end
  say("the rain stopped after an error, so it can't hold up your game. Type /reload to start it again. Error: "
    .. tostring(err):match("^[^\n]*"))
end

function Rain:stopDriver()
  if self.driver then self.driver:Hide() end
  if self.auto and self.auto.active then self.auto:stop() end
end

-- Share codes ------------------------------------------------------------------
function Rain:exportCode()
  return Codec.export(function(key) return self:get(key) end)
end

function Rain:importCode(code)
  local settings, why = Codec.import(code)
  if not settings then return false, why end
  MatrixRainUIDB = MatrixRainUIDB or {}
  for k, v in pairs(settings) do
    if v ~= nil and self.DEFAULTS[k] ~= nil then MatrixRainUIDB[k] = v end
  end
  for k in pairs(self.live) do self.live[k] = nil end
  self:reload()
  return true, why
end

-- Every setting pushed again (after a reset or an import).
function Rain:reload()
  if not self.field then return end
  for _, key in ipairs(self.LOOK) do self:applyKey(key, false) end
  for _, key in ipairs({ "color", "custom", "drift" }) do self:applyKey(key, false) end
  self.lookChanged = true
  self:apply()
end

-- Slash command ---------------------------------------------------------------
local function pick(list, text)
  text = (text or ""):lower()
  for _, c in ipairs(list) do
    if c[1] == text or c[2]:lower() == text then return c[1] end
  end
end
Rain.pick = pick

function Rain:colorByName(text)
  text = (text or ""):lower()
  for _, c in ipairs(self.COLORS) do
    if c[2]:lower() == text or c[1] == text or c[1] == "#" .. text then return c[1] end
  end
  if text:match("^#?%x%x%x%x%x%x$") then return "#" .. text:gsub("^#", "") end
end

function Rain:probe()
  say(("screen %dx%d field pixels, %d columns, %d on"):format(self.field.width, self.field.height, self.field.columns, #self.field.active))
  local rep = Inputs.report or {}
  say(("inputs: %d movement hooks, jump %s, actions %s, keys %s, facing %s, speed %s"):format(rep.hooks or 0, rep.jump and "yes" or "no",
    rep.action and "yes" or "no", rep.keyboard and "yes" or "no", GetPlayerFacing and tostring(Safe.call(GetPlayerFacing) ~= nil) or "no",
    GetUnitSpeed and "yes" or "no"))
  local any = false
  for _, p in ipairs(self.panels) do
    if p.window:IsVisible() then
      any = true
      local c = p.counts or { textures = 0, text = 0 }
      say(("%s: strata %s level %d, rain level %d/%d, %d copies, %d backgrounds hidden, %d texts lightened"):format(
        p.window.mruiName or "?", Safe.string(p.window:GetFrameStrata()) or "?", Safe.method(1, p.window, "GetFrameLevel") or -1,
        Safe.method(1, p.frame, "GetFrameLevel") or -1,
        p.rainLevel or 0, p.live, c.textures, c.text))
    end
  end
  if not any then say(("%d windows found; open one and probe again"):format(#self.panels)) end
end

local USAGE = "/mrui on | off | auto on/off | cloud on/off | reactions on/off | palette <name> | color <name or #hex> | "
  .. "pattern <name> | chars <set> | flow single/counterflow/crossflow | direction <follow|down|up|left|right|toward|away> | "
  .. "reverse | view 3d/flat | camera <name> | speed/density/font/strength <number> | trails even/varied | fade stepped/smooth | "
  .. "export | import <code> | steer | reset | probe | stats | budget <number> | text | art | leave"

function Rain:slash(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  local word = rest:lower()
  local onoff = nil
  if word == "on" then onoff = true elseif word == "off" then onoff = false end
  local num = tonumber(rest)
  if cmd == "on" or cmd == "off" then
    self:set("enabled", cmd == "on")
    say("rain " .. cmd)
  elseif cmd == "auto" and onoff ~= nil then
    self:set("auto", onoff and "idle" or "off"); say("Auto " .. word)
  elseif cmd == "cloud" and onoff ~= nil then
    self:set("cloud", onoff); say("Cloud in Auto " .. word)
  elseif cmd == "reactions" and onoff ~= nil then
    self:set("reactions", onoff); say("reactions " .. word)
  elseif cmd == "palette" and (word == "single" or Color.PALETTE[word]) then
    self:set("palette", word); say("palette " .. word)
  elseif cmd == "color" and self:colorByName(rest) then
    self:set("color", self:colorByName(rest)); self:set("palette", "single")
    say("color " .. self:get("color"))
  elseif cmd == "pattern" and pick(Color.PATTERNS, word) then
    self:set("pattern", pick(Color.PATTERNS, word)); say("pattern " .. word)
  elseif cmd == "chars" and pick(self.CHARSETS, word) then
    self:set("chars", pick(self.CHARSETS, word)); say("characters " .. word)
  elseif cmd == "custom" and rest ~= "" then
    self:set("custom", rest:sub(1, 512)); self:set("chars", "custom"); say("custom characters set")
  elseif cmd == "flow" and pick(Field.FLOWS, word) then
    self:set("flow", pick(Field.FLOWS, word)); say("flow " .. word)
  elseif cmd == "direction" and pick(self.DIRECTIONS, word) then
    self:set("direction", pick(self.DIRECTIONS, word)); say("direction " .. word)
  elseif cmd == "reverse" then
    self:set("reverse", not self:get("reverse")); say("reverse " .. (self:get("reverse") and "on" or "off"))
  elseif cmd == "view" and (word == "3d" or word == "flat") then
    self:set("view", word); say("view " .. word)
  elseif cmd == "camera" and pick(self.CAMERAS, word) then
    self:set("camera", pick(self.CAMERAS, word)); say("camera " .. self:get("camera"))
  elseif (cmd == "speed" or cmd == "density" or cmd == "strength") and num then
    self:set(cmd, max(cmd == "strength" and 20 or 1, min(100, floor(num)))); say(("%s %d"):format(cmd, self:get(cmd)))
  elseif cmd == "font" and num then
    self:set("font", max(4, min(40, floor(num)))); say(("font %d"):format(self:get("font")))
  elseif cmd == "trails" and (word == "even" or word == "varied") then
    self:set("trails", word); say("trails " .. word)
  elseif cmd == "fade" and (word == "stepped" or word == "smooth") then
    self:set("fade", word); say("fade " .. word)
  elseif cmd == "export" then
    local code = self:exportCode()
    if ns.ShowCode then ns.ShowCode(code) else say(code) end
  elseif cmd == "import" and rest ~= "" then
    local ok, why = self:importCode(rest)
    say(ok and ("code loaded" .. (why ~= "" and (": " .. why) or "")) or why)
  elseif cmd == "steer" then
    self.steerLog = not self.steerLog
    local s = self.steering
    say(("steering log %s. now: wanted %s, showing %s, rain %s, speed %.1f, camera %s"):format(self.steerLog and "on" or "off",
      s.wanted, s.current, self:direction(), s.speed or 0, self.camera.mode))
  elseif cmd == "reset" then
    MatrixRainUIDB = {}
    self.BUDGET = self.BUDGET_DEFAULT
    for k in pairs(self.live) do self.live[k] = nil end
    self:reload()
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
  elseif cmd == "budget" then
    -- how many glyph copies all open windows share (lower is lighter on the game)
    local n = tonumber(rest)
    if n then
      MatrixRainUIDB.budget = max(2000, min(40000, floor(n)))
      self.BUDGET = MatrixRainUIDB.budget
      self:fitFar(true)
      for p in pairs(self.visible) do p:rebuild() end
    end
    say(("windows share %d glyph copies (2000 to 40000; /mrui budget <number>)"):format(self.BUDGET))
  elseif cmd == "stats" then
    local live = 0
    for p in pairs(self.visible) do live = live + p.live end
    say(("%d glyph copies on screen in %d windows, %d textures made, %.2f ms a frame, seeing %d of %d deep, Auto %s%s"):format(live,
      self.nVisible, Panel.stats(), self.cost or 0, self.far or Field.FAR, Field.FAR,
      self.auto and self.auto.active and (self.auto.phase == "cloud" and "on (Cloud)" or "on") or "off",
      self.failed and (", stopped after an error: " .. tostring(self.failed):match("^[^\n]*")) or ""))
  elseif cmd == "options" or cmd == "" then
    if ns.OpenOptions then ns.OpenOptions() end
    say(USAGE)
  else
    say(USAGE)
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
local onEvent
events:SetScript("OnEvent", function(_, event, arg1) Rain:guard(onEvent, event, arg1) end)
function onEvent(event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    MatrixRainUIDB = MatrixRainUIDB or {}
  elseif event == "PLAYER_LOGIN" then
    if type(MatrixRainUIDB.budget) == "number" then Rain.BUDGET = MatrixRainUIDB.budget end
    Rain:ensureField()
    Rain:pressed()
    Rain.inputs = Inputs.attach(Rain:inputHandler())
    Rain:apply()
    Rain:discover()
    if ns.BuildOptions then ns.BuildOptions() end
    local timer = 0
    events:SetScript("OnUpdate", function(_, elapsed)
      timer = timer + elapsed
      if timer >= Rain.DISCOVER then
        timer = 0
        if Rain.pendingDiscover then Rain:guard(Rain.discover, Rain) end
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
end

SLASH_MATRIXRAINUI1 = "/mrui"
SlashCmdList.MATRIXRAINUI = function(msg) Rain:slash(msg) end

return Rain
