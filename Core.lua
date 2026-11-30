-- Farseer: shaman helper for the WoW Forever client.
-- Core: saved settings, logging, events, slash commands, test/unlock state
-- and the helpers every module shares (movable anchors, pulses, engine slots).
--
-- Why everything is engine-driven: on the Forever client, addons cannot read
-- auras in combat ("secret values"), so Lua can never ask "are we at 5
-- stacks?" or "does party2 have a poison?". What the client does allow is an
-- AuraContainer: we hand it frames, and the game engine itself shows a slot
-- frame while the unit has a matching aura (and can fill in the aura's icon,
-- color a texture by dispel type, set a text by dispel type, fill a bar from
-- the stack count). The engine draws it in and out of combat.
--
-- Rules learned in-game (found with numbered probe squares), keep them:
--   * minApplications == maxApplications (5..5) never lights; use 4..5.
--   * one AuraContainer per layer / indicator, in its own plain frames, built
--     once out of combat and never touched again (no SetAlpha / Show / Hide /
--     SetShown / animation Stop on it or its ancestors). An alert built inside
--     the movable frame and faded in/out with SetAlpha never rendered, while
--     identical squares built this way did.
--   * moving works by anchoring: the engine frames hang off UIParent and are
--     anchored to a separate movable anchor frame. A looping pulse on a plain
--     ancestor, started once and never stopped, is fine.
--   * modules switched off are simply not built, so toggling one needs /reload.
-- Our own (non-engine) copies of the indicators only serve /sham test and
-- /sham unlock. Technique borrowed from MaelstromBar (MIT, Drbmk/MaelstromBar).

local ADDON, ns = ...
ns.ADDON = ADDON
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
local PREFIX = "|cff33ccffFarseer|r: "

ns.DEFAULTS = {
    -- Maelstrom Weapon alert
    maelstrom = true,
    point = { "CENTER", "CENTER", 0, 150 },
    scale = 1,
    icon = true,
    text = true,
    edge = true,
    pulse = true,
    -- cleanse: you
    cleanseSelf = true,
    cleansePoison = true,
    cleanseDisease = true,
    cleanseSelfPoint = { "CENTER", "CENTER", 0, 20 },
    cleanseSelfScale = 1,
    -- cleanse: party
    cleanseParty = true,
    cleansePartyScale = 1,
    -- "types" = HARMFUL + includeDispelTypes, "rpd" = HARMFUL|RAID_PLAYER_DISPELLABLE,
    -- "raid" = HARMFUL|RAID (no type filter for the last two)
    cleanseFilter = "types",
    -- purge
    purge = true,
    purgePoint = { "CENTER", "CENTER", 290, 150 },
    purgeScale = 1,
}

-- Settings that shape the engine frames: changing one needs a /reload.
ns.ENGINE_KEYS = { "maelstrom", "icon", "text", "edge", "pulse", "cleanseSelf", "cleansePoison",
    "cleanseDisease", "cleanseParty", "cleanseFilter", "purge" }

ns.testing = false
ns.unlocked = false
ns.modules = {}
ns.commands = {}

---------------------------------------------------------------- helpers
function ns.Print(msg) print(PREFIX .. msg) end

function ns.IsSecret(v) return issecretvalue and issecretvalue(v) end

function ns.Log(msg)
    local db = ns.db
    if not db then return end
    db.log = db.log or {}
    table.insert(db.log, date("%H:%M:%S") .. " " .. msg)
    while #db.log > 80 do table.remove(db.log, 1) end
end

