-- Run from the addon folder:  lua5.1 tests/test_logic.lua
dofile("tests/wow_stub.lua")
local ns = {}
for _, f in ipairs({ "Util.lua", "Sign.lua", "Data.lua", "Items.lua", "Groups.lua", "Comm.lua", "Chat.lua" }) do
  assert(loadfile(f))("Shingle", ns)
end

local fails, passes = 0, 0
local function check(cond, label, extra)
  if cond then passes = passes + 1 else fails = fails + 1; print("FAIL " .. label .. (extra and (": " .. tostring(extra)) or "")) end
end
local function eq(a, b, label) check(a == b, label, string.format("got %q want %q", tostring(a), tostring(b))) end

-- set up a character -----------------------------------------------------
check(ns.IS_FOREVER, "forever detected")
ns.InitDB()
local me, key = ns.Me()
eq(key, "Shadow Cabinet", "two-part name key")
ns.UpdateIdentity()
eq(me.guild, "Cabal", "guild")
me.profs.Alchemy = { skill = 300, max = 300, recipes = {
  [17635] = { n = "Flask of the Titans", item = 13510, d = 0 },
  [17571] = { n = "Elixir of the Mongoose", item = 13452, d = 1 },
  [17187] = { n = "Transmute: Arcanite", item = 12360, d = 0 },
  [2330] = { n = "Minor Healing Potion", item = 118, d = 3 },
} }
me.profs.Herbalism = { skill = 290, max = 300 }
me.cds[17187] = { n = "Transmute: Arcanite", prof = "Alchemy", ready = NOW + 3 * 3600 + 120, len = 169200 }
me.cds[11480] = { n = "Transmute: Mithril to Truesilver", prof = "Alchemy", ready = NOW - 10, len = 3600 }
me.offers[17635] = { star = true, g = "15", p = "25", mats = "own" }
me.offers[17571] = { g = "free", gonly = true }
me.sign.rule = { guild = "Your mats, free for guildies", public = "Your mats + tip" }

local alt = ns.NewChar("Triffid Md")
alt.profs.Tailoring = { skill = 300, max = 300, recipes = { [18560] = { n = "Mooncloth", item = 14342, d = 1 } } }
alt.cds[18560] = { n = "Mooncloth", prof = "Tailoring", ready = NOW + 7200, len = 345600 }
ns.db.chars["Triffid Md"] = alt

-- prices -------------------------------------------------------------------
eq(ns.FormatPrice("15"), "15g", "bare number is gold")
eq(ns.FormatPrice(" 2.5 g "), "2.5g", "decimal gold")
eq(ns.FormatPrice("tip"), "tip", "words stay")
eq(ns.FormatPrice(""), nil, "empty")
eq(ns.OfferText(me.offers[17635], "guild"), "15g, your mats", "guild price")
eq(ns.OfferText(me.offers[17635], "public"), "25g, your mats", "public price")
eq(ns.OfferText(me.offers[17571], "public"), nil, "guild only hidden")
eq(ns.OfferText({ p = "10" }, "guild"), "10g", "guild falls back to public price")

-- replies ------------------------------------------------------------------
local r = ns.BuildReply("flask", "guild")
eq(r, "Flask of the Titans (15g, your mats)", "flask guild")
eq(ns.BuildReply("FLASK titans", "public"), "Flask of the Titans (25g, your mats)", "two words, public")
eq(ns.BuildReply("mongoose", "guild"), "Elixir of the Mongoose (free)", "guild-only, guild asker")
check(ns.BuildReply("mongoose", "public"):find("^Sorry"), "guild-only hidden from public")
local t = ns.BuildReply("transmute", "guild")
check(t:find("Arcanite %(cooldown 3h 2m%)"), "transmute shows cooldown", t)
eq(ns.BuildReply("mooncloth", "guild"), "Mooncloth (on Triffid Md, cooldown 2h 0m)", "alt recipe")
ns.db.opts.alts = false
check(ns.BuildReply("mooncloth", "guild"):find("^Sorry"), "alts off")
ns.db.opts.alts = true
local s = ns.BuildReply("", "guild")
print("summary: " .. s)
check(s:find("I craft Alchemy 300") and s:find("alt Triffid Md: Tailoring 300") and s:find("Ready now: Mithril to Truesilver")
  and s:find("Your mats, free for guildies") and s:find("!craft <item>"), "summary content")
check(not s:find("Herbalism"), "gathering left out of summary")
local cd = ns.BuildReply("cd", "public")
print("cd: " .. cd)
check(cd:find("Arcanite in 3h 2m") and cd:find("Mooncloth in 2h 0m %(Triffid Md%)"), "cooldown reply")

