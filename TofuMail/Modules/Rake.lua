local TofuMail = LibStub("AceAddon-3.0"):GetAddon("TofuMail")
local TofuMail_Rake = TofuMail:NewModule("Rake", "AceEvent-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale("TofuMail")
TofuMail_Rake.description = L["Prints the amount of money collected during a mail session."]

local money

function TofuMail_Rake:OnEnable()
	self:RegisterEvent("MAIL_SHOW")
end

-- Disabling modules unregisters all events/hook automatically
--function TofuMail_Rake:OnDisable()
--end

function TofuMail_Rake:MAIL_SHOW()
	money = GetMoney()
	self:RegisterEvent("MAIL_CLOSED")
end

function TofuMail_Rake:MAIL_CLOSED()
	self:UnregisterEvent("MAIL_CLOSED")
	money = GetMoney() - money
	if money > 0 then
		TofuMail:Print(L["Collected"].." "..TofuMail:GetMoneyString(money))
	end
end