function ns.RegisterModule(m) ns.modules[#ns.modules + 1] = m; return m end

-- Runs fn on the next frame (after Blizzard's own handlers of the same event).
function ns.Defer(fn)
    if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end

function ns.MakePulse(frame, lo, dur)
    local ag = frame:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(lo); a:SetDuration(dur)
    return ag
end

function ns.NeedsReload()
    local built, db = ns.builtSettings, ns.db
    if not built or not db then return false end
    for _, k in ipairs(ns.ENGINE_KEYS) do
        if built[k] ~= db[k] then return true end
    end
    return false
end

function ns.SpellIcon(spellID, fallback)
    local tex
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, spellID); if ok then tex = t end
    end
    if not tex and GetSpellTexture then
        local ok, t = pcall(GetSpellTexture, spellID); if ok then tex = t end
    end
    return tex or fallback
end

---------------------------------------------------------------- anchors
-- A movable plain frame that only positions things (engine frames are
-- anchored to it, preview copies are its children). Draggable while unlocked.
-- scaleKey: the setting holding this indicator's size; the anchor grows with
-- it, and the module scales its own frames with ns.SetScaleOOC.
function ns.CreateAnchor(name, pointKey, w, h, label, scaleKey)
    local a = CreateFrame("Frame", name, UIParent)
    a:SetSize(w, h)
    a:SetFrameStrata("HIGH")
    a:SetClampedToScreen(true)
    a:SetMovable(true)
    a:Hide()
    local box = a:CreateTexture(nil, "BACKGROUND")
    box:SetAllPoints(a)
    box:SetColorTexture(0.1, 0.6, 1, 0.25)
    box:Hide()
    local text = a:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("BOTTOM", a, "TOP", 0, 4)
    text:SetText(label)
    text:Hide()
    a:RegisterForDrag("LeftButton")
    a:SetScript("OnDragStart", function(self) if ns.unlocked then self:StartMoving() end end)
    a:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        ns.db[pointKey] = { p, rp, math.floor(x + 0.5), math.floor(y + 0.5) }
    end)
    -- on: the module is on (draggable while unlocked). The anchor itself
    -- stays shown: engine frames are anchored to it.
    function a:ApplyLayout(on)
        local p = ns.db[pointKey]
        if not InCombatLockdown() then
            local s = self:Scale()
            self:SetSize(w * s, h * s)
            self:ClearAllPoints()
            self:SetPoint(p[1], UIParent, p[2], p[3], p[4])
        end
        self:Show()
        local drag = on and ns.unlocked or false
        self:EnableMouse(drag)
        box:SetShown(drag)
        text:SetShown(drag)
    end
    function a:Scale()
        return scaleKey and tonumber(ns.db[scaleKey]) or 1
    end
    return a
end

-- Sizes change out of combat only (like positions): the engine frames are
-- built once and are only ever moved or scaled between fights.
function ns.SetScaleOOC(frame, s)
    if frame and not InCombatLockdown() then frame:SetScale(s) end
end

---------------------------------------------------------------- engine slots
-- One engine-driven indicator: box (plain, parented to UIParent, positioned
-- by anchoring only) -> parent -> host -> AuraContainer with a single slot
-- laid over host. o = { box, unit, key, filter, candidateFilters, init(frame, host) }.
-- init builds the visuals inside the slot frame; they show exactly when the
-- engine shows the slot. Errors propagate: callers pcall this.
function ns.BuildAuraSlot(o)
    local parent = CreateFrame("Frame", nil, o.box)
    if o.place then o.place(parent, o.box) else parent:SetAllPoints(o.box) end
    local host = CreateFrame("Frame", nil, parent)
    host:SetAllPoints(parent)
    host:SetFrameLevel(parent:GetFrameLevel() + 5)
    local container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
    container:SetUnit(o.unit)
    local slot = container:AddAuraSlot(o.key, o.filter, {
        candidateFilters = o.candidateFilters,
        initializeFrame = function(frame)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
            frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
            frame:SetFrameLevel(host:GetFrameLevel() + 1)
            pcall(frame.SetMouseClickEnabled, frame, false)
            pcall(frame.EnableMouseMotion, frame, false)
            o.init(frame, host)
        end,
    })
    if not slot then error("aura slot unavailable") end
    return container
end

-- Filter for the cleanse slots (see cleanseFilter in DEFAULTS).
function ns.CleanseFilter(types)
    local mode = ns.db.cleanseFilter
    if mode == "rpd" then return "HARMFUL|RAID_PLAYER_DISPELLABLE", nil end
    if mode == "raid" then return "HARMFUL|RAID", nil end
    return "HARMFUL", { includeDispelTypes = types }
end

---------------------------------------------------------------- shared looks
ns.COLOR = {
    Poison = { 0.30, 0.85, 0.25 },
    Disease = { 0.85, 0.58, 0.12 },
    Magic = { 0.67, 0.35, 1.0 },
}
ns.ICON = {
    poison = "Interface\\Icons\\Spell_Nature_NullifyPoison",
    disease = "Interface\\Icons\\Spell_Nature_RemoveDisease",
    party = "Interface\\Icons\\Spell_Nature_DiseaseCleansingTotem",
    purge = "Interface\\Icons\\Spell_Nature_Purge",
    magicBuff = "Interface\\Icons\\Spell_Holy_PowerWordShield",
}
ns.CLEANSE_TEXT = {
    Poison = "|cff6ee164CURE POISON|r",
    Disease = "|cffebaf46CURE DISEASE|r",
    None = "|cffd8f0c8CLEANSE|r",
}
ns.GLOW_PAD = 12

