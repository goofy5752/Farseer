-- Farseer: shaman helper for the WoW Forever client. Module 1: a big
-- center-screen "LIGHTNING BOLT!" alert at 5 Maelstrom Weapon stacks, plus a
-- pulsing glow on the screen edges.
--
-- How it works: on the Forever client, addons cannot read player auras in
-- combat ("secret values"), so Lua can never ask "are we at 5 stacks?". What
-- the client does allow is an AuraContainer whose slots let the game engine
-- itself drive a StatusBar from the aura's stack count. Every visual piece of
-- the alert is such a StatusBar with min 4 / max 5: empty up to 4 stacks,
-- full (= visible) at 5. The engine draws it in and out of combat.
--
-- Rules learned in-game (found with numbered probe squares), keep them:
--   * minApplications == maxApplications (5..5) never lights; use 4..5.
--   * one AuraContainer per layer, in its own plain frame, never touched
--     again after it is built (no SetAlpha / Show / Hide / animation Stop on
--     it or its ancestors). An alert built inside the movable frame and
--     faded in/out with SetAlpha never rendered, while identical squares
--     built this way did.
-- Our own (non-engine) copy of the layers only serves /sham test and
-- /sham unlock. Technique borrowed from MaelstromBar (MIT, Drbmk/MaelstromBar).

local ADDON = ...
local PREFIX = "|cff33ccffFarseer|r: "
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
local MAX_STACKS = 5

-- Maelstrom Weapon aura IDs (Forever / Classic+ first; the others are
-- harmless on clients where they don't exist).
local NATIVE_IDS = { [408505] = true, [408498] = true, [53817] = true, [344179] = true }
local READ_IDS = { 408505, 408498, 53817, 344179 }
local LIGHTNING_BOLT = 403

local DEFAULTS = {
    point = { "CENTER", "CENTER", 0, 150 },
    scale = 1,
    icon = true,
    text = true,
    edge = true,
    pulse = true,
}

local db
local testing = false
local unlocked = false

---------------------------------------------------------------- helpers
local function Print(msg) print(PREFIX .. msg) end

local function IsSecret(v) return issecretvalue and issecretvalue(v) end

local function Log(msg)
    if not db then return end
    db.log = db.log or {}
    table.insert(db.log, date("%H:%M:%S") .. " " .. msg)
    while #db.log > 50 do table.remove(db.log, 1) end
end

local function LightningBoltIcon()
    local tex
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, LIGHTNING_BOLT); if ok then tex = t end
    end
    if not tex and GetSpellTexture then
        local ok, t = pcall(GetSpellTexture, LIGHTNING_BOLT); if ok then tex = t end
    end
    return tex or "Interface\\Icons\\Spell_Nature_Lightning"
end

-- Out of combat only (in combat the client refuses): the stack count, a
-- secret value, or 0. Used by /sham status and the no-engine fallback.
local function ReadStacks()
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        for _, id in ipairs(READ_IDS) do
            local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            if ok and a then
                local c = a.applications
                if IsSecret(c) then return c end
                return (c and c > 0) and c or 1
            end
        end
        return 0
    end
    for i = 1, 40 do
        local name, _, count, _, _, _, _, _, _, spellId = UnitBuff("player", i)
        if not name then break end
        if NATIVE_IDS[spellId] then return (count and count > 0) and count or 1 end
    end
    return 0
end

---------------------------------------------------------------- layout
local ROOT_W, ROOT_H = 420, 190
local COLOR_GLOW = { 0.25, 0.75, 1.0 }
local COLOR_TEXT = { 1.0, 0.86, 0.25 }
-- Offsets are from the centre of the alert box; "fill" covers the screen.
local LAYERS = {
    { group = "icon", tex = "UI-ActionButton-Border", w = 150, h = 150, x = 0, y = 45, blend = "ADD", color = COLOR_GLOW, alpha = 1 },
    { group = "icon", tex = "UI-ActionButton-Border", w = 124, h = 124, x = 0, y = 45, blend = "ADD", color = { 1, 1, 1 }, alpha = 0.7 },
    { group = "icon", tex = "ICON", w = 68, h = 68, x = 0, y = 45, color = { 1, 1, 1 }, alpha = 1 },
    { group = "text", tex = MEDIA .. "textglow", w = 420, h = 105, x = 0, y = -50, blend = "ADD", color = COLOR_GLOW, alpha = 1 },
    { group = "text", tex = MEDIA .. "text", w = 420, h = 105, x = 0, y = -50, color = COLOR_TEXT, alpha = 1 },
    { group = "edge", tex = MEDIA .. "edge", fill = true, blend = "ADD", color = COLOR_GLOW, alpha = 0.55 },
}

