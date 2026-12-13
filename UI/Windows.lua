-- MatrixRainUI windows: finds Blizzard's own menus and windows, takes their
-- background art away so the rain shows through on black, and keeps their
-- text readable. Other addons' windows are never touched.
--
-- Nothing here is protected: background art is only made transparent with
-- SetAlpha (it stays in place, so nothing anchored to it moves), dark text
-- meant for parchment is lightened, and everything is put back exactly when
-- the rain is turned off.
local _, ns = ...
ns = ns or {}
local Safe = ns.Safe
local num, str = Safe.number, Safe.string

local Windows = {}
ns.Windows = Windows

-- Blizzard windows by global name. Missing names are simply skipped; windows
-- that load later (talents, achievements, collections...) are picked up when
-- their Blizzard addon loads. Anything in UIPanelWindows that Blizzard itself
-- registered is added too.
Windows.NAMES = {
  "GameMenuFrame", "SettingsPanel", "InterfaceOptionsFrame", "VideoOptionsFrame", "AudioOptionsFrame",
  "KeyBindingFrame", "MacroFrame", "AddonList", "HelpFrame", "ChatConfigFrame",
  "CharacterFrame", "InspectFrame", "DressUpFrame", "SpellBookFrame", "PlayerSpellsFrame",
  "TalentFrame", "PlayerTalentFrame", "ClassTalentFrame", "ProfessionsBookFrame",
  "QuestLogFrame", "QuestFrame", "GossipFrame", "ItemTextFrame", "QuestLogPopupDetailFrame", "QuestLogDetailFrame",
  "PetitionFrame", "GuildRegistrarFrame", "ArenaRegistrarFrame",
  "FriendsFrame", "WhoFrame", "GuildFrame", "CommunitiesFrame", "RaidFrame", "LFGParentFrame",
  "LFDParentFrame", "PVEFrame", "PVPFrame", "PVPUIFrame", "HonorFrame", "BattlefieldFrame",
  "MerchantFrame", "BankFrame", "GuildBankFrame", "MailFrame", "OpenMailFrame", "TradeFrame",
  "AuctionFrame", "AuctionHouseFrame", "ClassTrainerFrame", "TradeSkillFrame", "CraftFrame",
  "ProfessionsFrame", "TabardFrame", "PetStableFrame", "AchievementFrame", "CollectionsJournal", "EncounterJournal",
  "LootFrame", "GroupLootHistoryFrame", "CalendarFrame", "TimeManagerFrame",
  "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
}
for i = 1, 13 do Windows.NAMES[#Windows.NAMES + 1] = "ContainerFrame" .. i end
Windows.NAMES[#Windows.NAMES + 1] = "ContainerFrameCombinedBags"

-- Windows whose picture is the point: maps you read and click, and screens
-- built around your character in the world. They get no rain and nothing
-- in them is touched.
Windows.SKIP = {
  WorldMapFrame = true, BattlefieldMapFrame = true, BattlefieldMinimap = true, MinimapCluster = true, Minimap = true,
  TaxiFrame = true, FlightMapFrame = true, QuestMapFrame = true,
  BarberShopFrame = true, CharacterCustomizeFrame = true, CinematicFrame = true, MovieFrame = true,
}
-- The same for windows found only through UIPanelWindows, by name: maps,
-- mission tables, choice cards and full-screen scenes are all pictures.
Windows.SKIP_PATTERNS = { "Map", "Barber", "Customiz", "Cinematic", "Movie", "Choice", "Mission", "Landing",
  "Renown", "Perks", "Talking", "Covenant", "Garrison", "Azerite", "Scrapping" }
local function skipped(name)
  if Windows.SKIP[name] then return true end
  for _, pat in ipairs(Windows.SKIP_PATTERNS) do
    if name:find(pat, 1, true) then return true end
  end
  return false
end
Windows.skipped = skipped

-- Inside a window, small art that carries information stays: icons,
-- portraits, swatches, highlights and anything that marks a selection.
-- Textures with these words in their names stay when they are small next to
-- the window (KEPT_SHARE); large art goes black whatever it is called, so a
-- backdrop or wallpaper can never hide behind a name. A child frame with one
-- of these words keeps its art only while it is small too; a map frame
-- (Map in its name) keeps its picture at any size.
Windows.KEEP = { "Icon", "Portrait", "Map", "Preview", "Swatch", "Highlight", "Selected", "Selection", "Glow", "Flash",
  "Emblem", "Spark", "Fill", "Arrow", "Branch", "Pin" }
local function kept(name)
  if not name then return false end
  for _, word in ipairs(Windows.KEEP) do
    if name:find(word, 1, true) then return true end
  end
  return false
end
Windows.kept = kept
-- Frame kinds whose whole picture is content.
-- Models are not among them: the model draws itself, and the race or class
-- backdrop around it is wallpaper that goes black.
local CONTENT = { Minimap = true, CinematicModel = true, MovieFrame = true }
Windows.KEPT_SHARE = 0.25      -- a kept-name texture or frame below this share of the window stays;
                               -- wallpaper covers more of a window than any mark or icon does

local function share(region, area)
  local w, h = Safe.size(region)
  if not (w and h) or area <= 0 then return nil end
  return (w * h) / area
end

-- A child frame whose whole picture stays (its text is still made readable).
local function pictureFrame(child, name, area)
  if not name then return false end
  if name:find("Map", 1, true) then return true end
  if kept(name) then
    local s = share(child, area)
    return s ~= nil and s < Windows.KEPT_SHARE
  end
  return false
end
Windows.pictureFrame = pictureFrame

-- Frames whose own art is the control itself: buttons, item slots, bars,
-- sliders, edit boxes, scroll bars. Their textures are never touched.
local CONTROL = { Button = true, CheckButton = true, ItemButton = true, StatusBar = true,
  Slider = true, EditBox = true, ScrollBar = true, Cooldown = true, ColorSelect = true }

local function isBlizzard(name)
  if type(name) ~= "string" then return false end
  if issecurevariable then
    local ok, secure = pcall(issecurevariable, name)
    return ok and secure
  end
  return true
end
Windows.isBlizzard = isBlizzard

-- Every Blizzard window that exists right now, by name.
function Windows.candidates(out)
  out = out or {}
  local seen = {}
  local function add(name)
    if seen[name] or skipped(name) then return end
    seen[name] = true
    local frame = _G[name]
    if type(frame) == "table" and frame.GetObjectType and isBlizzard(name) then
      out[#out + 1] = frame
      frame.mruiName = name
    end
  end
  for _, name in ipairs(Windows.NAMES) do add(name) end
  if type(UIPanelWindows) == "table" then
    local names = {}
    for name in pairs(UIPanelWindows) do
      if type(name) == "string" then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do add(name) end
  end
  return out
end

-- Blackening ------------------------------------------------------------------
local hidden = {}      -- texture -> alpha it had
local lightened = {}   -- fontstring or html -> color Blizzard last asked for
local shadowed = {}    -- fontstring -> { x, y, r, g, b, a } shadow it had
local watched = {}     -- text whose SetTextColor / SetFontObject we follow
local inked = {}       -- fontstring -> { Blizzard's text, the text with its ink lightened }
local guard = false
local active = false   -- true while windows are blackened
Windows.hidden, Windows.lightened, Windows.shadowed = hidden, lightened, shadowed

-- Text Blizzard drew in dark ink for parchment. On black it can't be seen, so
-- it is redrawn light, keeping its hue: brown ink becomes a warm off-white,
-- red stays reddish, black becomes light grey. All of it gets a black shadow.
Windows.LIGHTNESS = 0.86
Windows.SATURATION = 0.40
local function luma(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
-- Only plain colors are judged: a color the client keeps secret is left as it is.
local function dark(r, g, b)
  r, g, b = num(r), num(g), num(b)
  return r ~= nil and g ~= nil and b ~= nil and luma(r, g, b) < 0.40
end
Windows.dark = dark

function Windows.light(r, g, b)
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local l = (mx + mn) / 2
  local h, s = 0, 0
  if mx > mn then
    local d = mx - mn
    s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
    if mx == r then h = (g - b) / d % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
    h = h / 6
  end
  s = math.min(s, Windows.SATURATION)
  l = Windows.LIGHTNESS
  local q = l < 0.5 and l * (1 + s) or l + s - l * s
  local p = 2 * l - q
  local function hue(t)
    t = t % 1
    if t < 1 / 6 then return p + (q - p) * 6 * t end
    if t < 1 / 2 then return q end
    if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
    return p
  end
  return hue(h + 1 / 3), hue(h), hue(h - 1 / 3)
end

local function shade(fs)
  if shadowed[fs] or not fs.SetShadowColor then return end
  local x, y = Safe.method(2, fs, "GetShadowOffset")
  local r, g, b, a = Safe.method(4, fs, "GetShadowColor")
  shadowed[fs] = { x or 0, y or 0, r or 0, g or 0, b or 0, a or 0 }
  if (x or 0) == 0 and (y or 0) == 0 then fs:SetShadowOffset(1, -1) end
  fs:SetShadowColor(0, 0, 0, 1)
end

-- Lighten one font string if its current color is dark. Returns 1 if it did.
local function fix(fs)
  local r, g, b, a = Safe.method(4, fs, "GetTextColor")
  if not dark(r, g, b) then return 0 end
  a = a or 1
  lightened[fs] = { r, g, b, a }
  guard = true
  local lr, lg, lb = Windows.light(r, g, b)
  fs:SetTextColor(lr, lg, lb, a or 1)
  shade(fs)
  guard = false
  return 1
end

-- Some text carries its ink inside the words: quest titles in a quest
-- giver's list are written "|cff000000Title|r" (Blizzard's
-- NORMAL_QUEST_DISPLAY), black whatever the font's own color is. Each dark
-- color code in the text is swapped for the same light ink fix() uses.
local function hex(v) return string.format("%02x", math.floor(v * 255 + 0.5)) end
local function lightCode(r, g, b)
  if not dark(r, g, b) then return nil end
  local lr, lg, lb = Windows.light(r, g, b)
  return "|cff" .. hex(lr) .. hex(lg) .. hex(lb)
end
function Windows.lightenCodes(text)
  local out = text:gsub("|c(%x%x)(%x%x)(%x%x)(%x%x)", function(a, r, g, b)
    local code = lightCode(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255)
    return code or ("|c" .. a .. r .. g .. b)
  end)
  out = out:gsub("|cn([%w_]+):", function(name)
    local c = rawget(_G, name)
    if type(c) == "table" and c.GetRGB then
      local ok, r, g, b = pcall(c.GetRGB, c)
      local code = ok and lightCode(r, g, b)
      if code then return code end
    end
    return "|cn" .. name .. ":"
  end)
  return out
end
local function fixCodes(fs)
  if not fs or not fs.GetText then return 0 end
  local text = str(fs:GetText())
  if not text or not text:find("|c", 1, true) then return 0 end
  local new = Windows.lightenCodes(text)
  if new == text then return 0 end
  inked[fs] = { text, new }
  guard = true
  fs:SetText(new)
  shade(fs)
  guard = false
  return 1
end

-- SimpleHTML (books, letters, some quest text) keeps one color per text type.
local HTML_TYPES = { "P", "H1", "H2", "H3" }
local function fixHtml(html)
  local n = 0
  guard = true
  for _, kind in ipairs(HTML_TYPES) do
    local ok, r, g, b, a = pcall(html.GetTextColor, html, kind)
    if ok and dark(r, g, b) then
      a = num(a) or 1
      lightened[html] = lightened[html] or {}
      lightened[html][kind] = { r, g, b, a or 1 }
      local lr, lg, lb = Windows.light(r, g, b)
      pcall(html.SetTextColor, html, kind, lr, lg, lb, a or 1)
      n = 1
    end
  end
  if n > 0 and html.SetShadowColor then
    for _, kind in ipairs(HTML_TYPES) do
      pcall(html.SetShadowOffset, html, kind, 1, -1)
      pcall(html.SetShadowColor, html, kind, 0, 0, 0, 1)
    end
  end
  guard = false
  return n
end

-- Blizzard sets colors again when it fills a window (quest text, gossip,
-- books): every font string in a blackened window is followed, and dark ink
-- is lightened the moment it is set.
local function onColor(fs)
  if guard or not active then return end
  fix(fs)
end
local function onText(fs)
  if guard or not active then return end
  fixCodes(fs)
end
-- A button's own SetText / SetFormattedText fills its label without going
-- through the label's methods, so the button is followed too.
local function onButtonText(button)
  if guard or not active then return end
  fixCodes(button:GetFontString())
end
local function onHtmlColor(html)
  if guard or not active then return end
  fixHtml(html)
end

local function watch(region, kind)
  if watched[region] or not hooksecurefunc then return end
  watched[region] = true
  if kind == "SimpleHTML" then
    hooksecurefunc(region, "SetTextColor", onHtmlColor)
    if region.SetFontObject then hooksecurefunc(region, "SetFontObject", onHtmlColor) end
  else
    hooksecurefunc(region, "SetTextColor", onColor)
    if region.SetFontObject then hooksecurefunc(region, "SetFontObject", onColor) end
    if region.SetText then hooksecurefunc(region, "SetText", onText) end
    if region.SetFormattedText then hooksecurefunc(region, "SetFormattedText", onText) end
  end
end

-- Text a panel keeps the rain dim behind (see Panel:setQuiet): every line in
-- windows made for reading, and paragraphs (more than one line) elsewhere.
Windows.READING = {
  QuestFrame = true, QuestLogFrame = true, QuestLogDetailFrame = true, QuestLogPopupDetailFrame = true,
  GossipFrame = true, ItemTextFrame = true, MailFrame = true, OpenMailFrame = true, MerchantFrame = true,
  ClassTrainerFrame = true, TabardFrame = true, PetitionFrame = true, GuildRegistrarFrame = true, HelpFrame = true,
}

local function hasText(region)
  if Safe.plain(region:IsVisible()) ~= true then return false end
  local text = region.GetText and str(region:GetText())
  return text ~= nil and text:find("%S") ~= nil
end

-- A texture is background art when it is large next to the window, or sits
-- in the BACKGROUND layer and is more than a small badge.
local function isBackground(tex, area)
  local part = share(tex, area)
  if not part then return false end
  if part < Windows.KEPT_SHARE and kept(str(tex:GetName())) then return false end
  if tex.GetBlendMode and str(tex:GetBlendMode()) == "ADD" then return false end   -- glows and highlights
  local layer = str(tex:GetDrawLayer())
  if layer == "BACKGROUND" then return part >= 0.02 end
  if layer == "HIGHLIGHT" or layer == "OVERLAY" then return false end
  return part >= 0.10
end

-- Background art is looked for six frames deep; text all the way down,
-- including the labels on buttons (gossip options, quest titles), whose own
-- art is never touched.
local ART_DEPTH, TEXT_DEPTH = 6, 16

local function scan(frame, area, depth, own, counts, textOnly)
  if frame == own or frame.mruiOwn then return end
  local kind = frame:GetObjectType()
  if frame.GetFontString and frame.SetFormattedText and not watched[frame] and hooksecurefunc then
    watched[frame] = true
    hooksecurefunc(frame, "SetText", onButtonText)
    hooksecurefunc(frame, "SetFormattedText", onButtonText)
  end
  if kind == "SimpleHTML" then
    watch(frame, kind)
    counts.text = counts.text + fixHtml(frame)
    if counts.texts and frame:IsVisible() then counts.texts[#counts.texts + 1] = frame end
  end
  local regions = { frame:GetRegions() }
  for i = 1, #regions do
    local region = regions[i]
    local rkind = region:GetObjectType()
    if rkind == "Texture" then
      if textOnly or depth > ART_DEPTH then
        -- controls keep their art
      elseif hidden[region] == nil then
        if isBackground(region, area) then
          hidden[region] = Safe.method(1, region, "GetAlpha") or 1
          region:SetAlpha(0)
          counts.textures = counts.textures + 1
          if counts.names then counts.names[#counts.names + 1] = str(region:GetName()) or ((str(frame:GetName()) or "?") .. " art") end
        end
      elseif (Safe.method(1, region, "GetAlpha") or 1) > 0 then
        region:SetAlpha(0)   -- Blizzard faded it back in
      end
    elseif rkind == "FontString" then
      watch(region, rkind)
      counts.text = counts.text + fix(region) + fixCodes(region)
      if counts.texts and hasText(region) then
        local multi = (Safe.method(1, region, "GetNumLines") or 1) > 1
        if counts.reading or multi then counts.texts[#counts.texts + 1] = region end
      end
    end
  end
  if depth >= TEXT_DEPTH then return end
  local children = { frame:GetChildren() }
  for i = 1, #children do
    local child = children[i]
    local name = str(child:GetName())
    if (name == nil or isBlizzard(name)) and not Windows.SKIP[name or ""] then
      -- inside a window, a map or other picture keeps its art; its text is still made readable
      local ckind = child:GetObjectType()
      scan(child, area, depth + 1, own, counts, textOnly or CONTROL[ckind] or CONTENT[ckind] or pictureFrame(child, name, area)
        or (name and skipped(name)))
    end
  end
end

-- Take the window's background art away (again, if Blizzard redrew it).
-- counts.texts lists the visible text the rain should stay dim behind.
function Windows.blacken(window, own)
  active = true
  local counts = { textures = 0, text = 0, texts = {}, names = {}, reading = Windows.READING[window.mruiName or ""] }
  local w, h = Safe.size(window)
  if w and h and w > 0 and h > 0 then scan(window, w * h, 0, own, counts, false) end
  return counts
end

-- What a window's text looks like now, for /mrui text: how many strings
-- show, and the first ones still drawn too dark to read on black.
function Windows.inspect(window)
  local out = { shown = 0, dark = {}, fixed = 0 }
  local function walk(frame, depth)
    for _, region in ipairs({ frame:GetRegions() }) do
      if region:GetObjectType() == "FontString" and hasText(region) then
        out.shown = out.shown + 1
        if lightened[region] then out.fixed = out.fixed + 1 end
        local r, g, b = Safe.method(3, region, "GetTextColor")
        if dark(r, g, b) and #out.dark < 3 then
          out.dark[#out.dark + 1] = ("%s (%.2f %.2f %.2f)"):format(str(region:GetName()) or (str(frame:GetName()) or "?") .. " text", r, g, b)
        end
      end
    end
    if depth < TEXT_DEPTH then
      for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1) end
    end
  end
  walk(window, 0)
  return out
end

-- Names of the art hidden in a window now, for /mrui art.
function Windows.hiddenIn(window)
  local out = {}
  local function walk(frame, depth)
    for _, region in ipairs({ frame:GetRegions() }) do
      if hidden[region] ~= nil then out[#out + 1] = str(region:GetName()) or ((str(frame:GetName()) or "?") .. " art") end
    end
    if depth < TEXT_DEPTH then
      for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1) end
    end
  end
  walk(window, 0)
  return out
end

-- A window as big as the screen is a scene around the world, not a menu.
Windows.FULL_SCREEN = 0.85
function Windows.fullScreen(window)
  local w, h = Safe.size(window)
  local sw, sh = Safe.size(UIParent)
  if not (w and h and sw and sh) or sw <= 0 or sh <= 0 then return false end
  local scale = (Safe.method(1, window, "GetEffectiveScale") or 1) / (Safe.method(1, UIParent, "GetEffectiveScale") or 1)
  return w * h * scale * scale >= Windows.FULL_SCREEN * sw * sh
end

-- Put back one window's art (it turned out to be a scene).
function Windows.release(window)
  local function walk(frame, depth)
    for _, region in ipairs({ frame:GetRegions() }) do
      if hidden[region] ~= nil then region:SetAlpha(hidden[region]); hidden[region] = nil end
    end
    if depth < TEXT_DEPTH then
      for _, child in ipairs({ frame:GetChildren() }) do walk(child, depth + 1) end
    end
  end
  walk(window, 0)
end

-- Put every background and text color back as it was.
function Windows.restore()
  active = false
  for tex, alpha in pairs(hidden) do
    tex:SetAlpha(alpha)
    hidden[tex] = nil
  end
  guard = true
  for fs, c in pairs(lightened) do
    lightened[fs] = nil
    if c[1] then
      fs:SetTextColor(c[1], c[2], c[3], c[4])
    else
      for kind, k in pairs(c) do pcall(fs.SetTextColor, fs, kind, k[1], k[2], k[3], k[4]) end
    end
  end
  for fs, t in pairs(inked) do
    inked[fs] = nil
    if str(fs:GetText()) == t[2] then fs:SetText(t[1]) end
  end
  for fs, sh in pairs(shadowed) do
    shadowed[fs] = nil
    fs:SetShadowOffset(sh[1], sh[2])
    fs:SetShadowColor(sh[3], sh[4], sh[5], sh[6])
  end
  guard = false
end

return Windows
