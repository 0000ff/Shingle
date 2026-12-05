-- Shingle: the window. Your shop's name, house rule and note; which
-- professions are shown; a price for any recipe you charge for.
local ADDON, ns = ...
ns = ns or _G.ShingleNS

local UI = {}
ns.UI = UI

local W, H = 600, 648
local ROW = 24
local BRASS = { 0.85, 0.64, 0.25 }
local DIFF = {
  [0] = { 1, 0.5, 0.25 },     -- orange
  [1] = { 1, 1, 0 },          -- yellow
  [2] = { 0.25, 0.75, 0.25 }, -- green
  [3] = { 0.55, 0.55, 0.55 }, -- grey
}

local frame, w = nil, {} -- the window and its widgets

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

local function Tip(f, title, body)
  f:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if body then GameTooltip:AddLine(body, nil, nil, nil, true) end
    GameTooltip:Show()
  end)
  f:HookScript("OnLeave", GameTooltip_Hide)
end

local function Check(parent, label, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb.label = Text(parent, "GameFontHighlightSmall", label)
  cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return cb
end

-- A text box that saves when you press Enter or click away (Escape undoes).
local function Edit(parent, width, maxLetters, onCommit)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  e:SetMaxLetters(maxLetters)
  e:SetFontObject("ChatFontSmall")
  e:SetScript("OnEnterPressed", e.ClearFocus)
  e:SetScript("OnEscapePressed", function(self) self.undo = true; self:ClearFocus() end)
  e:SetScript("OnEditFocusGained", function(self) self.undo = nil; self.before = self:GetText() end)
  e:SetScript("OnEditFocusLost", function(self)
    if self.undo then self:SetText(self.before or ""); self.undo = nil; return end
    if self:GetText() ~= self.before then onCommit(self, ns.Trim(self:GetText())) end
  end)
  return e
end

-- Set text without stomping on a box you're typing in.
local function SetEditText(e, text)
  if not e:HasFocus() then e:SetText(text or "") end
end

------------------------------------------------------------------------------
-- Recipe rows: category headings, and recipes with a price box
------------------------------------------------------------------------------
local function BuildRow(row)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()

  row.heading = Text(row, "GameFontNormal")
  row.heading:SetPoint("LEFT", 6, -2)
  row.rule = row:CreateTexture(nil, "ARTWORK")
  row.rule:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.35)
  row.rule:SetHeight(1)
  row.rule:SetPoint("LEFT", row.heading, "RIGHT", 8, 0)
  row.rule:SetPoint("RIGHT", -6, -2)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", 8, 0)

  row.incl = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.incl:SetSize(22, 22)
  row.incl:SetPoint("RIGHT", -40, 0)
  row.incl:SetScript("OnClick", function(self)
    local c = ns.Me()
    if c and row.id then ns.SetPrice(c, row.id, nil, self:GetChecked() and true or false) end
  end)

  row.price = Edit(row, 70, 24, function(self, text)
    local c = ns.Me()
    if not (c and self.forId) then return end
    ns.SetPrice(c, self.forId, text, nil)
    if row.id == self.forId then UI.FillRow(row) end
    UI.RefreshCount()
  end)
  row.price:SetPoint("RIGHT", row.incl, "LEFT", -18, 0)
  row.price:HookScript("OnEditFocusGained", function(self) self.forId = row.id end)

  row.name = Text(row, "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
  row.name:SetPoint("RIGHT", row.price, "LEFT", -12, 0)
  row.name:SetWordWrap(false)

  row:SetScript("OnEnter", function(self)
    if not self.id then return end
    self.bg:SetColorTexture(1, 0.8, 0.4, 0.10)
    GameTooltip:SetOwner(self.icon, "ANCHOR_LEFT")
    if self.entry.item then GameTooltip:SetItemByID(self.entry.item) else GameTooltip:SetText(self.entry.n, 1, 1, 1) end
    local rg = ns.Items.ReagentText(self.entry)
    if rg ~= "" then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine("Reagents: " .. rg, BRASS[1], BRASS[2], BRASS[3], true)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function(self)
    if self.id then self.bg:SetColorTexture(1, 1, 1, self.odd and 0.03 or 0) end
    GameTooltip_Hide()
  end)
  row.built = true
end

-- Show a row's price and whether "mats included" applies (only with a price).
function UI.FillRow(row)
  local o = ns.Price(ns.Me(), row.id)
  SetEditText(row.price, o and o.price or "")
  row.incl:SetChecked(o and o.incl or false)
  row.incl:SetEnabled(o ~= nil)
  row.incl:SetAlpha(o and 1 or 0.35)
end

local function InitRow(row, data)
  if not row.built then BuildRow(row) end
  local isHeading = data.heading ~= nil
  row.heading:SetShown(isHeading)
  row.rule:SetShown(isHeading)
  for _, part in ipairs({ row.icon, row.name, row.price, row.incl }) do part:SetShown(not isHeading) end
  if isHeading then
    row.id, row.entry = nil, nil
    row.heading:SetText(data.heading)
    row.bg:SetColorTexture(0, 0, 0, 0)
    return
  end
  row.id, row.entry, row.odd = data.id, data.e, data.odd
  row.bg:SetColorTexture(1, 1, 1, data.odd and 0.03 or 0)
  row.icon:SetTexture(data.e.icon or 134400)
  local col = DIFF[data.e.d] or DIFF[1]
  row.name:SetText(data.e.n)
  row.name:SetTextColor(col[1], col[2], col[3])
  UI.FillRow(row)
end

local function ResetRow(row)
  if row.price then row.price:ClearFocus() end
end

------------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------------
-- Crafting professions this character knows, highest skill first.
local function Professions(c)
  local list = {}
  for name in pairs(c.profs) do
    if not ns.GATHERING[name] then list[#list + 1] = name end
  end
  table.sort(list, function(a, b)
    local sa, sb = c.profs[a].skill or 0, c.profs[b].skill or 0
    if sa ~= sb then return sa > sb end
    return a < b
  end)
  return list
end

local function CurrentProf(c)
  local p = UI.prof and c.profs[UI.prof]
  if not p or ns.GATHERING[UI.prof] then UI.prof = Professions(c)[1] end
  return UI.prof and c.profs[UI.prof]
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
    ns.db.pos = { p, rp, x, y }
  end)
  local pos = ns.db.pos
  if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
  Backdrop(frame)
  tinsert(UISpecialFrames, "ShingleFrame")

  local icon = frame:CreateTexture(nil, "ARTWORK")
  icon:SetSize(28, 28)
  icon:SetPoint("TOPLEFT", 14, -10)
  icon:SetTexture("Interface\\Icons\\Trade_Alchemy")
  local title = Text(frame, "GameFontNormalHuge", "Shingle")
  title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  title:SetTextColor(BRASS[1], BRASS[2], BRASS[3])
  local sub = Text(frame, "GameFontDisableSmall", "your web shop")
  sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 2)
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  -- with alts: whether this character is in the shop at all
  w.listed = Check(frame, "List this character", function(v)
    local c = ns.Me(); if not c then return end
    c.shop.show = v
    ns.Changed(c)
  end)
  w.listed:SetPoint("TOPRIGHT", -150, -14)
  Tip(w.listed, "List this character", "Untick to leave this character out of your web shop.")

  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.4)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 10, -46)
  line:SetPoint("TOPRIGHT", -10, -46)

  -- the shop's name, house rule and note
  local y = -58
  local function Field(label, maxLetters, key, tip)
    local fs = Text(frame, "GameFontNormal", label)
    fs:SetPoint("TOPLEFT", 18, y - 3)
    local e = Edit(frame, W - 140, maxLetters, function(_, text)
      local c = ns.Me(); if not c then return end
      c.shop[key] = text
      ns.Changed(c, true)
      UI.RefreshHints()
    end)
    e:SetPoint("TOPLEFT", 120, y)
    Tip(e, label, tip)
    e.hint = Text(e, "GameFontDisableSmall")
    e.hint:SetPoint("LEFT", 2, 0)
    e:HookScript("OnEditFocusGained", function(self) self.hint:Hide() end)
    e:HookScript("OnEditFocusLost", function() UI.RefreshHints() end)
    y = y - 28
    return e
  end
  w.title = Field("Shop name", 60, "title", "The heading of your web shop. Leave it empty for your name and \"Apothecary\" (or \"Workshop\").")
  w.rule = Field("House rule", 160, "rule", "Shown under the shop's name and on any recipe without a price.")
  w.note = Field("Note", 120, "note", "Anything else, e.g. \"Online most evenings, mail me mats any time\". Optional.")
  w.link = Field("Shop link", 100, "link", "Your shop's address. Added to !r replies: type !r in chat and shift-click a recipe to send its materials.")

  -- professions
  w.profBar = CreateFrame("Frame", nil, frame)
  w.profBar:SetPoint("TOPLEFT", 14, -178)
  w.profBar:SetSize(W - 220, 24)
  w.profTabs = {}
  w.profShow = Check(frame, "Show in the shop", function(v)
    local c = ns.Me(); local p = c and CurrentProf(c)
    if p then p.hide = (not v) or nil; ns.Changed(c) end
  end)
  w.profShow:SetPoint("TOPRIGHT", -150, -178)

  w.search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
  w.search:SetSize(200, 20)
  w.search:SetPoint("TOPLEFT", 20, -210)
  w.search:HookScript("OnTextChanged", function() UI.RefreshList() end)
  w.count = Text(frame, "GameFontDisableSmall")
  w.count:SetPoint("LEFT", w.search, "RIGHT", 14, 0)

  -- the recipe list
  local inset = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  inset:SetPoint("TOPLEFT", 10, -254)
  inset:SetPoint("BOTTOMRIGHT", -10, 52)
  Backdrop(inset, { 0, 0, 0, 0.35 }, { 0.4, 0.32, 0.18 })
  local list = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
  list:SetPoint("TOPLEFT", 4, -4)
  list:SetPoint("BOTTOMRIGHT", -18, 4)
  local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
  bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
  if bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW)
  view:SetElementInitializer("Button", InitRow)
  if view.SetElementResetter then view:SetElementResetter(ResetRow) end
  ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, view)
  w.list = list

  local priceHead = Text(frame, "GameFontNormalSmall", "Price")
  priceHead:SetPoint("BOTTOMLEFT", list, "TOPRIGHT", -154, 8)
  Tip(priceHead, "Price", "A number is gold: 15 shows as 15g. Words work too: free, tip, 2g + mats. Leave it empty and your house rule applies.")
  local inclHead = Text(frame, "GameFontNormalSmall", "Mats incl.")
  inclHead:SetPoint("BOTTOMLEFT", list, "TOPRIGHT", -72, 8)
  Tip(inclHead, "Materials included", "Tick when your price includes the materials. Otherwise the shop says \"Plus your materials\".")
  w.heads = { priceHead, inclHead }

  w.empty = Text(inset, "GameFontDisable")
  w.empty:SetPoint("CENTER")
  w.empty:SetWidth(420)
  w.empty:SetJustifyH("CENTER")

  -- saving
  w.status = Text(frame, "GameFontDisableSmall")
  w.status:SetPoint("BOTTOMLEFT", 18, 22)
  w.status:SetPoint("RIGHT", frame, "RIGHT", -170, 0)
  w.status:SetWordWrap(true)
  local update = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  update:SetSize(140, 24)
  update:SetText("Update shop now")
  update:SetPoint("BOTTOMRIGHT", -16, 16)
  update:SetScript("OnClick", ReloadUI)
  Tip(update, "Update shop now",
    "WoW only saves addon data when you log out or reload. This reloads your UI so the companion can update your web shop straight away.")

  frame:Hide()
