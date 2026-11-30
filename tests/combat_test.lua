-- Rule learned in-game: once built, the engine-driven frames (and their
-- ancestors) must never be faded, hidden, shown or have an animation stopped.
-- This drives login, combat, test/unlock/scale/toggles and checks that no
-- such call ever reaches them. Run: bash t.sh
local scripts, frames, containers = {}, {}, {}
local WATCH = { SetAlpha = true, Hide = true, Show = true, SetShown = true }
local function Stub(kind, parent, owner)
  local o = { kind = kind, parent = parent, owner = owner, calls = {}, value = 0 }
  return setmetatable(o, { __index = function(t, k)
    if k == "SetScript" then return function(self, n, f) scripts[self] = scripts[self] or {}; scripts[self][n] = f end end
    if k == "AddAuraSlot" then return function(self, key, filt, opts)
      if key:find("^fsmw") then assert(opts.candidateFilters.includeSpellIDs[408505], "slot must track Maelstrom Weapon") end
      self.slotKey, self.filter = key, filt
      local f = Stub("SlotFrame")
      f.SetApplicationBar = function(_, bar, o2)
        assert(o2.minApplications < o2.maxApplications, "min == max never lights in game")
        self.appBar = o2
      end
      opts.initializeFrame(f); return {} end end
    if k == "SetUnit" then return function(self, u) self.unit = u end end
    if k == "SetValue" then return function(self, v) self.value = v end end
    if k == "CreateAnimationGroup" then return function(self) return Stub("AnimGroup", nil, self) end end
    if k == "Stop" then return function(self) if self.owner then table.insert(self.owner.calls, "anim:Stop") end end end
    if WATCH[k] then return function(self, ...) table.insert(self.calls, k .. "(" .. tostring((...)) .. ")") end end
    if k == "CreateAnimation" or k == "CreateTexture" or k == "CreateFontString" or k == "GetStatusBarTexture" then
      return function() return Stub(k) end end
    if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 150 end end
    if k == "GetFrameLevel" then return function() return 1 end end
    return function() end
  end })
end
CreateFrame = function(kind, name, parent)
  local f = Stub(kind, parent); frames[#frames + 1] = f
  if kind == "AuraContainer" then containers[#containers + 1] = f end
  return f
end
UIParent = Stub("UIParent")
local lockdown = false
InCombatLockdown = function() return lockdown end
UnitAffectingCombat = function() return lockdown end
UnitClass = function() return "Shaman", "SHAMAN" end
C_UnitAuras = { GetPlayerAuraBySpellID = function() if lockdown then error("secret") end return nil end }
SlashCmdList = {}
strsplit = function(sep, s) return s:match("^(%S*)%s*(.-)$") end
strtrim = function(s) return s end
CopyTable = function(t) local r = {} for k, v in pairs(t) do r[k] = type(v) == "table" and CopyTable(v) or v end return r end
date = os.date
print = function() end

MaelstromAlertDB = { scale = 1.4, point = { "CENTER", "CENTER", 0, 99 } } -- settings saved under the old name
assert(loadfile(arg[1] or "Farseer.lua"))("Farseer", {})
local ev = frames[#frames]
scripts[ev].OnEvent(ev, "PLAYER_LOGIN")

local fails = 0
local function check(cond, msg) if not cond then fails = fails + 1; io.write("FAIL ", msg, "\n") end end

check(FarseerDB and FarseerDB.point[4] == 99 and MaelstromAlertDB == nil, "old MaelstromAlertDB settings were not moved to FarseerDB")
check(#containers == 6, "expected 6 engine layers, got " .. #containers)
for i, c in ipairs(containers) do check(rawget(c, "appBar"),"engine layer " .. i .. " has no valid application bar") end
-- engine frames: container -> host -> layer parent -> engineBox/engineEdge
local engine = {}
for _, c in ipairs(containers) do
  local f = c
  while f and f ~= UIParent do engine[f] = true; f = f.parent end
end
for f in pairs(engine) do f.calls = {} end -- ignore anything done while building

local slash = SlashCmdList.FARSEER
local preview = {}
for _, f in ipairs(frames) do if f.kind == "StatusBar" and not engine[f.parent] and f.parent and f.parent.kind ~= "SlotFrame" then preview[#preview + 1] = f end end
check(#preview == 6, "expected 6 preview bars, got " .. #preview)

slash("test"); check(preview[1].value == 5, "preview not full during /mwa test")
slash("test"); check(preview[1].value == 0, "preview not empty after /mwa test")
lockdown = true
scripts[ev].OnEvent(ev, "PLAYER_REGEN_DISABLED")
scripts[ev].OnEvent(ev, "UNIT_AURA", "player")
lockdown = false
scripts[ev].OnEvent(ev, "PLAYER_REGEN_ENABLED")
for _, c in ipairs({ "unlock", "lock", "scale 1.4", "icon", "icon", "pulse", "pulse", "status", "reset" }) do slash(c) end
check(preview[1].value == 0, "preview should be empty after lock")

for f in pairs(engine) do
  for _, call in ipairs(f.calls) do check(false, f.kind .. " engine frame touched: " .. call) end
end
-- /sham probe: cleanse / purge test squares on the right units
local before = #containers
slash("probe")
check(#containers - before == 10, "expected 10 probe squares, got " .. (#containers - before))
local units = {}
for i = before + 1, #containers do units[#units + 1] = rawget(containers[i], "unit") or "?" end
check(table.concat(units, ",") == "player,player,player,player,player,party1,party1,target,target,target",
  "probe units: " .. table.concat(units, ","))
UnitCanAttack = function() return true end
scripts[ev].OnEvent(ev, "PLAYER_TARGET_CHANGED")

io.write(fails == 0 and "PASS\n" or ("FAILED " .. fails .. "\n"))
os.exit(fails == 0 and 0 or 1)
