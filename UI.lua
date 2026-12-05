-- Shingle: the window. "My sign" (recipes, prices, rules, cooldowns),
-- "Guild signs" (what guildmates running Shingle can make) and "Settings".
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local UI = { pages = {}, tabs = {} }
ns.UI = UI

local W, H = 800, 560
local ROW = 24
local BRASS = { 0.85, 0.64, 0.25 }
local DIFF = {
  [0] = { 1, 0.5, 0.25 },   -- orange
  [1] = { 1, 1, 0 },        -- yellow
  [2] = { 0.25, 0.75, 0.25 }, -- green
  [3] = { 0.55, 0.55, 0.55 }, -- grey
}

------------------------------------------------------------------------------
-- Little builders
------------------------------------------------------------------------------
local function Backdrop(f, bg, border)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  f:SetBackdropColor(unpack(bg or { 0.08, 0.06, 0.04, 0.96 }))
  f:SetBackdropBorderColor(unpack(border or BRASS))
end

local function Text(parent, template, text)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  if text then fs:SetText(text) end
  fs:SetJustifyH("LEFT")
  return fs
end

local function Button(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 120, h or 22)
  b:SetText(text)
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

local function Tip(frame, title, body)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if body then GameTooltip:AddLine(body, nil, nil, nil, true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", GameTooltip_Hide)
end

local function Check(parent, label, get, set, tip)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb.label = Text(parent, "GameFontHighlightSmall", label)
  cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
  cb.Refresh = function(self) self:SetChecked(get() and true or false) end
  if tip then Tip(cb, label, tip) end
  return cb
end

local function Edit(parent, w, maxLetters, onCommit)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20)
  e:SetAutoFocus(false)
  e:SetMaxLetters(maxLetters or 60)
  e:SetFontObject("ChatFontSmall")
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self)
    self.cancel = true
    self:ClearFocus()
  end)
  e:SetScript("OnEditFocusGained", function(self) self.cancel = nil; self.before = self:GetText() end)
  e:SetScript("OnEditFocusLost", function(self)
    if self.cancel then self:SetText(self.before or ""); self.cancel = nil; return end
    if self:GetText() ~= self.before then onCommit(self, self:GetText()) end
  end)
  return e
end

-- Set text without stomping on a box you're typing in.
local function SetEditText(e, text)
  if not e:HasFocus() then e:SetText(text or "") end
end

local function NewList(parent, extent, init, reset)
  local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
  local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
  bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
  if bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(extent)
  view:SetElementInitializer("Button", init)
  if reset and view.SetElementResetter then view:SetElementResetter(reset) end
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  box.SetList = function(self, list, keep)
    self:SetDataProvider(CreateDataProvider(list), keep and ScrollBoxConstants.RetainScrollPosition or nil)
  end
  return box
end

------------------------------------------------------------------------------
-- Which character and profession the window shows
------------------------------------------------------------------------------
function UI.Char()
  local db = ns.db
  if not db then return nil end
  if not (UI.key and db.chars[UI.key]) then UI.key = ns.myKey end
  return UI.key and db.chars[UI.key], UI.key
end

local function CharKeys()
  local keys = {}
  for key in pairs(ns.db.chars) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b)
    if a == ns.myKey then return true end
    if b == ns.myKey then return false end
    return a < b
  end)
  return keys
end

------------------------------------------------------------------------------
-- My sign
------------------------------------------------------------------------------
local sign = {}

local function SaveOffer(id, field, value)
  local c = UI.Char()
  if not (c and id) then return end
  local o = ns.Offer(c, id, true)
  o[field] = value
  ns.TidyOffer(c, id)
  ns.Changed(c, "offer")
  UI.RefreshSide()
end

