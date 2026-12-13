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
  "QuestLogFrame", "QuestFrame", "GossipFrame", "ItemTextFrame", "QuestLogPopupDetailFrame",
  "FriendsFrame", "WhoFrame", "GuildFrame", "CommunitiesFrame", "RaidFrame", "LFGParentFrame",
  "LFDParentFrame", "PVEFrame", "PVPFrame", "PVPUIFrame", "HonorFrame", "BattlefieldFrame",
  "MerchantFrame", "BankFrame", "GuildBankFrame", "MailFrame", "OpenMailFrame", "TradeFrame",
  "AuctionFrame", "AuctionHouseFrame", "ClassTrainerFrame", "TradeSkillFrame", "CraftFrame",
  "ProfessionsFrame", "TabardFrame", "PetStableFrame", "TaxiFrame", "FlightMapFrame",
  "BarberShopFrame", "AchievementFrame", "CollectionsJournal", "EncounterJournal",
  "LootFrame", "GroupLootHistoryFrame", "CalendarFrame", "TimeManagerFrame",
  "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
}
for i = 1, 13 do Windows.NAMES[#Windows.NAMES + 1] = "ContainerFrame" .. i end
Windows.NAMES[#Windows.NAMES + 1] = "ContainerFrameCombinedBags"

-- Content, not a menu background: the map's own picture must stay.
Windows.SKIP = { WorldMapFrame = true, BattlefieldMapFrame = true, MinimapCluster = true }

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
    if seen[name] or Windows.SKIP[name] then return end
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
local lightened = {}   -- fontstring -> { r, g, b, a } it had
local hooked = {}      -- fontstrings whose SetTextColor we follow
local guard = false
Windows.hidden, Windows.lightened = hidden, lightened

Windows.TEXT = { 0.88, 0.88, 0.88 }   -- for text that was dark ink on parchment
local function dark(r, g, b)
  return r and (0.299 * r + 0.587 * g + 0.114 * b) < 0.35
end

local function onSetTextColor(fs, r, g, b)
  if guard or not lightened[fs] then return end
  if dark(r, g, b) then
    guard = true
    local t = Windows.TEXT
    fs:SetTextColor(t[1], t[2], t[3])
    guard = false
  end
end

local function lighten(fs)
  if lightened[fs] then return 0 end
  local r, g, b, a = fs:GetTextColor()
  if not dark(r, g, b) then return 0 end
  lightened[fs] = { r, g, b, a or 1 }
  if not hooked[fs] and hooksecurefunc then
    hooked[fs] = true
    hooksecurefunc(fs, "SetTextColor", onSetTextColor)
  end
  guard = true
  local t = Windows.TEXT
  fs:SetTextColor(t[1], t[2], t[3])
  guard = false
  return 1
end

-- A texture is background art when it is large next to the window, or sits
-- in the BACKGROUND layer and is more than a small badge.
local function isBackground(tex, area)
  local w, h = tex:GetWidth(), tex:GetHeight()
  if not (w and h) or area <= 0 then return false end
  local share = (w * h) / area
  if tex.GetBlendMode and tex:GetBlendMode() == "ADD" then return false end   -- glows and highlights
  local layer = tex:GetDrawLayer()
  if layer == "BACKGROUND" then return share >= 0.02 end
  if layer == "HIGHLIGHT" or layer == "OVERLAY" then return false end
  return share >= 0.10
end

local function scan(frame, area, depth, own, counts)
  if frame == own or frame.mruiOwn then return end
  local regions = { frame:GetRegions() }
  for i = 1, #regions do
    local region = regions[i]
    local kind = region:GetObjectType()
    if kind == "Texture" then
      if hidden[region] == nil then
        if isBackground(region, area) then
          hidden[region] = region:GetAlpha()
          region:SetAlpha(0)
          counts.textures = counts.textures + 1
        end
      elseif region:GetAlpha() > 0 then
        region:SetAlpha(0)   -- Blizzard faded it back in
      end
    elseif kind == "FontString" then
      counts.text = counts.text + lighten(region)
    end
  end
  if depth >= 6 then return end
  local children = { frame:GetChildren() }
  for i = 1, #children do
    local child = children[i]
    local name = child:GetName()
    if not CONTROL[child:GetObjectType()] and (name == nil or isBlizzard(name)) and not Windows.SKIP[name or ""] then
      scan(child, area, depth + 1, own, counts)
    end
  end
end

-- Take the window's background art away (again, if Blizzard redrew it).
function Windows.blacken(window, own)
  local counts = { textures = 0, text = 0 }
  local w, h = window:GetWidth(), window:GetHeight()
  if w and h and w > 0 and h > 0 then scan(window, w * h, 0, own, counts) end
  return counts
end

-- Put every background and text color back as it was.
function Windows.restore()
  for tex, alpha in pairs(hidden) do
    tex:SetAlpha(alpha)
    hidden[tex] = nil
  end
  guard = true
  for fs, c in pairs(lightened) do
    lightened[fs] = nil
    fs:SetTextColor(c[1], c[2], c[3], c[4])
  end
  guard = false
end

return Windows
