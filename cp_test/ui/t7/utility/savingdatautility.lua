if not CoD.SavingDataUtility then
	CoD.SavingDataUtility = {}
end
local registerVal0 = {}
registerVal0 = {"primary", "secondary", "primarygrenade", "specialgrenade", "primarygadget", "primarygadgetattachment1", "primarygadgetattachment2", "primarygadgetattachment3", "secondarygadget", "primaryattachment1", "primaryattachment2", "primaryattachment3", "primaryattachment4", "primaryattachment5", "primaryattachment6", "secondaryattachment1", "secondaryattachment2", "secondaryattachment3", "secondaryattachment4", "secondaryattachment5", "secondaryattachment6", "specialty1", "specialty2", "specialty3", "specialty4", "specialty5", "specialty6", "bonuscard1", "bonuscard2", "bonuscard3", "killstreak1", "killstreak2", "killstreak3", "cybercore", "cybercom_ability1", "cybercom_ability2", "cybercom_ability3", "cybercom_tacrig1", "cybercom_tacrig2", "primarypaintjobslot", "primarycamo", "primaryreticle", "primarygunsmithvariant", "primaryreticlecolor", "primarylens", "primaryemblem", "primarytag", "secondarypaintjobslot", "secondarycamo", "secondaryreticle"}
registerVal0 = {"secondarygunsmithvariant", "secondaryreticlecolor", "secondarylens", "secondaryemblem", "secondarytag", "primaryattachment1cosmeticvariant", "primaryattachment2cosmeticvariant", "primaryattachment3cosmeticvariant", "primaryattachment4cosmeticvariant", "primaryattachment5cosmeticvariant", "primaryattachment6cosmeticvariant", "secondaryattachment1cosmeticvariant", "secondaryattachment2cosmeticvariant", "secondaryattachment3cosmeticvariant", "secondaryattachment4cosmeticvariant", "secondaryattachment5cosmeticvariant", "secondaryattachment6cosmeticvariant"}
local function __FUNC_A56_(arg0, arg1, arg2)
	if arg1 < 50.000000 then
		local registerVal5 = math.floor((arg1 / 5.000000))
		Engine.SetBubbleGumBuff(0.000000, registerVal5, (arg1 % 5.000000), arg2)
		Engine.StorageWrite(0.000000, Enum.StorageFileType.STORAGE_ZM_LOADOUTS_OFFLINE)
	else
		registerVal5 = math.floor(((arg1 - 50.000000) / #registerVal0))
		Engine.SetClassItem(0.000000, registerVal5, registerVal0[(((arg1 - 50.000000) % #registerVal0) + 1.000000)], arg2)
		Engine.Exec(0.000000, "saveLoadout")
	end
end

CoD.SavingDataUtility.SaveData = __FUNC_A56_
local function __FUNC_C6A_(arg0, arg1)
	if arg1 < 50.000000 then
		local registerVal4 = math.floor((arg1 / 5.000000))
		return Engine.GetBubbleGumBuff(0.000000, registerVal4, (arg1 % 5.000000))
	else
		registerVal4 = math.floor(((arg1 - 50.000000) / #registerVal0))
		return Engine.GetClassItem(0.000000, registerVal4, registerVal0[(((arg1 - 50.000000) % #registerVal0) + 1.000000)], false)
	end
end

CoD.SavingDataUtility.GetData = __FUNC_C6A_
