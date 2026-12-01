-- A party member with a poison / disease leaves the group (or you leave):
-- the engine keeps showing the last debuff of a unit that no longer exists,
-- so its slots must be switched off (in or out of combat) and, out of
-- combat, its boxes and debuff icons moved off screen. They come back when
-- someone fills that party slot again.
-- Run: bash t.sh
package.path = "tests/?.lua;" .. package.path
local H = require("stub")
local T = H.checker()
local check = T.check

local function slots(env, i) return { env.slot("fscleanse" .. i .. "p"), env.slot("fscleanse" .. i .. "d") } end
local function onFrame(env, i)
  for _, c in ipairs(slots(env, i)) do
    if rawget(env.box(c), "allPoints") ~= env.partyFrames["party" .. i] then return false end
  end
  return true
end
local function enabled(env, i, want)
  for _, c in ipairs(slots(env, i)) do if rawget(c, "enabled") ~= want then return false end end
  return true
end
-- the engine debuff icons of member i (children of its slot frames)
local function icons(env, i)
  local list = {}
  for _, c in ipairs(slots(env, i)) do
    for _, r in ipairs(env.regions) do
      if r.kind == "CreateTexture" and r.parent and r.parent.kind == "SlotFrame" and rawget(r.parent, "container") == c then
        local p = rawget(r, "points")
        if p and p[1][1] == "CENTER" and type(p[1][2]) == "table" then list[#list + 1] = p[1][2] end
      end
    end
  end
  return list
end
local function spotNear(spot, frame)
  local p = rawget(spot, "points")
  if not p then return false end
  local to = p[1][2]
  if to == frame then return true end
  return type(to) == "table" and rawget(to, "points") and to.points[1][2] == frame
end

---------------------------------------------------------------- full party at login
local env = H.load({ party = "party" })
for i = 1, 4 do
  check(enabled(env, i, true), "party" .. i .. " slots should be on while the member is there")
  check(onFrame(env, i), "party" .. i .. " slots should sit on its party frame")
end

---------------------------------------------------------------- party2 leaves, out of combat
local before = rawget(slots(env, 2)[1], "unitSets") or 0
env.absent["party2"] = true
env.fire("GROUP_ROSTER_UPDATE")
check(enabled(env, 2, false), "party2 left: its slots must be switched off")
check(not onFrame(env, 2), "party2 left: its boxes must leave the party frame")
check((rawget(slots(env, 2)[1], "unitSets") or 0) > before, "party2 left: the unit should be set again so the engine rescans")
local ic = icons(env, 2)
check(#ic == 2, "expected 2 engine icons for party2, got " .. #ic)
for _, spot in ipairs(ic) do
  check(not spotNear(spot, env.partyFrames.party2), "party2 left: its debuff icons must leave the party frame")
end
check(enabled(env, 1, true) and onFrame(env, 1), "party1 stayed: its slots must not change")

-- /sham test still previews every member on its frame
env.slash("test")
check(rawget(env.ns.modules[3].previews[2], "allPoints") == env.partyFrames.party2, "party2 preview should stay on its frame")
env.slash("test")

---------------------------------------------------------------- party2 slot filled again
env.absent["party2"] = nil
env.fire("GROUP_ROSTER_UPDATE")
check(enabled(env, 2, true), "party2 back: its slots must be switched on")
check(onFrame(env, 2), "party2 back: its boxes must return to the party frame")
for _, spot in ipairs(icons(env, 2)) do
  check(spotNear(spot, env.partyFrames.party2), "party2 back: its debuff icons must return beside the frame")
end

---------------------------------------------------------------- party3 leaves in combat
env.fire("PLAYER_REGEN_DISABLED")
env.lockdown = true
local engine = env.engine()
for f in pairs(engine) do f.anchorCalls = {} end
local sets = rawget(slots(env, 3)[1], "unitSets")
env.absent["party3"] = true
env.fire("GROUP_ROSTER_UPDATE")
check(enabled(env, 3, false), "party3 left in combat: its slots must be switched off right away")
check(rawget(slots(env, 3)[1], "unitSets") == sets, "the unit must not be set again in combat")
for f in pairs(engine) do
  for _, a in ipairs(f.anchorCalls) do check(not a[2], f.kind .. " engine frame re-anchored in combat: " .. a[1]) end
end
env.lockdown = false
env.fire("PLAYER_REGEN_ENABLED")
check(not onFrame(env, 3), "party3 left in combat: its boxes must leave the frame after combat")

---------------------------------------------------------------- unreadable presence keeps the slots on
env.absent = "error"
env.fire("GROUP_ROSTER_UPDATE")
check(enabled(env, 1, true) and onFrame(env, 1), "unreadable presence: slots must stay on")

---------------------------------------------------------------- solo at login
local solo = H.load({ party = "party", absent = { party1 = true, party2 = true, party3 = true, party4 = true } })
for i = 1, 4 do
  check(enabled(solo, i, false), "solo login: party" .. i .. " slots should be off")
end
solo.absent = {}
solo.fire("GROUP_ROSTER_UPDATE")
for i = 1, 4 do
  check(enabled(solo, i, true) and onFrame(solo, i), "joining a group: party" .. i .. " slots should come on, on the frame")
end

T.done()
