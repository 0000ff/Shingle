-- Loads the whole addon against stubs and drives the UI and events once, to
-- catch runtime errors in code paths the logic tests don't reach.
--   lua5.1 tests/test_smoke.lua
dofile("tests/wow_stub.lua")

local FrameMT = {}
local function Mock() return setmetatable({}, FrameMT) end
local RET = {
  GetFontString = function() return Mock() end, CreateFontString = function() return Mock() end,
  CreateTexture = function() return Mock() end,
  GetStringWidth = function() return 40 end, GetWidth = function() return 80 end, GetStringHeight = function() return 30 end,
  GetFrameLevel = function() return 5 end, GetText = function(self) return rawget(self, "_text") or "" end,
  SetText = function(self, t) rawset(self, "_text", t) end,
  HasFocus = function() return false end, GetChecked = function() return false end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
  IsShown = function(self) return rawget(self, "_shown") end,
  Show = function(self) rawset(self, "_shown", true) end, Hide = function(self) rawset(self, "_shown", false) end,
  SetShown = function(self, v) rawset(self, "_shown", v and true or false) end,
  SetScript = function(self, name, fn) rawset(self, "_s_" .. name, fn) end,
  GetScript = function(self, name) return rawget(self, "_s_" .. name) end,
  HookScript = function(self, name, fn) rawset(self, "_h_" .. name, fn) end,
  SetAttribute = function(self, k, v) rawset(self, "_a_" .. k, v) end,
  GetAttribute = function(self, k) return rawget(self, "_a_" .. k) end,
  SetDataProvider = function(self, dp) rawset(self, "_dp", dp) end,
}
RET.Instructions = Mock()
RET.CloseButton = Mock()
FrameMT.__index = function(t, k)
  if RET[k] then return RET[k] end
  if type(k) == "string" and k:match("^[a-z_]") then return nil end -- fields
  return function() end
end
function CreateFrame(kind, name) local f = Mock(); if name then _G[name] = f end; return f end
UIParent = Mock()
GameTooltip = Mock()
GameTooltip_Hide = function() end
UISpecialFrames = {}
StaticPopupDialogs = {}
StaticPopup_Show = function() end
RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" } }
ScrollBoxConstants = { RetainScrollPosition = 1 }
ROWS = {}
function CreateScrollBoxListLinearView()
  local v = {}
  function v:SetElementExtent() end
  function v:SetElementInitializer(kind, fn) self.init = fn end
  function v:SetElementResetter(fn) self.reset = fn end
  return v
end
ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, bar, view) rawset(box, "_view", view) end }
function CreateDataProvider(list) return list end
Enum = { TooltipDataType = { Item = 0 } }
TOOLTIP_HOOK = nil
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) TOOLTIP_HOOK = fn end }
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 300, maxSkillLevel = 300 } end,
  GetAllRecipeIDs = function() return { 17635, 17187, 2330, 999 } end,
  GetRecipeInfo = function(id)
    local names = { [17635] = "Flask of the Titans", [17187] = "Transmute: Arcanite", [2330] = "Minor Healing Potion", [999] = "Unlearned" }
    return { name = names[id], learned = id ~= 999, icon = 1, relativeDifficulty = id == 2330 and 3 or 0, categoryID = 5 }
  end,
  GetCategoryInfo = function() return { name = "Flasks" } end,
  GetRecipeSchematic = function(id) return { outputItemID = id + 1, reagentSlotSchematics = {
    { reagents = { { itemID = 8846 } }, quantityRequired = 30, required = true },
    { reagents = { { itemID = 13468 } }, quantityRequired = 1 } } } end,
  GetRecipeCooldown = function(id) if id == 17187 then return 7200 end return 0 end,
  IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
  IsNPCCrafting = function() return false end, IsTradeSkillReady = function() return true end,
}
Professions = { GetProfessionInfo = function() return { skillLevel = 300, maxSkillLevel = 300 } end }
function GetProfessions() return 1, 2, nil, 4, 5 end
function GetProfessionInfo(i)
  local t = { [1] = { "Alchemy", 1, 300, 300 }, [2] = { "Herbalism", 2, 280, 300 }, [4] = { "Fishing", 3, 150, 300 }, [5] = { "Cooking", 4, 200, 300 } }
  return unpack(t[i])
