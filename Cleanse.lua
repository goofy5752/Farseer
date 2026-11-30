-- Cleanse indicators: Poison / Disease on you (calm icon under the alert) and
-- on your party members (glowing border on their unit frame + debuff icon).
-- Both are engine-driven slots (see Core.lua): the game shows them while the
-- unit has a matching debuff, fills in its icon and colors the border by its
-- dispel type, in and out of combat.

local ADDON, ns = ...

local CALM_LO, CALM_DUR = 0.5, 1.4 -- soft, slow pulse (the 5/5 alert: 0.55 / 0.35)

---------------------------------------------------------------- you
local SELF_ICON = 44
local S = ns.RegisterModule({ name = "cleanseSelf", key = "cleanseSelf" })
local selfAnchor = ns.CreateAnchor("FarseerCleanseAnchor", "cleanseSelfPoint", 150, 84, "Cleanse (you)", "cleanseSelfScale")
S.anchor = selfAnchor

-- icon at the top centre, label under it; used by the engine slot and the preview
local function LayoutSelf(owner, frame)
    local icon = ns.CreateIcon(owner, SELF_ICON, "ARTWORK")
    icon:SetPoint("TOP", frame, "TOP", 0, -(ns.GLOW_PAD - 2))
    local glow = ns.CreateGlow(owner, icon, "BORDER")
    local label = owner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetFont("Fonts\\FRIZQT__.TTF", 13, "OUTLINE")
    label:SetPoint("TOP", icon, "BOTTOM", 0, -(ns.GLOW_PAD - 2))
    label:SetShadowOffset(1, -1)
    return icon, glow, label
end

local function SelfTypes()
    local t, any = {}, false
    if ns.db.cleansePoison then t.Poison = true; any = true end
    if ns.db.cleanseDisease then t.Disease = true; any = true end
    return t, any
end

local selfBuilt, selfStatus
function S.Build()
    if selfBuilt or InCombatLockdown() then return end
    selfBuilt = true
    local types, any = SelfTypes()
    local filter, candidates = ns.CleanseFilter(types)
    if not any and candidates then
        selfStatus = "nothing to watch (poison and disease both off)"
        ns.Log("cleanse you: " .. selfStatus); return
    end
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("HIGH")
    box:SetAllPoints(selfAnchor)
    box:SetScale(selfAnchor:Scale())
    S.box = box
    local ok, err = pcall(ns.BuildAuraSlot, {
        box = box, unit = "player", key = "fscleanse0", filter = filter, candidateFilters = candidates,
        init = function(frame)
            local icon, glow, label = LayoutSelf(frame, frame)
            ns.EngineIcon(frame, icon, ns.ICON.poison, "cleanse you")
            ns.EngineDispelColor(frame, glow, ns.COLOR.Poison, "cleanse you")
            ns.EngineDispelText(frame, label, ns.CLEANSE_TEXT.None, "cleanse you")
        end,
    })
    -- started once, never stopped (see the rules in Core.lua)
    ns.MakePulse(box, CALM_LO, CALM_DUR):Play()
    selfStatus = ok and ("|cff55ff55ready|r (" .. filter .. ")") or "|cffff5555failed|r"
    ns.Log("cleanse you: " .. (ok and ("built, filter " .. filter) or ("failed: " .. tostring(err))))
end

-- preview copy (/sham test, /sham unlock)
local selfPreview = CreateFrame("Frame", nil, selfAnchor)
selfPreview:SetAllPoints(selfAnchor)
selfPreview:Hide()
do
    local icon, glow, label = LayoutSelf(selfPreview, selfPreview)
    S.previewIcon, S.previewGlow, S.previewLabel = icon, glow, label
end
local selfPreviewPulse = ns.MakePulse(selfPreview, CALM_LO, CALM_DUR)
S.preview = selfPreview

function S.Refresh()
    local db = ns.db
    local on = db.cleanseSelf and true or false
    selfAnchor:ApplyLayout(on)
    ns.SetScaleOOC(S.box, selfAnchor:Scale())
    ns.SetScaleOOC(selfPreview, selfAnchor:Scale())
    local show = on and (ns.testing or ns.unlocked) and true or false
    -- sample: a poison if poison is watched, else a disease
    local kind = db.cleansePoison and "Poison" or "Disease"
    S.previewIcon:SetTexture(kind == "Poison" and ns.ICON.poison or ns.ICON.disease)
    local c = ns.COLOR[kind]
    S.previewGlow:SetVertexColor(c[1], c[2], c[3], 1)
    S.previewLabel:SetText(ns.CLEANSE_TEXT[kind])
    selfPreview:SetShown(show)
    if show then selfPreviewPulse:Play() else selfPreviewPulse:Stop() end
end

