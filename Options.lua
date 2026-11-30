-- Options panel (/sham): the classic Blizzard Interface-Options look. A dark
-- dialog with the stone border, gold section headers, standard checkboxes,
-- a slider for the alert scale and red buttons. Movable, closes with Escape.
-- Settings that shape the in-combat (engine) frames apply after a reload; the
-- panel says so and offers a Reload UI button.

local ADDON, ns = ...

local W = 400
local panel, checks, deps, sliders, notice, testBtn, unlockBtn
local syncing = false

-- CreateFrame with a Blizzard template, or without it if the client lacks it.
local function Make(kind, name, parent, template)
    local ok, f = pcall(CreateFrame, kind, name, parent, template)
    if ok and f then return f, true end
    ns.Log("options: template " .. tostring(template) .. " unavailable: " .. tostring(f))
    return CreateFrame(kind, name, parent), false
end

local function SectionHeader(y, icon, text)
    local tex = panel:CreateTexture(nil, "ARTWORK")
    tex:SetSize(20, 20)
    tex:SetPoint("TOPLEFT", panel, "TOPLEFT", 22, y)
    tex:SetTexture(icon)
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    fs:SetPoint("LEFT", tex, "RIGHT", 8, 0)
    fs:SetText(text)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.42, 0.38, 0.32, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, y - 24)
    line:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -20, y - 24)
    return y - 30
end

