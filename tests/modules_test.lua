-- Per-module checks: switched-off modules build nothing, the cleanse filter
-- switch, party frame lookup and fallback row, and what happens when the
-- client refuses engine calls. Run: bash t.sh
package.path = "tests/?.lua;" .. package.path
local H = require("stub")
local T = H.checker()
local check = T.check

local function keys(env)
  local k = {}
  for _, c in ipairs(env.containers) do k[#k + 1] = rawget(c, "slotKey") or "?" end
  table.sort(k)
  return table.concat(k, ",")
end
local OFF = { maelstrom = false, cleanseSelf = false, cleanseParty = false, purge = false }
local function only(key)
  local db = {}
  for k, v in pairs(OFF) do db[k] = v end
  db[key] = true
  return db
end

---------------------------------------------------------------- disabled modules build nothing
local env = H.load({ db = only("none"), party = "party" })
check(#env.containers == 0, "all modules off should build nothing, got " .. keys(env))
check(#env.ns.modules >= 4, "modules not registered")
env.slash("test")
check(rawget(env.ns.modules[2].previews[1], "shown") == false and rawget(env.ns.modules[4].preview, "shown") == false
  and rawget(env.ns.modules[3].previews[1], "shown") == false, "a switched-off module should not preview")
local litBars = 0
for _, f in ipairs(env.frames) do
  if f.kind == "StatusBar" and rawget(f, "shown") then litBars = litBars + 1 end
end
check(litBars == 0, "maelstrom off: its preview must not show (" .. litBars .. " bars)")
env = H.load({ db = only("maelstrom"), party = "party" })
check(keys(env) == "fsmw1,fsmw2,fsmw3,fsmw4,fsmw5,fsmw6", "maelstrom only: " .. keys(env))
env = H.load({ db = only("cleanseSelf"), party = "party" })
check(keys(env) == "fscleanse0d,fscleanse0p", "self cleanse only: " .. keys(env))
env = H.load({ db = only("cleanseParty"), party = "party" })
check(keys(env) == "fscleanse1d,fscleanse1p,fscleanse2d,fscleanse2p,fscleanse3d,fscleanse3p,fscleanse4d,fscleanse4p",
  "party cleanse only: " .. keys(env))
env = H.load({ db = only("purge"), party = "party" })
check(keys(env) == "fspurge", "purge only: " .. keys(env))
env = H.load({ db = { icon = false, text = false }, party = "party" })
check(#env.containers == 1 + 11, "alert with icon and text off should keep only the edge layer, got " .. keys(env))

-- poison / disease sub-toggles define the self cleanse types
env = H.load({ db = { cleanseDisease = false } })
local cf = env.slot("fscleanse0p") and rawget(env.slot("fscleanse0p"), "candidateFilters")
check(cf and cf.includeDispelTypes.Poison and not cf.includeDispelTypes.Disease and env.slot("fscleanse0d") == nil,
  "poison only: one Poison slot expected")
local bx = env.slot("fscleanse0p") and env.box(env.slot("fscleanse0p"))
check(bx and bx.points and bx.points[1][4] == 0, "a single watched type sits in the centre")
check(env.slot("fscleanse1d") and rawget(env.slot("fscleanse1d"), "candidateFilters").includeDispelTypes.Disease
  and env.slot("fscleanse1p"), "party cleanse must keep both types")
env = H.load({ db = { cleansePoison = false, cleanseDisease = false } })
check(env.slot("fscleanse0p") == nil and env.slot("fscleanse0d") == nil, "self cleanse with nothing to watch should not be built")

---------------------------------------------------------------- filter switch
env = H.load({ party = "party" })
env.slash("filter rpd")
check(FarseerDB.cleanseFilter == "rpd", "/sham filter rpd not saved")
check(rawget(env.slot("fscleanse0p"), "filter") == "HARMFUL", "filter must not change before a reload")
check(env.ns.NeedsReload(), "filter change should ask for a reload")
env.slash("filter nonsense")
check(FarseerDB.cleanseFilter == "rpd", "invalid filter must be ignored")
env = H.load({ db = FarseerDB, party = "party" }) -- /reload
for i = 0, 4 do
  local c = env.slot("fscleanse" .. i)
  check(c and rawget(c, "filter") == "HARMFUL|RAID_PLAYER_DISPELLABLE" and rawget(c, "candidateFilters") == nil,
    "after /sham filter rpd + reload, fscleanse" .. i .. " filter is " .. tostring(c and rawget(c, "filter")))
end
check(env.slot("fscleanse0p") == nil and env.slot("fscleanse0d") == nil,
  "rpd: one self slot (engine sets color and label), not one per type")
check(rawget(env.slot("fspurge"), "filter") == "HELPFUL", "the filter switch must not touch purge")
env.slash("filter raid")
env = H.load({ db = FarseerDB, party = "party" })
check(rawget(env.slot("fscleanse2"), "filter") == "HARMFUL|RAID", "filter raid not applied after reload")
env.slash("filter types")
env = H.load({ db = FarseerDB, party = "party" })
check(rawget(env.slot("fscleanse2p"), "filter") == "HARMFUL", "filter types not applied after reload")

---------------------------------------------------------------- party frames
-- compact (raid-style) frames are sorted: match by unit, not by index
env = H.load({ party = "compact" })
for i = 1, 4 do
  local c = env.slot("fscleanse" .. i .. "d")
  check(rawget(env.box(c), "allPoints") == env.partyFrames["party" .. i],
    "party" .. i .. " cleanse not on the compact frame showing party" .. i)
end
-- no party frames at all: the fallback row with names
env = H.load({ party = "none" })
local seen = {}
for i = 1, 4 do
  local c = env.slot("fscleanse" .. i .. "p")
  local target = rawget(env.box(c), "allPoints")
  check(target and target.kind == "Frame" and target.parent and target.parent.parent == UIParent,
    "party" .. i .. " cleanse should sit in the fallback row")
  check(target and not seen[target], "fallback row cells must differ")
  if target then seen[target] = true end
end
check(env.ns.modules[3].fallback == true, "fallback row not reported")
local log = table.concat(FarseerDB.log, "\n")
check(log:find("party1 cleanse %-> fallback row"), "fallback not logged")
local named = 0
for _, r in ipairs(env.regions) do
  if rawget(r, "text") == "Name-party2" and r.parent.kind == "SlotFrame" then named = named + 1 end
end
check(named == 2, "fallback row should show party member names in the engine slot")
-- frames appearing later (e.g. raid-style frames created on joining): re-anchored out of combat only
env = H.load({ party = "none" })
local c3 = env.slot("fscleanse3p")
local f = env.Stub("CompactUnitFrame"); f.unit = "party3"
_G.CompactPartyFrameMember1 = f
env.lockdown = true
env.fire("GROUP_ROSTER_UPDATE"); env.fire("UNIT_AURA", "player"); env.slash("test"); env.slash("status")
check(rawget(env.box(c3), "allPoints") ~= f, "party slots must not be re-anchored in combat")
env.lockdown = false
env.fire("PLAYER_REGEN_ENABLED")
check(rawget(env.box(c3), "allPoints") == f, "party slot not moved to the new frame after combat")

---------------------------------------------------------------- client refuses engine calls
env = H.load({ party = "party", reject = { SetIcon = true, AddDispelTypeTexture = true, SetDispelTypeText = true } })
check(#env.containers == 17, "rejected engine calls must not stop the build, got " .. #env.containers)
log = table.concat(FarseerDB.log, "\n")
check(log:find("cleanse you Poison icon: .*fixed icon"), "icon fallback not logged")
-- the single engine-labelled self slot exists only with the rpd / raid filters
local rejectLog = log
H.load({ party = "party", db = { cleanseFilter = "rpd" }, reject = { AddDispelTypeTexture = true, SetDispelTypeText = true } })
log = table.concat(FarseerDB.log, "\n")
check(log:find("cleanse you dispel border: .*fixed color"), "self border fallback not logged")
check(log:find("cleanse party1 dispel border: .*fixed color"), "party border fallback not logged")
check(log:find("cleanse you dispel text: .*fixed label"), "label fallback not logged")
log = rejectLog
check(log:find("purge icon: .*fixed icon"), "purge icon fallback not logged")

-- no AuraContainer at all
env = H.load({ party = "party", noEngine = true })
check(#env.containers == 0, "no engine: nothing should be built")
check(env.printed and env.printed:find("cannot draw the alert"), "no engine: user not told")
env.slash("test"); env.slash("status"); env.slash("")

-- logging in mid-fight builds after combat
env = H.load({ party = "party", combat = true })
check(#env.containers == 0, "nothing may be built in combat")
env.lockdown = false
env.fire("PLAYER_REGEN_ENABLED")
check(#env.containers == 17, "not built after combat, got " .. #env.containers)
env.fire("PLAYER_REGEN_ENABLED")
check(#env.containers == 17, "built twice")

-- other classes: nothing at all
env = H.load({ party = "party", class = "MAGE" })
check(#env.containers == 0 and env.ns.db == nil, "non-shaman should do nothing")
env.slash("")

T.done()
