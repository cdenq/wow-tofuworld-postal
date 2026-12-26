local TofuMail = LibStub("AceAddon-3.0"):NewAddon("TofuMail", "AceEvent-3.0", "AceHook-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale("TofuMail")
_G["TofuMail"] = TofuMail

-- defaults for storage
local defaults = {
	profile = {
		ModuleEnabledState = {
			["*"] = true
		},
		OpenSpeed = 0,
		Select = {
			SpamChat = true,
			KeepFreeSpace = 1,
		},
		OpenAll = {
			AHCancelled = true,
			AHExpired = true,
			AHOutbid = true,
			AHSuccess = true,
			AHWon = true,
			NeutralAHCancelled = true,
			NeutralAHExpired = true,
			NeutralAHOutbid = true,
			NeutralAHSuccess = true,
			NeutralAHWon = true,
			Attachments = true,
			SpamChat = true,
			KeepFreeSpace = 1,
		},
		Express = {
			EnableAltClick = true,
			AutoSend = true,
			MouseWheel = true,
			MultiItemTooltip = true,
		},
		BlackBook = {
			AutoFill = true,
			contacts = {},
			recent = {},
			AutoCompleteAlts = true,
			AutoCompleteRecent = true,
			AutoCompleteContacts = true,
			AutoCompleteFriends = true,
			AutoCompleteGuild = true,
			ExcludeRandoms = true,
			DisableBlizzardAutoComplete = false,
			UseAutoComplete = true,
		},
	},
	global = {
		BlackBook = {
			alts = {},
		},
	},
}
local _G = getfenv(0)
local t = {}
local aboutFrame
TofuMail.keepFreeOptions = {0, 1, 2, 3, 5, 10, 15, 20, 25, 30}
-- Tofu: minimum delay in seconds between mail takes (OpenSpeed, default 0), counted from when the last take shows as landed; the learned gap below is added on top when larger
TofuMail.openSpeedOptions = {0, 0.1, 0.2, 0.3, 0.5, 1}
-- Tofu: taking mail. The 3.3.5a client ignores a mail request sent while its last one is still open, so each take is confirmed by its own item (or the mail's gold) leaving the inbox, and re-sent while it is still there.
-- TakePoll: how often the inbox is rechecked while waiting (also on every MAIL_INBOX_UPDATE); TakeRetry: re-send a take still in the inbox after this long; TakeMaxSends: sends per take at most; TakeTimeout: give up on one take after this long.
-- take.gap: learned this session; starts at 0 and grows by TakeGapStep (up to TakeGapMax) each time a take needed a re-send, so the next take waits until this client is ready again.
TofuMail.TakePoll = 0.03
TofuMail.TakeGapStep = 0.05
TofuMail.TakeGapMax = 0.5
TofuMail.TakeRetry = 0.4
TofuMail.TakeMaxSends = 8
TofuMail.TakeTimeout = 10
TofuMail.take = {gap = 0}

-- Identifies a mail by fields a take does not change, so a mail that moved to another index is told apart
local function TakeMailSig(m)
	local _, _, sender, subject, _, cod, _, _, _, wasReturned = GetInboxHeaderInfo(m)
	if not sender and not subject then return nil end
	return (sender or "").."\001"..(subject or "").."\001"..tostring(cod or 0).."\001"..tostring(wasReturned)
end

local function TakeSend(t)
	if t.attach > 0 then
		TakeInboxItem(t.mail, t.attach)
	else
		TakeInboxMoney(t.mail)
	end
end

-- Takes item `attach` of mail `m`, or its gold when attach is 0
function TofuMail:StartTake(m, attach)
	local t, now = self.take, GetTime()
	t.mail, t.attach = m, attach
	t.sig = TakeMailSig(m)
	t.link = attach > 0 and GetInboxItemLink(m, attach) or nil
	t.first, t.sent, t.sends, t.landed = now, now, 1, nil
	TakeSend(t)
	self:Trace("take %s mail %d%s", attach > 0 and "item" or "gold", m, attach > 0 and (" slot "..attach) or "")
end

local function TakeStillThere(t)
	if TakeMailSig(t.mail) ~= t.sig then return false end
	if t.attach > 0 then
		return GetInboxItemLink(t.mail, t.attach) == t.link
	end
	local money = select(5, GetInboxHeaderInfo(t.mail))
	return money ~= nil and money > 0
end

-- Returns "landed", "wait", or "timeout" for the take in progress
function TofuMail:CheckTake()
	local t, now = self.take, GetTime()
	if not TakeStillThere(t) then
		if not t.landed then
			t.landed = now
			if t.sends > 1 then t.gap = min(t.gap + self.TakeGapStep, self.TakeGapMax) end
			self:Trace("landed after %.2f s, %d send(s), gap %.2f s", now - t.first, t.sends, t.gap)
		end
		if now - t.landed >= max(self.db.profile.OpenSpeed or 0, t.gap) then return "landed" end
		return "wait"
	end
	t.landed = nil
	if now - t.first > self.TakeTimeout then
		self:Trace("gave up on mail %d after %.1f s, %d send(s)", t.mail, now - t.first, t.sends)
		return "timeout"
	end
	if now - t.sent >= self.TakeRetry and t.sends < self.TakeMaxSends then
		t.sent = now
		t.sends = t.sends + 1
		TakeSend(t)
		self:Trace("re-send %d to mail %d%s", t.sends, t.mail, t.attach > 0 and (" slot "..t.attach) or "")
	end
	return "wait"
end

-- Tofu: /tofumail trace (or /tm trace) prints every take, re-send, landing, inbox update, and red error with a timestamp (this session only)
TofuMail.trace = false
function TofuMail:Trace(fmt, ...)
	if self.trace then
		DEFAULT_CHAT_FRAME:AddMessage(format("|cff33ff99Tofu Mail trace|r %.2f "..fmt, GetTime(), ...))
	end
end
SLASH_TOFUMAIL1 = "/tofumail"
SLASH_TOFUMAIL2 = "/tm"
SlashCmdList["TOFUMAIL"] = function(msg)
	if strlower(strtrim(msg or "")) == "trace" then
		TofuMail.trace = not TofuMail.trace
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tofu Mail|r: trace "..(TofuMail.trace and "on (type /tofumail trace again to stop)" or "off"))
	else
		DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Tofu Mail|r: options are in the arrow menu at the top right of the mailbox. /tofumail trace turns a troubleshooting log on or off.")
	end
end
local traceFrame = CreateFrame("Frame")
traceFrame:RegisterEvent("MAIL_INBOX_UPDATE")
traceFrame:RegisterEvent("UI_ERROR_MESSAGE")
traceFrame:RegisterEvent("MAIL_CLOSED")
traceFrame:SetScript("OnEvent", function(self, event, arg1)
	if not TofuMail.trace then return end
	if event == "MAIL_INBOX_UPDATE" then
		local shown, total = GetInboxNumItems()
		TofuMail:Trace("inbox update: %d shown, %d on the server", shown or 0, total or 0)
	elseif event == "UI_ERROR_MESSAGE" then
		TofuMail:Trace("red error: %s", tostring(arg1))
	else
		TofuMail:Trace("mailbox closed")
	end
end)

-- Use a common frame and setup some common functions for the Tofu Mail dropdown menus
local TofuMail_DropDownMenu = CreateFrame("Frame", "TofuMail_DropDownMenu")
TofuMail_DropDownMenu.displayMode = "MENU"
TofuMail_DropDownMenu.info = {}
TofuMail_DropDownMenu.levelAdjust = 0
TofuMail_DropDownMenu.UncheckHack = function(dropdownbutton)
	_G[dropdownbutton:GetName().."Check"]:Hide()
end
TofuMail_DropDownMenu.HideMenu = function()
	if UIDROPDOWNMENU_OPEN_MENU == TofuMail_DropDownMenu then
		CloseDropDownMenus()
	end
end

-- Functions for long subject mouseover
local function subjectHoverIn(self)
	local s = _G["MailItem"..self:GetID().."Subject"]
	if s:GetStringWidth() + 25 > s:GetWidth() then
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(s:GetText())
		GameTooltip:Show()
	end
end
local function subjectHoverOut(self)
	GameTooltip:Hide()
end


---------------------------
-- Tofu Mail Core Functions --
---------------------------

function TofuMail:OnInitialize()
	-- Version number
	if not self.version then self.version = GetAddOnMetadata("TofuMail", "Version") end

	-- Initialize database
	self.db = LibStub("AceDB-3.0"):New("TofuMailDB", defaults)
	self.db.RegisterCallback(self, "OnProfileChanged", "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileCopied", "OnProfileChanged")
	self.db.RegisterCallback(self, "OnProfileReset", "OnProfileChanged")

	-- Enable/disable modules based on saved settings
	for name, module in self:IterateModules() do 
		module:SetEnabledState(self.db.profile.ModuleEnabledState[name] or false)
		if module.OnEnable then
			hooksecurefunc(module, "OnEnable", self.OnModuleEnable_Common) -- Posthook
		end
	end

	-- Register events
	self:RegisterEvent("MAIL_CLOSED")

	-- Create the Menu Button
	local TofuMail_ModuleMenuButton = CreateFrame("Button", "TofuMail_ModuleMenuButton", MailFrame)
	TofuMail_ModuleMenuButton:SetWidth(25)
	TofuMail_ModuleMenuButton:SetHeight(25)
	TofuMail_ModuleMenuButton:SetPoint("TOPRIGHT", -53, -12)
	TofuMail_ModuleMenuButton:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
	TofuMail_ModuleMenuButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Round")
	TofuMail_ModuleMenuButton:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Disabled")
	TofuMail_ModuleMenuButton:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
	TofuMail_ModuleMenuButton:SetScript("OnClick", function(self, button, down)
		if TofuMail_DropDownMenu.initialize ~= TofuMail.Menu then
			CloseDropDownMenus()
			TofuMail_DropDownMenu.initialize = TofuMail.Menu
		end
		ToggleDropDownMenu(1, nil, TofuMail_DropDownMenu, self:GetName(), 0, 0)
	end)
	TofuMail_ModuleMenuButton:SetScript("OnHide", TofuMail_DropDownMenu.HideMenu)

	-- Create 7 buttons for mouseover on long subject lines
	for i = 1, 7 do
		local b = CreateFrame("Button", "TofuMailSubjectHover"..i, _G["MailItem"..i])
		b:SetID(i)
		b:SetAllPoints(_G["MailItem"..i.."Subject"])
		b:SetScript("OnEnter", subjectHoverIn)
		b:SetScript("OnLeave", subjectHoverOut)
	end

	-- To fix Blizzard's bug caused by the new "self:SetFrameLevel(2);"
	hooksecurefunc("UIDropDownMenu_CreateFrames", TofuMail.FixMenuFrameLevels)

	self.OnInitialize = nil
end

function TofuMail:OnProfileChanged(event, database, newProfileKey)
	for name, module in self:IterateModules() do 
		if self.db.profile.ModuleEnabledState[name] then
			module:Enable()
		else
			module:Disable()
		end
	end
end

function TofuMail:OnModuleEnable_Common()
	-- If the module is enabled with the MailFrame open (at mailbox)
	-- run the MAIL_SHOW() event function
	if self.MAIL_SHOW and MailFrame:IsVisible() then
		self:MAIL_SHOW()
	end
end

-- Hides the minimap unread mail button if there are no unread mail on closing the mailbox.
-- Does not scan past the first 50 items since only the first 50 are viewable.
function TofuMail:MAIL_CLOSED()
	for i = 1, GetInboxNumItems() do
		if not select(9, GetInboxHeaderInfo(i)) then return end
	end
	MiniMapMailFrame:Hide()
end

function TofuMail:Print(...)
	local text = "|cff33ff99Tofu Mail|r:"
	for i = 1, select("#", ...) do
		text = text.." "..tostring(select(i, ...))
	end
	print(text)
end

function TofuMail.SaveOption(dropdownbutton, arg1, arg2, checked)
	TofuMail.db.profile[arg1][arg2] = checked
end

function TofuMail.ToggleModule(dropdownbutton, arg1, arg2, checked)
	TofuMail.db.profile.ModuleEnabledState[arg1] = checked
	if checked then arg2:Enable() else arg2:Disable() end
end

function TofuMail.SetOpenSpeed(dropdownbutton, arg1, arg2, checked)
	TofuMail.db.profile.OpenSpeed = arg1
end

function TofuMail.ProfileFunc(dropdownbutton, arg1, arg2, checked)
	if arg1 == "NewProfile" then
		StaticPopup_Show("TOFUMAIL_NEW_PROFILE")
	else
		TofuMail.db[arg1](TofuMail.db, arg2)
	end
	CloseDropDownMenus()
end

StaticPopupDialogs["TOFUMAIL_NEW_PROFILE"] = {
	text = L["New Profile Name:"],
	button1 = ACCEPT,
	button2 = CANCEL,
	hasEditBox = 1,
	maxLetters = 128,
	hasWideEditBox = 1,
	OnAccept = function(self)
		TofuMail.db:SetProfile(strtrim(self.wideEditBox:GetText()))
	end,
	OnShow = function(self)
		self.wideEditBox:SetText(TofuMail.db:GetCurrentProfile())
		self.wideEditBox:SetFocus()
	end,
	OnHide = StaticPopupDialogs["SET_GUILDMOTD"].OnHide,
	EditBoxOnEnterPressed = function(self)
		local parent = self:GetParent()
		TofuMail.db:SetProfile(strtrim(parent.wideEditBox:GetText()))
		parent:Hide()
	end,
	EditBoxOnEscapePressed = StaticPopupDialogs["SET_GUILDMOTD"].EditBoxOnEscapePressed,
	timeout = 0,
	exclusive = 1,
	whileDead = 1,
	hideOnEscape = 1
}

function TofuMail.Menu(self, level)
	if not level then return end
	local info = self.info
	wipe(info)
	if level == 1 then
		info.isTitle = 1
		info.text = "Tofu Mail"
		info.notCheckable = 1
		UIDropDownMenu_AddButton(info, level)

		info.disabled = nil
		info.isTitle = nil
		info.notCheckable = nil

		info.keepShownOnClick = 1
		for name, module in TofuMail:IterateModules() do 
			info.text = L[name]
			info.func = TofuMail.ToggleModule
			info.arg1 = name
			info.arg2 = module
			info.checked = module:IsEnabled()
			info.hasArrow = module.ModuleMenu ~= nil
			info.value = module
			UIDropDownMenu_AddButton(info, level)
		end

		wipe(info)
		info.disabled = 1
		UIDropDownMenu_AddButton(info, level)
		info.disabled = nil

		info.text = L["Opening Speed"]
		info.func = self.UncheckHack
		info.notCheckable = 1
		info.keepShownOnClick = 1
		info.hasArrow = 1
		info.value = "OpenSpeed"
		UIDropDownMenu_AddButton(info, level)

		info.text = L["Profile"]
		info.func = self.UncheckHack
		info.value = "Profile"
		UIDropDownMenu_AddButton(info, level)

		wipe(info)
		info.notCheckable = 1
		info.text = L["Help"]
		info.func = TofuMail.About
		UIDropDownMenu_AddButton(info, level)

		info.disabled = 1
		info.text = nil
		info.func = nil
		UIDropDownMenu_AddButton(info, level)

		info.disabled = nil
		info.text = CLOSE
		info.func = self.HideMenu
		info.tooltipTitle = CLOSE
		UIDropDownMenu_AddButton(info, level)

	elseif level == 2 then
		if UIDROPDOWNMENU_MENU_VALUE == "OpenSpeed" then
			-- Tofu: mail is taken as soon as the server confirms each take; this is only a minimum delay between takes
			local speed = TofuMail.db.profile.OpenSpeed
			for _, s in ipairs(TofuMail.openSpeedOptions) do
				info.text = format("%0.2f", s)
				info.func = TofuMail.SetOpenSpeed
				info.checked = s == speed
				info.arg1 = s
				UIDropDownMenu_AddButton(info, level)
			end

		elseif UIDROPDOWNMENU_MENU_VALUE == "Profile" then
			-- Profile stuff
			info.hasArrow = 1
			info.keepShownOnClick = 1
			info.func = self.UncheckHack
			info.notCheckable = 1

			info.text = L["Choose"]
			info.value = "SetProfile"
			UIDropDownMenu_AddButton(info, level)

			info.text = L["Copy From"]
			info.value = "CopyProfile"
			UIDropDownMenu_AddButton(info, level)

			info.text = L["Delete"]
			info.value = "DeleteProfile"
			UIDropDownMenu_AddButton(info, level)

			info.hasArrow = nil
			info.keepShownOnClick = nil
			info.func = TofuMail.ProfileFunc
			info.arg1 = "NewProfile"
			info.text = L["New Profile"]
			UIDropDownMenu_AddButton(info, level)

			info.text = L["Reset Profile"]
			info.func = TofuMail.ProfileFunc
			info.arg1 = "ResetProfile"
			info.arg2 = nil
			UIDropDownMenu_AddButton(info, level)
			
		elseif type(UIDROPDOWNMENU_MENU_VALUE) == "table" and UIDROPDOWNMENU_MENU_VALUE.ModuleMenu then
			-- Submenus for modules
			self.levelAdjust = 1
			UIDROPDOWNMENU_MENU_VALUE.ModuleMenu(self, level)
			self.levelAdjust = 0
			self.module = UIDROPDOWNMENU_MENU_VALUE
		end

	elseif level == 3 then
		if UIDROPDOWNMENU_MENU_VALUE == "SetProfile" then
			local cur = TofuMail.db:GetCurrentProfile()
			TofuMail.db:GetProfiles(t)
			table.sort(t)
			info.func = TofuMail.ProfileFunc
			info.arg1 = "SetProfile"
			for i = 1, #t do
				local s = t[i]
				info.text = s
				info.arg2 = s
				info.checked = cur == s
				UIDropDownMenu_AddButton(info, level)
			end

		elseif UIDROPDOWNMENU_MENU_VALUE == "CopyProfile" or UIDROPDOWNMENU_MENU_VALUE == "DeleteProfile" then
			local cur = TofuMail.db:GetCurrentProfile()
			TofuMail.db:GetProfiles(t)
			table.sort(t)
			info.func = TofuMail.ProfileFunc
			info.arg1 = UIDROPDOWNMENU_MENU_VALUE
			info.notCheckable = 1
			for i = 1, #t do
				local s = t[i]
				if s ~= cur then
					info.text = s
					info.arg2 = s
					UIDropDownMenu_AddButton(info, level)
				end
			end

		elseif self.module and self.module.ModuleMenu then
			self.levelAdjust = 1
			self.module.ModuleMenu(self, level)
			self.levelAdjust = 0
		end

	elseif level > 3 then
		if self.module and self.module.ModuleMenu then
			self.levelAdjust = 1
			self.module.ModuleMenu(self, level)
			self.levelAdjust = 0
		end

	end
end

function TofuMail:CreateAboutFrame()
	if not aboutFrame and Chatter and ChatterCopyFrame then
		aboutFrame = ChatterCopyFrame
		aboutFrame.editBox = Chatter:GetModule("Chat Copy").editBox
	end
	if not aboutFrame or not aboutFrame.editBox then
		aboutFrame = CreateFrame("Frame", "TofuMailAboutFrame", UIParent)
		tinsert(UISpecialFrames, "TofuMailAboutFrame")
		aboutFrame:SetBackdrop({
			bgFile = [[Interface\DialogFrame\UI-DialogBox-Background]],
			edgeFile = [[Interface\DialogFrame\UI-DialogBox-Border]],
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 3, right = 3, top = 5, bottom = 3 }
		})
		aboutFrame:SetBackdropColor(0,0,0,1)
		aboutFrame:SetWidth(500)
		aboutFrame:SetHeight(400)
		aboutFrame:SetPoint("CENTER", UIParent, "CENTER")
		aboutFrame:Hide()
		aboutFrame:SetFrameStrata("DIALOG")

		local scrollArea = CreateFrame("ScrollFrame", "TofuMailAboutScroll", aboutFrame, "UIPanelScrollFrameTemplate")
		scrollArea:SetPoint("TOPLEFT", aboutFrame, "TOPLEFT", 8, -30)
		scrollArea:SetPoint("BOTTOMRIGHT", aboutFrame, "BOTTOMRIGHT", -30, 8)

		local editBox = CreateFrame("EditBox", nil, aboutFrame)
		editBox:SetMultiLine(true)
		editBox:SetMaxLetters(99999)
		editBox:EnableMouse(true)
		editBox:SetAutoFocus(false)
		editBox:SetFontObject(ChatFontNormal)
		editBox:SetWidth(400)
		editBox:SetHeight(270)
		editBox:SetScript("OnEscapePressed", function() aboutFrame:Hide() end)
		aboutFrame.editBox = editBox

		scrollArea:SetScrollChild(editBox)

		local close = CreateFrame("Button", nil, aboutFrame, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", aboutFrame, "TOPRIGHT")
	end
	TofuMail.CreateAboutFrame = nil -- Kill ourselves
end

function TofuMail.About()
	if TofuMail.CreateAboutFrame then TofuMail:CreateAboutFrame() end
	local version = GetAddOnMetadata("TofuMail", "Version")
	wipe(t)
	tinsert(t, "|cFFFFCC00"..GetAddOnMetadata("TofuMail", "Title").." v"..version.."|r")
	tinsert(t, "-----")
	tinsert(t, "")
	for name, module in TofuMail:IterateModules() do
		tinsert(t, "|cffffcc00"..name.."|r")
		if module.description then
			tinsert(t, module.description)
		end
		if module.description2 then
			tinsert(t, "")
			tinsert(t, module.description2)
		end
		tinsert(t, "")
	end
	tinsert(t, "-----")
	tinsert(t, "Tofu Worldview's copy of Postal 3.3.2 by Xinhuan, with faster mail taking.")
	tinsert(t, "")
	tinsert(t, "Original Postal: Xinhuan (Blackrock US Alliance)")
	tinsert(t, "")
	aboutFrame.editBox:SetText(table.concat(t, "\n"))
	aboutFrame:Show()
	wipe(t) -- For garbage collection
end

-- To fix Blizzard's bug caused by the new "self:SetFrameLevel(2);"
local function FixFrameLevel(level, ...)
	for i = 1, select("#", ...) do
		local button = select(i, ...)
		button:SetFrameLevel(level)
	end
end
function TofuMail.FixMenuFrameLevels()
	for i = 1, 3 do
		local f = _G["DropDownList"..i]
		if f then
			FixFrameLevel(f:GetFrameLevel() + 2, f:GetChildren())
		end
	end
end

---------------------------
-- Common Mail Functions --
---------------------------

-- Disable Inbox Clicks
local function noop() end
function TofuMail:DisableInbox(disable)
	if disable then
		if not self:IsHooked("InboxFrame_OnClick") then
			self:RawHook("InboxFrame_OnClick", noop, true)
			for i = 1, 7 do
				_G["MailItem" .. i .. "ButtonIcon"]:SetDesaturated(1)
			end
		end
	else
		if self:IsHooked("InboxFrame_OnClick") then
			self:Unhook("InboxFrame_OnClick")
			for i = 1, 7 do
				_G["MailItem" .. i .. "ButtonIcon"]:SetDesaturated(nil)
			end
		end
	end
end

-- Return the type of mail a message subject is
local SubjectPatterns = {
	AHCancelled = gsub(AUCTION_REMOVED_MAIL_SUBJECT, "%%s", ".*"),
	AHExpired = gsub(AUCTION_EXPIRED_MAIL_SUBJECT, "%%s", ".*"),
	AHOutbid = gsub(AUCTION_OUTBID_MAIL_SUBJECT, "%%s", ".*"),
	AHSuccess = gsub(AUCTION_SOLD_MAIL_SUBJECT, "%%s", ".*"),
	AHWon = gsub(AUCTION_WON_MAIL_SUBJECT, "%%s", ".*"),
}
function TofuMail:GetMailType(msgSubject)
	if msgSubject then
		for k, v in pairs(SubjectPatterns) do
			if msgSubject:find(v) then return k end
		end
	end
	return "NonAHMail"
end

function TofuMail:GetMoneyString(money)
	local gold = floor(money / 10000)
	local silver = floor((money - gold * 10000) / 100)
	local copper = mod(money, 100)
	if gold > 0 then
		return format(GOLD_AMOUNT_TEXTURE.." "..SILVER_AMOUNT_TEXTURE.." "..COPPER_AMOUNT_TEXTURE, gold, 0, 0, silver, 0, 0, copper, 0, 0)
	elseif silver > 0 then
		return format(SILVER_AMOUNT_TEXTURE.." "..COPPER_AMOUNT_TEXTURE, silver, 0, 0, copper, 0, 0)
	else
		return format(COPPER_AMOUNT_TEXTURE, copper, 0, 0)
	end
end

function TofuMail:CountItemsAndMoney()
	local numAttach = 0
	local numGold = 0
	for i = 1, GetInboxNumItems() do
		local msgMoney, _, _, msgItem = select(5, GetInboxHeaderInfo(i))
		numAttach = numAttach + (msgItem or 0)
		numGold = numGold + msgMoney
	end
	return numAttach, numGold
end