end

function UI.RefreshHints()
  local c = ns.Me()
  if not (c and w.title) then return end
  local hints = {
    title = (c.name or "") .. ((c.profs.Alchemy and not c.profs.Alchemy.hide) and "'s Apothecary" or "'s Workshop"),
    rule = "None",
    note = "Optional",
    link = "e.g. 0000ff.github.io/Shingle/apothecary/",
  }
  for key, e in pairs({ title = w.title, rule = w.rule, note = w.note, link = w.link }) do
    e.hint:SetText(hints[key])
    e.hint:SetShown(not e:HasFocus() and ns.Trim(e:GetText()) == "")
  end
end

function UI.RefreshTabs(c)
  for _, t in ipairs(w.profTabs) do t:Hide() end
  local x = 0
  for i, prof in ipairs(Professions(c)) do
    local t = w.profTabs[i]
    if not t then
      t = CreateFrame("Button", nil, w.profBar, "UIPanelButtonTemplate")
      t:SetHeight(22)
      t:SetScript("OnClick", function(self) UI.prof = self.prof; UI.Refresh() end)
      w.profTabs[i] = t
    end
    local p = c.profs[prof]
    t.prof = prof
    t:SetText(prof .. (p.skill and (" " .. p.skill) or ""))
    t:SetWidth(math.max(70, t:GetFontString():GetStringWidth() + 18))
    t:ClearAllPoints()
    t:SetPoint("LEFT", x, 0)
    x = x + t:GetWidth() + 4
    if prof == UI.prof then t:LockHighlight() else t:UnlockHighlight() end
    t:SetAlpha(p.hide and 0.5 or 1)
    t:SetShown(x <= W - 220)
  end
