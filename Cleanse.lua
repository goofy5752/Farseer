-- Cleanse indicators: Poison / Disease on you (calm icon under the alert) and
-- on your party members (glowing border on their unit frame + debuff icon).
-- Both are engine-driven slots (see Core.lua): the game shows them while the
-- unit has a matching debuff, fills in its icon and colors the border by its
-- dispel type, in and out of combat.

local ADDON, ns = ...

local CALM_LO, CALM_DUR = 0.5, 1.4 -- soft, slow pulse (the 5/5 alert: 0.55 / 0.35)

---------------------------------------------------------------- you
-- One slot per dispel type, so a Poison and a Disease at the same time show
-- side by side (one slot would only show one of them). Each slot has a fixed
-- place: with both types watched, poison sits left and disease right of the
-- centre; with one type, it sits in the centre. With the rpd / raid filters
-- (no type split possible) there is a single slot whose color and label the
-- engine sets from the debuff's dispel type.
local SELF_ICON = 44
local SELF_SPREAD = 62 -- half the distance between the two side-by-side slots
local SELF_TYPES = { { kind = "Poison", key = "fscleanse0p" }, { kind = "Disease", key = "fscleanse0d" } }
local S = ns.RegisterModule({ name = "cleanseSelf", key = "cleanseSelf" })
local selfAnchor = ns.CreateAnchor("FarseerCleanseAnchor", "cleanseSelfPoint", 260, 84, "Cleanse (you)", "cleanseSelfScale")
S.anchor = selfAnchor
S.boxes = {}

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

-- Fixed look for a known type (the slot only ever shows that type).
local function PaintKind(icon, glow, label, kind)
    icon:SetTexture(kind == "Poison" and ns.ICON.poison or ns.ICON.disease)
    local c = ns.COLOR[kind]
    glow:SetVertexColor(c[1], c[2], c[3], 1)
    label:SetText(ns.CLEANSE_TEXT[kind])
end

