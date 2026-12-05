-- Shingle: small shared helpers.
local ADDON, ns = ...
ns = ns or {}

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (GetMeta and GetMeta(ADDON, "Version")) or "2.1.0"
ns.COLOR = "ffd9a441" -- warm brass

local interface = (GetBuildInfo and select(4, GetBuildInfo())) or 0
ns.IS_FOREVER = interface >= 16000 and interface < 20000

-- Forever hides some values from addons ("secret values"); anything read from
-- the game is checked before use.
local issecret = issecretvalue
function ns.Str(v)
  if v == nil or type(v) ~= "string" or (issecret and issecret(v)) then return nil end
  return v
end
function ns.Num(v)
  if v == nil or type(v) ~= "number" or (issecret and issecret(v)) then return nil end
  return v
end

function ns.Print(msg)
  print("|c" .. ns.COLOR .. "Shingle|r: " .. tostring(msg))
end

function ns.Trim(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- A character's name. On Forever, UnitName returns first and last name
-- ("Shadow", "Cabinet"); elsewhere the second value is the realm.
function ns.UnitKey(unit)
  local ok, first, second = pcall(UnitName, unit or "player")
  if not ok then return nil end
  first, second = ns.Str(first), ns.Str(second)
  if not first or first == "" or first == UNKNOWNOBJECT then return nil end
  if ns.IS_FOREVER and second and second ~= "" then return first .. " " .. second end
  return first
end

function ns.Ago(t)
  if not t then return "never" end
  local d = math.max(0, time() - t)
  if d < 90 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. " min ago" end
  if d < 86400 then return math.floor(d / 3600) .. " h ago" end
  return math.floor(d / 86400) .. " d ago"
end

_G.ShingleNS = ns -- for /dump
return ns