end

function UI.RefreshList()
  if not w.list then return end
  local c = ns.Me()
  local p = c and CurrentProf(c)
  local rows, empty = {}, nil
  if not p then
    empty = "Open your profession once so Shingle can read your recipes."
  elseif not p.recipes then
    empty = "Open " .. UI.prof .. " once so Shingle can read its recipes."
  else
    -- by the profession window's categories, in its order
    local q = ns.Trim(w.search:GetText()):lower()
    local recipes = {}
    for id, e in pairs(p.recipes) do
      if q == "" or (e.n or ""):lower():find(q, 1, true) then recipes[#recipes + 1] = { id = id, e = e } end
    end
    table.sort(recipes, function(a, b)
      local ca, cb = a.e.co or 99999, b.e.co or 99999
      if ca ~= cb then return ca < cb end
      if (a.e.cat or "") ~= (b.e.cat or "") then return (a.e.cat or "") < (b.e.cat or "") end
      return (a.e.n or "") < (b.e.n or "")
    end)
    local cat, n = nil, 0
    for _, r in ipairs(recipes) do
      local name = r.e.cat or "Other"
      if name ~= cat then
        cat = name
        rows[#rows + 1] = { heading = name }
        n = 0
      end
      n = n + 1
      r.odd = n % 2 == 1
      rows[#rows + 1] = r
    end
    if #rows == 0 then empty = "No recipes match." end
  end
  w.list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
  w.empty:SetText(empty or "")
  w.empty:SetShown(empty ~= nil)
  for _, h in ipairs(w.heads) do h:SetShown(#rows > 0) end
  w.profShow:SetShown(p ~= nil)
  w.profShow.label:SetShown(p ~= nil)
  w.profShow:SetChecked(p and not p.hide or false)
  UI.RefreshCount()
end

function UI.RefreshCount()
  local c = ns.Me()
  local p = c and CurrentProf(c)
  if not (p and p.recipes) then w.count:SetText(""); return end
  local total, priced = 0, 0
  for id in pairs(p.recipes) do
    total = total + 1
    if c.prices[id] then priced = priced + 1 end
  end
  if p.hide then
    w.count:SetText("|cffff6666Hidden from the shop|r")
  else
    w.count:SetText(string.format("%d recipes, %d with a price", total, priced))
  end
end

function UI.Refresh()
  if not (frame and frame:IsShown()) then return end
  local c = ns.Me()
  if not c then return end
  local alts = 0
  for _ in pairs(ns.db.chars) do alts = alts + 1 end
  w.listed:SetShown(alts > 1)
  w.listed.label:SetShown(alts > 1)
  w.listed:SetChecked(c.shop.show ~= false)
  SetEditText(w.title, c.shop.title)
  SetEditText(w.rule, c.shop.rule)
  SetEditText(w.note, c.shop.note)
  SetEditText(w.link, c.shop.link)
  UI.RefreshHints()
  UI.RefreshTabs(c)
  UI.RefreshList()
  local p = CurrentProf(c)
  w.status:SetText((p and p.scanned and (UI.prof .. " read " .. ns.Ago(p.scanned) .. ". ") or "") ..
    "Your shop updates when WoW saves: when you log out, or when you click Update shop now.")
end

function UI.Toggle(prof)
  if not ns.db then return end
  if not frame then Build() end
  if frame:IsShown() and not prof then frame:Hide(); return end
  if prof then UI.prof = prof end
  frame:Show()
  UI.Refresh()
end

-- A Shingle button on the profession window.
function UI.HookProfessionFrame()
  local pf = ProfessionsFrame
  if not pf or UI.profBtn then return end
  local b = CreateFrame("Button", nil, pf, "UIPanelButtonTemplate")
  b:SetSize(76, 20)
  b:SetText("Shingle")
  b:SetPoint("RIGHT", pf.CloseButton or pf, "LEFT", -6, 0)
  b:SetFrameLevel((pf:GetFrameLevel() or 1) + 20)
  b:SetScript("OnClick", function() UI.Toggle(ns.OpenProfessionName()) end)
  Tip(b, "Shingle", "Prices and what's shown in your web shop.")
  UI.profBtn = b
end

UI._w = w -- for tests