-- Soft glow + crisp line around region (media/frameglow, nine-sliced when the
-- client supports it, stretched otherwise).
-- pad: how far the glow reaches outside region (default ns.GLOW_PAD)
function ns.CreateGlow(owner, region, layer, pad)
    local t = owner:CreateTexture(nil, layer or "BORDER")
    t:SetTexture(ns.MEDIA .. "frameglow")
    pcall(t.SetTextureSliceMargins, t, 16, 16, 16, 16)
    if Enum and Enum.UITextureSliceMode then
        pcall(t.SetTextureSliceMode, t, Enum.UITextureSliceMode.Stretched)
    end
    pad = pad or ns.GLOW_PAD
    t:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
    t:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
    return t
end

function ns.CreateIcon(owner, size, layer)
    local t = owner:CreateTexture(nil, layer or "ARTWORK")
    t:SetSize(size, size)
    t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    return t
end

-- Engine fills tex with the aura's icon; if the client refuses, a fixed icon.
function ns.EngineIcon(frame, tex, fallback, what)
    tex:SetTexture(fallback)
    local ok, err = pcall(frame.SetIcon, frame, tex)
    if not ok then ns.Log(what .. " icon: " .. tostring(err) .. " - fixed icon") end
end

local function ColorMap()
    if not CreateColor then return nil end
    local map = {}
    for k, c in pairs(ns.COLOR) do map[k] = CreateColor(c[1], c[2], c[3], 1) end
    return map
end

-- Engine colors tex by the aura's dispel type (our colors, else Blizzard's);
-- if the client refuses, it keeps the fixed fallback color.
function ns.EngineDispelColor(frame, tex, fallback, what)
    tex:SetVertexColor(fallback[1], fallback[2], fallback[3], 1)
    local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    local opts = {
        style = styles and styles.PreserveAsset or 3,
        showWhenHarmful = true,
        showWithoutDispelType = true,
        customDispelColorMap = ColorMap(),
    }
    local ok, err = pcall(frame.AddDispelTypeTexture, frame, tex, opts)
    if not ok and opts.customDispelColorMap then
        ns.Log(what .. " dispel colors: " .. tostring(err) .. " - Blizzard colors")
        opts.customDispelColorMap = nil
        ok, err = pcall(frame.AddDispelTypeTexture, frame, tex, opts)
    end
    if not ok then ns.Log(what .. " dispel border: " .. tostring(err) .. " - fixed color") end
end

-- Engine sets fs to "CURE POISON" / "CURE DISEASE"; else a fixed label.
function ns.EngineDispelText(frame, fs, fallback, what)
    fs:SetText(fallback)
    local ok, err = pcall(frame.SetDispelTypeText, frame, fs, {
        showWhenHarmful = true,
        showWithoutDispelType = true,
        customDispelTextMap = ns.CLEANSE_TEXT,
    })
    if not ok then ns.Log(what .. " dispel text: " .. tostring(err) .. " - fixed label") end
end

---------------------------------------------------------------- state
function ns.Refresh()
    if not ns.db then return end
    if ns.testing and InCombatLockdown() then ns.testing = false end
    for _, m in ipairs(ns.modules) do
        if m.Refresh then m.Refresh() end
    end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

-- Built once per session, out of combat; disabled modules build nothing.
function ns.BuildAll()
    if InCombatLockdown() then return end
    for _, m in ipairs(ns.modules) do
        if m.Build and (not m.key or ns.db[m.key]) then m.Build() end
    end
end

function ns.SetTesting(on)
    if InCombatLockdown() then ns.Print("not in combat"); return end
    ns.testing = on and true or false
    ns.Refresh()
    ns.Print(ns.testing and "preview on (|cffffff00/sham test|r again to hide)" or "preview off")
end

function ns.SetUnlocked(on)
    if on and InCombatLockdown() then ns.Print("not in combat"); return end
    ns.unlocked = on and true or false
    ns.Refresh()
    ns.Print(ns.unlocked and "unlocked: drag the indicators, then |cffffff00/sham lock|r" or "locked")
end

