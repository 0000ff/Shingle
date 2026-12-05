-- Shingle: what a sign says. Pure functions over the saved data, used by the
-- chat replies, the guild post, the in-game preview and "copy for Discord".
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local GATHERING = { Mining = true, Herbalism = true, Skinning = true, Fishing = true }
ns.GATHERING = GATHERING

------------------------------------------------------------------------------
-- Names of recipes we only know by ID (guildmates' signs)
------------------------------------------------------------------------------
local nameCache = {}
function ns.RecipeName(id, e)
  if e and e.n then return e.n end
  if nameCache[id] then return nameCache[id] end
  local name
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok then name = ns.Str(n) end
  elseif GetSpellInfo then
    local ok, n = pcall(GetSpellInfo, id)
    if ok then name = ns.Str(n) end
  end
  if name then nameCache[id] = name end
  return name or ("Recipe " .. tostring(id))
end

------------------------------------------------------------------------------
-- Ordering
------------------------------------------------------------------------------
-- Professions to show: crafting ones by skill, then gathering ones.
function ns.ProfList(c, includeHidden)
  local list = {}
  for name, p in pairs(c.profs or {}) do
    if includeHidden or not p.hide then list[#list + 1] = name end
  end
  table.sort(list, function(a, b)
    local ga, gb = GATHERING[a] and 1 or 0, GATHERING[b] and 1 or 0
    if ga ~= gb then return ga < gb end
    local sa, sb = (c.profs[a].skill or 0), (c.profs[b].skill or 0)
    if sa ~= sb then return sa > sb end
    return a < b
  end)
  return list
end

-- Recipes of one profession, hardest first (orange, yellow, green, grey), by name.
-- audience nil = everything (the editor); "guild"/"public" drops what that
-- audience shouldn't see.
function ns.RecipeList(c, prof, audience)
  local p = c.profs and c.profs[prof]
  local list = {}
  if not p or not p.recipes then return list end
  for id, e in pairs(p.recipes) do
    local offer = c.offers and c.offers[id]
    local visible = true
    if audience then visible = ns.OfferFor(offer, audience) end
    if visible then
      list[#list + 1] = { id = id, e = e, offer = offer, name = ns.RecipeName(id, e), d = e.d or 1 }
    end
  end
  table.sort(list, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    return a.name < b.name
  end)
  return list
end

function ns.CooldownList(c)
  local list = {}
  for id, t in pairs(c.cds or {}) do
    local p = c.profs and c.profs[t.prof]
    if not (p and p.hide) then list[#list + 1] = { id = id, t = t, name = t.n or ns.RecipeName(id) } end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

local function ShortCd(name)
  return (name:gsub("^Transmute: ", ""))
end
ns.ShortCd = ShortCd

------------------------------------------------------------------------------
-- Which characters answer: the one you're on first, then alts with a sign.
------------------------------------------------------------------------------
function ns.SignChars(includeAlts)
  local out, me = {}, ns.myKey
  local db = ns.db
  if not db then return out end
  if me and db.chars[me] then out[1] = { key = me, c = db.chars[me] } end
  if includeAlts then
    local alts = {}
    for key, c in pairs(db.chars) do
      if key ~= me and c.sign and c.sign.show ~= false and next(c.profs or {}) then alts[#alts + 1] = key end
    end
    table.sort(alts)
    for _, key in ipairs(alts) do out[#out + 1] = { key = key, c = db.chars[key] } end
  end
  return out
end

------------------------------------------------------------------------------
-- Searching (chat replies, guild directory)
------------------------------------------------------------------------------
local function Words(q)
  local words = {}
  for w in ns.Trim(q):lower():gmatch("%S+") do words[#words + 1] = w end
  return words
end

local function Matches(name, words)
  local l = name:lower()
  for _, w in ipairs(words) do
    if not l:find(w, 1, true) then return false end
  end
  return true
end
ns.Matches = Matches

-- Results: { key, c, prof, id, name, offer, cd }
function ns.Search(chars, query, audience)
  local words, out = Words(query), {}
  if #words == 0 then return out end
  for order, ch in ipairs(chars) do
    for _, prof in ipairs(ns.ProfList(ch.c)) do
      for _, r in ipairs(ns.RecipeList(ch.c, prof, audience)) do
        if Matches(r.name, words) then
          out[#out + 1] = { key = ch.key, c = ch.c, prof = prof, id = r.id, name = r.name, offer = r.offer,
            cd = ch.c.cds and ch.c.cds[r.id], order = order, featured = ns.IsFeatured(r.offer) }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    if a.featured ~= b.featured then return a.featured end
    return a.name < b.name
  end)
  return out
end

------------------------------------------------------------------------------
-- Chat replies. Forever sends chat only from a click, so these are offered on
-- a toast with a Send button. 240 characters leaves room for "/r ".
------------------------------------------------------------------------------
ns.REPLY_MAX = 240

local function Append(buf, piece, max)
  local cur = table.concat(buf)
  if #cur + #piece > max then return false end
  buf[#buf + 1] = piece
  return true
end

local function ProfSummary(c)
  local parts = {}
  for _, prof in ipairs(ns.ProfList(c)) do
    local p = c.profs[prof]
    if not GATHERING[prof] then parts[#parts + 1] = prof .. (p.skill and (" " .. p.skill) or "") end
  end
  return table.concat(parts, ", ")
end
ns.ProfSummary = ProfSummary

local function CdState(t, now)
  local left = (t.ready or 0) - now
  if left <= 0 then return "ready" end
  return "in " .. ns.Left(left)
end

function ns.CooldownReply(chars)
  local now, bits = time(), {}
  for _, ch in ipairs(chars) do
    for _, cd in ipairs(ns.CooldownList(ch.c)) do
      local who = ch.key ~= ns.myKey and (" (" .. ch.key .. ")") or ""
      bits[#bits + 1] = ShortCd(cd.name) .. " " .. CdState(cd.t, now) .. who
    end
  end
  if #bits == 0 then return "No crafting cooldowns tracked." end
  local buf = { "Cooldowns: " }
  for i, b in ipairs(bits) do
    if not Append(buf, (i > 1 and " / " or "") .. b, ns.REPLY_MAX - 12) then
      Append(buf, string.format(" +%d more", #bits - i + 1), ns.REPLY_MAX); break
    end
  end
  return table.concat(buf)
end

function ns.SummaryReply(chars, audience, trigger)
  local buf, now = {}, time()
  local first = true
  for _, ch in ipairs(chars) do
    local s = ProfSummary(ch.c)
    if s ~= "" then
      local piece = first and ("I craft " .. s) or (" / alt " .. ch.key .. ": " .. s)
      if not Append(buf, piece, ns.REPLY_MAX - 60) then break end
      first = false
    end
  end
  if first then return "I don't have any crafting professions on my sign yet." end
  local ready = {}
  for _, ch in ipairs(chars) do
    for _, cd in ipairs(ns.CooldownList(ch.c)) do
      if (cd.t.ready or 0) <= now then ready[#ready + 1] = ShortCd(cd.name) end
    end
  end
  if #ready > 0 then Append(buf, ". Ready now: " .. table.concat(ready, ", "), ns.REPLY_MAX - 45) end
  local rule = chars[1] and chars[1].c.sign and chars[1].c.sign.rule
  rule = rule and ns.Trim(audience == "guild" and (rule.guild ~= "" and rule.guild or rule.public) or rule.public)
  if rule and rule ~= "" then Append(buf, ". " .. rule, ns.REPLY_MAX - 40) end
  Append(buf, ". Ask: " .. (trigger or "!craft") .. " <item>", ns.REPLY_MAX)
  return table.concat(buf)
end

function ns.SearchReply(chars, query, audience)
  local found = ns.Search(chars, query, audience)
  if #found == 0 then
    local s = chars[1] and ProfSummary(chars[1].c) or ""
    return string.format('Sorry, I can\'t make "%s".%s', ns.Trim(query):sub(1, 40), s ~= "" and (" I do " .. s .. ".") or "")
  end
  local buf, now, shown = {}, time(), 0
  for i, r in ipairs(found) do
    local bits = {}
    local offer = ns.OfferText(r.offer, audience)
    if offer then bits[#bits + 1] = offer end
    if r.key ~= ns.myKey then bits[#bits + 1] = "on " .. r.key end
    if r.cd and (r.cd.ready or 0) > now then bits[#bits + 1] = "cooldown " .. ns.Left(r.cd.ready - now) end
    local piece = r.name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
    if not Append(buf, (i > 1 and " / " or "") .. piece, ns.REPLY_MAX - 12) then break end
    shown = shown + 1
  end
  if shown < #found then Append(buf, string.format(" +%d more", #found - shown), ns.REPLY_MAX) end
  return table.concat(buf)
end

-- The whole answer to "!craft <query>".
function ns.BuildReply(query, audience)
  local chars = ns.SignChars(ns.db and ns.db.opts.alts)
  local q = ns.Trim(query):lower()
  local trigger = ns.db and ns.db.opts.trigger or "!craft"
  if q == "" or q == "help" or q == "?" then return ns.SummaryReply(chars, audience, trigger) end
  if q == "cd" or q == "cds" or q == "cooldown" or q == "cooldowns" then return ns.CooldownReply(chars) end
  return ns.SearchReply(chars, q, audience)
end

-- One line for guild chat advertising the sign.
function ns.GuildPostLine(c, key)
  local buf = { "[Shingle] " .. ((key and key ~= ns.myKey) and (key .. ": ") or "") }
  local s = ProfSummary(c)
  if s == "" then return nil end
  Append(buf, s, ns.REPLY_MAX)
  local now, ready, featured = time(), {}, {}
  for _, cd in ipairs(ns.CooldownList(c)) do
    if (cd.t.ready or 0) <= now then ready[#ready + 1] = ShortCd(cd.name) end
  end
  if #ready > 0 then Append(buf, " | Ready: " .. table.concat(ready, ", "), ns.REPLY_MAX - 60) end
  for _, prof in ipairs(ns.ProfList(c)) do
    for _, r in ipairs(ns.RecipeList(c, prof, "guild")) do
      if ns.IsFeatured(r.offer) then
        local _, price = ns.OfferFor(r.offer, "guild")
        featured[#featured + 1] = r.name .. (price and (" " .. price) or "")
      end
    end
  end
  for i, f in ipairs(featured) do
    if not Append(buf, (i == 1 and " | " or ", ") .. f, ns.REPLY_MAX - 32) then break end
  end
  Append(buf, " | whisper me " .. ((ns.db and ns.db.opts.trigger) or "!craft") .. " <item>", ns.REPLY_MAX)
  return table.concat(buf)
end

------------------------------------------------------------------------------
-- The line that says what an item does ("Use: ...", "Equip: ...") or an enchant's text.
function ns.MainEffect(id, e)
  local db = ns.db
  if not (db and e) then return nil end
  local fx = e.item and db.items and db.items[e.item] and db.items[e.item].fx
  if not e.item then fx = db.spells and db.spells[id] and db.spells[id].fx end
  if not fx then return nil end
  for _, l in ipairs(fx) do
    if l:find("^Use:") or l:find("^Equip:") or l:find("^Chance on hit:") then return l end
  end
  return not e.item and fx[1] or nil
end

-- "Requires Level N" from the item's tooltip, or nil.
function ns.RequiredLevel(e)
  local db = ns.db
  local it = e and e.item and db and db.items and db.items[e.item]
  for _, l in ipairs(it and it.fx or {}) do
    local n = l:match("^Requires Level (%d+)")
    if n then return tonumber(n) end
  end
  return nil
end

-- Discord text for "copy for Discord" (the companion app builds richer embeds
-- from the same data). <t:...:R> is Discord's live countdown.
------------------------------------------------------------------------------
local DISCORD_MAX = 1990

function ns.DiscordText(c, key, audience)
  local lines, now = {}, time()
  local profs = {}
  for _, prof in ipairs(ns.ProfList(c)) do
    local p = c.profs[prof]
    profs[#profs + 1] = prof .. (p.skill and (" " .. p.skill) or "")
  end
  lines[#lines + 1] = "**" .. key .. "**" .. (#profs > 0 and (" - " .. table.concat(profs, " · ")) or "")
  local rule = c.sign and c.sign.rule or {}
  local r = ns.Trim(audience == "guild" and (ns.Trim(rule.guild) ~= "" and rule.guild or rule.public) or rule.public)
  if r ~= "" then lines[#lines + 1] = "*" .. r .. "*" end
  local note = c.sign and ns.Trim(c.sign.note) or ""
  if note ~= "" then lines[#lines + 1] = note end

  local cds = ns.CooldownList(c)
  if #cds > 0 then
    lines[#lines + 1] = "__Cooldowns__"
    for _, cd in ipairs(cds) do
      if (cd.t.ready or 0) <= now then
        lines[#lines + 1] = ":white_check_mark: " .. cd.name .. " - ready"
      else
        lines[#lines + 1] = ":hourglass: " .. cd.name .. " - ready <t:" .. math.floor(cd.t.ready) .. ":R>"
      end
    end
  end

  -- the recipes ticked for Discord, under their headings, with level and reagents
  local heads, order = {}, {}
  for _, prof in ipairs(ns.ProfList(c)) do
    if not GATHERING[prof] then
      for _, rc in ipairs(ns.RecipeList(c, prof, audience)) do
        if rc.offer and rc.offer.star then
          local key, label = ns.HeadingOf(c, prof, rc.id, rc.e)
          if not heads[key] then heads[key] = { label = label, list = {} }; order[#order + 1] = key end
          table.insert(heads[key].list, rc)
        end
      end
    end
  end
  table.sort(order)
  for _, key in ipairs(order) do
    local h = heads[key]
    table.sort(h.list, function(a, b)
      local la, lb = ns.RequiredLevel(a.e) or 0, ns.RequiredLevel(b.e) or 0
      if la ~= lb then return la > lb end
      return a.name < b.name
    end)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "__**" .. h.label .. "**__"
    for _, rc in ipairs(h.list) do
      local lvl = ns.RequiredLevel(rc.e)
      local line = "`" .. (lvl and string.format("%2d", lvl) or "--") .. "` **" .. rc.name .. "**"
      local fx = ns.MainEffect and ns.MainEffect(rc.id, rc.e)
      if fx then line = line .. " - " .. fx:gsub("^Use: ", "") end
      local _, price = ns.OfferFor(rc.offer, audience)
      if price then line = line .. "  `" .. price .. "`" .. (rc.offer.mats == "incl" and " incl. mats" or "") end
      lines[#lines + 1] = line
      local rg = ns.Items and ns.Items.ReagentText(rc.e) or ""
      if rg ~= "" then lines[#lines + 1] = "↳ *" .. rg .. "*" end
    end
  end
  local text = table.concat(lines, "\n")
  if #text > DISCORD_MAX then
    text = text:sub(1, DISCORD_MAX - 30):gsub("[^\n]*$", "") .. "…(too long, use the companion)"
  end
  return text
end
