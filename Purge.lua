-- Purge: your hostile target has a Magic buff Purge can remove. A badge to
-- the right of the Maelstrom alert: the buff's own icon in a purple arcane
-- border, a "PURGE" label, a medium pulse. Engine-driven (see Core.lua).

local ADDON, ns = ...

local ICON = 52
local PULSE_LO, PULSE_DUR = 0.4, 0.7 -- between cleanse (0.5 / 1.4) and 5/5 (0.55 / 0.35)
local KEY = "fspurge"

local M = ns.RegisterModule({ name = "purge", key = "purge" })
local anchor = ns.CreateAnchor("FarseerPurgeAnchor", "purgePoint", 110, 104, "Purge", "purgeScale")
M.anchor = anchor

local function Layout(owner, frame)
    local icon = ns.CreateIcon(owner, ICON, "ARTWORK")
    icon:SetPoint("TOP", frame, "TOP", 0, -(ns.GLOW_PAD - 2))
    local glow = ns.CreateGlow(owner, icon, "BORDER")
    local c = ns.COLOR.Magic
    glow:SetVertexColor(c[1], c[2], c[3], 1)
    local label = owner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    label:SetFont("Fonts\\SKURRI.TTF", 20, "OUTLINE")
    label:SetPoint("TOP", icon, "BOTTOM", 0, -(ns.GLOW_PAD - 2))
    label:SetTextColor(0.84, 0.69, 1.0)
    label:SetShadowColor(0.67, 0.35, 1.0, 0.9)
    label:SetShadowOffset(0, 0)
    label:SetText("PURGE")
    return icon, glow, label
end

---------------------------------------------------------------- engine
local container, built, status

-- Friendly targets never show it: the slot is switched off unless we are
-- sure the target is hostile (an unreadable answer keeps it on).
local function UpdateHostility()
    if not container then return end
    local ok, foe = pcall(UnitCanAttack, "player", "target")
    local enabled = true
    if ok and not ns.IsSecret(foe) then
        enabled = foe and true or false
    else
        ns.Log("purge: target hostility unreadable (" .. tostring(ok and "secret" or foe) .. ") - slot stays on")
    end
    local ok2, err = pcall(container.SetAuraSlotEnabled, container, KEY, enabled)
    if not ok2 then ns.Log("purge: SetAuraSlotEnabled failed: " .. tostring(err)) end
end

function M.Build()
    if built or InCombatLockdown() then return end
    built = true
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("HIGH")
    box:SetAllPoints(anchor)
    box:SetScale(anchor:Scale())
    M.box = box
    local ok, res = pcall(ns.BuildAuraSlot, {
        box = box, unit = "target", key = KEY, filter = "HELPFUL",
        candidateFilters = { includeDispelTypes = { Magic = true } },
        init = function(frame)
            local icon = Layout(frame, frame)
            ns.EngineIcon(frame, icon, ns.ICON.magicBuff, "purge")
        end,
    })
    if ok then container = res end
    -- started once, never stopped (see the rules in Core.lua)
    ns.MakePulse(box, PULSE_LO, PULSE_DUR):Play()
    UpdateHostility()
    status = ok and "|cff55ff55ready|r" or "|cffff5555failed|r"
    ns.Log("purge: " .. (ok and "built" or ("failed: " .. tostring(res))))
end

---------------------------------------------------------------- preview
local preview = CreateFrame("Frame", nil, anchor)
preview:SetAllPoints(anchor)
preview:Hide()
do
    local icon = Layout(preview, preview)
    icon:SetTexture(ns.ICON.magicBuff)
end
local previewPulse = ns.MakePulse(preview, PULSE_LO, PULSE_DUR)
M.preview = preview

function M.Refresh()
    local on = ns.db.purge and true or false
    anchor:ApplyLayout(on)
    ns.SetScaleOOC(M.box, anchor:Scale())
    ns.SetScaleOOC(preview, anchor:Scale())
    local show = on and (ns.testing or ns.unlocked) and true or false
    preview:SetShown(show)
    if show then previewPulse:Play() else previewPulse:Stop() end
end

function M.Status()
    return "Purge: " .. (not ns.builtSettings.purge and "|cff888888off|r"
        or status or "|cffffff00pending (builds out of combat)|r")
end

M.events = { PLAYER_TARGET_CHANGED = UpdateHostility }
