-- Shingle: start-up, events and the /shingle command.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local ev = CreateFrame("Frame")
local H = {}

local scanTimer
local function ScanSoon(delay)
  if scanTimer then scanTimer:Cancel() end
  scanTimer = C_Timer.NewTimer(delay or 0.5, function()
    scanTimer = nil
    ns.ScanOpenProfession()
  end)
end

function H.ADDON_LOADED(name)
  if name == "Blizzard_Professions" and ns.db then ns.UI.HookProfessionFrame() end
  if name ~= ADDON then return end
  ns.InitDB()
  if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_Professions") then ns.UI.HookProfessionFrame() end
end

function H.PLAYER_LOGIN()
  ns.loginAt = GetTime()
  ns.Me()
  ns.UpdateIdentity()
  C_Timer.After(10, function() ns.UpdateIdentity() end)   -- the guild often arrives a little later
  ns.UpdateProfessions()
  ns.HookChat()
  -- fill in anything the shop page is still missing (effects, reagent names)
  C_Timer.After(6, ns.Items.EnsureAll)
end

function H.PLAYER_GUILD_UPDATE()
  -- well after login, a guild update saying "no guild" means you really left
  ns.UpdateIdentity(GetTime() - (ns.loginAt or 0) > 30)
end
function H.SKILL_LINES_CHANGED() ns.UpdateProfessions() end

function H.TRADE_SKILL_SHOW()
  ns.UI.HookProfessionFrame()
  ScanSoon(0.5)
end
function H.TRADE_SKILL_LIST_UPDATE() ScanSoon(0.8) end
function H.TRADE_SKILL_DATA_SOURCE_CHANGED() ScanSoon(0.5) end
function H.NEW_RECIPE_LEARNED() ScanSoon(1) end

function H.PLAYER_LOGOUT() pcall(ns.UpdateIdentity) end

function H.ITEM_DATA_LOAD_RESULT(itemID, success) ns.Items.OnItemLoaded(itemID, success) end
function H.GET_ITEM_INFO_RECEIVED(itemID, success) ns.Items.OnItemLoaded(itemID, success) end
function H.SPELL_DATA_LOAD_RESULT(spellID, success) ns.Items.OnSpellLoaded(spellID, success) end

ev:SetScript("OnEvent", function(_, event, ...)
  local ok, err = pcall(H[event], ...)
  if not ok then ns.Print("error in " .. event .. ": " .. tostring(err)) end
end)
for e in pairs(H) do pcall(ev.RegisterEvent, ev, e) end

------------------------------------------------------------------------------
-- /shingle and the addon compartment
------------------------------------------------------------------------------
SLASH_SHINGLE1 = "/shingle"
SlashCmdList.SHINGLE = function(msg)
  if not ns.db then return end
  local cmd = ns.Trim(msg):lower()
  if cmd == "" then
    ns.UI.Toggle()
  elseif cmd == "update" then
    ReloadUI()
  else
    ns.Print("/shingle opens your shop window. /shingle update saves now, so the companion updates your web shop (this reloads your UI).")
    ns.Print("In any chat box, type !r and shift-click one of your recipes: it becomes a rundown of its materials, ready to send with Enter.")
  end
end

function Shingle_OnCompartmentClick() ns.UI.Toggle() end
function Shingle_OnCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("Shingle")
  GameTooltip:AddLine("Your web shop: what's on show and your prices.", 1, 1, 1)
  GameTooltip:Show()
end
function Shingle_OnCompartmentLeave() GameTooltip_Hide() end
