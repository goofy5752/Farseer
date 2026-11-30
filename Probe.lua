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

local ADDON, ns = ...

local M = ns.RegisterModule({ name = "probe" })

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
    if not ok then ns.Log("probe " .. P.label .. " border: " .. tostring(err)) end
    local ag = ns.MakePulse(frame, 0.4, 0.8)
    ok, err = pcall(frame.AddAuraShownAnimation, frame, ag)
    if not ok then ns.Log("probe " .. P.label .. " pulse: " .. tostring(err)) end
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
            if not ok then ns.Log("probe " .. P.label .. " icon: " .. tostring(err)) end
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
    local enabled = ok and not ns.IsSecret(foe) and foe and true or false
    for _, p in ipairs(enemyOnlyProbes) do
        local ok2, err = pcall(p.container.SetAuraSlotEnabled, p.container, p.key, enabled)
        ns.Log(("probe 10 %s (combat %s): %s"):format(enabled and "on" or "off",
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
        if ok then built = built + 1 else ns.Log("probe " .. P.label .. " failed: " .. tostring(err)) end
    end
    UpdateEnemyOnlyProbes()
    ns.Log(("probes: %d of %d built"):format(built, #PROBES))
    return built
end

ns.commands.probe = function()
    if InCombatLockdown() then ns.Print("not in combat"); return end
    if not probeRow then
        ns.Print(("probes: %d of %d built (gone on /reload)"):format(BuildProbes(), #PROBES))
    else
        ns.Print("probes are already up; /reload removes them")
    end
end

M.events = { PLAYER_TARGET_CHANGED = UpdateEnemyOnlyProbes }