end
function ReloadUI() RELOADED = true end
SlashCmdList = {}
local printed = {}
local realPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

local ns = {}
for f in io.lines("Shingle.toc") do
  if f:match("%.lua$") then assert(loadfile(f))("Shingle", ns) end
end
local events = {}
-- find the event frame: the one whose OnEvent script is set by Core.lua
-- (CreateFrame returns mocks; Core keeps its frame local, so drive through the handler table)
local ev
for k, v in pairs(_G) do end
-- Core.lua's first CreateFrame result has _s_OnEvent; walk mocks created via a spy instead
local function Fire(event, ...)
  local handler = ns.__onevent
  handler(nil, event, ...)
end
-- re-load Core with a spy to grab its frame
local realCreate = CreateFrame
CreateFrame = function(...) local f = realCreate(...); LAST = f; return f end
assert(loadfile("Core.lua"))("Shingle", ns)
ns.__onevent = rawget(LAST, "_s_OnEvent")
CreateFrame = realCreate

-- a 1.x save: two rules, two prices, cooldowns, guild signs
ShingleDB = {
  opts = { trigger = "!craft", pos = { "CENTER", "CENTER", 10, 20 } },
  guild = { ["Someone Else"] = {} },
  items = { [13510] = { n = "Flask of the Titans", q = 1, icon = 5, fx = { "Use: +1200 health" } } },
  chars = { ["Shadow Cabinet"] = {
    name = "Shadow Cabinet", level = 60, race = "Troll",
    sign = { show = true, note = "hi", title = "", rule = { guild = "", public = "Free with your mats unless specified. Guild sourced recipes will always be free." }, ruleSet = true },
    offers = { [17635] = { star = true, g = "15", p = "25", mats = "incl" }, [17187] = { star = true }, [2330] = { p = "1", gonly = true } },
    cds = { [17187] = { n = "Transmute: Arcanite", ready = 1 } },
    profs = { Alchemy = { skill = 290, icon = 3, recipes = { [17635] = { n = "Flask of the Titans", o = 1, grp = "tank" } } } },
  } },
}
Fire("ADDON_LOADED", "Shingle")
local me = ns.db.chars["Shadow Cabinet"]
assert(ns.db.v == 2 and not ns.db.opts and not ns.db.guild and ns.db.pos[3] == 10, "db migrated")
assert(not me.sign and not me.offers and not me.cds and not me.level, "old fields gone")
assert(me.shop.rule == "Free with your mats unless specified." and me.shop.note == "hi" and me.shop.show == true, "old wording shortened")
assert(me.prices[17635].price == "15" and me.prices[17635].incl == true, "guild price kept, mats incl kept")
assert(me.prices[2330].price == "1" and not me.prices[17187], "public price used when no guild price; ticks dropped")
assert(not ns.db.items[13510].icon, "item icons dropped")
NUM_CHAT_WINDOWS = 1
ChatFrame1EditBox = Mock()
Fire("PLAYER_LOGIN")
RunTimers()
assert(me.guild == "Cabal" and me.classFile == "MAGE", "identity")
assert(me.profs.Herbalism and me.profs.Cooking and me.profs.Alchemy.skill == 300, "professions from skill lines")
GetSpellBaseCooldown = function(id) if id == 17635 then return 172800000, 0 end return 0, 1500 end
Fire("TRADE_SKILL_SHOW")
RunTimers()
local rs = me.profs.Alchemy.recipes
assert(rs[17635].item == 17636, "scan read recipes")
assert(not rs[999], "unlearned skipped")
assert(#rs[17635].rg == 2 and rs[17635].rg[1][2] == 30, "reagents read")
assert(rs[17635].cd == 172800, "cooldown length from the spell")
assert(rs[17187].cd == true, "cooldown with no known length")
assert(rs[2330].cd == nil, "no cooldown")
assert(rs[17635].cat == "Flasks", "category")
-- !r + a shift-clicked recipe becomes a rundown of its materials
me.shop.link = "0000ff.github.io/Shingle/apothecary/"
me.prices[17635] = { price = "15", incl = true }
ns.db.items[13468] = { n = "Black Lotus" }
local box = ChatFrame1EditBox
local changed = rawget(box, "_h_OnTextChanged")
assert(changed, "chat box hooked")
box:SetText("!r |cnIQ1:|Hitem:17636::::::::60:::::::|h[Flask of the Titans]|h|r")
changed(box)
local msg = box:GetText()
assert(msg:find("^|cnIQ1:|Hitem:17636"), "starts with the link: " .. msg)
assert(msg:find("30 item 8846") or msg:find("30 Gromsblood"), "materials: " .. msg)
assert(msg:find("1 Black Lotus") and msg:find("15g, mats included") and msg:find("2 day cooldown"), msg)
assert(msg:find("apothecary/#Alchemy/17635$") and #msg <= 255, msg)
box:SetText("!r |Henchant:17187|h[Transmute: Arcanite]|h")
changed(box)
assert(box:GetText():find("has a cooldown"), box:GetText())
box:SetText("!r |cff9d9d9d|Hitem:4|h[Junk]|h|r")
changed(box)
assert(box:GetText():find("Junk") and box:GetText():find("^!r"), "not a recipe: left alone")
box:SetText("hello |Hitem:17636|h[x]|h")
changed(box)
assert(box:GetText():find("^hello"), "no trigger: left alone")
assert(ns.CooldownText(169200) == "47 hour cooldown" and ns.CooldownText(86400) == "1 day cooldown")
Fire("PLAYER_GUILD_UPDATE")
Fire("ITEM_DATA_LOAD_RESULT", 17636, true)
Fire("SPELL_DATA_LOAD_RESULT", 17635, true)
RunTimers()

-- the window
SlashCmdList.SHINGLE("")
local w = ns.UI._w
local data = rawget(w.list, "_dp")
assert(data and #data == 4 and data[1].heading == "Flasks", "a heading and three recipes, got " .. tostring(data and #data))
local view = rawget(w.list, "_view")
local row = Mock()
for _, d in ipairs(data) do view.init(row, d) end
view.init(row, data[2])
local id = data[2].id
rawget(row.price, "_s_OnEditFocusGained")(row.price)
rawget(row.price, "_h_OnEditFocusGained")(row.price)
row.price:SetText(" 12 ")
rawget(row.price, "_s_OnEditFocusLost")(row.price)
assert(me.prices[id].price == "12", "price saved")
row.incl.GetChecked = function() return true end
rawget(row.incl, "_s_OnClick")(row.incl)
assert(me.prices[id].incl == true, "mats included saved")
rawget(row.price, "_s_OnEditFocusGained")(row.price)
row.price:SetText("")
rawget(row.price, "_s_OnEditFocusLost")(row.price)
assert(me.prices[id] == nil, "clearing the price removes it")
rawget(row, "_s_OnEnter")(row)
view.reset(row)
-- shop fields
rawget(w.rule, "_s_OnEditFocusGained")(w.rule)
w.rule:SetText("Tips welcome")
rawget(w.rule, "_s_OnEditFocusLost")(w.rule)
assert(me.shop.rule == "Tips welcome", "house rule saved")
-- profession off, search
w.profShow.GetChecked = function() return false end
rawget(w.profShow, "_s_OnClick")(w.profShow)
assert(me.profs.Alchemy.hide == true, "profession hidden")
w.search:SetText("zzz")
ns.UI.RefreshList()
assert(#rawget(w.list, "_dp") == 0, "search filters")
ns.UI.Toggle("Alchemy")
SlashCmdList.SHINGLE("help")
SlashCmdList.SHINGLE("update")
assert(RELOADED, "update reloads")
-- the guild survives WoW saying "no guild" at logout, but a real leave clears it
IsInGuild = function() return false end
Fire("PLAYER_LOGOUT")
assert(me.guild == "Cabal", "logout kept the guild")
Fire("PLAYER_GUILD_UPDATE")
assert(me.guild == "Cabal", "an early blank guild update kept it")
CLOCK = CLOCK + 60
Fire("PLAYER_GUILD_UPDATE")
assert(me.guild == nil, "leaving the guild cleared it")

for _, line in ipairs(printed) do
  if line:find("error") then realPrint("ADDON ERROR: " .. line); os.exit(1) end
end
realPrint("smoke test ok")
