-- MatrixRainUI options: Options > AddOns > MatrixRainUI. Five controls.
local _, ns = ...
ns = ns or {}

local category

function ns.BuildOptions()
  local Rain = ns.Rain
  if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local cat, layout = Settings.RegisterVerticalLayoutCategory("MatrixRainUI")
  category = cat
  local VarType = Settings.VarType or {}

  local function register(key, varType, label)
    local variable = "MATRIXRAINUI_" .. key:upper()
    local function get() return Rain:get(key) end
    local function set(value)
      if value == nil or value == Rain:get(key) then return end
      Rain:set(key, value)
    end
    local setting = Settings.RegisterProxySetting(cat, variable, varType, label, Rain.DEFAULTS[key], get, set)
    if Settings.SetOnValueChangedCallback then
      Settings.SetOnValueChangedCallback(variable, function(_, _, value) set(value) end)
    end
    return setting
  end

  local create = Settings.CreateCheckbox or Settings.CreateCheckBox
  create(cat, register("enabled", VarType.Boolean, "Rain behind menus"),
    "Matrix rain on black behind Blizzard's menus and windows. Off puts their own backgrounds back.")

  local dropdown = Settings.CreateDropdown or Settings.CreateDropDown
  dropdown(cat, register("color", VarType.String, "Color"), function()
    local container = Settings.CreateControlTextContainer()
    for _, c in ipairs(Rain.COLORS) do container:Add(c[1], c[2]) end
    return container:GetData()
  end, "The colors Matrix Rain Omni offers. New glyphs take the new color; older ones keep theirs, as in the original.")

  dropdown(cat, register("camera", VarType.String, "Camera"), function()
    local container = Settings.CreateControlTextContainer()
    for _, c in ipairs(Rain.CAMERAS) do container:Add(c[1], c[2]) end
    return container:GetData()
  end, "Matrix Rain Omni's viewpoints. The rain stays where it is; Corkscrew, Gyroscope and Showcase turn the camera around it.")

  local strength = register("strength", VarType.Number, "Strength")
  local made = Settings.CreateSlider and Settings.CreateSliderOptions and pcall(function()
    local options = Settings.CreateSliderOptions(10, 100, 5)
    if options.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
      options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return ("%d%%"):format(v) end)
    end
    Settings.CreateSlider(cat, strength, options, "100% is the original's brightness.")
  end)
  if not made then
    dropdown(cat, strength, function()
      local container = Settings.CreateControlTextContainer()
      for v = 10, 100, 10 do container:Add(v, ("%d%%"):format(v)) end
      return container:GetData()
    end, "100% is the original's brightness.")
  end

  if layout and CreateSettingsButtonInitializer then
    layout:AddInitializer(CreateSettingsButtonInitializer("Settings", "Reset", function()
      MatrixRainUIDB = {}
      Rain:apply()
      Rain.say("settings reset")
    end, "Back to the original look.", true))
  end
  Settings.RegisterAddOnCategory(cat)
end

function ns.OpenOptions()
  ns.BuildOptions()
  if category and Settings.OpenToCategory and category.GetID and pcall(Settings.OpenToCategory, category:GetID()) then return end
end
