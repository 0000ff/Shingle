-- Minimal stand-ins for the WoW API, enough to run Shingle's logic in plain Lua 5.1.
NOW = 1796400000
CLOCK = 1000
function time() return NOW end
function GetTime() return CLOCK end
function GetBuildInfo() return "1.60.1", "99999", "Nov 1 2026", 16001 end
function UnitName(unit) if unit == "player" then return "Shadow", "Cabinet" end end
function GetRealmName() return "CAMWOW AU1 Realm 1 PvE" end
function UnitClass() return "Mage", "MAGE" end
function UnitLevel() return 60 end
function UnitRace() return "Troll" end
function UnitFactionGroup() return "Horde" end
function IsInGuild() return true end
function GetGuildInfo() return "Cabal" end
function InCombatLockdown() return false end
function GetCVarBool() return true end
function PlaySound() end
SOUNDKIT = {}
UIParent = {}
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert = table.insert
issecretvalue = function(v) return v == "SECRET" end
OUTBOX = {}
TIMERS = {}
C_Timer = {
  After = function(d, fn) TIMERS[#TIMERS + 1] = fn end,
  NewTimer = function(d, fn) local t = { Cancel = function(self) self.dead = true end }; TIMERS[#TIMERS + 1] = function() if not t.dead then fn() end end; return t end,
  NewTicker = function(d, fn) local t = { Cancel = function(self) self.dead = true end, fn = fn }; TICKERS = TICKERS or {}; TICKERS[#TICKERS + 1] = t; return t end,
}
function RunTimers()
  local n = 0
  while #TIMERS > 0 and n < 1000 do
    local fn = table.remove(TIMERS, 1); fn(); n = n + 1
  end
  for _, t in ipairs(TICKERS or {}) do
    for i = 1, 200 do if t.dead then break end CLOCK = CLOCK + 1.5; t.fn() end
  end
end
C_ChatInfo = {
  RegisterAddonMessagePrefix = function() end,
  SendAddonMessage = function(prefix, msg, channel) OUTBOX[#OUTBOX + 1] = msg; return 0 end,
  InChatMessagingLockdown = function() return false end,
}
local SPELLS = { [17635] = "Flask of the Titans", [17571] = "Elixir of the Mongoose", [17187] = "Transmute: Arcanite",
  [2330] = "Minor Healing Potion", [18560] = "Mooncloth", [11480] = "Transmute: Mithril to Truesilver" }
C_Spell = { GetSpellName = function(id) return SPELLS[id] end }

-- frames: accept any call, remember scripts
local FrameMT = {}
FrameMT.__index = function(t, k)
  return function(self, ...)
    if k == "SetScript" then local name, fn = ...; rawset(self, "_s_" .. name, fn) end
    if k == "GetAttribute" then return rawget(self, "_attr") end
    if k == "SetAttribute" then local a, v = ...; if a == "type" then rawset(self, "_attr", v) end end
    if k == "CreateFontString" or k == "CreateTexture" then return setmetatable({}, FrameMT) end
    if k == "IsShown" then return rawget(self, "_shown") end
    if k == "Show" then rawset(self, "_shown", true) end
    if k == "Hide" then rawset(self, "_shown", false) end
    return nil
  end
end
function CreateFrame() return setmetatable({}, FrameMT) end
