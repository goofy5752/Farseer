-- Rule learned in-game: once built, the engine-driven frames (and their
-- ancestors) must never be faded, hidden, shown or have an animation stopped,
-- and are only re-anchored out of combat. This logs in with every module on,
-- checks what was built, then drives combat, events, every slash command and
-- every options-panel control, and checks no such call ever reaches them.
-- Run: bash t.sh
package.path = "tests/?.lua;" .. package.path
local H = require("stub")
local T = H.checker()
local check = T.check

local env = H.load({ party = "party", oldDB = { scale = 1.4, point = { "CENTER", "CENTER", 0, 99 } } })
local ns, slash = env.ns, env.slash

---------------------------------------------------------------- migration
check(FarseerDB and FarseerDB.point[4] == 99 and FarseerDB.scale == 1.4 and MaelstromAlertDB == nil,
  "old MaelstromAlertDB settings were not moved to FarseerDB")
check(FarseerDB.purge == true and FarseerDB.cleanseFilter == "types" and FarseerDB.cleanseSelfPoint[4] == 20,
  "new defaults were not filled in for an existing user")

---------------------------------------------------------------- what was built
check(#env.containers == 17, "expected 17 engine containers (6 + 2 + 4x2 + 1), got " .. #env.containers)
for i = 1, 6 do
  local c = env.slot("fsmw" .. i)
  check(c and rawget(c, "unit") == "player" and rawget(c, "filter") == "HELPFUL" and rawget(c, "appBar"),
    "maelstrom layer " .. i .. " missing or wrong")
end
local function TypesAre(c, want)
  local cf = rawget(c, "candidateFilters")
  local t = cf and cf.includeDispelTypes
  if not t then return false end
  local n = 0
  for k in pairs(t) do n = n + 1; if not want[k] then return false end end
  for k in pairs(want) do if not t[k] then return false end end
  return true
end
local PD = { Poison = true, Disease = true }
-- one slot per type, so a poison and a disease at once show side by side
local mp, md = env.slot("fscleanse0p"), env.slot("fscleanse0d")
check(mp and rawget(mp, "unit") == "player" and rawget(mp, "filter") == "HARMFUL" and TypesAre(mp, { Poison = true }),
  "self cleanse poison slot: unit player, HARMFUL, Poison only")
check(md and rawget(md, "unit") == "player" and rawget(md, "filter") == "HARMFUL" and TypesAre(md, { Disease = true }),
  "self cleanse disease slot: unit player, HARMFUL, Disease only")
check(mp and rawget(mp, "icon") and md and rawget(md, "icon"), "self cleanse slots: engine icon")
local bp, bd = mp and env.box(mp), md and env.box(md)
local xp, xd = bp and rawget(bp, "points") and bp.points[1][4], bd and rawget(bd, "points") and bd.points[1][4]
check(xp and xd and xp < 0 and xd > 0 and xp == -xd, "poison left and disease right of the centre, got " .. tostring(xp) .. " / " .. tostring(xd))
-- one slot per type and member, so a poison and a disease at once both show
for i = 1, 4 do
  for suffix, kind in pairs({ p = "Poison", d = "Disease" }) do
    local c = env.slot("fscleanse" .. i .. suffix)
    check(c and rawget(c, "unit") == "party" .. i and rawget(c, "filter") == "HARMFUL" and TypesAre(c, { [kind] = true })
      and rawget(c, "icon"), "party" .. i .. " " .. kind .. " cleanse slot missing or wrong")
    check(c and rawget(env.box(c), "allPoints") == env.partyFrames["party" .. i],
      "party" .. i .. " " .. kind .. " cleanse not drawn on PartyFrame.MemberFrame" .. i)
  end
end
-- both rings visible at once: the disease glow sits inside the poison glow
local function GlowPad(slotKey)
  local c = env.slot(slotKey)
  for _, r in ipairs(env.regions) do
    local p = rawget(r, "points")
    if r.parent and r.parent.kind == "SlotFrame" and rawget(r.parent, "container") == c and p and p[1][1] == "TOPLEFT"
      and p[1][2] == r.parent then return -p[1][4] end
  end
end
local padP, padD = GlowPad("fscleanse1p"), GlowPad("fscleanse1d")
check(padP and padD and padD < padP, "party disease glow should be an inner ring (pads " .. tostring(padP) .. " / " .. tostring(padD) .. ")")
local purge = env.slot("fspurge")
check(purge and rawget(purge, "unit") == "target" and rawget(purge, "filter") == "HELPFUL"
  and TypesAre(purge, { Magic = true }) and rawget(purge, "icon"), "purge slot: target, HELPFUL, Magic only, icon")
check(purge and rawget(purge, "enabled") == true, "purge slot not enabled for a hostile target at build")

---------------------------------------------------------------- never touched again
local engine = env.engine()
for f in pairs(engine) do f.calls = {}; f.anchorCalls = {} end -- ignore anything done while building

-- preview copies of every indicator
local bars = {}
for _, f in ipairs(env.frames) do
  if f.kind == "StatusBar" and not engine[rawget(f, "parent")] and rawget(f, "parent") and f.parent.kind ~= "SlotFrame" then bars[#bars + 1] = f end
end
check(#bars == 6, "expected 6 maelstrom preview bars, got " .. #bars)
slash("test")
check(bars[1].value == 5, "maelstrom preview not full during /sham test")
local function previewsShown()
  local m = ns.modules
  local n = (rawget(m[2].previews[1], "shown") and 1 or 0) + (rawget(m[2].previews[2], "shown") and 1 or 0)
    + (rawget(m[4].preview, "shown") and 1 or 0)
  for i = 1, 4 do
    local p = m[3].previews[i]
    if rawget(p, "shown") and rawget(p, "allPoints") == env.partyFrames["party" .. i] then n = n + 1 end
  end
  return n
end
check(previewsShown() == 7, "test: self poison + disease, purge and 4 party previews (on the party frames) should show")
slash("test")
check(bars[1].value == 0, "maelstrom preview not empty after /sham test")
check(previewsShown() == 0, "previews should hide after /sham test")
slash("unlock"); check(previewsShown() == 7, "unlock should show the previews"); slash("lock")

-- combat: PLAYER_REGEN_DISABLED fires while lockdown is still false
env.fire("PLAYER_REGEN_DISABLED")
env.lockdown = true
env.fire("UNIT_AURA", "player")
env.foe = false
env.fire("PLAYER_TARGET_CHANGED")
check(rawget(purge, "enabled") == false, "purge slot not switched off for a friendly target")
env.foe = "error"
env.fire("PLAYER_TARGET_CHANGED")
check(rawget(purge, "enabled") == true, "purge slot must stay on when hostility is unreadable")
env.foe = true
env.fire("PLAYER_TARGET_CHANGED")
env.fire("GROUP_ROSTER_UPDATE")
for _, c in ipairs({ "test", "unlock", "", "", "status", "reset" }) do slash(c) end
env.lockdown = false
env.fire("PLAYER_REGEN_ENABLED")
env.fire("GROUP_ROSTER_UPDATE")

-- every slash command
for _, c in ipairs({ "help", "unlock", "lock", "test", "test", "scale 1.4", "icon", "icon", "text", "text",
  "edge", "edge", "pulse", "pulse", "filter", "filter raid", "filter types", "status", "options", "",
  "", "move", "lock", "bogus", "reset" }) do slash(c) end
check(bars[1].value == 0, "maelstrom preview should be empty after lock")

-- options panel: open it, click everything
local panel = _G.FarseerOptionsFrame
if panel and panel.shown then slash("") end
check(panel and not panel.shown, "/sham did not close the options panel")
slash("")
check(panel and panel.shown, "/sham did not open the options panel")
check(UISpecialFrames[1] == "FarseerOptionsFrame", "options panel does not close with Escape")
local checks, buttons, sliders = {}, {}, {}
for _, f in ipairs(env.frames) do
  if f.parent == panel then
    if f.kind == "CheckButton" then checks[#checks + 1] = f
    elseif f.kind == "Button" then buttons[#buttons + 1] = f
    elseif f.kind == "Slider" then sliders[#sliders + 1] = f end
  end
end
check(#checks == 10, "expected 10 option checkboxes, got " .. #checks)
check(#buttons == 5, "expected close + 4 buttons, got " .. #buttons)
check(#sliders == 4, "expected 4 size sliders (alert, cleanse you, cleanse party, purge), got " .. #sliders)
for _, cb in ipairs(checks) do
  cb.checked = not cb.checked; env.click(cb)
  check(ns.NeedsReload(), "options panel: a module/part change must ask for a reload")
  cb.checked = not cb.checked; env.click(cb)
end
check(not ns.NeedsReload(), "options panel: toggling back should clear the reload notice")
env.script(sliders[1], "OnValueChanged", 1.25)
check(FarseerDB.scale == 1.25, "scale slider did not change the scale")
env.lockdown = true
env.script(sliders[1], "OnValueChanged", 0.5)
check(FarseerDB.scale == 1.25, "scale slider must not change the scale in combat")
env.lockdown = false
-- size sliders for cleanse (you), cleanse (party), purge: setting + engine box scale
for i, key in ipairs({ "cleanseSelfScale", "cleansePartyScale", "purgeScale" }) do
  local v = 0.5 + i * 0.1
  env.script(sliders[i + 1], "OnValueChanged", v)
  check(math.abs((FarseerDB[key] or 0) - v) < 1e-9, key .. " slider did not change the setting")
  local seen = false
  for f in pairs(engine) do if math.abs((rawget(f, "scale") or 0) - v) < 1e-9 then seen = true end end
  check(seen, key .. " slider did not scale its engine frames")
end
env.lockdown = true
env.script(sliders[4], "OnValueChanged", 1.9)
check(math.abs(FarseerDB.purgeScale - 0.8) < 1e-9, "purge size must not change in combat")
local function anyScaled(v)
  for f in pairs(engine) do if math.abs((rawget(f, "scale") or 0) - v) < 1e-9 then return true end end
end
check(not anyScaled(1.9), "an engine frame was scaled in combat")
for _, b in ipairs(buttons) do env.click(b) end -- in combat too
env.lockdown = false
for _, b in ipairs(buttons) do env.click(b); env.click(b) end
check(env.reloads == 3, "Reload UI button did not reload (" .. env.reloads .. ")")
check(env.settingsRegistered and env.settingsCategory.name == "Farseer", "no Farseer category in the game settings")
env.click(ns.settingsButton)
check(panel.shown, "settings button did not open the panel")

for f in pairs(engine) do
  for _, call in ipairs(f.calls) do check(false, f.kind .. " engine frame touched: " .. call) end
  for _, a in ipairs(f.anchorCalls) do
    if a[2] then check(false, f.kind .. " engine frame re-anchored in combat: " .. a[1]) end
  end
  if rawget(f, "scaledInCombat") then check(false, f.kind .. " engine frame scaled in combat") end
end

---------------------------------------------------------------- /sham probe
local before = #env.containers
slash("probe")
check(#env.containers - before == 10, "expected 10 probe squares, got " .. (#env.containers - before))
local units = {}
for i = before + 1, #env.containers do units[#units + 1] = rawget(env.containers[i], "unit") or "?" end
check(table.concat(units, ",") == "player,player,player,player,player,party1,party1,target,target,target",
  "probe units: " .. table.concat(units, ","))
env.fire("PLAYER_TARGET_CHANGED")

T.done()