-- The watched types, in display order.
local function WatchedKinds()
    local list = {}
    for _, t in ipairs(SELF_TYPES) do
        if ns.db["cleanse" .. t.kind] then list[#list + 1] = t end
    end
    return list
end

-- x offset of slot n of count (left to right around the centre)
local function SelfOffset(n, count)
    return (n - (count + 1) / 2) * 2 * SELF_SPREAD
end

local function SelfBox(dx)
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("HIGH")
    box:SetPoint("TOPLEFT", selfAnchor, "TOPLEFT", dx, 0)
    box:SetPoint("BOTTOMRIGHT", selfAnchor, "BOTTOMRIGHT", dx, 0)
    box:SetScale(selfAnchor:Scale())
    S.boxes[#S.boxes + 1] = box
    return box
end

local selfBuilt, selfStatus
function S.Build()
    if selfBuilt or InCombatLockdown() then return end
    selfBuilt = true
    local kinds = WatchedKinds()
    local typed = ns.db.cleanseFilter ~= "rpd" and ns.db.cleanseFilter ~= "raid"
    if #kinds == 0 and typed then
        selfStatus = "nothing to watch (poison and disease both off)"
        ns.Log("cleanse you: " .. selfStatus); return
    end
    local built, filter = 0, nil
    if typed then
        for n, t in ipairs(kinds) do
            local box = SelfBox(SelfOffset(n, #kinds))
            local f, candidates = ns.CleanseFilter({ [t.kind] = true })
            filter = f
            local ok, err = pcall(ns.BuildAuraSlot, {
                box = box, unit = "player", key = t.key, filter = f, candidateFilters = candidates,
                init = function(frame)
                    local icon, glow, label = LayoutSelf(frame, frame)
                    PaintKind(icon, glow, label, t.kind)
                    ns.EngineIcon(frame, icon, t.kind == "Poison" and ns.ICON.poison or ns.ICON.disease, "cleanse you " .. t.kind)
                end,
            })
            if ok then built = built + 1 else ns.Log("cleanse you " .. t.kind .. " failed: " .. tostring(err)) end
            -- started once, never stopped (see the rules in Core.lua)
            ns.MakePulse(box, CALM_LO, CALM_DUR):Play()
        end
    else
        local box = SelfBox(0)
        filter = ns.CleanseFilter({})
        local ok, err = pcall(ns.BuildAuraSlot, {
            box = box, unit = "player", key = "fscleanse0", filter = filter,
            init = function(frame)
                local icon, glow, label = LayoutSelf(frame, frame)
                ns.EngineIcon(frame, icon, ns.ICON.poison, "cleanse you")
                ns.EngineDispelColor(frame, glow, ns.COLOR.Poison, "cleanse you")
                ns.EngineDispelText(frame, label, ns.CLEANSE_TEXT.None, "cleanse you")
            end,
        })
        if ok then built = 1 else ns.Log("cleanse you failed: " .. tostring(err)) end
        ns.MakePulse(box, CALM_LO, CALM_DUR):Play()
    end
    local want = typed and #kinds or 1
    selfStatus = built == want and ("|cff55ff55ready|r (" .. filter .. ")") or "|cffff5555failed|r"
    ns.Log(("cleanse you: %d of %d built, filter %s"):format(built, want, filter))
end

-- preview copies (/sham test, /sham unlock): both types side by side when
-- both are watched, exactly where the engine slots sit
local selfPreviews = {}
for n = 1, 2 do
    local p = CreateFrame("Frame", nil, selfAnchor)
    p:Hide()
    p.icon, p.glow, p.label = LayoutSelf(p, p)
    p.pulse = ns.MakePulse(p, CALM_LO, CALM_DUR)
    selfPreviews[n] = p
end
S.previews = selfPreviews

function S.Refresh()
    local db = ns.db
    local on = db.cleanseSelf and true or false
    local s = selfAnchor:Scale()
    selfAnchor:ApplyLayout(on)
    for _, box in ipairs(S.boxes) do ns.SetScaleOOC(box, s) end
    local show = on and (ns.testing or ns.unlocked) and true or false
    local kinds = WatchedKinds()
    if #kinds == 0 then kinds = { SELF_TYPES[1] } end -- unlock: still show where it goes
    for n, p in ipairs(selfPreviews) do
        local t = kinds[n]
        local visible = show and t ~= nil
        if t then
            local dx = SelfOffset(n, #kinds)
            ns.SetScaleOOC(p, s)
            p:ClearAllPoints()
            p:SetPoint("TOPLEFT", selfAnchor, "TOPLEFT", dx, 0)
            p:SetPoint("BOTTOMRIGHT", selfAnchor, "BOTTOMRIGHT", dx, 0)
            PaintKind(p.icon, p.glow, p.label, t.kind)
        end
        p:SetShown(visible)
        if visible then p.pulse:Play() else p.pulse:Stop() end
    end
end

function S.Status()
    return "Cleanse (you): " .. (not ns.builtSettings.cleanseSelf and "|cff888888off|r"
        or selfStatus or "|cffffff00pending (builds out of combat)|r")
end

---------------------------------------------------------------- party
local PARTY_ICON = 28
local CELL, CELL_GAP = 36, 40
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

-- Where the debuff icons go: two spots per member (poison first, disease
-- second), right of the party frame, or centred in the fallback cell.
-- Plain frames, not ancestors of anything engine-driven: free to move.
-- The engine icons and the preview icons have their own spots, so the engine
-- ones can be parked off screen while the previews stay.
local ICON_GAP = 6
local iconSpots, previewSpots = {}, {}
local function NewSpots()
    local a, b = CreateFrame("Frame", nil, UIParent), CreateFrame("Frame", nil, UIParent)
    a:SetSize(PARTY_ICON, PARTY_ICON); b:SetSize(PARTY_ICON, PARTY_ICON)
    b:SetPoint("LEFT", a, "RIGHT", ICON_GAP, 0)
    return { a, b }
end
for i = 1, 4 do iconSpots[i], previewSpots[i] = NewSpots(), NewSpots() end

-- Off screen: where an empty party slot's engine boxes and icons wait. The
-- engine keeps showing the last debuff of a member who left (no aura update
-- comes for a unit that no longer exists), so out of combat their frames go here.
local park = CreateFrame("Frame", nil, UIParent)
park:SetSize(120, 40)
park:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -4000, 4000)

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

-- One slot per dispel type and member, so a poison and a disease at once both
-- show: the poison glow is the outer ring, the disease glow an inner ring,
-- and the two icons sit side by side. With the rpd / raid filters there is a
-- single slot per member, colored by the engine.
local PARTY_KINDS = {
    { kind = "Poison", suffix = "p", spot = 1, pad = 0 },
    { kind = "Disease", suffix = "d", spot = 2, pad = 5 },
}

local partyBoxes, partyPreviews, partyLabels, used = {}, {}, {}, {}
local partySlots = {} -- [i] = { { container =, key = }, ... }
P.previews = partyPreviews
local attachedTarget, attachedBox, attachedPreview = {}, {}, {} -- what each member is anchored to now
local present = {} -- [i] = is someone in party slot i (as last applied)
local partyBuilt, partyCount = false, 0

local function Target(i)
    local f, name = FindPartyFrame(i)
    if f then return f, name end
    return cells[i], "fallback row"
end

-- Is anyone in party slot i? Unreadable counts as yes (slots stay on).
local function Present(i)
    local ok, exists = pcall(UnitExists, "party" .. i)
    if not ok or ns.IsSecret(exists) then return true end
    return exists and true or false
end

local function PlaceIconSpot(spots, target, onFrame)
    local s = spots[1]
    s:ClearAllPoints()
    if onFrame then
        s:SetPoint("LEFT", target, "RIGHT", 8, 0)
    else
        s:SetPoint("RIGHT", target, "CENTER", -ICON_GAP / 2, 0)
    end
end

-- Any time, in combat too: switch member i's slots off while nobody is in
-- that party slot (so a debuff of someone who left cannot linger) and back on
-- when someone joins. Out of combat the unit is also set again, so the engine
-- rescans whoever is partyN now.
local function SyncSlots()
    local combat = InCombatLockdown()
    for i = 1, 4 do
        local unit, now = "party" .. i, Present(i)
        for _, s in ipairs(partySlots[i] or {}) do
            local c = s.container
            if not combat then
                local ok, err = pcall(c.SetUnit, c, unit)
                if not ok then ns.Log(unit .. " cleanse: SetUnit failed: " .. tostring(err)) end
            end
            if present[i] ~= now then
                local ok, err = pcall(c.SetAuraSlotEnabled, c, s.key, now)
                if not ok then ns.Log(unit .. " cleanse: SetAuraSlotEnabled failed: " .. tostring(err)) end
            end
        end
        if present[i] ~= now and partySlots[i] then
            ns.Log(unit .. " cleanse: " .. (now and "member here, slots on" or "nobody, slots off"))
        end
        present[i] = now
    end
end

-- Out of combat only: (re)attach every party slot and preview to its frame.
-- An empty party slot's engine boxes and icons are parked off screen; the
-- previews always stay on the frame.
local function Reanchor()
    if InCombatLockdown() then return end
    local anyFallback = false
    for i = 1, 4 do
        local target, name = Target(i)
        local onFrame = target ~= cells[i]
        anyFallback = anyFallback or not onFrame
        local here = Present(i)
        local boxTarget = here and target or park
        -- re-anchor only when the target frame changed (keyed by the boxes:
        -- the engine boxes may be built after the preview was first attached)
        local boxes = partyBoxes[i] or false
        if attachedTarget[i] ~= boxTarget or attachedBox[i] ~= boxes then
            attachedTarget[i], attachedBox[i] = boxTarget, boxes
            PlaceIconSpot(iconSpots[i], boxTarget, here and onFrame)
            for _, box in ipairs(boxes or {}) do
                box:ClearAllPoints()
                box:SetAllPoints(boxTarget)
            end
        end
        if attachedPreview[i] ~= target then
            attachedPreview[i] = target
            PlaceIconSpot(previewSpots[i], target, onFrame)
            partyPreviews[i]:ClearAllPoints()
            partyPreviews[i]:SetAllPoints(target)
        end
        local ok, n = pcall(UnitName, "party" .. i)
        local label = (ok and type(n) == "string" and not ns.IsSecret(n)) and n or ("party" .. i)
        for _, fs in ipairs(partyLabels[i] or {}) do fs:SetText((onFrame or not here) and "" or label) end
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
-- edge and the debuff icons grow; the icon spots keep them beside the frame.
local function ApplyPartyScale()
    if InCombatLockdown() then return end
    local s = tonumber(ns.db.cleansePartyScale) or 1
    for i = 1, 4 do
        for _, box in ipairs(partyBoxes[i] or {}) do ns.SetScaleOOC(box, s) end
        ns.SetScaleOOC(partyPreviews[i], s)
        for _, spots in ipairs({ iconSpots[i], previewSpots[i] }) do
            local a, b = spots[1], spots[2]
            a:SetSize(PARTY_ICON * s, PARTY_ICON * s)
            b:SetSize(PARTY_ICON * s, PARTY_ICON * s)
            b:ClearAllPoints()
            b:SetPoint("LEFT", a, "RIGHT", ICON_GAP * s, 0)
        end
    end
end

-- One engine slot for member i. k = a PARTY_KINDS entry, or nil for the
-- single engine-colored slot of the rpd / raid filters.
local function BuildPartySlot(i, k)
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("MEDIUM")
    partyBoxes[i] = partyBoxes[i] or {}
    table.insert(partyBoxes[i], box)
    local filter, candidates = ns.CleanseFilter(k and { [k.kind] = true } or PARTY_TYPES)
    local key = "fscleanse" .. i .. (k and k.suffix or "")
    local container = ns.BuildAuraSlot({
        box = box, unit = "party" .. i, key = key,
        filter = filter, candidateFilters = candidates,
        init = function(frame)
            local what = "cleanse party" .. i .. (k and (" " .. k.kind) or "")
            local glow = ns.CreateGlow(frame, frame, "OVERLAY", ns.GLOW_PAD - (k and k.pad or 0))
            local icon = ns.CreateIcon(frame, PARTY_ICON, "OVERLAY")
            icon:SetPoint("CENTER", iconSpots[i][k and k.spot or 1], "CENTER", 0, 0)
            if k then
                local c = ns.COLOR[k.kind]
                glow:SetVertexColor(c[1], c[2], c[3], 1)
                ns.EngineIcon(frame, icon, k.kind == "Poison" and ns.ICON.poison or ns.ICON.disease, what)
            else
                ns.EngineDispelColor(frame, glow, ns.COLOR.Poison, what)
                ns.EngineIcon(frame, icon, ns.ICON.poison, what)
            end
            local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            label:SetPoint("TOP", cells[i], "BOTTOM", 0, -2)
            partyLabels[i] = partyLabels[i] or {}
            table.insert(partyLabels[i], label)
        end,
    })
    partySlots[i] = partySlots[i] or {}
    table.insert(partySlots[i], { container = container, key = key })
end

function P.Build()
    if partyBuilt or InCombatLockdown() then return end
    partyBuilt = true
    local typed = ns.db.cleanseFilter ~= "rpd" and ns.db.cleanseFilter ~= "raid"
    for i = 1, 4 do
        local ok, err = true, nil
        if typed then
            for _, k in ipairs(PARTY_KINDS) do
                local ok2, err2 = pcall(BuildPartySlot, i, k)
                if not ok2 then ok, err = false, err2 end
            end
        else
            ok, err = pcall(BuildPartySlot, i, nil)
        end
        if ok then partyCount = partyCount + 1 else ns.Log("cleanse party" .. i .. " failed: " .. tostring(err)) end
    end
    ApplyPartyScale()
    SyncSlots()
    Reanchor()
    -- one pulse per slot box, started once and never stopped
    for i = 1, 4 do
        for _, box in ipairs(partyBoxes[i] or {}) do ns.MakePulse(box, CALM_LO, CALM_DUR):Play() end
    end
    ns.Log(("cleanse party: %d of 4 built, filter %s%s"):format(partyCount,
        (ns.CleanseFilter(PARTY_TYPES)), typed and " (poison + disease slots)" or ""))
end

-- preview copies: one per member, on the same frames / cells, showing a
-- poison and a disease at once (outer green ring, inner brown ring, 2 icons)
for i = 1, 4 do
    local p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata("MEDIUM")
    p:Hide()
    for _, k in ipairs(PARTY_KINDS) do
        local glow = ns.CreateGlow(p, p, "OVERLAY", ns.GLOW_PAD - k.pad)
        local c = ns.COLOR[k.kind]
        glow:SetVertexColor(c[1], c[2], c[3], 1)
        local icon = ns.CreateIcon(p, PARTY_ICON, "OVERLAY")
        icon:SetPoint("CENTER", previewSpots[i][k.spot], "CENTER", 0, 0)
        icon:SetTexture(k.kind == "Poison" and ns.ICON.poison or ns.ICON.disease)
    end
    local label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", cells[i], "BOTTOM", 0, -2)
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
    if partyBuilt then SyncSlots() end -- slots on / off works in combat too
    if InCombatLockdown() then return end -- re-anchored on PLAYER_REGEN_ENABLED
    ns.Defer(Reanchor)
end

local function CombatEnded()
    if InCombatLockdown() then return end
    ns.Defer(Reanchor)
end

P.events = {
    GROUP_ROSTER_UPDATE = RosterChanged,
    PLAYER_REGEN_ENABLED = CombatEnded,
}