function S.Status()
    return "Cleanse (you): " .. (not ns.builtSettings.cleanseSelf and "|cff888888off|r"
        or selfStatus or "|cffffff00pending (builds out of combat)|r")
end

---------------------------------------------------------------- party
local PARTY_ICON = 28
local CELL, CELL_GAP = 36, 30
local P = ns.RegisterModule({ name = "cleanseParty", key = "cleanseParty" })
local PARTY_TYPES = { Poison = true, Disease = true }

-- Fallback when no party frame shows partyN: a small fixed row under the
-- "you" indicator, one cell per party slot.
local row = CreateFrame("Frame", nil, UIParent)
row:SetSize(4 * CELL + 3 * CELL_GAP, CELL)
row:SetPoint("TOP", selfAnchor, "BOTTOM", 0, -16)
local cells = {}
for i = 1, 4 do
    local c = CreateFrame("Frame", nil, row)
    c:SetSize(CELL, CELL)
    c:SetPoint("LEFT", row, "LEFT", (i - 1) * (CELL + CELL_GAP), 0)
    cells[i] = c
end

-- Where the debuff icon goes: right of the party frame, or inside the cell.
-- Plain frames, not ancestors of anything engine-driven: free to move.
local iconSpots = {}
for i = 1, 4 do
    iconSpots[i] = CreateFrame("Frame", nil, UIParent)
    iconSpots[i]:SetSize(PARTY_ICON, PARTY_ICON)
end