function ns.Reset()
    if InCombatLockdown() then ns.Print("not in combat"); return end
    FarseerDB = CopyTable(ns.DEFAULTS); ns.db = FarseerDB
    ns.unlocked, ns.testing = false, false
    ns.Refresh()
    ns.Print("settings reset - |cffffff00/reload|r to rebuild the in-combat indicators")
end

function ns.ReloadHint(what)
    ns.Print(what .. " - type |cffffff00/reload|r to apply it to the in-combat indicators")
end

---------------------------------------------------------------- slash commands
local function Help()
    ns.Print("commands:")
    print("  /sham - options panel   /sham help - this list")
    print("  /sham test - show/hide a preview of every indicator")
    print("  /sham unlock | lock - move the indicators")
    print("  /sham scale 0.4-3 - size of the Maelstrom alert")
    print("  /sham icon | text | edge | pulse - toggle alert parts (then /reload)")
    print("  /sham filter types | rpd | raid - cleanse aura filter (then /reload)")
    print("  /sham status - state   /sham probe - engine test squares   /sham reset")
end

local FILTERS = { types = true, rpd = true, raid = true }

SLASH_FARSEER1 = "/sham"
SLASH_FARSEER2 = "/farseer"
SLASH_FARSEER3 = "/mwa"
SlashCmdList.FARSEER = function(msg)
    local cmd, arg = strsplit(" ", strtrim(msg or ""):lower(), 2)
    if not ns.db then ns.Print("only active on Shamans"); return end
    if cmd == "" or cmd == nil then
        if ns.ToggleOptions then ns.ToggleOptions() else Help() end
    elseif cmd == "help" then Help()
    elseif cmd == "options" or cmd == "config" then
        if ns.ToggleOptions then ns.ToggleOptions(true) end
    elseif cmd == "unlock" or cmd == "move" then ns.SetUnlocked(true)
    elseif cmd == "lock" then ns.SetUnlocked(false)
    elseif cmd == "test" then ns.SetTesting(not ns.testing)
    elseif cmd == "reset" then ns.Reset()
    elseif cmd == "filter" then
        if not FILTERS[arg or ""] then
            ns.Print("cleanse filter is |cffffff00" .. tostring(ns.db.cleanseFilter)
                .. "|r - usage: /sham filter types | rpd | raid")
            return
        end
        ns.db.cleanseFilter = arg
        ns.Refresh()
        ns.ReloadHint("cleanse filter " .. arg)
    elseif cmd == "status" then
        for _, m in ipairs(ns.modules) do
            if m.Status then ns.Print(m.Status()) end
        end
        if ns.NeedsReload() then ns.Print("|cffff8800settings changed - /reload to apply|r") end
    elseif ns.commands[cmd] then
        ns.commands[cmd](arg)
    else
        Help()
    end
end

---------------------------------------------------------------- events
local isShaman = select(2, UnitClass("player")) == "SHAMAN"

local ev = CreateFrame("Frame")
ns.eventFrame = ev
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        if not isShaman then return end -- nothing to do on other classes
        -- one-time move of the settings of the addon's old name
        if FarseerDB == nil and type(MaelstromAlertDB) == "table" then
            FarseerDB = MaelstromAlertDB
        end
        MaelstromAlertDB = nil
        FarseerDB = FarseerDB or {}
        local db = FarseerDB
        ns.db = db
        for k, v in pairs(ns.DEFAULTS) do
            if db[k] == nil then db[k] = type(v) == "table" and CopyTable(v) or v end
        end
        db.engineAlways = nil -- leftovers from diagnostic builds
        db.log = {}
        ns.builtSettings = {}
        for _, k in ipairs(ns.ENGINE_KEYS) do ns.builtSettings[k] = db[k] end
        ns.Refresh()
        ns.BuildAll()
        if ns.InitOptions then pcall(ns.InitOptions) end
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterUnitEvent("UNIT_AURA", "player")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        ns.Print("loaded - |cffffff00/sham|r for options, |cffffff00/sham test|r to preview")
        return
    end
    if not ns.db then return end
    if event == "PLAYER_REGEN_ENABLED" then
        ns.BuildAll() -- in case we logged in mid-fight
    end
    for _, m in ipairs(ns.modules) do
        local h = m.events and m.events[event]
        if h then h(...) end
    end
    if event ~= "PLAYER_TARGET_CHANGED" and event ~= "GROUP_ROSTER_UPDATE" then ns.Refresh() end
end)
