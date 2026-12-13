-- MatrixRainUI options: Options > AddOns > MatrixRainUI. Every setting, in
-- groups, with share codes and a Reset.
local _, ns = ...
ns = ns or {}

local category

local function list(pairsList)
  return function()
    local container = Settings.CreateControlTextContainer()
    for _, c in ipairs(pairsList) do container:Add(c[1], c[2]) end
    return container:GetData()
  end
end

-- Share-code windows (Blizzard's own popup with an edit box).
local function popups()
  if not StaticPopupDialogs or StaticPopupDialogs.MATRIXRAINUI_EXPORT then return end
  local function box(self) return self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()) end
  StaticPopupDialogs.MATRIXRAINUI_EXPORT = {
    text = "MatrixRainUI share code. Press Ctrl+C to copy it. It also loads in Matrix Rain Omni.",
    button1 = OKAY or "Okay", hasEditBox = true, editBoxWidth = 320, timeout = 0, whileDead = true, hideOnEscape = true,
    OnShow = function(self, code)
      local e = box(self)
      if e then e:SetText(code or ""); e:HighlightText(); e:SetFocus() end
    end,
    EditBoxOnEscapePressed = function(e) e:GetParent():Hide() end,
  }
  local function load(self)
    local e = box(self)
    local ok, why = ns.Rain:importCode(e and e:GetText() or "")
    ns.Rain.say(ok and ("code loaded" .. (why and why ~= "" and (": " .. why) or "")) or why)
  end
  StaticPopupDialogs.MATRIXRAINUI_IMPORT = {
    text = "Paste a MatrixRainUI or Matrix Rain Omni share code.",
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true, editBoxWidth = 320, timeout = 0,
    whileDead = true, hideOnEscape = true,
    OnAccept = load,
    EditBoxOnEnterPressed = function(e) load(e:GetParent()); e:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(e) e:GetParent():Hide() end,
  }
end

function ns.ShowCode(code)
  popups()
  if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs.MATRIXRAINUI_EXPORT then
    StaticPopup_Show("MATRIXRAINUI_EXPORT", nil, nil, code)
  else
    ns.Rain.say(code)
  end
end