-- Frames that may show partyN, most specific first. Classic-style names as
-- a fallback for older UIs; all lookups defensive.
local function Candidates(i)
    local list = {}
    local pf = rawget(_G, "PartyFrame")
    if type(pf) == "table" then
        local f = pf["MemberFrame" .. i]
        if type(f) == "table" then list[#list + 1] = { f, "PartyFrame.MemberFrame" .. i } end
    end
    local f = rawget(_G, "PartyMemberFrame" .. i)
    if type(f) == "table" then list[#list + 1] = { f, "PartyMemberFrame" .. i } end
    for n = 1, 5 do -- compact (raid-style) party frames are sorted: check them all
        f = rawget(_G, "CompactPartyFrameMember" .. n)
        if type(f) == "table" then list[#list + 1] = { f, "CompactPartyFrameMember" .. n, sorted = true } end
    end
    return list
end

local function FrameUnit(f)
    local u = f.unit
    if type(u) ~= "string" and f.GetAttribute then
        local ok, a = pcall(f.GetAttribute, f, "unit"); if ok then u = a end
    end
    return type(u) == "string" and u or nil
end

local function IsVisible(f)
    local ok, v = pcall(f.IsVisible, f)
    return ok and v == true
end

-- The frame showing partyN: a visible one if any, else any frame for that unit.
local function FindPartyFrame(i)
    local unit, hidden = "party" .. i, nil
    for _, c in ipairs(Candidates(i)) do
        local f = c[1]
        local u = FrameUnit(f)
        if u == nil and not c.sorted then u = unit end -- fixed per index
        if u == unit then
            if IsVisible(f) then return f, c[2] end
            hidden = hidden or c
        end
    end
    if hidden then return hidden[1], hidden[2] end
end

local partyBoxes, partyPreviews, partyLabels, used = {}, {}, {}, {}
P.previews = partyPreviews
local attachedTarget, attachedBox = {}, {} -- what each slot is anchored to now
local partyBuilt, partyCount = false, 0

local function Target(i)
    local f, name = FindPartyFrame(i)
    if f then return f, name end
    return cells[i], "fallback row"
end

local function PlaceIconSpot(i, target, onFrame)
    local s = iconSpots[i]
    s:ClearAllPoints()
    if onFrame then
        s:SetPoint("LEFT", target, "RIGHT", 8, 0)
    else
        s:SetPoint("CENTER", target, "CENTER", 0, 0)
    end
end

-- Out of combat only: (re)attach every party slot and preview to its frame.
local function Reanchor()
    if InCombatLockdown() then return end
    local anyFallback = false
    for i = 1, 4 do
        local target, name = Target(i)
        local onFrame = target ~= cells[i]
        anyFallback = anyFallback or not onFrame
        -- re-anchor only when the target frame changed (keyed by box: the
        -- engine box may be built after the preview was first attached)
        local box = partyBoxes[i] or false
        if attachedTarget[i] ~= target or attachedBox[i] ~= box then
            attachedTarget[i], attachedBox[i] = target, box
            PlaceIconSpot(i, target, onFrame)
            if box then
                box:ClearAllPoints()
                box:SetAllPoints(target)
            end
            partyPreviews[i]:ClearAllPoints()
            partyPreviews[i]:SetAllPoints(target)
        end
        local ok, n = pcall(UnitName, "party" .. i)
        local label = (ok and type(n) == "string" and not ns.IsSecret(n)) and n or ("party" .. i)
        if partyLabels[i] then partyLabels[i]:SetText(onFrame and "" or label) end
        partyPreviews[i].label:SetText(onFrame and "" or label)
        if used[i] ~= name then
            used[i] = name
            ns.Log("party" .. i .. " cleanse -> " .. name)
        end
    end
    P.fallback = anyFallback
end
P.Reanchor = Reanchor

-- Size (out of combat): the slot boxes and previews are scaled, so the glow
-- edge and the debuff icon grow; the icon spot keeps the icon beside the frame.
local function ApplyPartyScale()
    if InCombatLockdown() then return end
    local s = tonumber(ns.db.cleansePartyScale) or 1
    for i = 1, 4 do
        ns.SetScaleOOC(partyBoxes[i], s)
        ns.SetScaleOOC(partyPreviews[i], s)
        iconSpots[i]:SetSize(PARTY_ICON * s, PARTY_ICON * s)
    end
end

local function BuildPartySlot(i)
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("MEDIUM")
    partyBoxes[i] = box
    local filter, candidates = ns.CleanseFilter(PARTY_TYPES)
    ns.BuildAuraSlot({
        box = box, unit = "party" .. i, key = "fscleanse" .. i, filter = filter, candidateFilters = candidates,
        init = function(frame)
            local what = "cleanse party" .. i
            local glow = ns.CreateGlow(frame, frame, "OVERLAY")
            ns.EngineDispelColor(frame, glow, ns.COLOR.Poison, what)
            local icon = ns.CreateIcon(frame, PARTY_ICON, "OVERLAY")
            icon:SetPoint("CENTER", iconSpots[i], "CENTER", 0, 0)
            ns.EngineIcon(frame, icon, ns.ICON.poison, what)
            local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetPoint("TOP", iconSpots[i], "BOTTOM", 0, -4)
            partyLabels[i] = label
        end,
    })
end

function P.Build()
    if partyBuilt or InCombatLockdown() then return end
    partyBuilt = true
    for i = 1, 4 do
        local ok, err = pcall(BuildPartySlot, i)
        if ok then partyCount = partyCount + 1 else ns.Log("cleanse party" .. i .. " failed: " .. tostring(err)) end
    end
    ApplyPartyScale()
    Reanchor()
    -- one pulse per slot box, started once and never stopped
    for i = 1, 4 do
        if partyBoxes[i] then ns.MakePulse(partyBoxes[i], CALM_LO, CALM_DUR):Play() end
    end
    ns.Log(("cleanse party: %d of 4 built, filter %s"):format(partyCount, (ns.CleanseFilter(PARTY_TYPES))))
end

-- preview copies: one per party slot, on the same frames / cells
for i = 1, 4 do
    local p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata("MEDIUM")
    p:Hide()
    local glow = ns.CreateGlow(p, p, "OVERLAY")
    local icon = ns.CreateIcon(p, PARTY_ICON, "OVERLAY")
    icon:SetPoint("CENTER", iconSpots[i], "CENTER", 0, 0)
    local label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", iconSpots[i], "BOTTOM", 0, -4)
    -- sample: alternate poison / disease
    local kind = (i % 2 == 1) and "Poison" or "Disease"
    local c = ns.COLOR[kind]
    glow:SetVertexColor(c[1], c[2], c[3], 1)
    icon:SetTexture(kind == "Poison" and ns.ICON.poison or ns.ICON.disease)
    p.label = label
    p.pulse = ns.MakePulse(p, CALM_LO, CALM_DUR)
    partyPreviews[i] = p
end

function P.Refresh()
    local on = ns.db.cleanseParty and true or false
    ApplyPartyScale()
    Reanchor()
    local show = on and (ns.testing or ns.unlocked) and true or false
    for i = 1, 4 do
        local p = partyPreviews[i]
        p:SetShown(show)
        if show then p.pulse:Play() else p.pulse:Stop() end
    end
end

function P.Status()
    if not ns.builtSettings.cleanseParty then return "Cleanse (party): |cff888888off|r" end
    if not partyBuilt then return "Cleanse (party): |cffffff00pending (builds out of combat)|r" end
    local where = {}
    for i = 1, 4 do where[i] = "party" .. i .. "=" .. tostring(used[i]) end
    return ("Cleanse (party): %d of 4 ready - %s"):format(partyCount, table.concat(where, ", "))
end

local function RosterChanged()
    if InCombatLockdown() then return end -- re-anchored on PLAYER_REGEN_ENABLED
    ns.Defer(Reanchor)
end

P.events = {
    GROUP_ROSTER_UPDATE = RosterChanged,
    PLAYER_REGEN_ENABLED = RosterChanged,
}