local function RowInit(row, data)
  if not row.built then
    row.built = true
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0.03)

    row.list = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.list:SetSize(22, 22)
    row.list:SetPoint("LEFT", 2, 0)
    row.list:SetScript("OnClick", function(self)
      local on = self:GetChecked() and true or nil
      SaveOffer(row.id, "star", on)
      if on and row.entry then ns.Items.EnsureRecipe(row.id, row.entry) end
      UI.RefreshCount()
    end)
    Tip(row.list, "Feature", "Featured recipes are starred and listed first in your web shop, and listed in your Discord post if it shows recipes. Every recipe of a shown profession is in the shop either way.")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", row.list, "RIGHT", 4, 0)
    row.name = Text(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(222)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.g = Edit(row, 62, 20, function(self, text) SaveOffer(self.forId, "g", ns.Trim(text)) end)
    row.g:SetPoint("LEFT", row, "LEFT", 300, 0)
    row.p = Edit(row, 62, 20, function(self, text) SaveOffer(self.forId, "p", ns.Trim(text)) end)
    row.p:SetPoint("LEFT", row.g, "RIGHT", 12, 0)
    for _, e in ipairs({ row.g, row.p }) do
      e:HookScript("OnEditFocusGained", function(self) self.forId = row.id end)
      e:SetScript("OnTabPressed", function(self)
        if self == row.g then row.p:SetFocus() else self:ClearFocus() end
      end)
    end

    row.mats = Button(row, "-", 74, 20, function(self)
      local c = UI.Char()
      local o = c and ns.Offer(c, row.id, true)
      if not o then return end
      local nextMats = (o.mats == nil and "own") or (o.mats == "own" and "incl") or nil
      SaveOffer(row.id, "mats", nextMats)
      UI.RefreshList(true)
    end)
    row.mats:SetPoint("LEFT", row.p, "RIGHT", 8, 0)
    Tip(row.mats, "Materials", "Click to switch between: not said / your mats (they bring them) / mats included in the price.")

    row.gonly = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.gonly:SetSize(22, 22)
    row.gonly:SetPoint("LEFT", row.mats, "RIGHT", 12, 0)
    row.gonly:SetScript("OnClick", function(self)
      SaveOffer(row.id, "gonly", self:GetChecked() or nil)
    end)
    Tip(row.gonly, "Guild only", "Hidden from your public Discord post and from people outside your guild.")

    row.cd = Text(row, "GameFontNormalSmall")
    row.cd:SetPoint("RIGHT", row, "LEFT", 294, 0)
    row.cd:SetJustifyH("RIGHT")
    row.grp = Text(row, "GameFontDisableSmall")
    row.grp:SetPoint("RIGHT", row, "LEFT", 294, 0)
    row.grp:SetJustifyH("RIGHT")

    -- right-click: choose the heading this recipe goes under on Discord
    row:RegisterForClicks("RightButtonUp")
    row:SetScript("OnClick", function(self, button)
      if button ~= "RightButton" or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
      if ns.db.opts.headings ~= "role" then
        ns.Print("Discord uses your profession window's categories. To choose headings yourself, turn on \"List recipes by what they do\" in Settings.")
        return
      end
      local c = UI.Char()
      if not c then return end
      local id, e, prof = self.id, self.entry, UI.prof
      local function current() local o = c.offers[id]; return o and o.grp end
      MenuUtil.CreateContextMenu(self, function(_, root)
        root:CreateTitle("Heading on Discord")
        root:CreateRadio("Automatic (" .. ns.GROUP_LABEL[ns.AutoGroup(prof, id, e)] .. ")",
          function() return current() == nil end,
          function() SaveOffer(id, "grp", nil); UI.RefreshList(true) end)
        for _, g in ipairs(ns.GROUPS) do
          root:CreateRadio(g.label, function() return current() == g.key end,
            function() SaveOffer(id, "grp", g.key); UI.RefreshList(true) end)
        end
      end)
    end)

    row:SetScript("OnEnter", function(self)
      self.bg:SetColorTexture(1, 0.8, 0.4, 0.10)
      GameTooltip:SetOwner(self.icon, "ANCHOR_LEFT")
      if self.item then
        GameTooltip:SetItemByID(self.item)
      else
        GameTooltip:SetText(self.name:GetText() or "", 1, 1, 1)
      end
      local rg = ns.Items.ReagentText(self.entry)
      if rg ~= "" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Reagents: " .. rg, 0.85, 0.64, 0.25, true)
      end
      if ns.db.opts.headings == "role" then
        GameTooltip:AddLine("Right-click: choose its heading on Discord", 0.5, 0.5, 0.5)
      end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
      self.bg:SetColorTexture(1, 1, 1, self.odd and 0.03 or 0)
      GameTooltip_Hide()
    end)
  end

  local c = UI.Char()
  local o = c and c.offers[data.id]
  row.id, row.item = data.id, data.e.item
  row.odd = data.odd
  row.bg:SetColorTexture(1, 1, 1, data.odd and 0.03 or 0)
  row.icon:SetTexture(data.e.icon or 134400)
  local col = DIFF[data.d] or DIFF[1]
  row.name:SetText(data.name)
  row.name:SetTextColor(col[1], col[2], col[3])
  row.entry = data.e
  row.list:SetChecked(o and o.star or false)
  SetEditText(row.g, o and o.g or "")
  SetEditText(row.p, o and o.p or "")
  row.mats:SetText(o and o.mats and ns.MATS[o.mats] or "-")
  row.gonly:SetChecked(o and o.gonly or false)
  local t = c and c.cds[data.id]
  local onCd = t and (t.ready or 0) > time()
  if onCd then row.cd:SetText(ns.Left(t.ready - time())) else row.cd:SetText("") end
  -- the heading it's posted under (posted recipes, when listing by role)
  if o and o.star and not onCd and ns.db.opts.headings == "role" then
    local g = ns.GroupOf(c, UI.prof, data.id, data.e)
    row.grp:SetText(ns.GROUP_LABEL[g])
  else
    row.grp:SetText("")
  end
  local label = math.max(onCd and row.cd:GetStringWidth() or 0, row.grp:GetStringWidth() or 0)
  row.name:SetWidth(label > 0 and (222 - label - 8) or 222)
end

local function RowReset(row)
  if row.g then row.g:ClearFocus(); row.p:ClearFocus() end
end

local function BuildSignPage(page)
  -- character picker
  sign.charBtn = Button(page, "", 190, 22, function(self)
    local keys = CharKeys()
    if MenuUtil and MenuUtil.CreateContextMenu then
      MenuUtil.CreateContextMenu(self, function(_, root)
        root:CreateTitle("Your characters")
        for _, key in ipairs(keys) do
          root:CreateRadio(key, function() return UI.key == key end, function()
            UI.key, UI.prof = key, nil
            UI.Refresh()
          end)
        end
      end)
    else
      local i = 1
      for n, key in ipairs(keys) do if key == UI.key then i = n end end
      UI.key, UI.prof = keys[(i % #keys) + 1], nil
      UI.Refresh()
    end
  end)
  sign.charBtn:SetPoint("TOPLEFT", 14, -12)
  Tip(sign.charBtn, "Character", "Your characters that have run Shingle. You can edit an alt's sign from here.")

  sign.show = Check(page, "Show this sign", function()
    local c = UI.Char(); return c and c.sign.show ~= false
  end, function(v)
    local c = UI.Char(); if not c then return end
    c.sign.show = v
    ns.Changed(c, "sign")
  end, "Turn off to keep this character off Discord, out of answers and away from guildmates.")
  sign.show:SetPoint("LEFT", sign.charBtn, "RIGHT", 12, 0)

  sign.publish = Button(page, "Save for Discord", 130, 22, function() ReloadUI() end)
  sign.publish:SetPoint("TOPRIGHT", -14, -12)
  Tip(sign.publish, "Save for Discord now",
    "WoW saves addon data when you log out or reload. This reloads your UI so the Shingle companion app can update your Discord post right away.")

  -- profession tabs
  sign.profBar = CreateFrame("Frame", nil, page)
  sign.profBar:SetPoint("TOPLEFT", 14, -44)
  sign.profBar:SetSize(590, 24)
  sign.profTabs = {}

  sign.search = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
  sign.search:SetSize(150, 20)
  sign.search:SetPoint("TOPLEFT", 400, -13)
  sign.search:HookScript("OnTextChanged", function() UI.RefreshList() end)

  sign.featuredOnly = Check(page, "Featured only", function() return UI.featuredOnly end, function(v)
    UI.featuredOnly = v; UI.RefreshList()
  end, "Only show the recipes you've featured.")
  sign.featuredOnly:SetPoint("LEFT", sign.search, "RIGHT", 8, 0)

  -- this profession on or off, and how many recipes are posted
  sign.profShow = Check(page, "Show this profession on my sign", function()
    local c = UI.Char(); local p = c and UI.prof and c.profs[UI.prof]
    return p and not p.hide
  end, function(v)
    local c = UI.Char(); local p = c and UI.prof and c.profs[UI.prof]
    if p then p.hide = (not v) or nil; ns.Changed(c, "prof"); UI.Refresh() end
  end, "Off: this profession is left off Discord, out of chat answers and away from guildmates.")
  sign.profShow:SetPoint("TOPLEFT", 12, -70)
  sign.count = Text(page, "GameFontDisableSmall")
  sign.count:SetPoint("TOPRIGHT", page, "TOPLEFT", 598, -77)
  sign.count:SetJustifyH("RIGHT")

  -- column heads
  local heads = CreateFrame("Frame", nil, page)
  heads:SetPoint("TOPLEFT", 14, -96)
  heads:SetSize(560, 16)
  local function Head(text, x)
    local fs = Text(heads, "GameFontNormalSmall", text)
    fs:SetPoint("LEFT", x, 0)
    return fs
  end
  Head("Feature", 0); Head("Recipe", 54); Head("Guild price", 300); Head("Public price", 374); Head("Materials", 450); Head("Guild only", 528)
  sign.heads = heads

  local inset = CreateFrame("Frame", nil, page, "BackdropTemplate")
  inset:SetPoint("TOPLEFT", 10, -114)
  inset:SetSize(590, 392)
  Backdrop(inset, { 0, 0, 0, 0.35 }, { 0.4, 0.32, 0.18 })
  sign.list = NewList(inset, ROW, RowInit, RowReset)
  sign.list:SetPoint("TOPLEFT", 4, -4)
  sign.list:SetPoint("BOTTOMRIGHT", -18, 4)

  sign.empty = Text(inset, "GameFontDisable")
  sign.empty:SetPoint("CENTER")
  sign.empty:SetWidth(440)
  sign.empty:SetJustifyH("CENTER")

  sign.status = Text(page, "GameFontDisableSmall")
  sign.status:SetPoint("TOPRIGHT", inset, "BOTTOMRIGHT", -4, -10)
  sign.status:SetJustifyH("RIGHT")

  -- right side: cooldowns, rules, actions
  local side = CreateFrame("Frame", nil, page, "BackdropTemplate")
  side:SetPoint("TOPLEFT", inset, "TOPRIGHT", 10, 40)
  side:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -10, 10)
  Backdrop(side, { 0, 0, 0, 0.35 }, { 0.4, 0.32, 0.18 })
  sign.side = side

  local y = -10
  local function Label(text)
    local fs = Text(side, "GameFontNormal", text)
    fs:SetPoint("TOPLEFT", 10, y)
    y = y - 18
    return fs
  end
  Label("Cooldowns")
  sign.cdLines = {}
  for i = 1, 5 do
    local fs = Text(side, "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 12, y)
    fs:SetPoint("RIGHT", -10, 0)
    fs:SetWordWrap(false)
    sign.cdLines[i] = fs
    y = y - 15
  end
  y = y - 8

  Label("Shop")
  sign.title = (function()
    local fs = Text(side, "GameFontHighlightSmall", "Name")
    fs:SetPoint("TOPLEFT", 12, y - 3)
    local e = Edit(side, 120, 60, function(_, text)
      local c = UI.Char(); if c then c.sign.title = ns.Trim(text); ns.Changed(c, "title") end
    end)
    e:SetPoint("TOPLEFT", 64, y)
    e:SetPoint("RIGHT", -12, 0)
    Tip(e, "Shop name", "The heading of your web shop, e.g. \"Shadow Cabinet's Apothecary\". Empty: your name and \"Apothecary\" (or \"Workshop\").")
    y = y - 28
    return e
  end)()
  Label("House rules")
  local function RuleBox(label, maxLetters, get, set, tip)
    local fs = Text(side, "GameFontHighlightSmall", label)
    fs:SetPoint("TOPLEFT", 12, y - 3)
    local e = Edit(side, 120, maxLetters, function(_, text) set(ns.Trim(text)) end)
    e:SetPoint("TOPLEFT", 64, y)
    e:SetPoint("RIGHT", -12, 0)
    if tip then Tip(e, label, tip) end
    e.get = get
    y = y - 24
    return e
  end
  sign.ruleG = RuleBox("Guild", 160, function(c) return c.sign.rule.guild end, function(v)
    local c = UI.Char(); if c then c.sign.rule.guild = v; ns.Changed(c, "rule") end
  end, "What guildmates see, e.g. \"Your mats, free for guildies\". Empty = same as public.")
  sign.ruleP = RuleBox("Public", 160, function(c) return c.sign.rule.public end, function(v)
    local c = UI.Char(); if c then c.sign.rule.public = v; ns.Changed(c, "rule") end
  end, "What everyone else sees, e.g. \"Your mats + tip\".")
  sign.note = RuleBox("Note", 120, function(c) return c.sign.note end, function(v)
    local c = UI.Char(); if c then c.sign.note = v; ns.Changed(c, "note") end
  end, "Anything else, e.g. \"Online most evenings, mail me mats any time\".")

  local help = Text(side, "GameFontDisableSmall",
    "Prices: a number is gold (15 = 15g). Words work too: free, tip, 2g + mats.")
  help:SetPoint("TOPLEFT", 12, y - 2)
  help:SetPoint("RIGHT", -12, 0)
  help:SetWordWrap(true)
  y = y - 44

  Label("Share")
  local copy = Button(side, "Copy for Discord...", 160, 22, function() UI.ShowCopy() end)
  copy:SetPoint("TOPLEFT", 12, y)
  Tip(copy, "Copy for Discord", "Paste your sign into any Discord channel. For a post that keeps itself up to date, use the Shingle companion app (see Settings).")
  y = y - 26
  local post = Button(side, "Post to guild chat...", 160, 22, function()
    local c, key = UI.Char()
    local line = c and ns.GuildPostLine(c, key)
    if line then ns.Chat.Post(line) else ns.Print("nothing to post yet: open a profession first.") end
  end)
  post:SetPoint("TOPLEFT", 12, y)
  Tip(post, "Post to guild chat", "Shows the line first; one click on Send posts it.")
  y = y - 26
  local test = Button(side, "Preview a reply...", 160, 22, function() UI.ShowTestAsk() end)
  test:SetPoint("TOPLEFT", 12, y)
  Tip(test, "Preview a reply", "See what someone gets when they whisper you " .. (ns.db and ns.db.opts.trigger or "!craft") .. " <item>.")
end

function UI.RefreshProfTabs()
  local c = UI.Char()
  for _, t in ipairs(sign.profTabs) do t:Hide() end
  if not c then return end
  local profs = ns.ProfList(c, true)
  if not (UI.prof and c.profs[UI.prof]) then
    UI.prof = nil
    for _, p in ipairs(profs) do if not ns.GATHERING[p] then UI.prof = p; break end end
    UI.prof = UI.prof or profs[1]
  end
  local x = 0
  for i, prof in ipairs(profs) do
    local t = sign.profTabs[i]
    if not t then
      t = CreateFrame("Button", nil, sign.profBar, "UIPanelButtonTemplate")
      t:SetHeight(22)
      t:SetScript("OnClick", function(self) UI.prof = self.prof; UI.Refresh() end)
      sign.profTabs[i] = t
    end
    local p = c.profs[prof]
    t.prof = prof
    t:SetText(prof .. (p.skill and (" " .. p.skill) or ""))
    t:SetWidth(math.max(60, t:GetFontString():GetStringWidth() + 16))
    t:ClearAllPoints()
    t:SetPoint("LEFT", x, 0)
    x = x + t:GetWidth() + 3
    if prof == UI.prof then t:LockHighlight() else t:UnlockHighlight() end
    t:SetAlpha(p.hide and 0.5 or 1)
    t:SetShown(x <= 594)
  end
end

function UI.RefreshList(keep)
  if not sign.list then return end
  local c = UI.Char()
  local list = {}
  local empty
  if not c or not next(c.profs) then
    empty = "Open each of your professions once (on this character) so Shingle can read your recipes."
  elseif not UI.prof then
    empty = ""
  else
    local p = c.profs[UI.prof]
    if ns.GATHERING[UI.prof] then
      empty = UI.prof .. " is a gathering profession: your sign shows it with its skill."
    elseif not p.recipes then
      empty = "Open " .. UI.prof .. " once" .. (UI.key ~= ns.myKey and (" on " .. UI.key) or "") .. " so Shingle can read its recipes."
    else
      local q = ns.Trim(sign.search:GetText()):lower()
      for _, r in ipairs(ns.RecipeList(c, UI.prof)) do
        local okQ = q == "" or ns.Matches(r.name, { q })
        local okF = not UI.featuredOnly or (r.offer and r.offer.star)
        if okQ and okF then
          r.odd = (#list % 2) == 0
          list[#list + 1] = r
        end
      end
      if #list == 0 then empty = UI.featuredOnly and "Nothing featured yet: tick a recipe to feature it." or "No recipes match." end
    end
  end
  sign.list:SetList(list, keep)
  sign.empty:SetText(empty or "")
  sign.empty:SetShown(empty ~= nil)
  sign.heads:SetShown(#list > 0)
  local p = c and UI.prof and c.profs[UI.prof]
  sign.profShow:SetShown(p ~= nil)
  sign.profShow.label:SetShown(p ~= nil)
  sign.profShow.label:SetText("Show " .. (UI.prof or "") .. " on my sign")
  sign.profShow:Refresh()
  sign.status:SetText(p and p.scanned and ("Read " .. ns.Ago(p.scanned)) or "")
  UI.RefreshCount()
end

function UI.RefreshCount()
  if not sign.count then return end
  local c = UI.Char()
  local p = c and UI.prof and c.profs[UI.prof]
  if not (p and p.recipes) then sign.count:SetText(""); return end
  local total, posted = 0, 0
  for id in pairs(p.recipes) do
    total = total + 1
    if c.offers[id] and c.offers[id].star then posted = posted + 1 end
  end
  if p.hide then
    sign.count:SetText("|cffff6666Hidden from your sign|r")
  else
    sign.count:SetText(string.format("%d recipes, %d featured", total, posted))
  end
end

function UI.RefreshSide()
  local c = UI.Char()
  if not (c and sign.cdLines) then return end
  local cds = ns.CooldownList(c)
  local now = time()
  for i, fs in ipairs(sign.cdLines) do
    local cd = cds[i]
    if i == 5 and #cds > 5 then
      fs:SetText(string.format("|cff999999+%d more|r", #cds - 4))
    elseif cd then
      local left = (cd.t.ready or 0) - now
      fs:SetText((left > 0 and ("|cffff9933" .. ns.Left(left) .. "|r  ") or "|cff33ff33ready|r  ") .. ns.ShortCd(cd.name))
    elseif i == 1 then
      fs:SetText("|cff999999None tracked. Transmutes and other cooldown recipes show here once you open that profession.|r")
    else
      fs:SetText("")
    end
  end
  sign.cdLines[1]:SetWordWrap(#cds == 0)
  SetEditText(sign.ruleG, c.sign.rule.guild)
  SetEditText(sign.ruleP, c.sign.rule.public)
  SetEditText(sign.note, c.sign.note)
  SetEditText(sign.title, c.sign.title or "")
end

------------------------------------------------------------------------------
-- Guild signs
------------------------------------------------------------------------------
local guild = {}

local function ClassHex(classFile)
  local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  return c and c.colorStr or "ffffffff"
end

local function GuildRowInit(row, data)
  if not row.built then
    row.built = true
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.left = Text(row, "GameFontHighlightSmall")
    row.left:SetPoint("LEFT", 8, 0)
    row.left:SetWidth(300)
    row.left:SetWordWrap(false)
    row.right = Text(row, "GameFontHighlightSmall")
    row.right:SetPoint("LEFT", 312, 0)
    row.right:SetPoint("RIGHT", -6, 0)
    row.right:SetWordWrap(false)
    row:SetScript("OnClick", function(self) UI.guildKey = self.key; UI.RefreshGuildDetail(); UI.RefreshGuild(true) end)
    row:SetScript("OnEnter", function(self) self.bg:SetColorTexture(1, 0.8, 0.4, 0.10) end)
    row:SetScript("OnLeave", function(self) self.bg:SetColorTexture(1, 1, 1, self.odd and 0.03 or 0) end)
  end
  row.key, row.odd = data.key, data.odd
  row.bg:SetColorTexture(1, 1, 1, (data.key == UI.guildKey) and 0.12 or (data.odd and 0.03 or 0))
  row.left:SetText(data.left)
  row.right:SetText(data.right)
end

local function BuildGuildPage(page)
  guild.search = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
  guild.search:SetSize(260, 20)
  guild.search:SetPoint("TOPLEFT", 20, -14)
  guild.search:HookScript("OnTextChanged", function() UI.RefreshGuild() end)
  if guild.search.Instructions then guild.search.Instructions:SetText("Who can make...") end

  guild.count = Text(page, "GameFontDisableSmall")
  guild.count:SetPoint("LEFT", guild.search, "RIGHT", 12, 0)

  local refresh = Button(page, "Ask the guild", 120, 22, function()
    ns.Comm.Hello(); ns.Print("asked guildmates running Shingle for their signs.")
  end)
  refresh:SetPoint("TOPRIGHT", -14, -12)

  local inset = CreateFrame("Frame", nil, page, "BackdropTemplate")
  inset:SetPoint("TOPLEFT", 10, -44)
  inset:SetSize(520, 466)
  Backdrop(inset, { 0, 0, 0, 0.35 }, { 0.4, 0.32, 0.18 })
  guild.list = NewList(inset, ROW, GuildRowInit)
  guild.list:SetPoint("TOPLEFT", 4, -4)
  guild.list:SetPoint("BOTTOMRIGHT", -18, 4)
  guild.empty = Text(inset, "GameFontDisable")
  guild.empty:SetPoint("CENTER")
  guild.empty:SetWidth(420)
  guild.empty:SetJustifyH("CENTER")

  local side = CreateFrame("Frame", nil, page, "BackdropTemplate")
  side:SetPoint("TOPLEFT", inset, "TOPRIGHT", 10, 0)
  side:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -10, 10)
  Backdrop(side, { 0, 0, 0, 0.35 }, { 0.4, 0.32, 0.18 })
  local scroll = CreateFrame("ScrollFrame", nil, side, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -10)
  scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local body = CreateFrame("Frame", nil, scroll)
  body:SetSize(200, 10)
  scroll:SetScrollChild(body)
  guild.detail = Text(body, "GameFontHighlightSmall")
  guild.detail:SetPoint("TOPLEFT")
  guild.detail:SetWidth(200)
  guild.detail:SetJustifyV("TOP")
  guild.detail:SetSpacing(2)
  guild.detailBody = body
end

function UI.RefreshGuild(keep)
  if not guild.list then return end
  local signs = ns.Comm.GuildSigns()
  local q = ns.Trim(guild.search:GetText())
  local list = {}
  if q == "" then
    for _, s in ipairs(signs) do
      list[#list + 1] = {
        key = s.key,
        left = "|c" .. ClassHex(s.c.classFile) .. s.key .. "|r",
        right = ns.ProfSummary(s.c) .. "  |cff888888" .. ns.Ago(s.c.updated) .. "|r",
      }
    end
  else
    local chars = {}
    for _, ch in ipairs(ns.SignChars(true)) do chars[#chars + 1] = ch end
    for _, s in ipairs(signs) do chars[#chars + 1] = s end
    for _, r in ipairs(ns.Search(chars, q, "guild")) do
      local o = ns.OfferText(r.offer, "guild")
      local cd = r.cd and (r.cd.ready or 0) > time() and (" |cffff9933cd " .. ns.Left(r.cd.ready - time()) .. "|r") or ""
      list[#list + 1] = {
        key = r.key,
        left = r.name,
        right = "|c" .. ClassHex(r.c.classFile) .. r.key .. "|r" .. (o and (" |cffffd100" .. o .. "|r") or "") .. cd,
      }
    end
  end
  for i, d in ipairs(list) do d.odd = (i % 2) == 1 end
  guild.list:SetList(list, keep)
  local inGuild = IsInGuild and IsInGuild()
  guild.count:SetText(string.format("%d guildmate sign%s", #signs, #signs == 1 and "" or "s"))
  local empty
  if not inGuild then empty = "You're not in a guild."
  elseif not ns.db.opts.share then empty = "Guild sharing is off (Settings)."
  elseif #list == 0 and q ~= "" then empty = "Nobody with Shingle in your guild lists that yet."
  elseif #list == 0 then empty = "No signs yet. Guildmates who run Shingle show up here (and on item tooltips) when they're online." end
  guild.empty:SetText(empty or "")
  guild.empty:SetShown(empty ~= nil)
end

function UI.RefreshGuildDetail()
  if not guild.detail then return end
  local c = UI.guildKey and (ns.db.guild[UI.guildKey] or ns.db.chars[UI.guildKey])
  if not c then
    guild.detail:SetText("|cff999999Select a sign to see its cooldowns, featured recipes and house rules.|r")
    return
  end
  local lines, now = {}, time()
  lines[#lines + 1] = "|c" .. ClassHex(c.classFile) .. UI.guildKey .. "|r"
  if c.level or c.class then lines[#lines + 1] = "|cff999999" .. ("Level " .. (c.level or "?") .. " " .. (c.class or "")) .. "|r" end
  local rule = ns.Trim(c.sign.rule.guild) ~= "" and c.sign.rule.guild or c.sign.rule.public
  if ns.Trim(rule) ~= "" then lines[#lines + 1] = "|cffffd100" .. rule .. "|r" end
  if ns.Trim(c.sign.note) ~= "" then lines[#lines + 1] = c.sign.note end
  local cds = ns.CooldownList(c)
  if #cds > 0 then
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cffd9a441Cooldowns|r"
    for _, cd in ipairs(cds) do
      local left = (cd.t.ready or 0) - now
      lines[#lines + 1] = (left > 0 and ("|cffff9933" .. ns.Left(left) .. "|r ") or "|cff33ff33ready|r ") .. ns.ShortCd(cd.name)
    end
  end
  for _, prof in ipairs(ns.ProfList(c)) do
    local p = c.profs[prof]
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cffd9a441" .. prof .. (p.skill and (" " .. p.skill) or "") .. "|r"
    local n, featured = 0, 0
    for _, r in ipairs(ns.RecipeList(c, prof, "guild")) do
      n = n + 1
      if ns.IsFeatured(r.offer) then
        featured = featured + 1
        local o = ns.OfferText(r.offer, "guild")
        lines[#lines + 1] = "  " .. r.name .. (o and (" |cffffd100" .. o .. "|r") or "")
      end
    end
    if n > featured then lines[#lines + 1] = string.format("  |cff999999%s%d recipes|r", featured > 0 and "+" or "", n - featured) end
  end
  if c.seen then lines[#lines + 1] = " "; lines[#lines + 1] = "|cff777777Updated " .. ns.Ago(c.updated) .. "|r" end
  guild.detail:SetText(table.concat(lines, "\n"))
  guild.detailBody:SetHeight(guild.detail:GetStringHeight() + 10)
end

------------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------------
local settings = {}

local function BuildSettingsPage(page)
  local opts = function() return ns.db.opts end
  local y = -16
  local function Head(text)
    local fs = Text(page, "GameFontNormalLarge", text)
    fs:SetPoint("TOPLEFT", 20, y)
    y = y - 26
  end
  local function Opt(key, label, tip)
    local cb = Check(page, label, function() return opts()[key] end, function(v)
      opts()[key] = v
      ns.Fire("options", key, v)
    end, tip)
    cb:SetPoint("TOPLEFT", 24, y)
    y = y - 26
    settings[#settings + 1] = cb
    return cb
  end

  Head("Answering questions in chat")
  Opt("respond", "Notice whispers that start with the trigger word",
    "When someone whispers you the trigger (e.g. \"!craft flask\"), Shingle writes the answer and shows it on a card. One click on Send posts it.")
  Opt("respondGuild", "Notice the trigger word in guild chat")
  Opt("replyInGuild", "Answer guild questions in guild chat (otherwise by whisper)")
  Opt("alts", "Include my alts' recipes in answers")
  Opt("sound", "Play a sound when a question comes in")
  local tl = Text(page, "GameFontHighlightSmall", "Trigger word")
  tl:SetPoint("TOPLEFT", 30, y - 4)
  settings.trigger = Edit(page, 100, 16, function(_, text)
    text = ns.Trim(text)
    if text == "" then text = "!craft" end
    ns.db.opts.trigger = text
    settings.trigger:SetText(text)
  end)
  settings.trigger:SetPoint("TOPLEFT", 110, y)
  y = y - 34

  Head("Guild")
  Opt("share", "Share my sign with guildmates who run Shingle",
    "Hidden addon messages on the guild channel; nothing appears in chat. Guild-only prices are only ever shared with your guild.")
  Opt("tooltips", "Show who can craft an item on its tooltip")
  Opt("profButton", "Shingle button on the profession window")
  y = y - 8

  Head("Discord")
  local byRole = Check(page, "List recipes by what they do (Tanking, Spellcasting...) instead of the game's own categories",
    function() return ns.db.opts.headings == "role" end,
    function(v) ns.db.opts.headings = v and "role" or "game"; ns.Changed(nil, "headings") end,
    "Off (default): the same categories and order as your profession window. On: headings by role; right-click a recipe in My sign to move it.")
  byRole:SetPoint("TOPLEFT", 24, y)
  settings[#settings + 1] = byRole
  y = y - 30
  local d = Text(page, "GameFontHighlightSmall",
    "The Shingle companion app on your PC publishes your shop: a web page like your profession window (every recipe, " ..
    "with effects, materials, prices and live cooldowns) and a Discord sign that links to it. It updates whenever WoW " ..
    "saves: when you log out, or click \"Save for Discord\".\n\n" ..
    "Without the app, \"Copy for Discord...\" on the My sign page gives you text to paste.")
  d:SetPoint("TOPLEFT", 24, y)
  d:SetWidth(W - 80)
  d:SetWordWrap(true)
  y = y - 70

  local ver = Text(page, "GameFontDisableSmall", "Shingle " .. ns.VERSION .. "   /shingle  ·  /shingle help")
  ver:SetPoint("BOTTOMLEFT", 20, 14)
end

function UI.RefreshSettings()
  for _, cb in ipairs(settings) do cb:Refresh() end
  if settings.trigger then SetEditText(settings.trigger, ns.db.opts.trigger) end
end

------------------------------------------------------------------------------
-- Copy for Discord
------------------------------------------------------------------------------
local copy

function UI.ShowCopy()
  if not copy then
    copy = CreateFrame("Frame", "ShingleCopyFrame", UIParent, "BackdropTemplate")
    copy:SetSize(560, 440)
    copy:SetPoint("CENTER")
    copy:SetFrameStrata("DIALOG")
    copy:EnableMouse(true)
    copy:SetMovable(true)
    copy:RegisterForDrag("LeftButton")
    copy:SetScript("OnDragStart", copy.StartMoving)
    copy:SetScript("OnDragStop", copy.StopMovingOrSizing)
    Backdrop(copy)
    tinsert(UISpecialFrames, "ShingleCopyFrame")
    local title = Text(copy, "GameFontNormalLarge", "Copy for Discord")
    title:SetPoint("TOPLEFT", 14, -12)
    local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    local hint = Text(copy, "GameFontDisableSmall", "Ctrl+C to copy, then paste in Discord. Countdowns update by themselves there.")
    hint:SetPoint("TOPLEFT", 14, -36)

    copy.audience = "guild"
    copy.guildBtn = Button(copy, "Guild version", 110, 22, function() copy.audience = "guild"; UI.FillCopy() end)
    copy.guildBtn:SetPoint("TOPLEFT", 14, -56)
    copy.publicBtn = Button(copy, "Public version", 110, 22, function() copy.audience = "public"; UI.FillCopy() end)
    copy.publicBtn:SetPoint("LEFT", copy.guildBtn, "RIGHT", 6, 0)
    copy.all = Check(copy, "All my characters", function() return copy.allChars end, function(v) copy.allChars = v; UI.FillCopy() end)
    copy.all:SetPoint("LEFT", copy.publicBtn, "RIGHT", 12, 0)

    local scroll = CreateFrame("ScrollFrame", nil, copy, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -86)
    scroll:SetPoint("BOTTOMRIGHT", -34, 14)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetFontObject("ChatFontNormal")
    box:SetWidth(500)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function() copy:Hide() end)
    box:SetScript("OnTextChanged", function(self, user) if user then UI.FillCopy() end end) -- read-only
    scroll:SetScrollChild(box)
    copy.box = box
  end
  copy:Show()
  UI.FillCopy()
end

function UI.FillCopy()
  if not copy then return end
  local parts = {}
  if copy.allChars then
    for _, key in ipairs(CharKeys()) do
      local c = ns.db.chars[key]
      if c.sign.show ~= false and next(c.profs) then parts[#parts + 1] = ns.DiscordText(c, key, copy.audience) end
    end
  else
    local c, key = UI.Char()
    if c then parts[1] = ns.DiscordText(c, key, copy.audience) end
  end
  local text = table.concat(parts, "\n\n")
  if text == "" then text = "Nothing on your sign yet." end
  copy.box:SetText(text)
  copy.box:SetFocus()
  copy.box:HighlightText()
  if copy.audience == "guild" then copy.guildBtn:LockHighlight(); copy.publicBtn:UnlockHighlight()
  else copy.publicBtn:LockHighlight(); copy.guildBtn:UnlockHighlight() end
  copy.all:Refresh()
end

-- A sample customer question, answered as a guildmate would see it.
function UI.ShowTestAsk()
  StaticPopupDialogs.SHINGLE_TEST = StaticPopupDialogs.SHINGLE_TEST or {
    text = "What would someone ask? (e.g. flask, transmute, cd, or leave empty)",
    button1 = OKAY, button2 = CANCEL, hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(self)
      local box = self.editBox or self.EditBox
      local q = box and box:GetText() or ""
      ns.Print("|cffffd100" .. (ns.db.opts.trigger or "!craft") .. " " .. q .. "|r")
      ns.Print("guildmate gets: " .. ns.BuildReply(q, "guild"))
      ns.Print("anyone else gets: " .. ns.BuildReply(q, "public"))
    end,
    EditBoxOnEnterPressed = function(self)
      local parent = self:GetParent()
      StaticPopupDialogs.SHINGLE_TEST.OnAccept(parent)
      parent:Hide()
    end,
  }
  StaticPopup_Show("SHINGLE_TEST")
end

------------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------------
local frame

local function SelectTab(name)
  UI.tab = name
  for n, page in pairs(UI.pages) do page:SetShown(n == name) end
  for n, t in pairs(UI.tabs) do
    if n == name then t:LockHighlight(); t.text:SetTextColor(1, 0.82, 0) else t:UnlockHighlight(); t.text:SetTextColor(0.8, 0.8, 0.8) end
  end
  UI.Refresh()
end

local function Build()
  frame = CreateFrame("Frame", "ShingleFrame", UIParent, "BackdropTemplate")
  frame:SetSize(W, H)
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.opts.pos = { p, rp, x, y }
  end)
  local pos = ns.db.opts.pos
  if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
  Backdrop(frame)
  tinsert(UISpecialFrames, "ShingleFrame")

  local icon = frame:CreateTexture(nil, "ARTWORK")
  icon:SetSize(28, 28)
  icon:SetPoint("TOPLEFT", 14, -10)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
  local title = Text(frame, "GameFontNormalHuge", "Shingle")
  title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  title:SetTextColor(BRASS[1], BRASS[2], BRASS[3])
  local sub = Text(frame, "GameFontDisableSmall", "your crafting sign")
  sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 2)

  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  local x = 300
  for _, def in ipairs({ { "sign", "My sign" }, { "guild", "Guild signs" }, { "settings", "Settings" } }) do
    local t = CreateFrame("Button", nil, frame)
    t:SetSize(110, 26)
    t:SetPoint("TOPLEFT", x, -12)
    t.text = Text(t, "GameFontNormal", def[2])
    t.text:SetPoint("CENTER")
    t:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
    t:SetScript("OnClick", function() SelectTab(def[1]) end)
    UI.tabs[def[1]] = t
    x = x + 114
  end

  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.4)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 10, -44)
  line:SetPoint("TOPRIGHT", -10, -44)

  for _, name in ipairs({ "sign", "guild", "settings" }) do
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", 0, -46)
    page:SetPoint("BOTTOMRIGHT")
    page:Hide()
    UI.pages[name] = page
  end
  BuildSignPage(UI.pages.sign)
  BuildGuildPage(UI.pages.guild)
  BuildSettingsPage(UI.pages.settings)

  -- live cooldown timers while open
  local acc = 0
  frame:SetScript("OnUpdate", function(_, el)
    acc = acc + el
    if acc < 1 then return end
    acc = 0
    if UI.tab == "sign" then UI.RefreshSide() elseif UI.tab == "guild" then UI.RefreshGuildDetail() end
  end)
  frame:Hide()
end

function UI.Refresh()
  if not (frame and frame:IsShown()) then return end
  if UI.tab == "sign" then
    local c, key = UI.Char()
    sign.charBtn:SetText(key or "?")
    sign.show:Refresh()
    UI.RefreshProfTabs()
    UI.RefreshList(true)
    UI.RefreshSide()
  elseif UI.tab == "guild" then
    UI.RefreshGuild(true)
    UI.RefreshGuildDetail()
  elseif UI.tab == "settings" then
    UI.RefreshSettings()
  end
end

function UI.Toggle(tab, prof)
  if not ns.db then return end
  if not frame then Build() end
  if frame:IsShown() and not tab and not prof then frame:Hide(); return end
  if prof then UI.key, UI.prof = ns.myKey, prof end
  frame:Show()
  SelectTab(tab or UI.tab or "sign")
end

function UI.IsShown() return frame and frame:IsShown() end

------------------------------------------------------------------------------
-- A button on the profession window
------------------------------------------------------------------------------
function UI.HookProfessionFrame()
  local pf = ProfessionsFrame
  if not pf or UI.profBtn then return end
  local b = CreateFrame("Button", nil, pf, "UIPanelButtonTemplate")
  b:SetSize(76, 20)
  b:SetText("Shingle")
  local anchor = pf.CloseButton or pf
  b:SetPoint("RIGHT", anchor, "LEFT", -6, 0)
  b:SetFrameLevel((pf:GetFrameLevel() or 1) + 20)
  b:SetScript("OnClick", function() UI.Toggle("sign", ns.OpenProfessionName()) end)
  Tip(b, "Shingle", "Prices and featured recipes for your crafting sign.")
  UI.profBtn = b
  b:SetShown(ns.db.opts.profButton)
  ns.On("options", function(key, v) if key == "profButton" then b:SetShown(v) end end)
end

UI._sign, UI._guild = sign, guild -- for tests

ns.On("changed", function(c, why)
  if not UI.IsShown() then return end
  if why == "offer" or why == "rule" or why == "note" then return end -- the row/box already shows it
  UI.Refresh()
end)
ns.On("guild", function() if UI.IsShown() and UI.tab == "guild" then UI.Refresh() end end)
