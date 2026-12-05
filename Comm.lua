-- Shingle: sharing signs with guildmates who also run Shingle, through hidden
-- addon messages on the guild channel (nothing appears in chat).
--
--   W                          who has a sign? (sent at login)
--   H  key  stamp              I have a sign for <key>, last changed <stamp>
--   Q  key  stamp              please send <key> (I have <stamp>)
--   D  key  stamp  seq  total  chunk     the sign itself, in pieces
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local PREFIX = "Shingle"
local CHUNK = 170
local Comm = {}
ns.Comm = Comm

------------------------------------------------------------------------------
-- Serialising a sign
------------------------------------------------------------------------------
local ESC = "[%%~%^`|\t\n\r,:]"
local function esc(s)
  s = tostring(s == nil and "" or s)
  return (s:gsub(ESC, function(ch) return string.format("%%%02X", ch:byte()) end))
end
local function unesc(s)
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function split(s, sep)
  local out, i = {}, 1
  while true do
    local j = s:find(sep, i, true)
    if not j then out[#out + 1] = s:sub(i); break end
    out[#out + 1] = s:sub(i, j - 1)
    i = j + 1
  end
  return out
end
local function num(s) return tonumber(s) end
local function flag(b) return b and "1" or "" end

function Comm.Encode(c, key)
  local parts = {}
  local sign = c.sign or {}
  local rule = sign.rule or {}
  parts[1] = table.concat({ esc(key), esc(c.class), esc(c.classFile), esc(c.level), esc(c.race), esc(c.guild),
    esc(c.faction), esc(c.updated), esc(sign.note), esc(rule.guild), esc(rule.public) }, "~")
  for prof, p in pairs(c.profs or {}) do
    if not p.hide then
      local ids = {}
      for id, e in pairs(p.recipes or {}) do
        local visible = ns.OfferFor(c.offers and c.offers[id], "guild")
        if visible then ids[#ids + 1] = id .. ":" .. (e.item or "") .. ":" .. (e.d or "") end
      end
      table.sort(ids)
      parts[#parts + 1] = table.concat({ "P", esc(prof), esc(p.skill), esc(p.max), table.concat(ids, ",") }, "~")
    end
  end
  for id, t in pairs(c.cds or {}) do
    local p = c.profs and c.profs[t.prof]
    if not (p and p.hide) then
      parts[#parts + 1] = table.concat({ "C", id, esc(t.ready), esc(t.len), esc(t.prof) }, "~")
    end
  end
  for id, o in pairs(c.offers or {}) do
    if ns.IsFeatured(o) or o.mats or o.gonly then
      parts[#parts + 1] = table.concat({ "O", id, flag(o.star), esc(o.g), esc(o.p), esc(o.mats), flag(o.gonly) }, "~")
    end
  end
  return table.concat(parts, "`")
end

function Comm.Decode(s)
  local sections = split(s, "`")
  local h = split(sections[1] or "", "~")
  local key = unesc(h[1] or "")
  if key == "" then return nil end
  local c = ns.NewChar(key)
  c.class, c.classFile = unesc(h[2] or ""), unesc(h[3] or "")
  c.level, c.race, c.guild = num(unesc(h[4] or "")), unesc(h[5] or ""), unesc(h[6] or "")
  c.faction, c.updated = unesc(h[7] or ""), num(unesc(h[8] or ""))
  c.sign.note, c.sign.rule.guild, c.sign.rule.public = unesc(h[9] or ""), unesc(h[10] or ""), unesc(h[11] or "")
  for i = 2, #sections do
    local f = split(sections[i], "~")
    if f[1] == "P" then
      local p = { skill = num(unesc(f[3] or "")), max = num(unesc(f[4] or "")), recipes = {} }
      for _, rec in ipairs(f[5] ~= "" and split(f[5] or "", ",") or {}) do
        local id, item, d = rec:match("^(%d+):(%d*):(%d*)$")
        if id then p.recipes[tonumber(id)] = { item = tonumber(item), d = tonumber(d) } end
      end
      p.count = 0
      for _ in pairs(p.recipes) do p.count = p.count + 1 end
      c.profs[unesc(f[2] or "?")] = p
    elseif f[1] == "C" and tonumber(f[2]) then
      c.cds[tonumber(f[2])] = { ready = num(unesc(f[3] or "")), len = num(unesc(f[4] or "")), prof = unesc(f[5] or "") }
    elseif f[1] == "O" and tonumber(f[2]) then
      c.offers[tonumber(f[2])] = { star = f[3] == "1" or nil, g = unesc(f[4] or ""), p = unesc(f[5] or ""),
        mats = (f[6] and f[6] ~= "") and unesc(f[6]) or nil, gonly = f[7] == "1" or nil }
    end
  end
  return c, key
end

Comm.esc, Comm.unesc, Comm.split = esc, unesc, split

------------------------------------------------------------------------------
-- Sending, gently: a small burst then about one message a second, and never
-- while chat is locked (combat, encounters).
------------------------------------------------------------------------------
local queue, tokens, lastRefill, backoff = {}, 6, 0, 0
local ticker

local function SendNow(msg)
  local api = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  if not api then return true end
  local ok, res = pcall(api, PREFIX, msg, "GUILD")
  if not ok then return true end -- give up on that one
  if res == nil or res == true or res == 0 then return true end
  local E = Enum and Enum.SendAddonMessageResult
  if E and res == E.Success then return true end
  return false -- throttled or blocked: try again later
end

local function Pump()
  local now = GetTime()
  if now < backoff then return end
  tokens = math.min(6, tokens + (now - lastRefill) / 1.2)
  lastRefill = now
  while #queue > 0 and tokens >= 1 do
    if ns.ChatLocked() or not (IsInGuild and IsInGuild()) then return end
    local msg = queue[1]
    if SendNow(msg) then
      table.remove(queue, 1)
      tokens = tokens - 1
    else
      backoff = now + 3
      return
    end
  end
  if #queue == 0 and ticker then ticker:Cancel(); ticker = nil end
end

local function Send(msg)
  if #msg > 255 then return end
  queue[#queue + 1] = msg
  if not ticker then ticker = C_Timer.NewTicker(0.25, Pump) end
end

------------------------------------------------------------------------------
-- Which of my signs I share: shown, and in the guild I'm in now.
------------------------------------------------------------------------------
local function MyGuild()
  local me = ns.Me()
  return me and me.guild
end

local function Shareable(key)
  local db = ns.db
  if not (db and db.opts.share) then return nil end
  local c = db.chars[key]
  local g = MyGuild()
  if not c or not g or c.guild ~= g or not (c.sign and c.sign.show ~= false) then return nil end
  if not next(c.profs or {}) then return nil end
  return c
end

local function MySharedKeys()
  local out = {}
  for key in pairs(ns.db and ns.db.chars or {}) do
    if Shareable(key) then out[#out + 1] = key end
  end
  return out
end

local function Announce(key)
  local c = Shareable(key)
  if c then Send(table.concat({ "H", esc(key), tostring(c.updated or 0) }, "\t")) end
end

local lastData = {}
local function SendSign(key)
  local c = Shareable(key)
  if not c then return end
  local stamp = tostring(c.updated or 0)
  local tag = key .. "@" .. stamp
  if lastData[tag] and GetTime() - lastData[tag] < 20 then return end
  lastData[tag] = GetTime()
  local payload = Comm.Encode(c, key)
  local total = math.ceil(#payload / CHUNK)
  for i = 1, total do
    Send(table.concat({ "D", esc(key), stamp, tostring(i), tostring(total), payload:sub((i - 1) * CHUNK + 1, i * CHUNK) }, "\t"))
  end
end

------------------------------------------------------------------------------
-- Receiving
------------------------------------------------------------------------------
local pendingQ, partial = {}, {}

local function Request(key, stamp)
  local tag = key .. "@" .. stamp
  if pendingQ[tag] then return end
  pendingQ[tag] = true
  -- wait a moment: if someone else asks first, their answer reaches us too
  C_Timer.After(0.5 + math.random() * 2.5, function()
    if pendingQ[tag] then
      pendingQ[tag] = nil
      local have = ns.db.guild[key]
      if not have or (have.updated or 0) < tonumber(stamp) then
        Send(table.concat({ "Q", esc(key), stamp }, "\t"))
      end
    end
  end)
end

local function Store(c, key, sender)
  if ns.db.chars[key] then return end -- one of mine
  local old = ns.db.guild[key]
  if old and (old.updated or 0) > (c.updated or 0) then return end
  c.seen, c.from = time(), sender
  -- names travel as IDs; look them up here so the saved copy (and the
  -- companion app's guild directory) has readable names
  for _, p in pairs(c.profs) do
    for id, e in pairs(p.recipes or {}) do
      local n = ns.RecipeName(id)
      if not n:find("^Recipe ") then e.n = n end
    end
  end
  for id, t in pairs(c.cds) do
    local n = ns.RecipeName(id)
    if not n:find("^Recipe ") then t.n = n end
  end
  ns.db.guild[key] = c
  ns.Fire("guild", key, c)
end

function Comm.OnMessage(prefix, text, channel, sender)
  if prefix ~= PREFIX or channel ~= "GUILD" then return end
  text, sender = ns.Str(text), ns.Str(sender)
  if not text or not sender or not ns.db then return end
  if ns.SameName(sender, ns.myKey) then return end
  local f = split(text, "\t")
  local kind = f[1]
  if kind == "W" then
    for _, key in ipairs(MySharedKeys()) do
      C_Timer.After(1 + math.random() * 7, function() Announce(key) end)
    end
  elseif kind == "H" and f[2] and tonumber(f[3]) then
    local key = unesc(f[2])
    if ns.db.chars[key] then return end
    local have = ns.db.guild[key]
    if have then have.seen = time() end
    if not have or (have.updated or 0) < tonumber(f[3]) then Request(key, f[3]) end
  elseif kind == "Q" and f[2] then
    local key = unesc(f[2])
    pendingQ[key .. "@" .. (f[3] or "")] = nil
    for k in pairs(pendingQ) do if k:find(key .. "@", 1, true) == 1 then pendingQ[k] = nil end end
    if Shareable(key) then C_Timer.After(0.2 + math.random(), function() SendSign(key) end) end
  elseif kind == "D" and #f >= 6 then
    local key, stamp, seq, total = unesc(f[2]), f[3], tonumber(f[4]), tonumber(f[5])
    if not (seq and total) or total > 60 then return end
    local chunk = table.concat(f, "\t", 6) -- chunks never contain tabs, but be safe
    local tag = sender .. "|" .. key .. "|" .. stamp
    local buf = partial[tag]
    if not buf or buf.total ~= total then buf = { total = total, parts = {}, n = 0 }; partial[tag] = buf end
    buf.t = GetTime()
    if not buf.parts[seq] then buf.parts[seq] = chunk; buf.n = buf.n + 1 end
    if buf.n == total then
      partial[tag] = nil
      local ok, c, k = pcall(Comm.Decode, table.concat(buf.parts))
      if ok and c and k == key then Store(c, key, sender) end
    end
    for t, b in pairs(partial) do if GetTime() - b.t > 90 then partial[t] = nil end end
  end
end

------------------------------------------------------------------------------
-- Wiring
------------------------------------------------------------------------------
local announceTimer
function Comm.Init()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
  elseif RegisterAddonMessagePrefix then
    RegisterAddonMessagePrefix(PREFIX)
  end
  -- your sign changed: tell the guild in a little while (edits come in bursts)
  ns.On("changed", function(c, why)
    if not ns.db.opts.share or why == "login" then return end
    if announceTimer then announceTimer:Cancel() end
    announceTimer = C_Timer.NewTimer(15, function()
      announceTimer = nil
      for _, key in ipairs(MySharedKeys()) do Announce(key) end
    end)
  end)
end

function Comm.Hello()
  if not (ns.db and ns.db.opts.share) then return end
  pcall(ns.UpdateIdentity)
  if not (IsInGuild and IsInGuild()) then return end
  Send("W")
  for _, key in ipairs(MySharedKeys()) do Announce(key) end
end

-- Guildmates' signs in your current guild, newest first.
function Comm.GuildSigns()
  local g = MyGuild()
  local out = {}
  for key, c in pairs(ns.db and ns.db.guild or {}) do
    if g and c.guild == g then out[#out + 1] = { key = key, c = c } end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end