-- long answers stay inside a whisper
for i = 1, 40 do me.profs.Alchemy.recipes[50000 + i] = { n = "Potion of Testing Number " .. i, d = 1 } end
local long = ns.BuildReply("potion", "guild")
check(#long <= ns.REPLY_MAX, "long reply capped", #long)
check(long:find("%+%d+ more$"), "long reply says how many more", long)

-- guild post + discord text --------------------------------------------------
local post = ns.GuildPostLine(me, key)
print("post: " .. post)
check(#post <= ns.REPLY_MAX and post:find("^%[Shingle%] Alchemy 300") and post:find("Flask of the Titans 15g"), "guild post")
eq(ns.GuildPostLine(alt, "Triffid Md"):sub(1, 23), "[Shingle] Triffid Md: T", "alt post names the alt")
local d = ns.DiscordText(me, key, "public")
print("---- discord (public)\n" .. d .. "\n----")
check(d:find("<t:" .. (NOW + 3 * 3600 + 120) .. ":R>"), "discord countdown")
check(not d:find("Mongoose"), "public discord hides guild-only")
check(not d:find("Minor Healing"), "unticked recipes not posted")
check(d:find("`%-%-` %*%*Flask of the Titans%*%*  `25g`"), "ticked recipe posted with price only", d)

-- recipe details ------------------------------------------------------------
eq(ns.Items.Clean("|cff00ff00Use:|r Heals |T123:0|t you"), "Use: Heals  you", "clean codes")
check(ns.Items.Skip("Binds when picked up") and ns.Items.Skip("Requires Alchemy (300)") and not ns.Items.Skip("Requires Level 50"), "skip rules")
LOADED = {}
C_Item = {
  GetItemNameByID = function(id) return LOADED[id] end,
  GetItemQualityByID = function(id) return 1 end,
  GetItemIconByID = function(id) return 134821 end,
  RequestLoadItemDataByID = function(id) REQUESTED = id end,
}
C_TooltipInfo = { GetItemByID = function(id) return { lines = {
  { leftText = "Flask of the Titans" }, { leftText = "Item Level 60" }, { leftText = "Requires Level 50" },
  { leftText = "|cff00ff00Use: Raises maximum health by 1200 for 2 hours.|r" }, { leftText = "Max Stack: 20" },
  { leftText = "Sell Price:" }, { leftText = "Head", rightText = "Cloth" } } } end }
assert(loadfile("Items.lua"))("Shingle", ns) -- pick up the stubbed C_Item
ns.db.items, ns.db.spells = {}, {}
local flask = me.profs.Alchemy.recipes[17635]
flask.rg = { { 8846, 30 }, { 13423, 10 }, { 13468, 1 } }
check(not ns.Items.Fill(13510, true), "unloaded item waits")
eq(REQUESTED, 13510, "item load requested")
LOADED[13510] = "Flask of the Titans"; LOADED[8846] = "Gromsblood"; LOADED[13423] = "Stonescale Oil"; LOADED[13468] = "Black Lotus"
ns.Items.OnItemLoaded(13510, true)
RunTimers() -- load events are handled a moment later
local it = ns.db.items[13510]
check(it and it.n == "Flask of the Titans" and it.q == 1, "item filled after load")
eq(it.fx and #it.fx, 3, "effect lines kept")
eq(it.fx[2], "Use: Raises maximum health by 1200 for 2 hours.", "use line cleaned")
eq(it.fx[3], "Head  ·  Cloth", "left/right combined")
ns.Items.EnsureChar(me)
eq(ns.db.items[8846] and ns.db.items[8846].n, "Gromsblood", "reagent names cached")
check(ns.db.items[8846].fx == nil, "reagents skip effects")
eq(ns.Items.ReagentText(flask), "30 Gromsblood, 10 Stonescale Oil, Black Lotus", "reagent text")
eq(ns.MainEffect(17635, flask), "Use: Raises maximum health by 1200 for 2 hours.", "main effect")
local d2 = ns.DiscordText(me, key, "guild")
print("---- discord (guild)\n" .. d2 .. "\n----")
check(d2:find("↳ %*30 Gromsblood"), "copy text has reagents")
check(d2:find("Flask of the Titans%*%* %- Raises maximum health"), "copy text has effect")
check(d2:find("`50` %*%*Flask of the Titans"), "copy text has the level")
flask.cat, flask.co = "Flasks", 3
check(ns.DiscordText(me, key, "guild"):find("__%*%*Flasks%*%*__"), "game categories by default")
ns.db.opts.headings = "role"
check(ns.DiscordText(me, key, "guild"):find("__%*%*Tanking & survival%*%*__"), "role headings when chosen")
ns.db.opts.headings = "game"

-- an item with nothing worth keeping on its tooltip isn't asked for again
local realTip = C_TooltipInfo.GetItemByID
C_TooltipInfo.GetItemByID = function(id) return { lines = { { leftText = "Arcanite Bar" }, { leftText = "Crafting Reagent" } } } end
LOADED[12360] = "Arcanite Bar"; REQUESTED = nil; ns.Items.pending[12360] = nil
ns.Items.Fill(12360, true)
check(ns.db.items[12360].fx and #ns.db.items[12360].fx == 0 and ns.Items.pending[12360] == nil and REQUESTED == nil, "no retry loop")
-- a tooltip that isn't loaded yet is retried, but only a few times
C_TooltipInfo.GetItemByID = function(id) return { lines = {} } end
LOADED[5555] = "Slow Item"
for i = 1, 6 do ns.Items.Fill(5555, true); ns.Items.OnItemLoaded(5555, true); RunTimers() end
check(ns.Items.pending[5555] == nil, "retries capped", ns.Items.tries[5555])
C_TooltipInfo.GetItemByID = realTip

-- grammar codes and headings ----------------------------------------------
eq(ns.Items.Clean("for 1 |4hour:hrs;."), "for 1 hour.", "grammar singular")
eq(ns.Items.Clean("for 30 |4min:mins;."), "for 30 mins.", "grammar plural")
local function grp(name, fx, cat, prof, item)
  ns.db.items[777] = fx and { n = name, fx = fx } or nil
  return ns.AutoGroup(prof or "Alchemy", 777, { n = name, item = item == nil and 777 or item, cat = cat })
end
eq(grp("Flask of the Titans", { "Use: Raises maximum health by 1200 for 2 hours." }), "tank", "titans -> tank")
eq(grp("Greater Stoneshield Potion", { "Use: Increases armor by 2,000 for 2 min." }), "tank", "armor -> tank")
eq(grp("Arcane Elixir", { "Use: Increases spell damage by up to 20 for 30 min." }), "caster", "spell damage")
eq(grp("Elixir of Fire Power", { "Use: Increases spell fire damage by up to 10 for 30 min." }), "caster", "fire power")
eq(grp("Elixir of Wisdom", { "Use: Increases Intellect by 6 for 1 hour." }), "caster", "intellect")
eq(grp("Elixir of the Mongoose", { "Use: Increases Agility by 25 and chance to get a critical hit by 2% for 1 hour." }), "phys", "agility")
eq(grp("Great Rage Potion", { "Use: Increases Rage by 30 to 60." }), "phys", "rage")
eq(grp("Greater Mana Potion", { "Use: Restores 700 to 900 mana." }), "heal", "mana potion")
eq(grp("Wildvine Potion", { "Use: Restores 1 to 1,875 health and 1 to 1,875 mana." }), "heal", "wildvine")
eq(grp("Fire Protection Potion", { "Use: Absorbs 975 to 1625 fire damage. Lasts 1 hour." }), "resist", "protection")
eq(grp("Draught of Water Breathing", { "Use: Allows the Imbiber to breathe water for 30 min." }), "utility", "water breathing")
eq(grp("Catseye Draught", { "Use: Slightly increases your stealth detection for 10 min." }), "utility", "stealth detection")
eq(grp("Oil of Immolation", { "Use: Does 50 fire damage to any enemies within a 5 yard radius." }), "offense", "immolation")
eq(grp("Cerulean Dye", { "\"Crafted by alchemists.\"" }), "reagent", "dye")
eq(grp("Stonescale Oil", { }, "Reagents"), "reagent", "reagent category")
eq(grp("Transmute: Arcanite", nil), "transmute", "transmute")
eq(grp("Heavy Runecloth Bandage", nil, nil, "First Aid"), "bandage", "bandage")
me.offers[17635].grp = "utility"
eq(ns.GroupOf(me, "Alchemy", 17635, flask), "utility", "override wins")
me.offers[17635].grp = nil
ns.StampGroups(me)
eq(flask.grp, "tank", "group stamped for the companion")
C_Spell.GetSpellDescription = function(id) if id == 13868 then return "Permanently enchant gloves to +7 Herbalism." end end
check(ns.Items.FillSpell(13868), "enchant text")
eq(ns.MainEffect(13868, { n = "Enchant Gloves - Herbalism" }), "Permanently enchant gloves to +7 Herbalism.", "enchant effect")

-- comm round trip ----------------------------------------------------------
me.sign.note = "weird ~`%|,: chars\tand tabs"
local payload = ns.Comm.Encode(me, key)
local back, k2 = ns.Comm.Decode(payload)
eq(k2, key, "decode key")
eq(back.sign.note, me.sign.note, "note round trip")
eq(back.sign.rule.guild, me.sign.rule.guild, "rule round trip")
eq(back.offers[17635].g, "15", "offer round trip")
eq(back.offers[17635].mats, "own", "mats round trip")
eq(back.offers[17571].gonly, true, "gonly round trip")
eq(back.profs.Alchemy.recipes[17635].item, 13510, "recipe item")
eq(back.cds[17187].ready, NOW + 3 * 3600 + 120, "cooldown round trip")
eq(back.level, 60, "level")
check(not payload:find("\t"), "payload has no tabs")

-- a guildmate's sign arriving over the wire --------------------------------
local peer = ns.NewChar("Kael Dawn")
peer.guild, peer.updated, peer.classFile = "Cabal", NOW - 50, "PALADIN"
peer.profs.Blacksmithing = { skill = 300, recipes = { [16969] = { item = 12644, d = 0 } } }
peer.offers[16969] = { g = "5" }
local wire = ns.Comm.Encode(peer, "Kael Dawn")
OUTBOX = {}
ns.Comm.Init()
ns.Comm.OnMessage("Shingle", "H\tKael Dawn\t" .. peer.updated, "GUILD", "Kael-Dawn")
RunTimers()
check(OUTBOX[1] and OUTBOX[1]:find("^Q\tKael Dawn"), "asks for a newer sign", OUTBOX[1])
local total = math.ceil(#wire / 170)
for i = 1, total do
  ns.Comm.OnMessage("Shingle", table.concat({ "D", "Kael Dawn", tostring(peer.updated), i, total, wire:sub((i - 1) * 170 + 1, i * 170) }, "\t"), "GUILD", "Kael-Dawn")
end
check(ns.db.guild["Kael Dawn"] ~= nil, "peer stored")
eq(#ns.Comm.GuildSigns(), 1, "guild signs listed")
-- our own messages coming back are ignored
ns.Comm.OnMessage("Shingle", "Q\tShadow Cabinet\t0", "GUILD", "Shadow-Cabinet")
-- someone asks for my sign
OUTBOX = {}
ns.Comm.OnMessage("Shingle", "Q\tShadow Cabinet\t0", "GUILD", "Kael-Dawn")
RunTimers()
local dcount = 0
for _, m in ipairs(OUTBOX) do if m:find("^D\t") then dcount = dcount + 1; check(#m <= 255, "chunk size", #m) end end
check(dcount > 0, "sends my sign when asked", #OUTBOX)
-- reassemble what we sent
local parts = {}
for _, m in ipairs(OUTBOX) do
  local f = ns.Comm.split(m, "\t")
  if f[1] == "D" then parts[tonumber(f[4])] = table.concat(f, "\t", 6) end
end
local mine = ns.Comm.Decode(table.concat(parts))
eq(mine.sign.note, me.sign.note, "my sign over the wire")

-- search across guild signs (names come from the spell API in game)
local found = ns.Search({ { key = "Kael Dawn", c = ns.db.guild["Kael Dawn"] } }, "recipe", "guild")
eq(#found, 1, "guildmate recipe found")
eq(ns.OfferText(found[1].offer, "guild"), "5g", "guildmate price")

-- chat questions -----------------------------------------------------------
ns.Chat.OnEvent("CHAT_MSG_WHISPER", "!craft flask", "Kael Dawn", nil, nil, nil, nil, nil, nil, nil, nil, nil)
eq(#ns.Chat.queue, 1, "whisper question queued")
eq(ns.Chat.queue[1] and ns.Chat.queue[1].text, "Flask of the Titans (25g, your mats)", "non-guildie (no roster) gets public price")
ns.Chat.OnEvent("CHAT_MSG_WHISPER", "!craft flask", "Kael Dawn")
eq(#ns.Chat.queue, 1, "same question twice ignored")
ns.Chat.OnEvent("CHAT_MSG_WHISPER", "!crafty stuff", "Kael Dawn")
eq(#ns.Chat.queue, 1, "!crafty ignored")
ns.Chat.OnEvent("CHAT_MSG_GUILD", "!craft mongoose", "Someone Else")
eq(#ns.Chat.queue, 2, "guild question queued")
eq(ns.Chat.queue[2].text, "Elixir of the Mongoose (free)", "guild asker gets guild price")
ns.Chat.OnEvent("CHAT_MSG_GUILD", "!craft flask", "Shadow Cabinet")
eq(#ns.Chat.queue, 2, "own guild message ignored")
ns.Chat.OnEvent("CHAT_MSG_WHISPER", "SECRET", "Kael Dawn")
eq(#ns.Chat.queue, 2, "secret text ignored")
eq(ns.Chat.Clean("a|b;c\nd"), "a/b,c d", "macro-safe text")

print(string.format("\n%d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