function ns.BuildOptions()
  local Rain = ns.Rain
  if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local cat, layout = Settings.RegisterVerticalLayoutCategory("MatrixRainUI")
  category = cat
  local VarType = Settings.VarType or {}
  local checkbox = Settings.CreateCheckbox or Settings.CreateCheckBox
  local dropdown = Settings.CreateDropdown or Settings.CreateDropDown

  local function header(text)
    if layout and CreateSettingsListSectionHeaderInitializer then
      layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
    end
  end

  -- read/write turn the saved value into what the control shows and back
  local function register(key, varType, label, read, write, default)
    local variable = "MATRIXRAINUI_" .. key:upper()
    local function get()
      local v = Rain:get(key)
      if read then v = read(v) end
      return v
    end
    local function set(value)
      if value == nil then return end
      if write then value = write(value) end
      if value == Rain:get(key) then return end
      Rain:set(key, value)
    end
    local d = Rain.DEFAULTS[key]
    if default ~= nil then d = default elseif read then d = read(d) end
    local setting = Settings.RegisterProxySetting(cat, variable, varType, label, d, get, set)
    if Settings.SetOnValueChangedCallback then
      Settings.SetOnValueChangedCallback(variable, function(_, _, value) set(value) end)
    end
    return setting
  end

  local function check(key, label, tip, read, write)
    checkbox(cat, register(key, VarType.Boolean, label, read, write), tip)
  end
  local function choose(key, label, choices, tip)
    dropdown(cat, register(key, VarType.String, label), list(choices), tip)
  end
  local function slide(key, label, lo, hi, step, fmt, tip)
    local setting = register(key, VarType.Number, label)
    local made = Settings.CreateSlider and Settings.CreateSliderOptions and pcall(function()
      local options = Settings.CreateSliderOptions(lo, hi, step)
      if options.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return fmt:format(v) end)
      end
      Settings.CreateSlider(cat, setting, options, tip)
    end)
    if not made then
      local values = {}
      for v = lo, hi, (hi - lo) / 9 >= step and math.floor((hi - lo) / 9 / step + 0.5) * step or step do
        values[#values + 1] = { v, fmt:format(v) }
      end
      dropdown(cat, setting, list(values), tip)
    end
  end

  header("Rain")
  check("enabled", "Rain behind menus", "Matrix rain on black behind Blizzard's menus and windows. Off puts their own backgrounds back.")
  slide("strength", "Brightness", 20, 100, 5, "%d%%", "100% is the original's brightness.")

  header("Color")
  local palettes = { { "single", "One color" } }
  for _, p in ipairs(ns.Color.PALETTES) do palettes[#palettes + 1] = { p[1], p[2] } end
  choose("palette", "Palette", palettes, "Matrix Rain Omni's palettes: two inks a few degrees apart, mixed by the golden ratio. One color uses the color below.")
  choose("color", "Color", Rain.COLORS, "The color used when Palette is One color.")
  choose("drift", "Color drift", Rain.DRIFTS, "How far the colors wander over time, the suite's color fluctuation without the music.")
  choose("pattern", "Pattern", ns.Color.PATTERNS, "Classic, Rainbow, Pentad, Chaos and Harmonic, as in the suite.")

  header("Characters")
  choose("chars", "Characters", Rain.CHARSETS, "Custom uses the text set with /mrui custom <characters>.")
  slide("font", "Font size", 4, 40, 1, "%d px", "Glyph size. Size changes only ever come from here.")

  header("Movement")
  choose("direction", "Direction", Rain.DIRECTIONS, "Follow: forward brings the rain toward you, back sends it away, strafing and turning send it sideways.")
  choose("flow", "Flow", ns.Field.FLOWS, "Single, Counterflow or Crossflow, with the suite's detours and staggered turns.")
  check("reverse", "Reverse", "Every stream goes the other way.")
  slide("speed", "Speed", 1, 100, 1, "%d", "The suite's speed: 66 is a step every 35 ms.")
  slide("density", "Density", 1, 100, 1, "%d%%", "Share of columns raining.")

  header("Trails")
  choose("trails", "Trail lengths", { { "even", "Even" }, { "varied", "Varied" } }, "Varied gives each stream its own length between the two values below.")
  slide("tmin", "Shortest trail", 4, 160, 1, "%d", "Used with varied trails.")
  slide("tmax", "Longest trail", 4, 160, 1, "%d", "Used with varied trails.")
  choose("fade", "Fade", { { "stepped", "Stepped" }, { "smooth", "Smooth" } }, "Stepped is the original's eight-step fade; Smooth fades evenly.")

  header("Camera")
  choose("view", "View", { { "3d", "3D" }, { "flat", "Flat" } }, "Flat keeps every glyph at one depth and the camera still.")
  choose("camera", "Camera", Rain.CAMERAS, "The rain stays where it is; Corkscrew, Gyroscope and Showcase turn the camera around it.")

  header("Auto and reactions")
  check("auto", "Auto when idle", "When you leave the game alone with a window open, Auto changes the look the way the suite's Auto does. Any input brings your own settings back.",
    function(v) return v == "idle" end, function(v) return v and "idle" or "off" end)
  slide("idleDelay", "Idle after", 3, 60, 1, "%d s", "Seconds without input before Auto starts.")
  slide("autoInterval", "Auto scene time", 4, 60, 1, "%d s", "Seconds between Auto's changes.")
  check("cloud", "Cloud in Auto", "Auto spends some time as the suite's Cloud. Cloud never shows outside Auto.")
  check("reactions", "React to presses", "Jumps send heads up, actions and hotkeys flash their own color and turn the hue, casting speeds the rain.")

  if layout and CreateSettingsButtonInitializer then
    header("Share and reset")
    layout:AddInitializer(CreateSettingsButtonInitializer("Share code", "Export", function()
      ns.ShowCode(Rain:exportCode())
    end, "A code for these settings. It loads here and in Matrix Rain Omni.", true))
    layout:AddInitializer(CreateSettingsButtonInitializer("Load a code", "Import", function()
      popups()
      if StaticPopup_Show then StaticPopup_Show("MATRIXRAINUI_IMPORT") end
    end, "Paste a share code from MatrixRainUI or Matrix Rain Omni.", true))
    layout:AddInitializer(CreateSettingsButtonInitializer("Settings", "Reset", function()
      Rain:slash("reset")
    end, "Back to the original look.", true))
  end
  Settings.RegisterAddOnCategory(cat)
end

function ns.OpenOptions()
  ns.BuildOptions()
  if category and Settings.OpenToCategory and category.GetID and pcall(Settings.OpenToCategory, category:GetID()) then return end
end