local function LayerTexture(L)
    if L.tex == "ICON" then return LightningBoltIcon() end
    if L.tex == "UI-ActionButton-Border" then return "Interface\\Buttons\\UI-ActionButton-Border" end
    return L.tex
end

local function StyleBar(s, L)
    s:SetStatusBarTexture(LayerTexture(L))
    local t = s:GetStatusBarTexture()
    if L.blend and t and t.SetBlendMode then t:SetBlendMode(L.blend) end
    s:SetStatusBarColor(L.color[1], L.color[2], L.color[3], 1)
    if L.alpha ~= 1 then s:SetAlpha(L.alpha) end
end

-- Places f for layer L inside box (the alert box, or the screen for "fill").
local function PlaceLayer(f, L, box)
    f:ClearAllPoints()
    if L.fill then
        f:SetAllPoints(box)
    else
        f:SetSize(L.w, L.h)
        f:SetPoint("CENTER", box, "CENTER", L.x, L.y)
    end
end

local function MakePulse(frame, lo, dur)
    local ag = frame:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(lo); a:SetDuration(dur)
    return ag
end

---------------------------------------------------------------- preview copy
-- root is the movable box (drag target, preview layers). Preview layers are
-- plain StatusBars we fill ourselves: full during /sham test and /sham unlock.
local root = CreateFrame("Frame", "FarseerAlertFrame", UIParent)
root:SetSize(ROOT_W, ROOT_H)
root:SetFrameStrata("HIGH")
root:SetClampedToScreen(true)
root:SetMovable(true)
root:Hide()

local previewEdge = CreateFrame("Frame", nil, UIParent)
previewEdge:SetAllPoints(UIParent)
previewEdge:Hide()

