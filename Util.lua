-- Shingle: shared helpers. Everything here is safe to call at load time.
local ADDON, ns = ...
ns = ns or {}

local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (GetMeta and GetMeta(ADDON, "Version")) or "1.0.0"
ns.NAME = "Shingle"
ns.COLOR = "ffd9a441" -- warm brass, the sign's colour

local interface = (GetBuildInfo and select(4, GetBuildInfo())) or 0
ns.IS_FOREVER = interface >= 16000 and interface < 20000

------------------------------------------------------------------------------
-- Secret values: Forever hides some values from addons in combat and in
-- instances. Anything that came from an event or a unit query is checked.
------------------------------------------------------------------------------
local issecret = issecretvalue
function ns.IsSecret(v)
  return issecret ~= nil and issecret(v) == true
end
-- a plain, readable string, or nil
function ns.Str(v)
  if v == nil or ns.IsSecret(v) or type(v) ~= "string" then return nil end
  return v
end
function ns.Num(v)
  if v == nil or ns.IsSecret(v) or type(v) ~= "number" then return nil end
  return v
end

function ns.Print(msg)
  print("|c" .. ns.COLOR .. "Shingle|r: " .. tostring(msg))
end

function ns.Trim(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

------------------------------------------------------------------------------
-- Names. On Forever, UnitName returns first and last name ("Shadow", "Cabinet");
-- on other clients the second value is the realm. A character key is the
-- display name, e.g. "Shadow Cabinet".
------------------------------------------------------------------------------
function ns.UnitKey(unit)
  local ok, first, second = pcall(UnitName, unit or "player")
  if not ok then return nil end
  first, second = ns.Str(first), ns.Str(second)
  if not first or first == "" or first == UNKNOWNOBJECT then return nil end
  if ns.IS_FOREVER and second and second ~= "" then return first .. " " .. second end
  return first
end

-- Loose comparison for names that arrive in different shapes from chat,
-- roster and addon messages: "Shadow Cabinet", "Shadow-Cabinet", "Shadow Cabinet-Realm".
function ns.NormName(s)
  s = ns.Str(s)
  if not s then return "" end
  local realm = ns.Str(GetRealmName and GetRealmName() or nil)
  if realm and realm ~= "" then
    local r = realm:gsub("%s", "")
    local base, suffix = s:match("^(.-)%-([^%-]+)$")
    if base and suffix and suffix:gsub("%s", ""):lower() == r:lower() then s = base end
  end
  return (s:lower():gsub("[%s%-'%.]", ""))
end

function ns.SameName(a, b)
  local x, y = ns.NormName(a), ns.NormName(b)
  return x ~= "" and x == y
end

------------------------------------------------------------------------------
-- Time
------------------------------------------------------------------------------
function ns.Left(sec)
  sec = math.max(0, math.floor(sec or 0))
  if sec >= 86400 then return string.format("%dd %dh", sec / 86400, (sec % 86400) / 3600) end
  if sec >= 3600 then return string.format("%dh %dm", sec / 3600, (sec % 3600) / 60) end
  if sec >= 60 then return string.format("%dm", math.ceil(sec / 60)) end
  return "<1m"
end

function ns.Ago(t)
  if not t then return "never" end
  local d = time() - t
  if d < 90 then return "just now" end
  return ns.Left(d) .. " ago"
end

------------------------------------------------------------------------------
-- Prices are free text so "free", "tip" and "5g + mats" all work; a bare
-- number is gold.
------------------------------------------------------------------------------
function ns.FormatPrice(s)
  s = ns.Trim(s)
  if s == "" then return nil end
  local n = s:match("^(%d+%.?%d*)%s*[gG]?$")
  if n then return n .. "g" end
  return s
end

ns.MATS = { own = "your mats", incl = "mats incl." }
ns.MATS_ORDER = { nil, "own", "incl" }

-- A recipe is "featured" (listed by name, near the top) when starred or priced.
function ns.IsFeatured(offer)
  return offer ~= nil and (offer.star == true or ns.Trim(offer.g) ~= "" or ns.Trim(offer.p) ~= "")
end

-- What one audience ("guild" or "public") sees for an offer.
-- Returns visible, priceText (nil when no price).
function ns.OfferFor(offer, audience)
  if not offer then return true, nil end
  if audience ~= "guild" and offer.gonly then return false, nil end
  local price
  if audience == "guild" then
    price = ns.FormatPrice(offer.g) or ns.FormatPrice(offer.p)
  else
    price = ns.FormatPrice(offer.p)
  end
  return true, price
end

function ns.OfferText(offer, audience)
  local visible, price = ns.OfferFor(offer, audience)
  if not visible then return nil end
  local mats = offer and ns.MATS[offer.mats or ""]
  if price and mats then return price .. ", " .. mats end
  return price or mats
end

------------------------------------------------------------------------------
-- Small callback hub: data changed -> UI, comm, tooltips listen.
------------------------------------------------------------------------------
ns.listeners = {}
function ns.On(name, fn)
  ns.listeners[name] = ns.listeners[name] or {}
  table.insert(ns.listeners[name], fn)
end
function ns.Fire(name, ...)
  for _, fn in ipairs(ns.listeners[name] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then ns.Print("error (" .. name .. "): " .. tostring(err)) end
  end
end

-- Chat is locked for addons in combat and during encounters.
function ns.ChatLocked()
  if InCombatLockdown and InCombatLockdown() then return true end
  local info = C_ChatInfo
  if info and info.InChatMessagingLockdown then
    local ok, locked = pcall(info.InChatMessagingLockdown)
    if ok and locked and not ns.IsSecret(locked) then return true end
  end
  if IsEncounterInProgress and IsEncounterInProgress() then return true end
  return false
end

_G.ShingleNS = ns -- for /dump and other addons
return ns
