-- Maelstrom Weapon: a big center-screen "LIGHTNING BOLT!" alert at 5 stacks,
-- plus a pulsing glow on the screen edges.
--
-- Every visual piece of the alert is an engine-driven StatusBar with min 4 /
-- max 5: empty up to 4 stacks, full (= visible) at 5 (see the rules in Core.lua).

local ADDON, ns = ...
local MEDIA = ns.MEDIA
local MAX_STACKS = 5

-- Maelstrom Weapon aura IDs (Forever / Classic+ first; the others are
-- harmless on clients where they don't exist).
local NATIVE_IDS = { [408505] = true, [408498] = true, [53817] = true, [344179] = true }
local READ_IDS = { 408505, 408498, 53817, 344179 }
local LIGHTNING_BOLT = 403

local M = ns.RegisterModule({ name = "maelstrom", key = "maelstrom" })

local function IsSecret(v) return ns.IsSecret(v) end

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
    if L.tex == "ICON" then return ns.SpellIcon(LIGHTNING_BOLT, "Interface\\Icons\\Spell_Nature_Lightning") end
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

---------------------------------------------------------------- preview copy
-- root is the movable box (drag target, preview layers). Preview layers are
-- plain StatusBars we fill ourselves: full during /sham test and /sham unlock.
local root = ns.CreateAnchor("FarseerAlertFrame", "point", ROOT_W, ROOT_H, "Farseer - drag me, then /sham lock")
M.root = root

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
local rootPulse = ns.MakePulse(root, 0.55, 0.35)
local previewEdgePulse = ns.MakePulse(previewEdge, 0.25, 0.5)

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
    ns.BuildAuraSlot({
        box = box,
        place = function(parent) PlaceLayer(parent, L, box) end,
        unit = "player",
        key = key,
        filter = "HELPFUL",
        candidateFilters = { includeSpellIDs = NATIVE_IDS },
        init = function(frame)
            local s = CreateFrame("StatusBar", nil, frame)
            s:SetAllPoints(frame)
            s:SetFrameLevel(frame:GetFrameLevel() + 1)
            StyleBar(s, L)
            frame:SetApplicationBar(s, { minApplications = MAX_STACKS - 1, maxApplications = MAX_STACKS })
        end,
    })
end

-- Built once per session, out of combat. Disabled parts are simply not
-- built, which is why toggling a part needs a /reload.
function M.Build()
    local db = ns.db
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
                ns.Log("layer " .. i .. " failed: " .. tostring(err))
            end
        end
    end
    if attempted > 0 and engineLayers == 0 then engineUnavailable = true end
    -- pulse is started once and never stopped (see the rules in Core.lua)
    if db.pulse then
        ns.MakePulse(engineBox, 0.55, 0.35):Play()
        ns.MakePulse(engineEdge, 0.25, 0.5):Play()
    end
    ns.Log(("engine: %d layers built%s"):format(engineLayers, engineUnavailable and " (unavailable)" or ""))
    if engineUnavailable then
        ns.Print("|cffff5555this client cannot draw the alert in combat|r - only /sham test works")
    end
end

---------------------------------------------------------------- update
-- Only the preview copy is ever touched at runtime.
local function Update()
    local db = ns.db
    local on = db.maelstrom
    local value = 0
    if on and (ns.testing or ns.unlocked) then
        value = MAX_STACKS
    elseif on and engineUnavailable and not InCombatLockdown() then
        -- no engine on this client: at least show it out of combat
        local ok, res = pcall(ReadStacks)
        value = ok and res or 0
    end
    for _, p in ipairs(preview) do
        p.bar:SetShown(on and db[p.group] and true or false)
        p.bar:SetValue(value)
    end
end

function M.Refresh()
    local db = ns.db
    root:ApplyLayout(db.maelstrom)
    previewEdge:SetShown(db.maelstrom and true or false)
    if not InCombatLockdown() then
        root:SetScale(db.scale)
        engineBox:SetScale(db.scale)
    end
    if db.pulse and not ns.unlocked then
        rootPulse:Play(); previewEdgePulse:Play()
    else
        rootPulse:Stop(); previewEdgePulse:Stop()
    end
    Update()
end

function M.Status()
    local s = "Maelstrom alert: " .. (not ns.builtSettings.maelstrom and "|cff888888off|r"
        or engineUnavailable and "|cffff5555unavailable on this client|r"
        or engineBuilt and ("|cff55ff55ready|r (" .. engineLayers .. " layers)")
        or "|cffffff00pending (builds out of combat)|r")
    local ok, n = pcall(ReadStacks)
    return s .. ", stacks now: " .. (not ok and "unreadable (normal in combat)" or IsSecret(n) and "<secret>" or tostring(n))
end

---------------------------------------------------------------- slash commands
local function TogglePart(key, label)
    ns.db[key] = not ns.db[key]
    ns.ReloadHint(label .. (ns.db[key] and " |cff55ff55on|r" or " |cffff5555off|r"))
    ns.Refresh()
end

ns.commands.icon = function() TogglePart("icon", "icon") end
ns.commands.text = function() TogglePart("text", "text") end
ns.commands.edge = function() TogglePart("edge", "screen-edge glow") end
ns.commands.pulse = function() TogglePart("pulse", "pulse") end
ns.commands.scale = function(arg)
    if InCombatLockdown() then ns.Print("not in combat"); return end
    local n = tonumber(arg)
    if not n or n < 0.4 or n > 3 then ns.Print("usage: /sham scale 0.4-3"); return end
    ns.db.scale = n; ns.Refresh(); ns.Print("scale " .. n)
end
