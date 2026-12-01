-- Stubbed WoW API for the tests. H.load(opts) sets up fresh stubs, loads the
-- addon files listed in Farseer.toc (in order, sharing one namespace) and
-- returns an env to drive it. Any method a stub does not define is a no-op,
-- so fields must be read with rawget.
--   opts.db        saved FarseerDB (nil = first run)
--   opts.oldDB     saved MaelstromAlertDB (old addon name)
--   opts.party     "party" (PartyFrame.MemberFrameN), "compact" (sorted
--                  CompactPartyFrameMemberN) or "none" (no party frames)
--   opts.reject    { SetIcon = true, AddDispelTypeTexture = true, ... }:
--                  engine calls the "client" refuses
--   opts.noEngine  the client has no AuraContainer
--   opts.combat    log in while in combat
--   opts.class     player class (default SHAMAN)
local H = {}

-- calls that must never reach an engine frame or its ancestors once built
local WATCH = { SetAlpha = true, Hide = true, Show = true, SetShown = true }
local ANCHOR = { ClearAllPoints = true, SetAllPoints = true, SetPoint = true }

function H.load(opts)
  opts = opts or {}
  local env = { scripts = {}, frames = {}, regions = {}, containers = {}, reloads = 0, foe = true, lockdown = opts.combat or false }
  local scripts, frames, containers = env.scripts, env.frames, env.containers
  local reject = opts.reject or {}

  local Stub
  local function SlotFrame(container)
    local f = Stub("SlotFrame")
    f.container = container
    f.SetApplicationBar = function(_, bar, o)
      assert(o.minApplications < o.maxApplications, "min == max never lights in game")
      container.appBar = o
    end
    f.SetIcon = function(_, tex)
      if reject.SetIcon then error("SetIcon rejected") end
      container.icon = tex
    end
    f.AddDispelTypeTexture = function(_, tex, o)
      if reject.AddDispelTypeTexture then error("AddDispelTypeTexture rejected") end
      assert(type(o.style) == "number", "dispel texture style must be an enum value")
      container.dispelTextures = (rawget(container, "dispelTextures") or 0) + 1
      container.dispelOpts = o
    end
    f.SetDispelTypeText = function(_, fs, o)
      if reject.SetDispelTypeText then error("SetDispelTypeText rejected") end
      container.dispelText = o
    end
    return f
  end

  Stub = function(kind, parent, owner)
    local o = { kind = kind, parent = parent, owner = owner, calls = {}, anchorCalls = {}, value = 0, shown = true }
    return setmetatable(o, { __index = function(t, k)
      if k == "SetScript" then return function(self, n, f) scripts[self] = scripts[self] or {}; scripts[self][n] = f end end
      if k == "AddAuraSlot" then return function(self, key, filt, opts2)
        if key:find("^fsmw") then assert(opts2.candidateFilters.includeSpellIDs[408505], "slot must track Maelstrom Weapon") end
        self.slotKey, self.filter, self.candidateFilters = key, filt, opts2.candidateFilters
        opts2.initializeFrame(SlotFrame(self)); return {} end end
      if k == "SetAuraSlotEnabled" then return function(self, key, on)
        assert(key == self.slotKey, "unknown slot key " .. tostring(key))
        assert(type(on) == "boolean", "enabled must be a boolean")
        self.enabled = on end end
      if k == "SetUnit" then return function(self, u) self.unit = u; self.unitSets = (rawget(self, "unitSets") or 0) + 1 end end
      if k == "SetValue" then return function(self, v) self.value = v end end
      if k == "SetScale" then return function(self, v) self.scale = v; if env.lockdown then self.scaledInCombat = true end end end
      if k == "SetSize" then return function(self, w, h) self.w, self.h = w, h end end
      if k == "SetText" then return function(self, v) self.text = v end end
      if k == "SetChecked" then return function(self, v) self.checked = v end end
      if k == "GetChecked" then return function(self) return self.checked end end
      if k == "IsShown" or k == "IsVisible" then return function(self) return self.shown end end
      if k == "CreateAnimationGroup" then return function(self) return Stub("AnimGroup", nil, self) end end
      if k == "Play" then return function(self) self.playing = true end end
      if k == "Stop" then return function(self)
        self.playing = false
        if self.owner then table.insert(self.owner.calls, "anim:Stop") end end end
      if WATCH[k] then return function(self, ...)
        if k == "Show" then self.shown = true elseif k == "Hide" then self.shown = false
        elseif k == "SetShown" then self.shown = (...) and true or false end
        table.insert(self.calls, k .. "(" .. tostring((...)) .. ")") end end
      if ANCHOR[k] then return function(self, a, b, c, d, e)
        if k == "SetAllPoints" then self.allPoints = a end
        if k == "ClearAllPoints" then self.points = nil end
        if k == "SetPoint" then
          self.points = rawget(self, "points") or {}
          table.insert(self.points, { a, b, c, d, e })
        end
        table.insert(self.anchorCalls, { k, env.lockdown }) end end
      if k == "CreateAnimation" or k == "CreateTexture" or k == "CreateFontString" or k == "GetStatusBarTexture" then
        return function(self) local r = Stub(k, self); env.regions[#env.regions + 1] = r; return r end end
      if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 150 end end
      if k == "GetFrameLevel" then return function() return 1 end end
      return function() end
    end })
  end
  env.Stub = Stub

  -- globals
  CreateFrame = function(kind, name, parent, template)
    if kind == "AuraContainer" and opts.noEngine then error("unknown frame type AuraContainer") end
    local f = Stub(kind, parent); f.name, f.template = name, template
    frames[#frames + 1] = f
    if kind == "AuraContainer" then containers[#containers + 1] = f end
    if name then _G[name] = f end
    return f
  end
  UIParent = Stub("UIParent")
  InCombatLockdown = function() return env.lockdown end
  UnitAffectingCombat = InCombatLockdown
  UnitClass = function() return "Shaman", opts.class or "SHAMAN" end
  UnitName = function(u) return "Name-" .. u end
  -- env.absent[unit] = true: that party member left; env.absent = "error": unreadable
  env.absent = opts.absent or {}
  UnitExists = function(u)
    if env.absent == "error" then error("secret") end
    return not env.absent[u]
  end
  UnitCanAttack = function()
    if env.foe == "error" then error("secret") end
    return env.foe
  end
  C_UnitAuras = { GetPlayerAuraBySpellID = function() if env.lockdown then error("secret") end return nil end }
  C_Timer = { After = function(_, fn) fn() end }
  CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
  Enum = { CustomAuraButtonDispelTypeTextureStyle = { Border = 0, BorderWithIcon = 1, Icon = 2, PreserveAsset = 3, CustomAsset = 4 } }
  Settings = {
    RegisterCanvasLayoutCategory = function(frame, name) env.settingsCategory = { frame = frame, name = name }; return env.settingsCategory end,
    RegisterAddOnCategory = function(c) env.settingsRegistered = c end,
  }
  SettingsPanel = Stub("SettingsPanel")
  HideUIPanel = function() end
  ReloadUI = function() env.reloads = env.reloads + 1 end
  UISpecialFrames = {}
  tinsert = table.insert
  BACKDROP_DARK_DIALOG_32_32 = {}
  SlashCmdList = {}
  strsplit = function(sep, s) return s:match("^(%S*)%s*(.-)$") end
  strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
  CopyTable = function(t) local r = {} for k, v in pairs(t) do r[k] = type(v) == "table" and CopyTable(v) or v end return r end
  date = os.date
  print = function(...) env.printed = (env.printed or "") .. table.concat({ ... }, " ") .. "\n" end

  -- party frames
  PartyFrame = nil
  for i = 1, 5 do _G["PartyMemberFrame" .. i] = nil; _G["CompactPartyFrameMember" .. i] = nil end
  env.partyFrames = {}
  if opts.party == "party" or opts.party == "compact" then
    PartyFrame = Stub("PartyFrame")
    for i = 1, 4 do
      local f = Stub("PartyMemberFrame"); f.unit = "party" .. i; f.shown = opts.party == "party"
      PartyFrame["MemberFrame" .. i] = f
      if opts.party == "party" then env.partyFrames["party" .. i] = f end
    end
  end
  if opts.party == "compact" then
    local units = { "player", "party3", "party1", "party4", "party2" } -- sorted by role/group
    for n, u in ipairs(units) do
      local f = Stub("CompactUnitFrame"); f.unit = u
      _G["CompactPartyFrameMember" .. n] = f
      env.partyFrames[u] = f
    end
  end

  FarseerDB = opts.db
  MaelstromAlertDB = opts.oldDB

  env.ns = {}
  local toc = assert(io.open("Farseer.toc")):read("*a")
  for line in toc:gmatch("[^\r\n]+") do
    if line:match("%.lua$") and not line:match("^#") then
      assert(loadfile(line))("Farseer", env.ns)
    end
  end
  env.ev = env.ns.eventFrame
  env.slash = SlashCmdList.FARSEER

  function env.fire(event, ...) scripts[env.ev].OnEvent(env.ev, event, ...) end
  function env.click(f) assert(scripts[f] and scripts[f].OnClick, "no OnClick")(f, "LeftButton") end
  function env.script(f, name, ...) assert(scripts[f] and scripts[f][name], "no " .. name)(f, ...) end
  -- container for a slot key
  function env.slot(key)
    for _, c in ipairs(containers) do if rawget(c, "slotKey") == key then return c end end
  end
  -- every built engine frame: containers and all their ancestors below UIParent
  function env.engine()
    local set = {}
    for _, c in ipairs(containers) do
      local f = c
      while f and f ~= UIParent do set[f] = true; f = rawget(f, "parent") end
    end
    return set
  end
  -- the plain box an indicator's engine frames hang from (container -> host -> parent -> box)
  function env.box(container) return container.parent.parent.parent end

  env.fire("PLAYER_LOGIN")
  return env
end

-- tiny check helper
function H.checker()
  local c = { fails = 0 }
  function c.check(cond, msg) if not cond then c.fails = c.fails + 1; io.write("FAIL ", msg, "\n") end end
  function c.done()
    io.write(c.fails == 0 and "PASS\n" or ("FAILED " .. c.fails .. "\n"))
    os.exit(c.fails == 0 and 0 or 1)
  end
  return c
end

return H