-- dep: the module key this option depends on (dimmed while that is off)
local function Check(x, y, label, key, dep)
    local cb, templated = Make("CheckButton", nil, panel, "UICheckButtonTemplate")
    if not templated then
        cb:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
        cb:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
        cb:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
        cb:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    end
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    fs:SetText(label)
    cb.label = fs
    cb:SetHitRectInsets(0, -110, 0, 0)
    cb:SetScript("OnClick", function(self)
        ns.db[key] = self:GetChecked() and true or false
        ns.Refresh()
    end)
    checks[key] = cb
    if dep then deps[#deps + 1] = { cb = cb, dep = dep } end
    return cb
end

local function Button(text, x, onClick)
    local b = Make("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(86, 24)
    b:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", x, 18)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- A size slider for the setting `key` (50% - 200%), changed out of combat only.
local function MakeSlider(y, key, text)
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("TOPLEFT", panel, "TOPLEFT", 52, y - 4)
    label:SetText(text)
    local s, templated = Make("Slider", nil, panel, "UISliderTemplateWithLabels")
    if not templated then
        s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        local track = s:CreateTexture(nil, "BACKGROUND")
        track:SetColorTexture(0.05, 0.05, 0.05, 0.9)
        track:SetPoint("LEFT", s, "LEFT", 0, 0)
        track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
        track:SetHeight(6)
    end
    s:SetOrientation("HORIZONTAL")
    s:SetSize(190, 17)
    s:SetPoint("TOPLEFT", panel, "TOPLEFT", 110, y - 4)
    s:SetMinMaxValues(0.5, 2)
    s:SetValueStep(0.05)
    pcall(s.SetObeyStepOnDrag, s, true)
    if type(s.Low) == "table" then s.Low:SetText("50%") end
    if type(s.High) == "table" then s.High:SetText("200%") end
    if type(s.Text) == "table" then s.Text:SetText("") end
    local valueText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    valueText:SetPoint("LEFT", s, "RIGHT", 12, 0)
    s:SetScript("OnValueChanged", function(self, v)
        if syncing or type(v) ~= "number" then return end
        v = math.floor(v * 20 + 0.5) / 20
        if InCombatLockdown() then -- sizes change out of combat only
            syncing = true; self:SetValue(ns.db[key]); syncing = false
            return
        end
        ns.db[key] = v
        ns.Refresh()
    end)
    sliders[#sliders + 1] = { slider = s, key = key, text = valueText }
    return s
end

local function Build()
    checks, deps, sliders = {}, {}, {}
    panel = Make("Frame", "FarseerOptionsFrame", UIParent, "BackdropTemplate")
    panel:SetFrameStrata("DIALOG")
    panel:SetToplevel(true)
    panel:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    panel:Hide()
    if panel.SetBackdrop then
        local ok, err = pcall(panel.SetBackdrop, panel, BACKDROP_DARK_DIALOG_32_32 or {
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileEdge = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
        if not ok then ns.Log("options backdrop: " .. tostring(err)) end
    end
    tinsert(UISpecialFrames, "FarseerOptionsFrame") -- Escape closes it

    -- classic title plate
    local header = panel:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetSize(300, 64)
    header:SetPoint("TOP", panel, "TOP", 0, 12)
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", header, "TOP", 0, -14)
    title:SetText("Farseer |cffb8ab8a- /sham|r")
    local close = Make("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() panel:Hide() end)

    local y = -34
    y = SectionHeader(y, ns.SpellIcon(403, "Interface\\Icons\\Spell_Nature_Lightning"), "Maelstrom Weapon")
    Check(28, y, "Enabled", "maelstrom"); y = y - 26
    Check(52, y, "Icon", "icon", "maelstrom"); Check(200, y, "Text", "text", "maelstrom"); y = y - 26
    Check(52, y, "Screen edge", "edge", "maelstrom"); Check(200, y, "Pulse", "pulse", "maelstrom"); y = y - 30
    MakeSlider(y, "scale", "Size"); y = y - 40

    y = SectionHeader(y, ns.ICON.poison, "Cleanse - you")
    Check(28, y, "Enabled", "cleanseSelf"); y = y - 26
    Check(52, y, "Poison", "cleansePoison", "cleanseSelf"); Check(200, y, "Disease", "cleanseDisease", "cleanseSelf"); y = y - 30
    MakeSlider(y, "cleanseSelfScale", "Size"); y = y - 40

    y = SectionHeader(y, ns.ICON.party, "Cleanse - party")
    Check(28, y, "Enabled", "cleanseParty"); y = y - 30
    MakeSlider(y, "cleansePartyScale", "Size"); y = y - 40

    y = SectionHeader(y, ns.ICON.purge, "Purge")
    Check(28, y, "Enabled", "purge"); y = y - 30
    MakeSlider(y, "purgeScale", "Size"); y = y - 40

    local info = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    info:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, y)
    info:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -24, y)
    info:SetJustifyH("LEFT")
    info:SetText("Turning a module or an alert part on or off takes effect after Reload UI.")
    y = y - 18
    notice = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    notice:SetPoint("TOPLEFT", panel, "TOPLEFT", 24, y)
    notice:SetTextColor(1, 0.45, 0.1)
    notice:SetText("Changed - click Reload UI to apply.")
    notice:Hide()
    y = y - 24

    testBtn = Button("Test", 20, function() ns.SetTesting(not ns.testing) end)
    unlockBtn = Button("Unlock / Move", 110, function() ns.SetUnlocked(not ns.unlocked) end)
    Button("Reset", 200, function() ns.Reset() end)
    Button("Reload UI", 290, function() ReloadUI() end)

    panel:SetSize(W, -y + 52)
    panel:SetScript("OnShow", function() ns.RefreshOptions() end)
end

function ns.RefreshOptions()
    if not panel or not ns.db then return end
    local db = ns.db
    for key, cb in pairs(checks) do cb:SetChecked(db[key] and true or false) end
    for _, d in ipairs(deps) do
        local on = db[d.dep] and true or false
        d.cb:SetEnabled(on)
        if on then d.cb.label:SetTextColor(1, 1, 1) else d.cb.label:SetTextColor(0.5, 0.5, 0.5) end
    end
    syncing = true
    for _, sl in ipairs(sliders) do
        local v = tonumber(db[sl.key]) or 1
        sl.slider:SetValue(v)
        sl.text:SetText(math.floor(v * 100 + 0.5) .. "%")
    end
    syncing = false
    notice:SetShown(ns.NeedsReload())
    testBtn:SetText(ns.testing and "Stop test" or "Test")
    unlockBtn:SetText(ns.unlocked and "Lock" or "Unlock / Move")
end

function ns.ToggleOptions(show)
    if not panel then Build() end
    if panel:IsShown() and not show then
        panel:Hide()
    else
        panel:Show()
        ns.RefreshOptions()
    end
end

-- Also reachable from the game's own AddOns settings list.
function ns.InitOptions()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local f = CreateFrame("Frame")
    local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -16)
    title:SetText("Farseer")
    local b = Make("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(180, 24)
    b:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
    b:SetText("Open Farseer options")
    b:SetScript("OnClick", function()
        if SettingsPanel then pcall(HideUIPanel, SettingsPanel) end
        ns.ToggleOptions(true)
    end)
    local ok, err = pcall(function()
        local category = Settings.RegisterCanvasLayoutCategory(f, "Farseer")
        Settings.RegisterAddOnCategory(category)
    end)
    if not ok then ns.Log("settings category: " .. tostring(err)) end
    ns.settingsButton = b
end