local preview = {} -- { bar, group }
for i, L in ipairs(LAYERS) do
    local box = L.fill and previewEdge or root
    local s = CreateFrame("StatusBar", nil, box)
    PlaceLayer(s, L, box)
    s:SetFrameLevel(box:GetFrameLevel() + i)
    StyleBar(s, L)
    s:SetMinMaxValues(MAX_STACKS - 1, MAX_STACKS)
    s:SetValue(0)
    preview[#preview + 1] = { bar = s, group = L.group }
end
local rootPulse = MakePulse(root, 0.55, 0.35)
local previewEdgePulse = MakePulse(previewEdge, 0.25, 0.5)

local unlockBox = root:CreateTexture(nil, "BACKGROUND")
unlockBox:SetAllPoints(root)
unlockBox:SetColorTexture(0.1, 0.6, 1, 0.25)
unlockBox:Hide()
local unlockLabel = root:CreateFontString(nil, "OVERLAY", "GameFontNormal")
unlockLabel:SetPoint("BOTTOM", root, "TOP", 0, 4)
unlockLabel:SetText("Farseer - drag me, then /sham lock")
unlockLabel:Hide()

---------------------------------------------------------------- engine-driven alert
-- engineBox follows root by anchor (not parenting) and is never hidden,
-- faded or re-shown once built: the game alone decides what is drawn.
local engineBox = CreateFrame("Frame", nil, UIParent)
engineBox:SetFrameStrata("HIGH")
engineBox:SetAllPoints(root)
local engineEdge = CreateFrame("Frame", nil, UIParent)
engineEdge:SetAllPoints(UIParent)

local engineLayers = 0   -- layers successfully built
local engineUnavailable  -- the client has no AuraContainer
local engineBuilt

-- One engine-driven layer: its own parent frame, host and container, laid
-- out like the diagnostic probes that lit up in combat.
local function BuildEngineLayer(L, key, box)
    local parent = CreateFrame("Frame", nil, box)
    PlaceLayer(parent, L, box)
    local host = CreateFrame("Frame", nil, parent)
    host:SetAllPoints(parent)
    host:SetFrameLevel(parent:GetFrameLevel() + 5)
    local container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
    container:SetUnit("player")
    local slot = container:AddAuraSlot(key, "HELPFUL", {
        candidateFilters = { includeSpellIDs = NATIVE_IDS },
        initializeFrame = function(frame)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
            frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
            frame:SetFrameLevel(host:GetFrameLevel() + 1)
            pcall(frame.SetMouseClickEnabled, frame, false)
            pcall(frame.EnableMouseMotion, frame, false)
            local s = CreateFrame("StatusBar", nil, frame)
            s:SetAllPoints(frame)
            s:SetFrameLevel(frame:GetFrameLevel() + 1)
            StyleBar(s, L)
            frame:SetApplicationBar(s, { minApplications = MAX_STACKS - 1, maxApplications = MAX_STACKS })
        end,
    })
    if not slot then error("aura slot unavailable") end
end

-- Built once per session, out of combat. Disabled parts are simply not
-- built, which is why toggling a part needs a /reload.
local function BuildEngine()
    if engineBuilt or engineUnavailable or InCombatLockdown() then return end
    engineBuilt = true
    local attempted = 0
    for i, L in ipairs(LAYERS) do
        if db[L.group] then
            attempted = attempted + 1
            local ok, err = pcall(BuildEngineLayer, L, "fsmw" .. i, L.fill and engineEdge or engineBox)
            if ok then
                engineLayers = engineLayers + 1
            else
                Log("layer " .. i .. " failed: " .. tostring(err))
            end
        end
    end
    if attempted > 0 and engineLayers == 0 then engineUnavailable = true end
    -- pulse is started once and never stopped (see the rules at the top)
    if db.pulse then
        MakePulse(engineBox, 0.55, 0.35):Play()
        MakePulse(engineEdge, 0.25, 0.5):Play()
    end
    Log(("engine: %d layers built%s"):format(engineLayers, engineUnavailable and " (unavailable)" or ""))
    if engineUnavailable then
        Print("|cffff5555this client cannot draw the alert in combat|r - only /sham test works")
    end
end

---------------------------------------------------------------- diagnostic probes
-- /sham probe: numbered squares that answer, in game and in combat, what the
-- aura engine can tell us for the cleanse and purge modules. A square lights
-- (colored, with the aura's own icon) when the engine shows its slot, i.e.
-- when the unit has a matching aura. Built only on demand, gone on /reload.
--   1-5  you:      Poison/Disease by dispel type, the RAID_PLAYER_DISPELLABLE
--                  and RAID filters, any debuff (control), Curse (must stay dark)
--   6-7  party1:   Poison/Disease, RAID_PLAYER_DISPELLABLE
--   8-10 target:   Magic buff, any buff (control), Magic buff switched off by
--                  us whenever the target is not an enemy
-- #1 also tries the dispel-type border and an engine-played pulse.
local CLEANSE_TYPES = { Poison = true, Disease = true }
local PROBES = {
    { label = "1 me P/D", unit = "player", filter = "HARMFUL", types = CLEANSE_TYPES, extras = true },
    { label = "2 me RPD", unit = "player", filter = "HARMFUL|RAID_PLAYER_DISPELLABLE" },
    { label = "3 me RAID", unit = "player", filter = "HARMFUL|RAID" },
    { label = "4 me any", unit = "player", filter = "HARMFUL" },
    { label = "5 me Curse", unit = "player", filter = "HARMFUL", types = { Curse = true } },
    { label = "6 p1 P/D", unit = "party1", filter = "HARMFUL", types = CLEANSE_TYPES },
    { label = "7 p1 RPD", unit = "party1", filter = "HARMFUL|RAID_PLAYER_DISPELLABLE" },
    { label = "8 tgt Mag", unit = "target", filter = "HELPFUL", types = { Magic = true }, purge = true },
    { label = "9 tgt buff", unit = "target", filter = "HELPFUL", purge = true },
    { label = "10 foe Mag", unit = "target", filter = "HELPFUL", types = { Magic = true }, purge = true, enemyOnly = true },
}
local probeRow
local PROBE_SQ, PROBE_GAP = 40, 26
local enemyOnlyProbes = {} -- { container, key } switched on target change

local function ProbeExtras(frame, P)
    local border = frame:CreateTexture(nil, "OVERLAY")
    border:SetPoint("TOPLEFT", frame, "TOPLEFT", -6, 6)
    border:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 6, -6)
    local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    local ok, err = pcall(frame.AddDispelTypeTexture, frame, border,
        { style = styles and styles.Border, showWhenHarmful = true })
    if not ok then Log("probe " .. P.label .. " border: " .. tostring(err)) end
    local ag = MakePulse(frame, 0.4, 0.8)
    ok, err = pcall(frame.AddAuraShownAnimation, frame, ag)
    if not ok then Log("probe " .. P.label .. " pulse: " .. tostring(err)) end
end

local function BuildProbe(n, P, x)
    local parent = CreateFrame("Frame", nil, probeRow)
    parent:SetPoint("TOPLEFT", probeRow, "TOPLEFT", x, 0)
    parent:SetSize(PROBE_SQ, PROBE_SQ)
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(parent)
    bg:SetColorTexture(0.1, 0.1, 0.1, 0.7)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOP", parent, "BOTTOM", 0, -2)
    label:SetText(P.label)
    local host = CreateFrame("Frame", nil, parent)
    host:SetAllPoints(parent)
    host:SetFrameLevel(parent:GetFrameLevel() + 5)
    local container = CreateFrame("AuraContainer", nil, host, "CustomAuraContainerTemplate")
    container:SetUnit(P.unit)
    local key = "fsprobe" .. n
    local slot = container:AddAuraSlot(key, P.filter, {
        candidateFilters = P.types and { includeDispelTypes = P.types } or nil,
        initializeFrame = function(frame)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -2)
            frame:SetPoint("BOTTOMRIGHT", host, "TOPLEFT", PROBE_SQ - 2, -(PROBE_SQ - 2))
            frame:SetFrameLevel(host:GetFrameLevel() + 1)
            pcall(frame.SetMouseClickEnabled, frame, false)
            pcall(frame.EnableMouseMotion, frame, false)
            -- our own fill: visible exactly when the engine shows the slot
            local fill = frame:CreateTexture(nil, "BACKGROUND")
            fill:SetAllPoints(frame)
            if P.purge then fill:SetColorTexture(0.7, 0.3, 1, 1) else fill:SetColorTexture(0.3, 1, 0.3, 1) end
            local icon = frame:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
            icon:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
            local ok, err = pcall(frame.SetIcon, frame, icon)
            if not ok then Log("probe " .. P.label .. " icon: " .. tostring(err)) end
            if P.extras then ProbeExtras(frame, P) end
        end,
    })
    if not slot then error("slot unavailable") end
    if P.enemyOnly then enemyOnlyProbes[#enemyOnlyProbes + 1] = { container = container, key = key } end
end

-- Probe 10: does switching a slot off/on work, also in combat?
local function UpdateEnemyOnlyProbes()
    if #enemyOnlyProbes == 0 then return end
    local ok, foe = pcall(UnitCanAttack, "player", "target")
    local enabled = ok and not IsSecret(foe) and foe and true or false
    for _, p in ipairs(enemyOnlyProbes) do
        local ok2, err = pcall(p.container.SetAuraSlotEnabled, p.container, p.key, enabled)
        Log(("probe 10 %s (combat %s): %s"):format(enabled and "on" or "off",
            tostring(InCombatLockdown()), ok2 and "ok" or tostring(err)))
    end
end

local function BuildProbes()
    probeRow = CreateFrame("Frame", nil, UIParent)
    probeRow:SetSize(#PROBES * (PROBE_SQ + PROBE_GAP), PROBE_SQ + 20)
    probeRow:SetPoint("CENTER", UIParent, "CENTER", 0, -60)
    local built = 0
    for n, P in ipairs(PROBES) do
        local ok, err = pcall(BuildProbe, n, P, (n - 1) * (PROBE_SQ + PROBE_GAP))
        if ok then built = built + 1 else Log("probe " .. P.label .. " failed: " .. tostring(err)) end
    end
    UpdateEnemyOnlyProbes()
    Log(("probes: %d of %d built"):format(built, #PROBES))
    return built
end

---------------------------------------------------------------- update
local isShaman = select(2, UnitClass("player")) == "SHAMAN"

-- Only the preview copy is ever touched at runtime.
local function Update()
    if not db then return end
    if testing and InCombatLockdown() then testing = false end
    local value = 0
    if testing or unlocked then
        value = MAX_STACKS
    elseif engineUnavailable and not InCombatLockdown() then
        -- no engine on this client: at least show it out of combat
        local ok, res = pcall(ReadStacks)
        value = ok and res or 0
    end
    for _, p in ipairs(preview) do
        p.bar:SetShown(db[p.group] and true or false)
        p.bar:SetValue(value)
    end
end

local function ApplyLayout()
    local p = db.point
    root:ClearAllPoints()
    root:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    root:SetScale(db.scale)
    engineBox:SetScale(db.scale)
    root:EnableMouse(unlocked)
    unlockBox:SetShown(unlocked)
    unlockLabel:SetShown(unlocked)
    if db.pulse and not unlocked then
        rootPulse:Play(); previewEdgePulse:Play()
    else
        rootPulse:Stop(); previewEdgePulse:Stop()
    end
    Update()
end

root:RegisterForDrag("LeftButton")
root:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
root:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint(1)
    db.point = { p, rp, math.floor(x + 0.5), math.floor(y + 0.5) }
end)

---------------------------------------------------------------- slash commands
local function TogglePart(key, label)
    db[key] = not db[key]
    Print(label .. (db[key] and " |cff55ff55on|r" or " |cffff5555off|r")
        .. " - type |cffffff00/reload|r to apply it to the in-combat alert")
    ApplyLayout()
end

SLASH_FARSEER1 = "/sham"
SLASH_FARSEER2 = "/farseer"
SLASH_FARSEER3 = "/mwa"
SlashCmdList.FARSEER = function(msg)
    local cmd, arg = strsplit(" ", strtrim(msg or ""):lower(), 2)
    if not db then Print("only active on Shamans"); return end
    if cmd == "unlock" or cmd == "move" then
        if InCombatLockdown() then Print("not in combat"); return end
        unlocked = true; ApplyLayout()
        Print("unlocked: drag the alert, then |cffffff00/sham lock|r")
    elseif cmd == "lock" then
        unlocked = false; ApplyLayout(); Print("locked")
    elseif cmd == "test" then
        if InCombatLockdown() then Print("not in combat"); return end
        testing = not testing; Update()
        Print(testing and "preview on (|cffffff00/sham test|r again to hide)" or "preview off")
    elseif cmd == "scale" then
        if InCombatLockdown() then Print("not in combat"); return end
        local n = tonumber(arg)
        if not n or n < 0.4 or n > 3 then Print("usage: /sham scale 0.4-3"); return end
        db.scale = n; ApplyLayout(); Print("scale " .. n)
    elseif cmd == "icon" then TogglePart("icon", "icon")
    elseif cmd == "text" then TogglePart("text", "text")
    elseif cmd == "edge" then TogglePart("edge", "screen-edge glow")
    elseif cmd == "pulse" then TogglePart("pulse", "pulse")
    elseif cmd == "probe" then
        if InCombatLockdown() then Print("not in combat"); return end
        if not probeRow then
            Print(("probes: %d of %d built (gone on /reload)"):format(BuildProbes(), #PROBES))
        else
            Print("probes are already up; /reload removes them")
        end
    elseif cmd == "reset" then
        if InCombatLockdown() then Print("not in combat"); return end
        FarseerDB = CopyTable(DEFAULTS); db = FarseerDB
        unlocked, testing = false, false
        ApplyLayout(); Print("settings reset - |cffffff00/reload|r to rebuild the in-combat alert")
    elseif cmd == "status" then
        Print("in-combat alert: " .. (engineUnavailable and "|cffff5555unavailable on this client|r"
            or engineBuilt and ("|cff55ff55ready|r (" .. engineLayers .. " layers)")
            or "|cffffff00pending (builds out of combat)|r"))
        local ok, s = pcall(ReadStacks)
        Print("stacks now: " .. (not ok and "unreadable (normal in combat)" or IsSecret(s) and "<secret>" or tostring(s)))
    else
        Print("commands:")
        print("  /sham test - show/hide a preview")
        print("  /sham unlock | lock - move the alert")
        print("  /sham scale 0.4-3 - size")
        print("  /sham icon | text | edge | pulse - toggle parts (then /reload)")
        print("  /sham status - state   /sham probe - engine test squares   /sham reset")
    end
end

---------------------------------------------------------------- events
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        if not isShaman then return end -- nothing to do on other classes
        -- one-time move of the settings of the addon's old name
        if FarseerDB == nil and type(MaelstromAlertDB) == "table" then
            FarseerDB = MaelstromAlertDB
        end
        MaelstromAlertDB = nil
        FarseerDB = FarseerDB or {}
        db = FarseerDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = type(v) == "table" and CopyTable(v) or v end
        end
        db.engineAlways = nil -- leftovers from diagnostic builds
        db.log = {}
        root:Show(); previewEdge:Show()
        ApplyLayout()
        BuildEngine()
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterUnitEvent("UNIT_AURA", "player")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        Print("loaded - |cffffff00/sham test|r to preview, |cffffff00/sham|r for options")
    elseif event == "PLAYER_TARGET_CHANGED" then
        UpdateEnemyOnlyProbes()
    elseif event == "PLAYER_REGEN_ENABLED" then
        BuildEngine() -- in case we logged in mid-fight
        Update()
    else
        Update()
    end
end)
