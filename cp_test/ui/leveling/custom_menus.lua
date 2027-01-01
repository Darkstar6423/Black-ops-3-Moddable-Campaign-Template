require("ui.util.T7Overcharged")

local DEFAULT_SAVE_PATH = [[.\players\311210\3849441429\cp_test_leveling.txt]]
local ENABLE_PURCHASE_PATCHES = true
local ENABLE_FRONTEND_ONLY_PATCHES = false

local function resolveSavePath()
	if type(CPLeveling) == "table" and type(CPLeveling.SAVE_PATH) == "string" and CPLeveling.SAVE_PATH ~= "" then
		return CPLeveling.SAVE_PATH
	end
	local ok, loaded = pcall(require, "ui.leveling.leveling")
	if ok and type(loaded) == "table" and type(loaded.SAVE_PATH) == "string" and loaded.SAVE_PATH ~= "" then
		CPLeveling = loaded
		return loaded.SAVE_PATH
	end
	return DEFAULT_SAVE_PATH
end



local SAVE_PATH = resolveSavePath()

if CampaignRank == nil and type(InitializeT7OverchargedLuaOnly) == "function" then
	pcall(InitializeT7OverchargedLuaOnly, {
		modname = "cp_test",
		filespath = [[.\mods\cp_test\]],
		workshopid = "3849441429",
		showExternalConsole = false
	})
end

if CampaignRank ~= nil then
	if type(CampaignRank.SetSavePath) == "function" then
		pcall(CampaignRank.SetSavePath, SAVE_PATH)
	end
	if type(CampaignRank.Enable) == "function" then
		pcall(CampaignRank.Enable)
	end
end


local CustomMenus = {}
local cachedKits = nil

-- Challenge names and descriptions can be localization keys (CPUI_MEDAL_...). The
-- game only translates a string that is nothing but the key, so translate it here
-- before joining it with other text. Plain text is returned unchanged.
local function cpLocalizeText(value)
	local text = tostring(value or "")
	if Engine ~= nil and type(Engine.Localize) == "function" and string.match(text, "^[A-Z0-9_]+$") then
		local ok, localized = pcall(Engine.Localize, text)
		if ok and type(localized) == "string" and localized ~= "" then
			return localized
		end
	end
	return text
end

local function debugLog(message)
	if CampaignRank ~= nil and type(CampaignRank.Debug) == "function" then
		pcall(CampaignRank.Debug, message)
	end
end

local patchMarkers = CP_TEST_PATCH_MARKERS
if type(patchMarkers) ~= "table" then
	patchMarkers = {}
	CP_TEST_PATCH_MARKERS = patchMarkers
end

local function getPatch(name)
	return patchMarkers[name]
end

local function setPatch(name, value)
	patchMarkers[name] = value
end

local function getLevelingModule()
	if type(CPLeveling) == "table" then
		return CPLeveling
	end
	local ok, loaded = pcall(require, "ui.leveling.leveling")
	if ok and type(loaded) == "table" then
		CPLeveling = loaded
		return loaded
	end
	return nil
end

local function getPermanentMode(mode)
	if mode ~= nil then
		return mode
	end
	if CoD ~= nil and CoD.PrestigeUtility ~= nil and type(CoD.PrestigeUtility.GetPermanentUnlockMode) == "function" then
		local ok, value = pcall(CoD.PrestigeUtility.GetPermanentUnlockMode)
		if ok then
			return value
		end
	end
	return nil
end

local function applyWeaponLevelOverrides()
	local leveling = getLevelingModule()
	if leveling == nil then
		debugLog("weapon level overrides skipped: Leveling unavailable")
		return false
	end

	local marker = getPatch("__cp_test_weapon_level_patch")
	if marker == nil then
		marker = { originals = {}, patched = {} }
		setPatch("__cp_test_weapon_level_patch", marker)
	end
	local originals = marker.originals
	local patched = marker.patched

	local function normalizeItemIndex(value)
		local number = tonumber(value)
		if number == nil then
			return nil
		end
		number = math.floor(number + 0.5)
		if number < 0 then
			return nil
		end
		return number
	end

	local function resolveWeaponItemIndex(controller, itemIndex)
		local direct = normalizeItemIndex(itemIndex)
		if direct ~= nil then
			return direct
		end

		local okCAC, cacValue = pcall(function()
			if CoD ~= nil and CoD.CACUtility ~= nil and type(CoD.CACUtility.GetGunLevelWeaponIndex) == "function" then
				local idx = CoD.CACUtility.GetGunLevelWeaponIndex(controller)
				idx = normalizeItemIndex(idx)
				if idx ~= nil and (CoD.CACUtility.EmptyItemIndex == nil or idx ~= CoD.CACUtility.EmptyItemIndex) then
					return idx
				end
			end
			return nil
		end)
		if okCAC and cacValue ~= nil then
			return cacValue
		end

		local okGunsmith, gunsmithValue = pcall(function()
			if type(CoD) == "table" and type(CoD.GetCustomization) == "function" then
				local idx = CoD.GetCustomization(controller, "weapon_index")
				idx = normalizeItemIndex(idx)
				if idx ~= nil then
					return idx
				end
			end
			return nil
		end)
		if okGunsmith and gunsmithValue ~= nil then
			return gunsmithValue
		end

		local okModel, modelValue = pcall(function()
			local root = Engine.GetGlobalModel()
			if root == nil then
				return nil
			end
			local levelingModel = Engine.GetModel(root, "Leveling")
			if levelingModel == nil then
				return nil
			end
			local model = Engine.GetModel(levelingModel, "weaponItemIndex")
			if model == nil then
				return nil
			end
			return normalizeItemIndex(Engine.GetModelValue(model))
		end)
		if okModel and modelValue ~= nil then
			return modelValue
		end

		return nil
	end

	local function progression(controller, itemIndex)
		local ok, info = pcall(function()
			local resolvedItem = resolveWeaponItemIndex(controller, itemIndex)
			local xp = leveling.getWeaponXp(resolvedItem)
			local level = leveling.weaponLevelForXp(xp)
			local cap = leveling.getWeaponLevelCap()
			return {
				itemIndex = resolvedItem,
				xp = xp,
				level = level,
				cap = cap,
				progress = leveling.weaponProgressForXp(xp),
				isMax = level >= cap
			}
		end)
		if ok and type(info) == "table" and type(info.level) == "number" then
			return info
		end
		return nil
	end

	if next(patched) == nil then
		originals.GetCurrentWeaponLevel = GetCurrentWeaponLevel
		originals.GetCurrentWeaponLevelFromLoadout = GetCurrentWeaponLevelFromLoadout
		originals.GetNextWeaponLevel = GetNextWeaponLevel
		originals.GetCurrentWeaponXP = GetCurrentWeaponXP
		originals.IsWeaponLevelMax = IsWeaponLevelMax
		originals.GetGunsmithCurrentWeaponLevel = GetGunsmithCurrentWeaponLevel
		originals.GetGunsmithNextWeaponLevel = GetGunsmithNextWeaponLevel
		originals.GetGunsmithCurrentWeaponXP = GetGunsmithCurrentWeaponXP
		if Engine ~= nil and type(Engine.IsItemAttachmentLocked) == "function" then
			originals.EngineIsItemAttachmentLocked = Engine.IsItemAttachmentLocked
		end
		if CoD ~= nil and CoD.CACUtility ~= nil and type(CoD.CACUtility.GetCurrentWeaponXP) == "function" then
			originals.CACGetCurrentWeaponXP = CoD.CACUtility.GetCurrentWeaponXP
		end

		patched.GetCurrentWeaponLevel = function(controller, itemIndex, ...)
			local info = progression(controller, itemIndex)
			if info == nil then
				if type(originals.GetCurrentWeaponLevel) == "function" then
					return originals.GetCurrentWeaponLevel(controller, itemIndex, ...)
				end
				return 1
			end
			if info.isMax then
				return "MPUI_MAX_CAPS"
			end
			return info.level
		end

		patched.GetCurrentWeaponLevelFromLoadout = function(controller, itemIndex, ...)
			local info = progression(controller, itemIndex)
			if info == nil then
				if type(originals.GetCurrentWeaponLevelFromLoadout) == "function" then
					return originals.GetCurrentWeaponLevelFromLoadout(controller, itemIndex, ...)
				end
				return 1
			end
			if info.isMax then
				return "MPUI_MAX_CAPS"
			end
			return info.level
		end

		patched.GetNextWeaponLevel = function(controller, itemIndex, ...)
			local info = progression(controller, itemIndex)
			if info == nil then
				if type(originals.GetNextWeaponLevel) == "function" then
					return originals.GetNextWeaponLevel(controller, itemIndex, ...)
				end
				return 2
			end
			return math.min(info.cap, info.level + 1)
		end

		patched.GetCurrentWeaponXP = function(controller, itemIndex, ...)
			local info = progression(controller, itemIndex)
			if info == nil then
				if type(originals.GetCurrentWeaponXP) == "function" then
					return originals.GetCurrentWeaponXP(controller, itemIndex, ...)
				end
				return 0
			end
			return info.progress
		end

		patched.IsWeaponLevelMax = function(weaponIndex, controller, mode, ...)
			local info = progression(controller, weaponIndex)
			if info == nil then
				if type(originals.IsWeaponLevelMax) == "function" then
					return originals.IsWeaponLevelMax(weaponIndex, controller, mode, ...)
				end
				return false
			end
			return info.isMax
		end

		patched.GetGunsmithCurrentWeaponLevel = function(controller, mode, ...)
			local info = progression(controller, nil)
			if info == nil then
				if type(originals.GetGunsmithCurrentWeaponLevel) == "function" then
					return originals.GetGunsmithCurrentWeaponLevel(controller, mode, ...)
				end
				return 1
			end
			if info.isMax then
				return "MPUI_MAX_CAPS"
			end
			return info.level
		end

		patched.GetGunsmithNextWeaponLevel = function(controller, mode, ...)
			local info = progression(controller, nil)
			if info == nil then
				if type(originals.GetGunsmithNextWeaponLevel) == "function" then
					return originals.GetGunsmithNextWeaponLevel(controller, mode, ...)
				end
				return 2
			end
			return math.min(info.cap, info.level + 1)
		end

		patched.GetGunsmithCurrentWeaponXP = function(controller, mode, ...)
			local info = progression(controller, nil)
			if info == nil then
				if type(originals.GetGunsmithCurrentWeaponXP) == "function" then
					return originals.GetGunsmithCurrentWeaponXP(controller, mode, ...)
				end
				return 0
			end
			return info.progress
		end

		patched.CACGetCurrentWeaponXP = function(controller, weaponIndex, mode, ...)
			local info = progression(controller, weaponIndex)
			if info ~= nil then
				return info.xp
			end
			if type(originals.CACGetCurrentWeaponXP) == "function" then
				return originals.CACGetCurrentWeaponXP(controller, weaponIndex, mode, ...)
			end
			return 0
		end

		patched.EngineIsItemAttachmentLocked = function(controller, weaponIndex, itemIndex, mode, ...)
			local info = progression(controller, weaponIndex)
			if info ~= nil and Engine ~= nil and type(Engine.GetItemAttachmentRank) == "function" then
				local rankMode = getPermanentMode(mode)
				local okRank, rank = pcall(Engine.GetItemAttachmentRank, weaponIndex, itemIndex, rankMode)
				if okRank and type(rank) == "number" and rank >= 0 then
					local requiredLevel = math.floor(rank) + 2
					if info.level >= requiredLevel then
						return false
					end
				end
			end
			local original = originals.EngineIsItemAttachmentLocked
			if type(original) == "function" then
				if mode ~= nil then
					return original(controller, weaponIndex, itemIndex, mode, ...)
				end
				return original(controller, weaponIndex, itemIndex, ...)
			end
			return false
		end
		debugLog("weapon level overrides installed")
	end

	GetCurrentWeaponLevel = patched.GetCurrentWeaponLevel
	GetCurrentWeaponLevelFromLoadout = patched.GetCurrentWeaponLevelFromLoadout
	GetNextWeaponLevel = patched.GetNextWeaponLevel
	GetCurrentWeaponXP = patched.GetCurrentWeaponXP
	IsWeaponLevelMax = patched.IsWeaponLevelMax
	GetGunsmithCurrentWeaponLevel = patched.GetGunsmithCurrentWeaponLevel
	GetGunsmithNextWeaponLevel = patched.GetGunsmithNextWeaponLevel
	GetGunsmithCurrentWeaponXP = patched.GetGunsmithCurrentWeaponXP

	if Engine ~= nil then
		if originals.EngineIsItemAttachmentLocked == nil and type(Engine.IsItemAttachmentLocked) == "function" then
			originals.EngineIsItemAttachmentLocked = Engine.IsItemAttachmentLocked
		end
		if originals.EngineIsItemAttachmentLocked ~= nil then
			Engine.IsItemAttachmentLocked = patched.EngineIsItemAttachmentLocked
		end
	end
	if CoD ~= nil and CoD.CACUtility ~= nil then
		if originals.CACGetCurrentWeaponXP == nil and type(CoD.CACUtility.GetCurrentWeaponXP) == "function" then
			originals.CACGetCurrentWeaponXP = CoD.CACUtility.GetCurrentWeaponXP
		end
		if originals.CACGetCurrentWeaponXP ~= nil then
			CoD.CACUtility.GetCurrentWeaponXP = patched.CACGetCurrentWeaponXP
		end
	end

	return true
end

CustomMenus.applyWeaponLevelOverrides = applyWeaponLevelOverrides

local function toNonNegativeInteger(value, fallback)
	local number = tonumber(value)
	if number == nil then
		return fallback
	end
	number = math.floor(number)
	if number < 0 then
		return fallback
	end
	return number
end

local function setSavedKits(count)
	cachedKits = toNonNegativeInteger(count, 0)
	return cachedKits
end

function CustomMenus.getSavedKits()
	if CampaignRank ~= nil and type(CampaignRank.LoadKits) == "function" then
		local ok, saved = pcall(CampaignRank.LoadKits)
		if ok and type(saved) == "number" then
			return setSavedKits(saved)
		end
	end
	if cachedKits ~= nil then
		return cachedKits
	end
	return 0
end

local function cpKitCost(index)
	return 1
end

function CustomMenus.spendSavedKit(controller, cost)
	cost = cost or 1
	local kits = CustomMenus.getSavedKits()
	if kits < cost or CampaignRank == nil or type(CampaignRank.SaveKits) ~= "function" then
		return false
	end
	local remaining = kits - cost
	local ok = pcall(CampaignRank.SaveKits, remaining)
	if not ok then
		return false
	end
	setSavedKits(remaining)
	CustomMenus.setControllerKitModels(controller or 0)
	debugLog("kits spent=" .. cost .. " remaining=" .. remaining)
	return true
end

-- Grants unlock tokens (fabrication kits). Level-ups call this; it keeps the cached
-- count and the on-screen token models in sync with the native save.
function CustomMenus.addKits(amount, reason)
	local add = toNonNegativeInteger(amount, 0)
	if add <= 0 then
		return CustomMenus.getSavedKits()
	end
	if CampaignRank == nil or type(CampaignRank.SaveKits) ~= "function" then
		debugLog("kits grant failed: native SaveKits unavailable")
		return CustomMenus.getSavedKits()
	end
	local total = CustomMenus.getSavedKits() + add
	local okSave, written = pcall(CampaignRank.SaveKits, total)
	if not okSave or written ~= true then
		debugLog("kits grant failed amount=" .. add .. " total=" .. total)
		return nil
	end
	setSavedKits(total)
	-- The native save already succeeded at this point. UI/model refresh must not
	-- turn this into a "failed" grant, otherwise the caller retries forever and
	-- re-adds the tokens on every retry.
	pcall(CustomMenus.setControllerKitModels, 0)
	debugLog("kits granted=" .. add .. " total=" .. total .. " reason=" .. tostring(reason))
	return total
end

local patchedGetAllUnlockTokens = nil

local function applyFormatOverride()
	local marker = getPatch("__cp_test_format_patch")
	if marker ~= nil then
		patchedGetAllUnlockTokens = marker
		GetAllUnlockTokens = marker
		return
	end
	if patchedGetAllUnlockTokens == nil or GetAllUnlockTokens ~= patchedGetAllUnlockTokens then
		patchedGetAllUnlockTokens = function(controller, value)
			local kits = CustomMenus.getSavedKits()
			local ok, text = pcall(Engine.Localize, "CPUI_FABRICATION_KITS_AVAILABLE", kits)
			if ok and text ~= nil and text ~= "" then
				return text
			end
			return Engine.Localize("MPUI_UNLOCK_TOKENS_AVAILABLE", kits)
		end
		GetAllUnlockTokens = patchedGetAllUnlockTokens
		setPatch("__cp_test_format_patch", patchedGetAllUnlockTokens)
	end
end

local patchedIsCACHaveTokens = nil
local patchedEnginePurchaseItem = nil
local patchedIsItemPurchased = nil

local function getPurchaseContext()
	local context = {
		customizationMode = nil,
		permanentMode = nil,
		sessionMode = nil
	}
	if CoD ~= nil and CoD.CCUtility ~= nil then
		context.customizationMode = CoD.CCUtility.customizationMode
	end
	if CoD ~= nil and CoD.PrestigeUtility ~= nil and type(CoD.PrestigeUtility.GetPermanentUnlockMode) == "function" then
		local ok, mode = pcall(CoD.PrestigeUtility.GetPermanentUnlockMode)
		if ok then
			context.permanentMode = mode
		end
	end
	if Engine ~= nil and type(Engine.CurrentSessionMode) == "function" then
		local ok, mode = pcall(Engine.CurrentSessionMode)
		if ok then
			context.sessionMode = mode
		end
	end
	return context
end

local function resolvePurchaseMode(explicitMode, context)
	if explicitMode ~= nil then
		return explicitMode
	end
	if context.permanentMode ~= nil then
		return context.permanentMode
	end
	if context.customizationMode ~= nil then
		return context.customizationMode
	end
	if context.sessionMode ~= nil then
		return context.sessionMode
	end
	if Enum ~= nil and Enum.eModes ~= nil and Enum.eModes.MODE_CAMPAIGN ~= nil then
		return Enum.eModes.MODE_CAMPAIGN
	end
	return nil
end

local function getTokenMode()
	return resolvePurchaseMode(nil, getPurchaseContext())
end

local function itemPurchaseState(controller, itemIndex, mode)
	if Engine == nil or type(Engine.IsItemPurchased) ~= "function" then
		return nil
	end
	local index = tonumber(itemIndex)
	if index == nil or index < 0 then
		return nil
	end
	local ok, purchased
	if mode ~= nil then
		ok, purchased = pcall(Engine.IsItemPurchased, controller, index, mode)
	else
		ok, purchased = pcall(Engine.IsItemPurchased, controller, index)
	end
	if not ok then
		return nil
	end
	if purchased == true or purchased == 1 then
		return true
	end
	if purchased == false or purchased == 0 then
		return false
	end
	return nil
end

local function savedItemPurchased(index)
	if CampaignRank == nil or type(CampaignRank.IsPurchasedItem) ~= "function" then
		return false
	end
	local ok, result = pcall(CampaignRank.IsPurchasedItem, index)
	return ok and result == true
end

local function savePurchasedItem(index)
	if CampaignRank == nil or type(CampaignRank.SavePurchasedItem) ~= "function" then
		return false
	end
	local ok, result = pcall(CampaignRank.SavePurchasedItem, index)
	return ok and result == true
end

-- Purchased items live only in the CampaignRank save file, so the engine (and
-- therefore GSC) sees them as not purchased. Publish the owned index list so
-- the purchase sync can send it to the server (cybercore "_pro" upgrades are a
-- flag rather than a separate equip). The whole list is re-read from the save
-- on every publish.
local CP_PURCHASED_PROBE_MAX = 1024

function CP_PublishPurchasedItems(extraIndex)
	local owned = {}
	for index = 0, CP_PURCHASED_PROBE_MAX do
		if savedItemPurchased(index) then
			owned[index] = true
		end
	end
	if CPCustomCores ~= nil then
		pcall(CPCustomCores.appendOwned, owned)
	end
	local extra = tonumber(extraIndex)
	if extra ~= nil and extra >= 0 then
		owned[extra] = true
	end
	local indexes = {}
	for index in pairs(owned) do
		indexes[#indexes + 1] = index
	end
	table.sort(indexes)
	local parts = {}
	for i = 1, #indexes do
		parts[i] = tostring(indexes[i])
	end
	local joined = table.concat(parts, ",")
	if joined == "" and Engine ~= nil and type(Engine.DvarString) == "function" then
		local okCur, current = pcall(Engine.DvarString, nil, "cp_test_purchased_items")
		if okCur and type(current) == "string" and current ~= "" then
			return current
		end
	end
	if Engine ~= nil and type(Engine.SetDvar) == "function" then
		pcall(Engine.SetDvar, "cp_test_purchased_items", joined)
	end
	if Engine ~= nil and type(Engine.SendMenuResponse) == "function" then
		local okSend, errSend = pcall(Engine.SendMenuResponse, 0, "cp_purchases", "purchases:" .. joined)
		if not okSend then
			debugLog("send purchases err=" .. tostring(errSend))
		end
	end
	return joined
end

local function applyPurchaseStateOverride()
	if Engine == nil or type(Engine.IsItemPurchased) ~= "function" then
		return
	end
	local marker = getPatch("__cp_test_is_item_purchased_patch")
	if marker ~= nil then
		patchedIsItemPurchased = marker
		Engine.IsItemPurchased = marker
		return
	end
	if patchedIsItemPurchased == nil or Engine.IsItemPurchased ~= patchedIsItemPurchased then
		local original = Engine.IsItemPurchased
		patchedIsItemPurchased = function(controller, itemIndex, ...)
			-- Custom core abilities do not exist in the engine's item table.
			if CPCustomCores ~= nil and CPCustomCores.isCustomIndex(itemIndex) then
				return savedItemPurchased(tonumber(itemIndex))
			end
			local ok, result = pcall(original, controller, itemIndex, ...)
			if ok and (result == true or result == 1) then
				return result
			end
			local index = tonumber(itemIndex)
			local saved = index ~= nil and savedItemPurchased(index) or false
			debugLog("is purchased item=" .. tostring(itemIndex) .. " original=" .. tostring(result) .. " saved=" .. tostring(saved))
			if saved then
				return true
			end
			if ok then
				return result
			end
			return false
		end
		Engine.IsItemPurchased = patchedIsItemPurchased
		setPatch("__cp_test_is_item_purchased_patch", patchedIsItemPurchased)
	end
end

local function isInGameUI()
	if Engine == nil or type(Engine.IsInGame) ~= "function" then
		return false
	end
	local ok, result = pcall(Engine.IsInGame)
	return ok and (result == true or result == 1)
end

local function isFrontendRankContext()
	-- Campaign pregame lobby is frontend (pre-GSC). Be permissive: only block
	-- when clearly in live gameplay. If uncertain, allow override.
	local okInGame, inGame = pcall(function()
		return Engine ~= nil and type(Engine.IsInGame) == "function" and Engine.IsInGame()
	end)
	local inGameNow = okInGame and (inGame == true or inGame == 1)
	if not inGameNow then
		return true
	end
	-- Some lobby states may report in-game-ish; allow if not in a running match UI.
	local okLobby, inLobby = pcall(function()
		return Engine ~= nil and type(Engine.IsInLobby) == "function" and Engine.IsInLobby()
	end)
	if okLobby and (inLobby == true or inLobby == 1) then
		return true
	end
	return false
end

local function getLiveLevel()
	if Engine == nil or type(Engine.GetGlobalModel) ~= "function" or type(Engine.GetModel) ~= "function" then
		return nil
	end
	local ok, value = pcall(function()
		local root = Engine.GetGlobalModel()
		if root == nil then
			return nil
		end
		local leveling = Engine.GetModel(root, "Leveling")
		if leveling == nil then
			return nil
		end
		local model = Engine.GetModel(leveling, "playerLevel")
		if model == nil then
			return nil
		end
		return Engine.GetModelValue(model)
	end)
	if not ok then
		return nil
	end
	return tonumber(value)
end

-- The live level only exists once a mission's HUD is up. The loadout prompt at
-- mission start opens before that, so fall back to the level in the text save.
-- Kept with the patch markers because installed hooks outlive a script reload;
-- each reload clears it so a level gained since then is picked up.
setPatch("text_save_level", nil)
local function getSavedLevel()
	local level = getLiveLevel()
	if level ~= nil and level >= 1 then
		return level
	end
	local textSaveLevel = getPatch("text_save_level")
	if textSaveLevel == nil then
		local ok, saved = pcall(function()
			local leveling = getLevelingModule()
			return leveling.getInfo(leveling.loadXp()).level
		end)
		textSaveLevel = ok and tonumber(saved) or nil
		setPatch("text_save_level", textSaveLevel)
		debugLog("saved level from text save: " .. tostring(saved))
	end
	return textSaveLevel
end

local function getUnlockInfo(itemIndex, controller)
	if Engine == nil or type(Engine.GetUnlockableInfoModelByIndex) ~= "function" then
		return nil
	end
	local okMode, mode = pcall(function()
		if CoD ~= nil and CoD.PrestigeUtility ~= nil and type(CoD.PrestigeUtility.GetPermanentUnlockMode) == "function" then
			return CoD.PrestigeUtility.GetPermanentUnlockMode()
		end
		if Enum ~= nil and Enum.eModes ~= nil then
			return Enum.eModes.MODE_MULTIPLAYER
		end
		return nil
	end)
	if not okMode then
		return nil
	end
	local ok, info = pcall(Engine.GetUnlockableInfoModelByIndex, itemIndex, "cp_test_unlock_check_" .. tostring(itemIndex), mode)
	if not ok or info == nil then
		return nil
	end
	local okValues, levelValue, slotValue, refValue = pcall(function()
		local level = nil
		local slot = nil
		local ref = nil
		local levelModel = Engine.GetModel(info, "unlockLevel")
		if levelModel ~= nil then
			level = Engine.GetModelValue(levelModel)
		end
		local slotModel = Engine.GetModel(info, "loadoutSlot")
		if slotModel ~= nil then
			slot = Engine.GetModelValue(slotModel)
		end
		if type(Engine.GetItemRef) == "function" then
			local okRef, result = pcall(Engine.GetItemRef, itemIndex, mode)
			if okRef then
				ref = result
			end
		end
		return level, slot, ref
	end)
	if not okValues then
		return nil
	end
	return {
		level = tonumber(levelValue),
		slot = slotValue,
		ref = refValue,
		mode = mode
	}
end

local function getUnlockLevel(itemIndex, controller)
	local info = getUnlockInfo(itemIndex, controller)
	if info == nil then
		return nil
	end
	return info.level
end

local function isWeaponUnlock(info)
	if info == nil then
		return false
	end
	return info.slot == "primary" or info.slot == "secondary"
end

local function applyCamoKillOverrides()
	debugLog("applyCamoKillOverrides start v9")
	local leveling = getLevelingModule()
	local logSeen = {}

	local function logOnce(key, message)
		if logSeen[key] then return end
		logSeen[key] = true
		debugLog(message)
	end

	local function normalizeIndex(value)
		local number = tonumber(value)
		if number == nil then return nil end
		number = math.floor(number + 0.5)
		if number < 0 then return nil end
		return number
	end

	local function isValidWeaponItem(item)
		if item == nil then return false end
		if CoD ~= nil and CoD.CACUtility ~= nil and CoD.CACUtility.EmptyItemIndex ~= nil and item == CoD.CACUtility.EmptyItemIndex then
			return false
		end
		return true
	end

	local function getSessionMode()
		local eModes = Enum and Enum.eModes or nil
		if CoD ~= nil then
			if CoD.isZombie then return eModes and eModes.MODE_ZOMBIES end
			if CoD.isCampaign then return eModes and eModes.MODE_CAMPAIGN end
			if CoD.isMultiplayer then return eModes and eModes.MODE_MULTIPLAYER end
		end
		local mode = nil
		pcall(function() mode = Engine.CurrentSessionMode() end)
		return tonumber(mode)
	end

	local function getWeaponClass(weaponItem)
		local item = normalizeIndex(weaponItem)
		if item == nil then return nil end
		local mode = getSessionMode()
		local class = nil
		if mode ~= nil then
			pcall(function() class = Engine.GetItemGroup(item, mode) end)
		end
		if type(class) ~= "string" or class == "" then
			pcall(function() class = Engine.GetItemGroupByIndex(item) end)
		end
		if type(class) ~= "string" or class == "" then
			local ref = nil
			pcall(function() ref = Engine.GetItemRef(item, mode or 0) end)
			if type(ref) ~= "string" or ref == "" then
				pcall(function() ref = Engine.GetItemRef(item) end)
			end
			if type(ref) == "string" and ref ~= "" then
				local lower = string.lower(ref)
				if string.find(lower, "pistol", 1, true) then class = "weapon_pistol"
				elseif string.find(lower, "launcher", 1, true) then class = "weapon_launcher"
				elseif string.find(lower, "sniper", 1, true) then class = "weapon_sniper"
				elseif string.find(lower, "shotgun", 1, true) or string.find(lower, "cqb", 1, true) then class = "weapon_cqb"
				elseif string.find(lower, "smg", 1, true) then class = "weapon_smg"
				elseif string.find(lower, "lmg", 1, true) then class = "weapon_lmg"
				elseif string.find(lower, "knife", 1, true) or string.find(lower, "melee", 1, true) then class = "weapon_knife"
				elseif string.find(lower, "assault", 1, true) or string.find(lower, "ar_", 1, true) then class = "weapon_assault"
				end
			end
		end
		if type(class) ~= "string" or class == "" then return nil end
		if class == "weapon_shotgun" then class = "weapon_cqb" end
		if class == "weapon_projectile" then class = "weapon_launcher" end
		if class == "weapon_melee" then class = "weapon_knife" end
		return class
	end

	-- Accepted after "all_" in the requirement column: all_pistol,
	-- all_launcher, all_smg, all_assault, all_lmg, all_cqb, all_sniper,
	-- all_knife (plural/weapon_ prefixes also accepted).
	local CAMO_CLASS_ALIASES = {
		pistol = "weapon_pistol", pistols = "weapon_pistol",
		launcher = "weapon_launcher", launchers = "weapon_launcher", projectile = "weapon_launcher", projectiles = "weapon_launcher",
		smg = "weapon_smg", smgs = "weapon_smg",
		assault = "weapon_assault", assaults = "weapon_assault",
		assault_rifle = "weapon_assault", assault_rifles = "weapon_assault",
		ar = "weapon_assault", ars = "weapon_assault",
		lmg = "weapon_lmg", lmgs = "weapon_lmg",
		cqb = "weapon_cqb", shotgun = "weapon_cqb", shotguns = "weapon_cqb",
		sniper = "weapon_sniper", snipers = "weapon_sniper",
		knife = "weapon_knife", knives = "weapon_knife", melee = "weapon_knife",
	}

	local function normalizeCamoClass(token)
		if type(token) ~= "string" then return nil end
		local key = string.lower(token)
		key = string.gsub(key, "^weapon_", "")
		local mapped = CAMO_CLASS_ALIASES[key]
		if mapped ~= nil then return mapped end
		if string.match(key, "^[a-z0-9_]+$") ~= nil then return "weapon_" .. key end
		return nil
	end

	-- Campaign (CP) camo entries and requirements are driven by this CSV; it
	-- is included in core_mod.zone as a stringtable asset. The unique camo refs
	-- define which entries appear in the campaign camo menu (and in what order).
	-- Format (header row required, "default" applies to any unlisted class):
	--   camo,class,requirement,name
	--   camo_arctic,default,100
	--   camo_arctic,weapon_pistol,25
	--   camo_woodlums,default,all
	--   my_custom_ref,default,50,My Camo
	-- "requirement" is a kill count, "all"/"prev"/"previous"/"chain" to
	-- require every camo listed above it (same weapon), or
	-- "all_pistol"/"all_launcher"/"all_smg"/"all_assault"/"all_lmg"/"all_cqb"/
	-- "all_sniper"/"all_knife" to require every camo listed above it on every
	-- weapon of that class (e.g. all_pistol = all previous camos unlocked on
	-- every pistol), or "darkmatter"/"dark_matter"/"dm"/"all_everything"/
	-- "all_camos"/"all_weapons" to require every camo listed above it on every
	-- weapon in every class. Place the Dark Matter row last in the CSV so it
	-- acts as a true capstone. A camo with "all" as the first entry is
	-- unlocked immediately. A class-specific number overrides a class-wide/all
	-- keyword for that class.
	-- "name" is optional and only needed to override a stock name or label a
	-- custom entry.
	local CP_REQ_CSV = "ui/leveling/camo_requirements_cp.csv"
	local cpCsvReqs = nil
	local cpCsvOrder = nil
	local cpCsvNames = nil

	local function loadCpCsvReqs()
		if cpCsvReqs ~= nil then return cpCsvReqs end
		local reqs = {}
		local order = {}
		local names = {}
		local seen = {}
		local ok, count = pcall(function() return Engine.GetTableRowCount(CP_REQ_CSV) end)
		if not ok or type(count) ~= "number" or count <= 0 then
			logOnce("csv:missing", "camo csv: table missing or unloaded: " .. CP_REQ_CSV)
			return reqs
		end
		for row = 0, count - 1 do
			local rowOk, ref, class, amount = pcall(function()
				return Engine.TableGetColumnValueForRow(CP_REQ_CSV, row, 0),
					Engine.TableGetColumnValueForRow(CP_REQ_CSV, row, 1),
					Engine.TableGetColumnValueForRow(CP_REQ_CSV, row, 2)
			end)
			local name = nil
			if rowOk then
				local nameOk, value = pcall(function()
					return Engine.TableGetColumnValueForRow(CP_REQ_CSV, row, 3)
				end)
				if nameOk then name = value end
			end
			if rowOk and type(ref) == "string" and ref ~= "" and type(class) == "string" and class ~= "" then
				local refKey = string.lower(ref)
				local classKey = string.lower(class)
				local isHeader = classKey == "class" or classKey == "requirement"
				if not isHeader then
					local req = tonumber(amount)
					if req == nil and type(amount) == "string" then
						local token = string.lower((string.gsub(amount, "%s+", "")))
						if token == "all" or token == "prev" or token == "previous" or token == "chain" then
							req = "all"
						elseif token == "darkmatter" or token == "dark_matter" or token == "dm"
							or token == "all_everything" or token == "all_all"
							or token == "all_camos" or token == "all_weapons" then
							-- Every previous camo on every weapon, all classes.
							req = "class:*"
						elseif string.sub(token, 1, 4) == "all_" then
							local class = normalizeCamoClass(string.sub(token, 5))
							if class ~= nil then
								req = "class:" .. class
							end
						end
					end
					local key = classKey
					if key == "all" then key = "default" end
					-- Register every listed camo so the campaign menu order is
					-- driven by the CSV even when a requirement is 0/blank.
					if not seen[refKey] then
						seen[refKey] = true
						table.insert(order, refKey)
						if type(name) == "string" and name ~= "" then
							names[refKey] = name
						end
					end
					if req ~= nil and (type(req) == "string" or req >= 0) then
						reqs[refKey] = reqs[refKey] or {}
						reqs[refKey][key] = req
					end
				end
			end
		end
		cpCsvReqs = reqs
		cpCsvOrder = order
		cpCsvNames = names
		logOnce("csv:loaded", "camo csv: loaded " .. tostring(count) .. " rows, " .. tostring(#order) .. " camos from " .. CP_REQ_CSV .. " [" .. table.concat(order, ",") .. "]")
		return cpCsvReqs
	end

	local function cpReqFromCsv(camoRef, class)
		local reqs = loadCpCsvReqs()
		local entry = reqs[string.lower(camoRef)]
		if entry == nil then return nil end
		if class ~= nil then
			local byClass = entry[string.lower(class)]
			if byClass ~= nil then return byClass end
		end
		return entry.default
	end

	-- Fallback used only if the CSV is missing a camo/class entry.
	local CP_CAMO_REQS = {
		camo_arctic   = { default = 100, weapon_pistol = 25,  weapon_launcher = 30 },
		camo_jungle   = { default = 200, weapon_pistol = 60,  weapon_launcher = 75 },
		camo_hunstman = { default = 400, weapon_pistol = 100, weapon_launcher = 150 },
		camo_woodlums = { default = 650, weapon_pistol = 150, weapon_launcher = 300 },
	}
	-- Zombies camo tiers.
	local ZM_CAMO_REQS = {
		camo_contagious = { default = 100, weapon_pistol = 50, weapon_smg = 80, weapon_cqb = 80, weapon_sniper = 50, weapon_launcher = 25, weapon_knife = 50 },
		camo_fear       = { default = 300, weapon_pistol = 100, weapon_smg = 250, weapon_cqb = 250, weapon_sniper = 100, weapon_launcher = 50, weapon_knife = 100 },
		camo_wmd        = { default = 600, weapon_pistol = 200, weapon_smg = 500, weapon_cqb = 500, weapon_sniper = 200, weapon_launcher = 100, weapon_knife = 200 },
		camo_redhex     = { default = 1000, weapon_pistol = 400, weapon_smg = 900, weapon_cqb = 900, weapon_sniper = 400, weapon_launcher = 200, weapon_knife = 350 },
	}
	-- Multiplayer base-camo headshot tiers, reused as kill tiers. Knife uses
	-- its own (higher) kill counts.
	local MP_CAMO_TIERS = {
		camo_jungletek = 1, camo_ash = 2, camo_flectarn = 3, camo_heatstroke = 4,
		camo_snowjob = 5, camo_dante = 6, camo_integer = 7, camo_speed6 = 8, camo_interpol = 9,
	}
	local MP_TIER_REQS = { 5, 10, 15, 20, 30, 40, 50, 75, 100 }
	local MP_KNIFE_TIER_REQS = { 10, 20, 40, 60, 80, 100, 120, 160, 200 }
	-- Fallback only when the model has no "ref". weaponOptionSubIndex is the
	-- attachment-table camo index (verified in-game: arctic=18, jungle=19,
	-- hunstman=20, woodlums=21, gold=15).
	local CAMO_REF_BY_SUB = {
		[0] = "camo_none",
		[1] = "camo_jungletek", [2] = "camo_ash", [3] = "camo_flectarn",
		[4] = "camo_heatstroke", [5] = "camo_snowjob", [6] = "camo_dante",
		[7] = "camo_integer", [8] = "camo_speed6", [9] = "camo_interpol",
		[10] = "camo_ardent", [11] = "camo_burnt", [12] = "camo_bliss",
		[13] = "camo_artofwar_battle", [14] = "camo_chameleon",
		[15] = "camo_gold", [16] = "camo_diamond", [17] = "camo_darkmatter",
		[18] = "camo_arctic", [19] = "camo_jungle", [20] = "camo_hunstman",
		[21] = "camo_woodlums", [22] = "camo_contagious", [23] = "camo_fear",
		[24] = "camo_wmd", [25] = "camo_redhex", [26] = "camo_zod_pap",
		[126] = "camo_zm_lucid",
	}

	local reqForCamo
	local getKillsForItem

	-- Weapon items grouped by class, used by "all_<class>" requirements such
	-- as all_pistol. Built once per session mode from the same 0..255 scan the
	-- stock CAC/combat-record menus use.
	local weaponLists = nil
	local weaponListsMode = nil

	local function getWeaponLists()
		local mode = getSessionMode()
		if weaponLists ~= nil and weaponListsMode == mode then
			return weaponLists
		end
		local byClass = {}
		if mode ~= nil and Engine ~= nil then
			for i = 0, 255 do
				local okCost, cost = pcall(Engine.GetItemAllocationCost, i, mode)
				if okCost and type(cost) == "number" and cost >= 0 then
					local slot = nil
					pcall(function() slot = Engine.GetLoadoutSlotForItem(i, mode) end)
					if slot == "primary" or slot == "secondary" or slot == "melee" then
						local class = getWeaponClass(i)
						if type(class) == "string" and string.sub(class, 1, 7) == "weapon_" then
							byClass[class] = byClass[class] or {}
							table.insert(byClass[class], i)
						end
					end
				end
			end
		end
		weaponLists = byClass
		weaponListsMode = mode
		return byClass
	end

	-- Flat list of every weapon across every class, used by the Dark Matter
	-- style requirement.
	local function getAllWeaponItems()
		local all = {}
		for _, list in pairs(getWeaponLists()) do
			for _, item in ipairs(list) do
				all[#all + 1] = item
			end
		end
		return all
	end

	local function camoSpecFor(ref, class)
		local spec = cpReqFromCsv(ref, class)
		if spec ~= nil then return spec end
		local fallback = CP_CAMO_REQS[ref]
		if fallback ~= nil then
			return fallback[class] or fallback.default
		end
		return nil
	end

	-- Returns the target weapon class for "all_<class>" requirements.
	local function camoSpecClass(spec)
		if type(spec) ~= "string" then return nil end
		return string.match(spec, "^class:(.+)$")
	end

	-- Is the camo at CSV position `index` unlocked for this weapon? Handles
	-- numeric kills, "all" (previous camos on this weapon), and
	-- "all_<class>" (previous camos on every weapon of that class).
	-- `memo` keeps this cheap when several camos share prerequisites.
	local function isCamoUnlockedAt(index, weaponItem, kills, class, order, memo)
		local key = tostring(index) .. ":" .. tostring(weaponItem)
		if memo[key] ~= nil then return memo[key] end
		-- Guard against malformed/circular rows.
		memo[key] = false
		local spec = camoSpecFor(order[index], class)
		local unlocked = true
		if spec == "all" then
			for j = 1, index - 1 do
				if not isCamoUnlockedAt(j, weaponItem, kills, class, order, memo) then
					unlocked = false
					break
				end
			end
		else
			local scope = camoSpecClass(spec)
			if scope ~= nil then
				local weapons = (scope == "*") and getAllWeaponItems() or (getWeaponLists()[scope] or {})
				local indices = {}
				for _, other in ipairs(weapons) do
					indices[#indices + 1] = tostring(other)
				end
				logOnce("weapons:" .. scope, "camo scope " .. scope .. ": " .. tostring(#weapons) .. " weapons [" .. table.concat(indices, ",") .. "]")
				for _, other in ipairs(weapons) do
					local otherItem, otherKills = getKillsForItem(other)
					if otherItem ~= nil then
						local otherClass = getWeaponClass(otherItem)
						local allMet = true
						for j = 1, index - 1 do
							if not isCamoUnlockedAt(j, otherItem, otherKills, otherClass, order, memo) then
								allMet = false
								break
							end
						end
						if not allMet then
							unlocked = false
							break
						end
					end
				end
			elseif type(spec) == "number" then
				unlocked = (spec <= 0) or (kills >= spec)
			end
		end
		memo[key] = unlocked
		return unlocked
	end

	local function describeCamoRequirement(camoRef, weaponItem, kills)
		if type(camoRef) ~= "string" or camoRef == "" then return nil end
		local mode = getSessionMode()
		local eModes = Enum and Enum.eModes or {}
		local refKey = string.lower(camoRef)
		if mode ~= eModes.MODE_CAMPAIGN then
			local req = reqForCamo(camoRef, weaponItem)
			if type(req) ~= "number" then return nil end
			local unlocked = (req <= 0) or (kills >= req)
			local progress = ""
			if req > 0 then
				progress = tostring(math.min(kills, req)) .. " " .. tostring(req)
			end
			return unlocked, progress, req
		end

		if cpCsvOrder == nil then loadCpCsvReqs() end
		local order = cpCsvOrder or {}
		local class = getWeaponClass(weaponItem)
		local target = nil
		for i = 1, #order do
			if order[i] == refKey then
				target = i
				break
			end
		end
		if target == nil then
			-- Not listed in the CSV (e.g. a stock extra): use the old lookup.
			local req = reqForCamo(camoRef, weaponItem)
			if type(req) ~= "number" then return nil end
			local unlocked = (req <= 0) or (kills >= req)
			local progress = ""
			if req > 0 then
				progress = tostring(math.min(kills, req)) .. " " .. tostring(req)
			end
			return unlocked, progress, req
		end

		local memo = {}
		local spec = camoSpecFor(order[target], class)
		local unlocked = isCamoUnlockedAt(target, weaponItem, kills, class, order, memo)
		local progress = ""
		if spec == "all" then
			local total = target - 1
			local count = 0
			for j = 1, total do
				if isCamoUnlockedAt(j, weaponItem, kills, class, order, memo) then
					count = count + 1
				end
			end
			if total > 0 then
				progress = tostring(count) .. " " .. tostring(total)
			end
		else
			local scope = camoSpecClass(spec)
			if scope ~= nil then
				-- Progress = how many weapons have every previous camo
				-- unlocked (all weapons for Dark Matter style rows).
				local weapons = (scope == "*") and getAllWeaponItems() or (getWeaponLists()[scope] or {})
				local total = #weapons
				local done = 0
				for _, other in ipairs(weapons) do
					local otherItem, otherKills = getKillsForItem(other)
					if otherItem ~= nil then
						local otherClass = getWeaponClass(otherItem)
						local allMet = true
						for j = 1, target - 1 do
							if not isCamoUnlockedAt(j, otherItem, otherKills, otherClass, order, memo) then
								allMet = false
								break
							end
						end
						if allMet then done = done + 1 end
					end
				end
				if total > 0 then
					progress = tostring(done) .. " " .. tostring(total)
				end
			elseif type(spec) == "number" and spec > 0 then
				progress = tostring(math.min(kills, spec)) .. " " .. tostring(spec)
			end
		end
		return unlocked, progress, spec
	end

	reqForCamo = function(camoRef, weaponItem)
		if type(camoRef) ~= "string" or camoRef == "" then return nil end
		local mode = getSessionMode()
		local eModes = Enum and Enum.eModes or {}
		local class = getWeaponClass(weaponItem)
		local refKey = string.lower(camoRef)
		if mode == eModes.MODE_ZOMBIES then
			local reqs = ZM_CAMO_REQS[refKey]
			if reqs == nil then return nil end
			return reqs[class] or reqs.default
		elseif mode == eModes.MODE_MULTIPLAYER then
			local tier = MP_CAMO_TIERS[refKey]
			if tier == nil then return nil end
			local reqs = (class == "weapon_knife") and MP_KNIFE_TIER_REQS or MP_TIER_REQS
			return reqs[tier]
		end
		local fromCsv = cpReqFromCsv(refKey, class)
		if fromCsv ~= nil then return fromCsv end
		local reqs = CP_CAMO_REQS[refKey]
		if reqs == nil then return nil end
		return reqs[class] or reqs.default
	end

	getKillsForItem = function(weaponItem)
		local item = normalizeIndex(weaponItem)
		if not isValidWeaponItem(item) then return nil, 0 end
		local kills = nil
		if leveling ~= nil and type(leveling.getWeaponKills) == "function" then
			local ok, value = pcall(leveling.getWeaponKills, item)
			if ok then kills = tonumber(value) end
		end
		return item, tonumber(kills) or 0
	end

	local function resolveWeaponItem(controller)
		local okCustom, custom = pcall(function()
			if type(CoD) == "table" and type(CoD.GetCustomization) == "function" then
				return CoD.GetCustomization(controller, "weapon_index")
			end
			return nil
		end)
		local item = okCustom and normalizeIndex(custom) or nil
		if isValidWeaponItem(item) then return item end

		local okCAC, cac = pcall(function()
			if CoD ~= nil and CoD.CACUtility ~= nil and type(CoD.CACUtility.GetGunLevelWeaponIndex) == "function" then
				return CoD.CACUtility.GetGunLevelWeaponIndex(controller)
			end
			return nil
		end)
		item = okCAC and normalizeIndex(cac) or nil
		if isValidWeaponItem(item) then return item end

		local okModel, value = pcall(function()
			local root = Engine.GetGlobalModel and Engine.GetGlobalModel() or nil
			local lm = root and Engine.GetModel(root, "Leveling") or nil
			local wm = lm and Engine.GetModel(lm, "weaponItemIndex") or nil
			return wm and Engine.GetModelValue(wm) or nil
		end)
		item = okModel and normalizeIndex(value) or nil
		if isValidWeaponItem(item) then return item end
		return nil
	end

	local function getKillsForWeapon(controller)
		local item = resolveWeaponItem(controller or 0)
		if item == nil then return nil, 0 end
		return getKillsForItem(item)
	end

	local function modelValue(model, name)
		local ok, value = pcall(function()
			local m = Engine.GetModel(model, name)
			if m == nil then return nil end
			return Engine.GetModelValue(m)
		end)
		if ok then return value end
		return nil
	end

	local function setModelValue(model, name, value)
		pcall(function()
			local m = Engine.GetModel(model, name)
			if m == nil then m = Engine.CreateModel(model, name) end
			if m ~= nil then Engine.SetModelValue(m, value) end
		end)
	end

	local function isCamoEntryType(optType)
		local camoGroup = Enum and Enum.eWeaponOptionGroup and Enum.eWeaponOptionGroup.WEAPONOPTION_GROUP_CAMO or nil
		return camoGroup ~= nil and tonumber(optType) == camoGroup
	end

	local function readCamoRef(value)
		local ref = nil
		if type(value) == "table" then
			ref = value.ref
			if type(ref) ~= "string" or ref == "" then ref = value.weaponOptionRef end
			if type(ref) ~= "string" or ref == "" then
				local sub = normalizeIndex(value.weaponOptionSubIndex)
				ref = sub ~= nil and CAMO_REF_BY_SUB[sub] or nil
			end
		elseif value ~= nil then
			ref = modelValue(value, "ref")
			if type(ref) ~= "string" or ref == "" then ref = modelValue(value, "weaponOptionRef") end
			if type(ref) ~= "string" or ref == "" then
				local sub = normalizeIndex(modelValue(value, "weaponOptionSubIndex"))
				ref = sub ~= nil and CAMO_REF_BY_SUB[sub] or nil
			end
		end
		if type(ref) ~= "string" or ref == "" then return nil end
		return ref
	end

	local camoSubByRef = nil

	local function getCamoSubIndex(camoRef)
		if camoSubByRef == nil then
			camoSubByRef = {}
			for sub, ref in pairs(CAMO_REF_BY_SUB) do
				camoSubByRef[string.lower(ref)] = sub
			end
		end
		return camoSubByRef[string.lower(camoRef)]
	end

	local function collectCamoModelsByRef(optionsTable)
		local byRef = {}
		if type(optionsTable) ~= "table" then return byRef end
		for _, list in pairs(optionsTable) do
			if type(list) == "table" then
				for _, item in ipairs(list) do
					local ref = readCamoRef(item)
					if ref ~= nil then
						byRef[string.lower(ref)] = item
					end
				end
			end
		end
		return byRef
	end

	local function resolveCamoName(name)
		local text = tostring(name)
		-- Localize CSV names that look like localisation keys; literal names
		-- (e.g. "My Camo") are used as-is.
		if Engine ~= nil and type(Engine.Localize) == "function" and string.match(text, "^[A-Z0-9_]+$") then
			local ok, localized = pcall(Engine.Localize, text)
			if ok and type(localized) == "string" and localized ~= "" then
				return localized
			end
		end
		return text
	end

	-- Rebuild the campaign camo bucket ("camo_cp") from the CSV so the menu
	-- shows exactly the camos listed there, in CSV order. Stock camos are
	-- reused by ref; no custom name is needed for them.
	local function applyCsvCamoBucket(optionsTable, controller, weaponIndex)
		if type(optionsTable) ~= "table" then return false end
		local eModes = Enum and Enum.eModes or {}
		if getSessionMode() ~= eModes.MODE_CAMPAIGN then return false end
		if cpCsvOrder == nil then loadCpCsvReqs() end
		local order = cpCsvOrder
		if order == nil or #order == 0 then return false end

		local byRef = collectCamoModelsByRef(optionsTable)
		local ctrl = normalizeIndex(controller) or 0
		local wIndex = normalizeIndex(weaponIndex)
		local list = {}
		local added = {}
		local refs = {}
		local resolved = 0
		-- Keep the stock "none" entry first so the player can still remove a
		-- camo. It has weaponOptionSubIndex 0, which several menu paths search
		-- for explicitly.
		local noneModel = byRef["camo_none"]
		if noneModel == nil then
			-- Some builds do not expose a "ref" on the none model; fall back to
			-- the camo entry with weaponOptionSubIndex 0.
			for _, bucket in pairs(optionsTable) do
				if type(bucket) == "table" then
					for _, item in ipairs(bucket) do
						if isCamoEntryType(modelValue(item, "weaponOptionType"))
							and normalizeIndex(modelValue(item, "weaponOptionSubIndex")) == 0 then
							noneModel = item
							break
						end
					end
				end
				if noneModel ~= nil then break end
			end
		end
		if noneModel ~= nil then
			table.insert(list, noneModel)
			added[noneModel] = true
		end
		for _, ref in ipairs(order) do
			local model = byRef[ref]
			if model == nil then
				local sub = getCamoSubIndex(ref)
				if sub ~= nil and wIndex ~= nil then
					local ok, created = pcall(function()
						return Engine.GetWeaponOptionsInfoModelByIndex(ctrl, sub, "WeaponOptions", wIndex, 0)
					end)
					if ok then model = created end
				end
			end
			if model ~= nil then
				if not added[model] then
					added[model] = true
					resolved = resolved + 1
					table.insert(refs, ref)
					setModelValue(model, "unlockSessionMode", eModes.MODE_CAMPAIGN)
					local name = cpCsvNames and cpCsvNames[ref] or nil
					if name ~= nil then
						setModelValue(model, "name", resolveCamoName(name))
					end
					table.insert(list, model)
				end
			else
				logOnce("missing:" .. ref, "camo csv: no model for ref " .. ref .. " (weapon=" .. tostring(wIndex) .. ")")
			end
		end
		if resolved > 0 then
			optionsTable["camo_cp"] = list
			logOnce("inject:" .. tostring(wIndex),
				"camo csv: campaign list " .. #list .. " entries (weapon=" .. tostring(wIndex)
				.. ") [" .. table.concat(refs, ",") .. "]")
			return true
		end
		logOnce("noresolve:" .. tostring(wIndex),
			"camo csv: no campaign camo refs resolved (weapon=" .. tostring(wIndex) .. "); keeping stock list")
		return false
	end

	local function applyToModelHandle(model, controller, weaponIndex)
		local optType = modelValue(model, "weaponOptionType")
		if not isCamoEntryType(optType) then return false end
		local filter = modelValue(model, "filterMode")
		if filter == "bm" or filter == "extras" then return false end

		local weaponItem, kills
		local directItem = normalizeIndex(weaponIndex)
		if isValidWeaponItem(directItem) then
			weaponItem, kills = getKillsForItem(directItem)
		else
			weaponItem, kills = getKillsForWeapon(controller)
		end
		if weaponItem == nil then return false end

		local subIndex = modelValue(model, "weaponOptionSubIndex")
		local camoRef = readCamoRef(model)
		local unlocked, progress, req = describeCamoRequirement(camoRef, weaponItem, kills)
		if unlocked == nil then return false end
		setModelValue(model, "isLocked", not unlocked)
		setModelValue(model, "isChallengeClassified", false)
		setModelValue(model, "isBMClassified", false)
		setModelValue(model, "itemLocked", not unlocked)
		setModelValue(model, "unlockProgressAndTarget", progress or "")
		logOnce("model:" .. tostring(weaponItem) .. ":" .. tostring(camoRef),
			"camo model w=" .. tostring(weaponItem) .. " ref=" .. tostring(camoRef) .. " sub=" .. tostring(subIndex) .. " class=" .. tostring(getWeaponClass(weaponItem)) .. " k=" .. tostring(kills) .. " req=" .. tostring(req) .. " locked=" .. tostring(not unlocked))
		return true
	end

	local function applyToModelsTable(models, controller, weaponIndex)
		if type(models) ~= "table" then return false end
		if not isCamoEntryType(models.weaponOptionType) then return false end
		local filter = models.filterMode
		if filter == "bm" or filter == "extras" then return false end

		local weaponItem, kills
		local directItem = normalizeIndex(weaponIndex)
		if isValidWeaponItem(directItem) then
			weaponItem, kills = getKillsForItem(directItem)
		else
			weaponItem, kills = getKillsForWeapon(controller)
		end
		if weaponItem == nil then return false end

		local camoRef = readCamoRef(models)
		local unlocked, progress, req = describeCamoRequirement(camoRef, weaponItem, kills)
		if unlocked == nil then return false end
		models.isLocked = not unlocked
		models.isChallengeClassified = false
		models.isBMClassified = false
		models.itemLocked = not unlocked
		models.unlockProgressAndTarget = progress or ""
		logOnce("table:" .. tostring(weaponItem) .. ":" .. tostring(camoRef),
			"camo table w=" .. tostring(weaponItem) .. " ref=" .. tostring(camoRef) .. " sub=" .. tostring(models.weaponOptionSubIndex) .. " class=" .. tostring(getWeaponClass(weaponItem)) .. " k=" .. tostring(kills) .. " req=" .. tostring(req))
		return true
	end

	local applyToContainer

	local function applyToEntry(entry, controller, weaponIndex)
		if entry == nil then return false end
		local entryType = type(entry)
		if entryType ~= "table" and entryType ~= "userdata" then return false end
		if entryType == "table" then
			if type(entry.models) == "table" then
				return applyToModelsTable(entry.models, controller, weaponIndex)
			end
			if entry.weaponOptionType ~= nil then
				return applyToModelsTable(entry, controller, weaponIndex)
			end
			-- Filter tables are maps/lists of model handles or entries.
			for _, child in pairs(entry) do
				applyToContainer(child, controller, weaponIndex)
			end
			return false
		end
		return applyToModelHandle(entry, controller, weaponIndex)
	end

	applyToContainer = function(value, controller, weaponIndex)
		if value == nil then return end
		local valueType = type(value)
		if valueType ~= "table" then
			applyToEntry(value, controller, weaponIndex)
			return
		end
		if type(value.models) == "table" then
			applyToModelsTable(value.models, controller, weaponIndex)
			return
		end
		if value.weaponOptionType ~= nil then
			applyToModelsTable(value, controller, weaponIndex)
			return
		end
		for _, child in pairs(value) do
			applyToContainer(child, controller, weaponIndex)
		end
	end

	local function hasOptionModel(candidate, controller)
		if candidate == nil then return false end
		local candidateType = type(candidate)
		if candidateType ~= "userdata" and candidateType ~= "table" then return false end
		local ok, result = pcall(function()
			if type(candidate.getModel) ~= "function" then return false end
			return candidate:getModel(controller, "weaponOptionType") ~= nil
		end)
		return ok and result == true
	end

	local function computeCamoLock(menu, element, controller)
		local ctrl = nil
		if type(controller) == "number" then
			ctrl = controller
		elseif type(menu) == "number" then
			ctrl = menu
		end
		if ctrl == nil then ctrl = 0 end

		local el = nil
		if hasOptionModel(element, ctrl) then
			el = element
		elseif hasOptionModel(menu, ctrl) then
			el = menu
		elseif hasOptionModel(controller, ctrl) then
			el = controller
		end
		if el == nil then return nil end

		local ok, result = pcall(function()
			local typeModel = el:getModel(ctrl, "weaponOptionType")
			if typeModel == nil then return nil end
			local optType = Engine.GetModelValue(typeModel)
			if not isCamoEntryType(optType) then return nil end

			local filterModel = el:getModel(ctrl, "filterMode")
			local filter = filterModel and Engine.GetModelValue(filterModel) or nil
			if filter == "bm" or filter == "extras" then return nil end

			local subModel = el:getModel(ctrl, "weaponOptionSubIndex")
			local subIndex = subModel and Engine.GetModelValue(subModel) or nil
			local refModel = el:getModel(ctrl, "ref")
			local camoRef = refModel and Engine.GetModelValue(refModel) or nil
			if type(camoRef) ~= "string" or camoRef == "" then
				local sub = normalizeIndex(subIndex)
				camoRef = sub ~= nil and CAMO_REF_BY_SUB[sub] or nil
			end
			local weaponItem, kills = getKillsForWeapon(ctrl)
			if weaponItem == nil then return nil end

			local unlocked, progress, req = describeCamoRequirement(camoRef, weaponItem, kills)
			if unlocked == nil then return nil end
			local locked = not unlocked
			logOnce("lock:" .. tostring(weaponItem) .. ":" .. tostring(camoRef),
				"camo lock w=" .. tostring(weaponItem) .. " ref=" .. tostring(camoRef) .. " sub=" .. tostring(subIndex) .. " class=" .. tostring(getWeaponClass(weaponItem)) .. " k=" .. tostring(kills) .. " req=" .. tostring(req) .. " locked=" .. tostring(locked))
			return locked
		end)
		if ok then return result end
		return nil
	end

	local function makeLockWrapper(original)
		return function(menu, element, controller)
			local result = computeCamoLock(menu, element, controller)
			if result ~= nil then return result end
			return original(menu, element, controller)
		end
	end

	local function installLockOverrides()
		local lockMarker = getPatch("__cp_test_camo_kill_v4_lock_override")
		if lockMarker ~= nil then
			IsGunsmithItemWeaponOptionLocked = lockMarker
		elseif type(IsGunsmithItemWeaponOptionLocked) == "function" then
			IsGunsmithItemWeaponOptionLocked = makeLockWrapper(IsGunsmithItemWeaponOptionLocked)
			setPatch("__cp_test_camo_kill_v4_lock_override", IsGunsmithItemWeaponOptionLocked)
			debugLog("camo gunsmith lock override installed")
		end

		local itemLockMarker = getPatch("__cp_test_camo_kill_v4_item_lock_override")
		if itemLockMarker ~= nil then
			IsItemWeaponOptionLocked = itemLockMarker
		elseif type(IsItemWeaponOptionLocked) == "function" then
			IsItemWeaponOptionLocked = makeLockWrapper(IsItemWeaponOptionLocked)
			setPatch("__cp_test_camo_kill_v4_item_lock_override", IsItemWeaponOptionLocked)
			debugLog("camo item lock override installed")
		end
	end

	local function installTableOverride()
		local marker = getPatch("__cp_test_camo_kill_v6_table_override")
		if marker ~= nil then
			if CoD ~= nil then CoD.GetWeaponOptionsTableForCategory = marker end
			return
		end
		if CoD == nil or type(CoD.GetWeaponOptionsTableForCategory) ~= "function" then return end
		local orig = CoD.GetWeaponOptionsTableForCategory
		local patched = function(controller, outTable, category, weaponIndex, attachmentIndex, extra)
			local result = orig(controller, outTable, category, weaponIndex, attachmentIndex, extra)
			pcall(function()
				local camoGroup = Enum and Enum.eWeaponOptionGroup and Enum.eWeaponOptionGroup.WEAPONOPTION_GROUP_CAMO or nil
				if camoGroup == nil or tonumber(category) ~= camoGroup then return end
				local tableToPatch = outTable
				if type(tableToPatch) ~= "table" or next(tableToPatch) == nil then
					tableToPatch = result
				end
				if type(tableToPatch) ~= "table" then return end
				-- Campaign only: rebuild the "camo_cp" bucket from the CSV so the
				-- camo list itself is data-driven, then apply kill progress to
				-- every entry (including any stock camos added by the CSV).
				applyCsvCamoBucket(tableToPatch, controller, weaponIndex)
				for _, entry in pairs(tableToPatch) do
					applyToEntry(entry, controller, weaponIndex)
				end
				debugLog("camo table override applied ctrl=" .. tostring(controller) .. " weapon=" .. tostring(weaponIndex))
			end)
			return result
		end
		CoD.GetWeaponOptionsTableForCategory = patched
		setPatch("__cp_test_camo_kill_v6_table_override", patched)
		debugLog("camo table override installed")
	end

	local function installDsOverride(name, markerName)
		local marker = getPatch(markerName)
		if marker ~= nil then
			if DataSources ~= nil and DataSources[name] ~= nil then
				DataSources[name].getItem = marker
			end
			return
		end
		if DataSources == nil or DataSources[name] == nil then return end
		local ds = DataSources[name]
		if type(ds.getItem) ~= "function" then return end
		local origGetItem = ds.getItem
		local patched = function(a, b, c)
			local item = origGetItem(a, b, c)
			pcall(function()
				local controller = 0
				if type(a) == "number" then controller = a end
				applyToEntry(item, controller, nil)
			end)
			return item
		end
		ds.getItem = patched
		setPatch(markerName, patched)
		debugLog("camo ds " .. name .. " override installed")
	end

	local function installDsOverrides()
		installDsOverride("GunsmithWeaponOptions", "__cp_test_camo_kill_v2_ds_gunsmith")
		installDsOverride("WeaponOptions", "__cp_test_camo_kill_v2_ds_weapon")
	end

	local function installHideOverride()
		local marker = getPatch("__cp_test_camo_kill_v2_hide_override")
		if marker ~= nil then
			ShouldHideItemWeaponOptionInGunsmith = marker
			return
		end
		if type(ShouldHideItemWeaponOptionInGunsmith) ~= "function" then return end
		local orig = ShouldHideItemWeaponOptionInGunsmith
		local patched = function(element, controller)
			local ok, result = pcall(function()
				local ctrl = type(controller) == "number" and controller or 0
				if not hasOptionModel(element, ctrl) then return nil end
				local optType = Engine.GetModelValue(element:getModel(ctrl, "weaponOptionType"))
				if not isCamoEntryType(optType) then return nil end
				local subModel = element:getModel(ctrl, "weaponOptionSubIndex")
				local subIndex = subModel and Engine.GetModelValue(subModel) or nil
				local filterModel = element:getModel(ctrl, "filterMode")
				local filter = filterModel and Engine.GetModelValue(filterModel) or nil
				if subIndex ~= nil and subIndex > 0 and filter ~= "bm" and filter ~= "extras" then
					return false
				end
				return nil
			end)
			if ok and result ~= nil then return result end
			return orig(element, controller)
		end
		ShouldHideItemWeaponOptionInGunsmith = patched
		setPatch("__cp_test_camo_kill_v2_hide_override", patched)
		debugLog("camo gunsmith hide override installed")
	end

	local function readElementCamoType(element, controller)
		if not hasOptionModel(element, controller) then return nil, nil, nil end
		local ok, optType, subIndex, filter = pcall(function()
			local typeModel = element:getModel(controller, "weaponOptionType")
			local typeValue = typeModel and Engine.GetModelValue(typeModel) or nil
			local subModel = element:getModel(controller, "weaponOptionSubIndex")
			local subValue = subModel and Engine.GetModelValue(subModel) or nil
			local filterModel = element:getModel(controller, "filterMode")
			local filterValue = filterModel and Engine.GetModelValue(filterModel) or nil
			return typeValue, subValue, filterValue
		end)
		if not ok then return nil, nil, nil end
		return optType, subIndex, filter
	end

	local function installProgressionOverride()
		local marker = getPatch("__cp_test_camo_kill_v2_progression_override")
		if marker ~= nil then
			IsCACPersonalizationProgressionEnabled = marker
			return
		end
		if type(IsCACPersonalizationProgressionEnabled) ~= "function" then return end
		local orig = IsCACPersonalizationProgressionEnabled
		local patched = function(element, controller)
			local ctrl = type(controller) == "number" and controller or 0
			local optType, subIndex, filter = readElementCamoType(element, ctrl)
			if isCamoEntryType(optType) and subIndex ~= nil and subIndex > 0 and filter ~= "bm" then
				return true
			end
			return orig(element, controller)
		end
		IsCACPersonalizationProgressionEnabled = patched
		setPatch("__cp_test_camo_kill_v2_progression_override", patched)
		debugLog("camo progression override installed")
	end

	local function installCamoRuntimeOverrides()
		pcall(installLockOverrides)
		pcall(installTableOverride)
		pcall(installDsOverrides)
		pcall(installHideOverride)
		pcall(installProgressionOverride)
	end

	-- Forward declaration: NewForUIEditor needs this later-assigned local.
	local installCharacterCustomizationHook

	local function installNewMenuHook()
		if CPCustomCores == nil then
			pcall(require, "ui.leveling.custom_cores")
		end
		local marker = getPatch("__cp_test_camo_kill_v2_newmenu_hook")
		if marker ~= nil then
			if CoD ~= nil and CoD.Menu ~= nil then
				CoD.Menu.NewForUIEditor = marker
			end
			return
		end
		if CoD == nil or CoD.Menu == nil or type(CoD.Menu.NewForUIEditor) ~= "function" then return end
		local orig = CoD.Menu.NewForUIEditor
		local patched = function(menuName)
			local name = tostring(menuName)
			if type(CP_InstallSafehouseButton) == "function" then
				pcall(CP_InstallSafehouseButton)
			end
			if type(CP_InstallStartGameButton) == "function" then
				pcall(CP_InstallStartGameButton)
			end
			if name == "GunsmithCamoSelect" or name == "WeaponCustomization" then
				installCamoRuntimeOverrides()
				debugLog("camo menu build " .. name)
			elseif string.find(name, "AAR", 1, true) ~= nil then
				-- Install the campaign after-action rank/XP hooks before the
				-- menu's PreLoad calls CoD.AARUtilityCP.SetupUIModels. Match any
				-- AAR menu name (CPAAR, TrainingSimAAR, ...), not just CPAAR.
				debugLog("campaign AAR menu build " .. name)
				if type(CP_InstallAARRankHooks) == "function" then
					pcall(CP_InstallAARRankHooks)
				end
			elseif string.find(name, "CPMissionSelect", 1, true) ~= nil then
				-- Make sure the CPMapsList datasource has been patched before the
				-- menu sets its MapList datasource and prepare runs.
				if type(CP_InstallCPUsermapMissionSelect) == "function" then
					pcall(CP_InstallCPUsermapMissionSelect)
				end
			elseif name == "PersonalizeCharacter" or name == "ChooseHead" then
				if installCharacterCustomizationHook ~= nil then pcall(installCharacterCustomizationHook) end
				debugLog("cp_custom_char menu build " .. name)
			end
			if CPCustomCores ~= nil then
				local okCores, errCores = pcall(CPCustomCores.onMenuBuild, name)
				if not okCores then
					debugLog("custom cores " .. name .. " err=" .. tostring(errCores))
				end
			end
			if name == "AbilityWheel" then
				local wheel = orig(menuName)
				setPatch("ability_wheel", wheel)
				LUI.OverrideFunction_CallOriginalSecond(wheel, "close", function()
					if getPatch("ability_wheel") == wheel then
						setPatch("ability_wheel", nil)
					end
				end)
				return wheel
			elseif name == "ChooseClass_InGame" or name == "CybercoreSelectionMenu" then
				setPatch("ability_wheel", nil)
			end
			if name == "Lobby" and type(CP_WatchCampaignLobby) == "function" then
				local menu = orig(menuName)
				pcall(CP_WatchCampaignLobby, menu)
				return menu
			end
			return orig(menuName)
		end
		CoD.Menu.NewForUIEditor = patched
		setPatch("__cp_test_camo_kill_v2_newmenu_hook", patched)
		debugLog("camo new-menu hook installed")
	end

	local function installMenuHook(name, markerName)
		local marker = getPatch(markerName)
		if marker ~= nil then
			if LUI ~= nil and type(LUI.createMenu) == "table" then
				LUI.createMenu[name] = marker
			end
			return
		end
		if LUI == nil or type(LUI.createMenu) ~= "table" or type(LUI.createMenu[name]) ~= "function" then return end
		local orig = LUI.createMenu[name]
		local patched = function(controller)
			installCamoRuntimeOverrides()
			if installCharacterCustomizationHook ~= nil then pcall(installCharacterCustomizationHook) end
			debugLog("camo menu open " .. tostring(name))
			local menu = orig(controller)
			return menu
		end
		LUI.createMenu[name] = patched
		setPatch(markerName, patched)
		debugLog("camo menu hook installed " .. tostring(name))
	end


	-- Wardrobe helpers are defined later as globals. Do not redeclare them as
	-- locals here: a local would shadow the global at call time forever.

	local cpWrappedHeroPrepares = setmetatable({}, { __mode = "k" })

	local function cpWrapHeroOptionsPrepare(originalPrepare)
		if type(originalPrepare) ~= "function" then
			return originalPrepare
		end
		if cpWrappedHeroPrepares[originalPrepare] == true then
			return originalPrepare
		end
		local wrapped = function(controller, list)
			-- Only allow the engine lock/visibility wrappers to touch the save
			-- system while this wardrobe UI prepare is running. The stock
			-- prepare itself queries item locks, so the flag must be active
			-- before it is called.
			CP_WardrobeUIActive = true
			local okOriginal, items = pcall(originalPrepare, controller, list)
			if not okOriginal then
				-- Always clear the flag before propagating an error; a stuck flag
				-- would make the engine lock wrapper touch save data on map load.
				CP_WardrobeUIActive = false
				error(items)
			end
			if type(items) ~= "table" then
				CP_WardrobeUIActive = false
				return items
			end

			-- Force stock wardrobe lock models to match the challenge rules.
			-- Default option (index 1) stays unlocked; everything above it is
			-- locked unless a completed challenge names it in customization_unlock.
			pcall(function()
				for i = 1, #items do
					local item = items[i]
					if type(item) == "table" then
						local models = (type(item.models) == "table") and item.models or {}
						local props = (type(item.properties) == "table") and item.properties or {}
						local optionIndex = tonumber(models.optionIndex or props.optionIndex)
						if optionIndex ~= nil
							and models.isColorOption ~= true and props.isColorOption ~= true
							and type(CP_ShouldStockCustomizationOptionBeLocked) == "function" then
							local heroIndex = (CoD ~= nil and type(CoD.CCUtility) == "table"
								and type(CoD.CCUtility.Heroes) == "table") and CoD.CCUtility.Heroes.HeroIndexForEdits or nil
							local area = props.customizationArea
							if area == nil and CoD ~= nil and type(CoD.CCUtility) == "table"
								and type(CoD.CCUtility.PersonalizeHeroData) == "table" then
								area = CoD.CCUtility.PersonalizeHeroData.EdittingArea
							end
							local okLock, shouldLock = pcall(CP_ShouldStockCustomizationOptionBeLocked,
								area, optionIndex, heroIndex)
							if okLock and shouldLock ~= nil then
								models.isLocked = shouldLock == true
								props.isLocked = shouldLock == true
								if shouldLock == true then
									local okDef, def = pcall(CP_FindStockCustomizationUnlockChallenge,
										area, optionIndex, heroIndex)
									local text = "Complete a challenge to unlock"
									if okDef and type(def) == "table" and type(def.name) == "string" and def.name ~= "" then
										text = "Complete " .. cpLocalizeText(def.name) .. " to unlock"
									end
									models.unlockDescription = text
									models.customizationDescription = text
								else
									-- Stock prepare leaves isClassified set when campaign
									-- completion epic is not done; clear it for items the
									-- challenge has actually unlocked.
									models.isClassified = false
									props.isClassified = false
									models.isBMClassified = false
									props.isBMClassified = false
									models.unlockDescription = ""
									models.customizationDescription = ""
								end
							end
						end
					end
				end
			end)

			CP_WardrobeUIActive = false
			return items
		end
		cpWrappedHeroPrepares[wrapped] = true
		return wrapped
	end

	-- Face menu: stock will not select an entry whose "disabled" model is true, but
	-- shows nothing on it, so dim the face and add the stock lock icon.
	local function wrapFacePrepare(originalPrepare)
		return function(...)
			local items = originalPrepare(...)
			for _, item in ipairs(type(items) == "table" and items or {}) do
				if type(item.models) == "table" then
					local ok, locked = pcall(CP_IsFaceLocked, item.models.name)
					item.models.disabled = ok and locked == true
				end
			end
			return items
		end
	end

	local function installFaceLocks()
		local widget = CoD.chooseFaceOption
		if type(widget) == "table" and type(widget.new) == "function" and widget.__cp_face_lock ~= true then
			local originalNew = widget.new
			widget.new = function(...)
				local self = originalNew(...)
				pcall(function()
					local icon = LUI.UIImage.new()
					icon:setLeftRight(false, false, -16, 16)
					icon:setTopBottom(false, false, -21, 21)
					icon:setImage(RegisterImage("uie_t7_menu_cac_iconlock"))
					icon:setAlpha(0)
					self:addElement(icon)
					self.cpFaceLock = icon
					self:linkToElementModel(self, "disabled", true, function(model)
						local locked = Engine.GetModelValue(model) == true
						icon:setAlpha(locked and 1 or 0)
						if self.CharacterHeadExtraCamRender0 ~= nil then
							self.CharacterHeadExtraCamRender0:setAlpha(locked and 0.3 or 1)
						end
					end)
					LUI.OverrideFunction_CallOriginalSecond(self, "close", function()
						icon:close()
					end)
				end)
				return self
			end
			widget.__cp_face_lock = true
		end

		local ds = type(DataSources) == "table" and DataSources.HeroFaceButtonList or nil
		if type(ds) == "table" and ds.__cp_face_lock ~= true and CoD.CCUtility ~= nil
			and type(CoD.CCUtility.HeadListPrepare) == "function" and DataSourceHelpers ~= nil then
			-- Patched in place, the engine keeps the table it was first given.
			ds.prepare = DataSourceHelpers.ListSetup("HeroFaceButtonList",
				wrapFacePrepare(CoD.CCUtility.HeadListPrepare), true).prepare
			ds.__cp_face_lock = true
			debugLog("face lock installed")
		end
	end

	installCharacterCustomizationHook = function()
		if CoD == nil then
			return
		end
		if CoD.CCUtility == nil then
			pcall(require, "ui.t7.utility.ccutility")
		end
		if DataSourceHelpers == nil or type(ListHelper_Prepare) ~= "function" then
			pcall(require, "ui.uieditor.datasources")
		end

		-- (ListHelper_Prepare is local in datasources; cannot wrap global here.)

		-- Also wrap ListSetup so if ccutility loads AFTER this mod, we catch datasource creation.
		if DataSourceHelpers ~= nil and type(DataSourceHelpers.ListSetup) == "function" and DataSourceHelpers.__cp_custom_char_listsetup_wrapped ~= true then
			local origListSetup = DataSourceHelpers.ListSetup
			DataSourceHelpers.ListSetup = function(name, prepare, cleanup, customProps, post, spacer)
				local wrapped = prepare
				if name == "HeroCustomizationOptionList" and type(prepare) == "function" then
					wrapped = cpWrapHeroOptionsPrepare(prepare)
				end
				return origListSetup(name, wrapped, cleanup, customProps, post, spacer)
			end
			DataSourceHelpers.__cp_custom_char_listsetup_wrapped = true
		end

		-- Wardrobe visibility is forced in campaign so stock entries appear;
		-- lock state remains challenge-driven via challenges.csv
		-- `customization_unlock`. Do not set everythingUnlocked, which would
		-- bypass all item locks.
		pcall(CP_InstallWardrobeVisibility)
		pcall(CP_InstallChallengeCustomizationUnlocks)
		pcall(installFaceLocks)

		if CoD.CCUtility ~= nil and type(CoD.CCUtility.HeroOptionsListPrepare) == "function" then
			local wrappedPrepare = CoD.CCUtility.HeroOptionsListPrepare
			if CoD.CCUtility.__cp_custom_char_prepare_wrapped ~= true then
				wrappedPrepare = cpWrapHeroOptionsPrepare(CoD.CCUtility.HeroOptionsListPrepare)
				CoD.CCUtility.HeroOptionsListPrepare = wrappedPrepare
				CoD.CCUtility.__cp_custom_char_prepare_wrapped = true
			end

			-- Patch the existing engine-bound datasource in place. Replacing the
			-- DataSources entry would leave the engine holding the old table.
			if DataSources ~= nil and type(DataSources.HeroChooseOptionButtonList) == "table" and DataSources.HeroChooseOptionButtonList.__cp_custom_char_patched ~= true then
				local ds = DataSources.HeroChooseOptionButtonList
				-- Take the engine's own prepare closure, built around our wrapped
				-- prepare. Stock ListHelper_Prepare then builds the row models, so
				-- icons and 3D previews work as they do in the stock menu.
				local freshDs = DataSourceHelpers.ListSetup("HeroCustomizationOptionList", wrappedPrepare, true)
				ds.prepare = freshDs.prepare
				ds.__cp_custom_char_patched = true
				debugLog("cp_custom_char wardrobe datasource patched")
			else
				debugLog("cp_custom_char wardrobe datasource patch unavailable")
			end
		else
			debugLog("cp_custom_char ccutility unavailable")
		end
	end

	local function installAll()
		pcall(installCharacterCustomizationHook)
		installCamoRuntimeOverrides()
		pcall(installNewMenuHook)
		pcall(installMenuHook, "GunsmithCamoSelect", "__cp_test_camo_kill_v2_menu_gunsmith")
		pcall(installMenuHook, "WeaponCustomization", "__cp_test_camo_kill_v2_menu_weaponcustomization")
		pcall(installMenuHook, "PersonalizeCharacter", "__cp_test_custom_char_menu_personalize")
	end

	installAll()
end
local cpChallengeGateForRef = nil
local cpInstallChallengeUnlockText = nil

local function applySavedLevelUnlocks()
	if type(IsCACItemLockedHelper) ~= "function" then
		debugLog("saved unlock helper missing")
		return
	end
	local marker = getPatch("__cp_test_saved_unlock_patch")
	if marker ~= nil then
		IsCACItemLockedHelper = marker
		return
	end
	local original = IsCACItemLockedHelper
	IsCACItemLockedHelper = function(element, controller, mode, ...)
		local okIndex, itemIndex = pcall(function()
			local index = element.itemIndex
			if index == nil and type(element.getModel) == "function" then
				local model = element:getModel(controller, "itemIndex")
				if model ~= nil then
					index = Engine.GetModelValue(model)
				end
			end
			return tonumber(index)
		end)
		if okIndex and itemIndex ~= nil then
			local info = getUnlockInfo(itemIndex, controller)
			local gate = cpChallengeGateForRef ~= nil and cpChallengeGateForRef(info ~= nil and info.ref or nil) or nil
			if gate ~= nil then
				return not gate.complete
			end
			local unlockLevel = info ~= nil and info.level or nil
			local savedLevel = getSavedLevel()
			debugLog("saved unlock check index=" .. tostring(itemIndex) .. " saved=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel) .. " slot=" .. tostring(info ~= nil and info.slot) .. " ref=" .. tostring(info ~= nil and info.ref))
			if unlockLevel ~= nil and unlockLevel > 0 and savedLevel ~= nil and savedLevel >= unlockLevel then
				debugLog("saved unlock item=" .. tostring(itemIndex) .. " level=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel) .. " ref=" .. tostring(info ~= nil and info.ref))
				return false
			end
		end
		return original(element, controller, mode, ...)
	end
	setPatch("__cp_test_saved_unlock_patch", IsCACItemLockedHelper)
	debugLog("saved unlock helper installed")
end

local function applyNativeIsItemLockedOverride()
	if Engine == nil or type(Engine.IsItemLocked) ~= "function" then
		debugLog("native item lock missing")
		return
	end
	local marker = getPatch("__cp_test_native_item_lock_patch")
	if marker ~= nil then
		Engine.IsItemLocked = marker
		return
	end
	local original = Engine.IsItemLocked
	Engine.IsItemLocked = function(controller, item, mode, ...)
		local itemIndex = tonumber(item)
		if itemIndex == nil and type(item) == "string" and type(Engine.GetItemIndexFromReference) == "function" then
			local okIndex, converted = pcall(Engine.GetItemIndexFromReference, item, mode)
			if okIndex then
				itemIndex = tonumber(converted)
			end
		end
		local savedLevel = getSavedLevel()
		local info = nil
		if itemIndex ~= nil then
			info = getUnlockInfo(itemIndex, controller)
		end
		local gate = cpChallengeGateForRef ~= nil and cpChallengeGateForRef(info ~= nil and info.ref or nil) or nil
		if gate ~= nil then
			return not gate.complete
		end
		local unlockLevel = info ~= nil and info.level or nil
		debugLog("native lock check item=" .. tostring(item) .. " index=" .. tostring(itemIndex) .. " saved=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel) .. " slot=" .. tostring(info ~= nil and info.slot) .. " ref=" .. tostring(info ~= nil and info.ref))
		if unlockLevel ~= nil and unlockLevel > 0 and savedLevel ~= nil and savedLevel >= unlockLevel then
			return false
		end
		return original(controller, item, mode, ...)
	end
	setPatch("__cp_test_native_item_lock_patch", Engine.IsItemLocked)
	debugLog("native item lock override installed")
end

local function getMulticoreUnlockLevel()
	if CoD ~= nil and CoD.CACUtility ~= nil then
		local value = tonumber(CoD.CACUtility.MulticoreUnlockLevel)
		if value ~= nil then
			return value
		end
	end
	return 20
end

local function multicoreLockedBySavedLevel()
	local savedLevel = getSavedLevel()
	local unlockLevel = getMulticoreUnlockLevel()
	if savedLevel == nil then
		return false
	end
	return savedLevel < unlockLevel
end

local function applyMulticoreLockOverride()
	local locked = multicoreLockedBySavedLevel()
	if type(IsMulticoreActivated) == "function" then
		local marker = getPatch("__cp_test_multicore_activation_patch_v1")
		if marker ~= nil then
			IsMulticoreActivated = marker
		else
			local original = IsMulticoreActivated
			IsMulticoreActivated = function(...)
				-- Safehouses always have Multi-Core on the ability wheel. The
				-- loadout menus keep the lock: they only let the player choose
				-- a core while Multi-Core is off.
				if getPatch("ability_wheel") ~= nil then
					local okMap, mapName = pcall(Engine.GetCurrentMap)
					if okMap and type(mapName) == "string" and string.find(mapName, "_sh_", 1, true) ~= nil then
						return true
					end
				end
				if multicoreLockedBySavedLevel() then
					debugLog("multicore activation blocked saved=" .. tostring(getSavedLevel()) .. " need=" .. tostring(getMulticoreUnlockLevel()))
					return false
				end
				return original(...)
			end
			setPatch("__cp_test_multicore_activation_patch_v1", IsMulticoreActivated)
		end
	end
	if type(GetCybercoreItemIndex) == "function" then
		local marker = getPatch("__cp_test_cybercore_item_patch_v1")
		if marker ~= nil then
			GetCybercoreItemIndex = marker
		else
			local original = GetCybercoreItemIndex
			GetCybercoreItemIndex = function(controller, ...)
				if not multicoreLockedBySavedLevel() then
					return original(controller, ...)
				end
				if type(GetEquippedCybercoreItemIndex) == "function" then
					local ok, result = pcall(GetEquippedCybercoreItemIndex, controller, ...)
					if ok then
						debugLog("multicore equip blocked saved=" .. tostring(getSavedLevel()) .. " need=" .. tostring(getMulticoreUnlockLevel()))
						return result
					end
				end
				return original(controller, ...)
			end
			setPatch("__cp_test_cybercore_item_patch_v1", GetCybercoreItemIndex)
		end
	end
	debugLog("multicore lock override installed locked=" .. tostring(locked))
end

local function cpCybercoreBaseFromIndex(idx)
	if idx >= 100 and idx <= 106 then return idx end
	if idx >= 114 and idx <= 120 then return idx end
	if idx >= 107 and idx <= 113 then return idx - 7 end
	if idx >= 121 and idx <= 127 then return idx - 7 end
	return nil
end

function cpFillCybercoreIndexes(element)
	debugLog("cp fill start element=" .. type(element) .. " hasGetModel=" .. tostring(element ~= nil and type(element.getModel) == "function"))
	if element == nil or type(element.getModel) ~= "function" then return end
	local model = element:getModel()
	debugLog("cp fill model=" .. tostring(model ~= nil))
	if model == nil then return end
	local function modelValue(name)
		local m = Engine.GetModel(model, name)
		if m == nil then return nil end
		return Engine.GetModelValue(m)
	end
	local base = tonumber(modelValue("baseItemIndex")) or tonumber(element.baseItemIndex)
	local upgrade = tonumber(modelValue("upgradeItemIndex")) or tonumber(element.upgradeItemIndex)
	local prereq = tonumber(modelValue("prereqItemIndex")) or tonumber(element.prereqItemIndex)
	debugLog("cybercore fill model base=" .. tostring(modelValue("baseItemIndex")) .. " upgrade=" .. tostring(modelValue("upgradeItemIndex")) .. " prereq=" .. tostring(modelValue("prereqItemIndex")) .. " table base=" .. tostring(element.baseItemIndex))
	if base == nil and upgrade == nil then return end
	if base == nil then base = upgrade - 7 end
	if upgrade == nil then upgrade = base + 7 end
	local function set(name, v)
		local m = Engine.GetModel(model, name)
		if m == nil then m = Engine.CreateModel(model, name) end
		if m ~= nil then Engine.SetModelValue(m, v) end
	end
	set("prereqItemIndex", prereq or -1)
	set("baseItemIndex", base)
	set("upgradeItemIndex", upgrade)
	debugLog("cybercore fill set base=" .. tostring(base) .. " upgrade=" .. tostring(upgrade))
end

CP_MELEE_STRIKE_SLOTS = {
	{ slot = "cybercom_ability1", base = 104, pro = 111 },
	{ slot = "cybercom_ability2", base = 119, pro = 126 },
	{ slot = "cybercom_ability3", base = 130, pro = 137 },
}

local function cpApplyMeleeLoadout()
	local controller = 0
	local classNum = 0
	if CoD ~= nil and type(CoD.perController) == "table" and CoD.perController[controller] ~= nil then
		classNum = CoD.perController[controller].classNum or 0
	end
	local empty = (CoD ~= nil and CoD.CACUtility ~= nil and CoD.CACUtility.EmptyItemIndex) or 0
	local changed = false
	for _, strike in ipairs(CP_MELEE_STRIKE_SLOTS) do
		local want = nil
		if savedItemPurchased(strike.pro) then
			want = strike.pro
		elseif savedItemPurchased(strike.base) then
			want = strike.base
		end
		local okCur, cur = pcall(Engine.GetClassItem, controller, classNum, strike.slot)
		cur = okCur and tonumber(cur) or nil
		debugLog("cp melee loadout check slot=" .. strike.slot .. " current=" .. tostring(cur) .. " want=" .. tostring(want))
		if want == nil and cur ~= nil and cur > empty and cur < 100 then
			want = empty
		end
		if want ~= nil then
			local okSet, errSet = pcall(Engine.SetClassItem, controller, classNum, strike.slot, want, nil)
			debugLog("cp melee loadout slot=" .. strike.slot .. " item=" .. tostring(want) .. " set ok=" .. tostring(okSet) .. " err=" .. tostring(errSet))
			changed = changed or okSet
		end
	end
	if changed then
		local okSave, errSave = pcall(Engine.Exec, controller, "saveLoadout cp")
		debugLog("cp melee loadout save ok=" .. tostring(okSave) .. " err=" .. tostring(errSave))
	end
end

CP_DEFAULT_CYBERCORE_IDS = { [100] = true, [114] = true, [128] = true }

CP_PRO_DISPLAY_KEYS = {
	[107] = "WEAPON_GADGET_SYSTEM_OVERLOAD_PRO", [108] = "WEAPON_GADGET_EXO_BREAKDOWN_PRO",
	[109] = "WEAPON_GADGET_SERVO_SHORTOUT_PRO", [110] = "WEAPON_GADGET_SURGE_PRO",
	[111] = "WEAPON_GADGET_RAVAGE_CORE_PRO", [112] = "WEAPON_GADGET_REMOTE_HIJACK_PRO",
	[113] = "WEAPON_GADGET_IFF_OVERRIDE_PRO", [121] = "WEAPON_GADGET_OVERDRIVE_PRO",
	[122] = "WEAPON_GADGET_SMOKESCREEN_PRO", [123] = "WEAPON_GADGET_FORCED_MALFUNCTION_PRO",
	[124] = "WEAPON_GADGET_ACTIVE_CAMO_PRO", [125] = "WEAPON_GADGET_UNSTOPPABLE_FORCE_PRO",
	[126] = "WEAPON_GADGET_RAPID_STRIKE_PRO", [127] = "WEAPON_GADGET_CONCUSSIVE_WAVE_PRO",
	[140] = "WEAPON_GADGET_FIREFLY_SWARM_PRO",
}

local function cpInstallCybercoreFilter()
	if type(Engine) ~= "table" or type(Engine.GetTacticalMenuItems) ~= "function" or CP_TACTICAL_FILTER_INSTALLED == true then
		return
	end
	local originalTactical = Engine.GetTacticalMenuItems
	Engine.GetTacticalMenuItems = function(controller, slot, classNum, ...)
		local item = originalTactical(controller, slot, classNum, ...)
		if type(item) == "table" and type(item.name) == "string" and item.name ~= "" then
			local okIdx, idx = pcall(Engine.GetItemIndexFromReference, item.name)
			idx = okIdx and tonumber(idx) or nil
			if idx ~= nil and idx >= 100 and idx <= 158 then
				local isProIdx = (idx >= 107 and idx <= 113) or (idx >= 121 and idx <= 127) or (idx >= 135 and idx <= 141)
				if isProIdx then
					local okOwnP, ownedP = pcall(Engine.IsItemPurchased, controller, idx)
					if not savedItemPurchased(idx) and not (okOwnP and ownedP == true) then
						item.name = item.name:gsub("_pro$", "")
						debugLog("cybercore divert pro->base name=" .. tostring(item.name))
					end
					return item
				end
				local proName = item.name .. "_pro"
				local okPro, proIdx = pcall(Engine.GetItemIndexFromReference, proName)
				proIdx = okPro and tonumber(proIdx) or nil
				local proEngine = false
				if proIdx ~= nil and proIdx > 0 then
					local okEng, owned = pcall(Engine.IsItemPurchased, controller, proIdx)
					proEngine = okEng and owned == true
				end
				debugLog("cybercore wheel name=" .. tostring(item.name) .. " idx=" .. tostring(idx) .. " label=" .. tostring(item.displayName)
					.. " proIdx=" .. tostring(proIdx) .. " proSaved=" .. tostring(proIdx ~= nil and savedItemPurchased(proIdx))
					.. " proEngine=" .. tostring(proEngine))
				if proIdx ~= nil and proIdx > 0 and (proEngine or savedItemPurchased(proIdx)) then
					item.enabled = true
				elseif not CP_DEFAULT_CYBERCORE_IDS[idx] and not savedItemPurchased(idx) then
					item.enabled = false
				end
			end
		end
		return item
	end
	CP_TACTICAL_FILTER_INSTALLED = true
	debugLog("cybercore filter installed")
end

local function cpBuyCybercoreDirect(element, controller)
	local model = nil
	if element ~= nil and type(element.getModel) == "function" then
		local okM, m = pcall(element.getModel, element)
		model = okM and m or nil
	end
	local function value(name)
		local child = model ~= nil and Engine.GetModel(model, name) or nil
		if child == nil then
			return nil
		end
		return tonumber(Engine.GetModelValue(child))
	end
	local base = value("baseItemIndex") or (element ~= nil and tonumber(element.baseItemIndex)) or nil
	local upgrade = value("upgradeItemIndex") or (element ~= nil and tonumber(element.upgradeItemIndex)) or nil
	local prereq = value("prereqItemIndex") or (element ~= nil and tonumber(element.prereqItemIndex)) or nil
	if base == nil and upgrade == nil then
		debugLog("cp direct buy no indexes")
		return false
	end
	if base == nil then base = upgrade - 7 end
	if upgrade == nil then upgrade = base + 7 end
	if prereq ~= nil and prereq > 0 and not savedItemPurchased(prereq) and not CP_DEFAULT_CYBERCORE_IDS[prereq] then
		debugLog("cp direct buy prereq locked prereq=" .. tostring(prereq))
		return false
	end
	local target = nil
	if not savedItemPurchased(base) then
		target = base
	elseif not savedItemPurchased(upgrade) then
		target = upgrade
	end
	if target == nil then
		debugLog("cp direct buy already owned base=" .. tostring(base) .. " upgrade=" .. tostring(upgrade))
		return false
	end
	local okBuy, bought = pcall(Engine.PurchaseItem, controller, target)
	debugLog("cp direct buy target=" .. tostring(target) .. " ok=" .. tostring(okBuy) .. " result=" .. tostring(bought))
	if okBuy and bought == true then
		return target
	end
	return nil
end

local function applyActionLogging()

	if CP_MELEE_LOADOUT_APPLIED ~= true then
		CP_MELEE_LOADOUT_APPLIED = true
		pcall(cpApplyMeleeLoadout)
	end

	debugLog("cp action logging install try=" .. type(TryPurchaseCybercoreAbility) .. " wrapped=" .. tostring(CP_TRY_PURCHASE_FILL_WRAPPED))
	if type(PurchaseItem) == "function" then
		local original = PurchaseItem
		PurchaseItem = function(...)
			debugLog("purchase action")
			return original(...)
		end
	end
	if type(Engine) == "table" and type(Engine.EquipCybercore) == "function" and CP_EQUIP_LOGGED ~= true then
		local originalEquip = Engine.EquipCybercore
		Engine.EquipCybercore = function(controller, itemIndex, ...)
			debugLog("cybercore equip controller=" .. tostring(controller) .. " item=" .. tostring(itemIndex))
			pcall(CoD.OverlayUtility.ShowToast, "CPCybercoreEquip", "Cybercore selected", "Item " .. tostring(itemIndex), "uie_t7_mp_icon_header_gunsmith")
			return originalEquip(controller, itemIndex, ...)
		end
		CP_EQUIP_LOGGED = true
	end
	if type(Engine) == "table" and type(Engine.PurchaseItem) == "function" and Engine.__cp_purchase_logged ~= true then
		local originalEnginePurchase = Engine.PurchaseItem
		Engine.PurchaseItem = function(controller, itemIndex, mode, ...)
			debugLog("engine purchase item=" .. tostring(itemIndex) .. " mode=" .. tostring(mode))
			return originalEnginePurchase(controller, itemIndex, mode, ...)
		end
		Engine.__cp_purchase_logged = true
	end
end

local function applySpendOverrides()
	CP_PublishPurchasedItems()
	applyPurchaseStateOverride()
	applySavedLevelUnlocks()
	applyNativeIsItemLockedOverride()
	applyWeaponLevelOverrides()
	applyCamoKillOverrides()
	applyMulticoreLockOverride()
	applyActionLogging()
	if ENABLE_FRONTEND_ONLY_PATCHES and isInGameUI() then
		return
	end
	if Engine == nil or type(Engine.PurchaseItem) ~= "function" then
		return
	end
	local marker = getPatch("__cp_test_purchase_item_patch")
	if marker ~= nil then
		patchedEnginePurchaseItem = marker
		Engine.PurchaseItem = marker
	elseif patchedEnginePurchaseItem == nil or Engine.PurchaseItem ~= patchedEnginePurchaseItem then
		patchedEnginePurchaseItem = function(controller, itemIndex, ...)
			local index = tonumber(itemIndex)
			debugLog("purchase call item=" .. tostring(itemIndex) .. " saved=" .. CustomMenus.getSavedKits() .. " args=" .. tostring(select("#", ...)))
			if index ~= nil and savedItemPurchased(index) then
				debugLog("purchase already saved item=" .. tostring(itemIndex))
				CP_PublishPurchasedItems(index)
				return true
			end
			if CPCustomCores ~= nil and CPCustomCores.isCustomIndex(index) and not CPCustomCores.canPurchase(index) then
				debugLog("purchase denied custom item=" .. tostring(itemIndex))
				return false
			end
			local cost = cpKitCost(index)
			if index ~= nil and CustomMenus.getSavedKits() >= cost then
				local savedBefore = CustomMenus.getSavedKits()
				if CustomMenus.spendSavedKit(controller, cost) then
					if savePurchasedItem(index) then
						CustomMenus.setControllerKitModels(controller or 0)
						debugLog("purchase saved item=" .. tostring(itemIndex) .. " remaining=" .. CustomMenus.getSavedKits())
						CP_PublishPurchasedItems(index)
						return true
					end
					pcall(CampaignRank.SaveKits, savedBefore)
					setSavedKits(savedBefore)
					CustomMenus.setControllerKitModels(controller or 0)
					debugLog("purchase save failed item=" .. tostring(itemIndex))
				end
			end
			debugLog("purchase denied item=" .. tostring(itemIndex))
			return false
		end
		Engine.PurchaseItem = patchedEnginePurchaseItem
		setPatch("__cp_test_purchase_item_patch", patchedEnginePurchaseItem)
		debugLog("purchase wrapper installed")
	end
	debugLog("token gate install func=" .. tostring(type(IsCACHaveTokens)) .. " inGame=" .. tostring(isInGameUI()) .. " saved=" .. CustomMenus.getSavedKits())
	if type(IsCACHaveTokens) == "function" then
		local tokenMarker = getPatch("__cp_test_have_tokens_patch")
		if tokenMarker ~= nil then
			patchedIsCACHaveTokens = tokenMarker
			IsCACHaveTokens = tokenMarker
		elseif patchedIsCACHaveTokens == nil or IsCACHaveTokens ~= patchedIsCACHaveTokens then
			patchedIsCACHaveTokens = function(controller, ...)
				local saved = CustomMenus.getSavedKits()
				debugLog("token gate call saved=" .. tostring(saved) .. " controller=" .. tostring(controller))
				return saved > 0
			end
			IsCACHaveTokens = patchedIsCACHaveTokens
			setPatch("__cp_test_have_tokens_patch", patchedIsCACHaveTokens)
		end
	end
end

local function getControllerKitModel(controller, name)
	local okRoot, root = pcall(Engine.GetModelForController, controller)
	if not okRoot or root == nil then
		return nil
	end
	local okModel, model = pcall(Engine.GetModel, root, name)
	if okModel and model ~= nil then
		return model
	end
	local okCreate, created = pcall(Engine.CreateModel, root, name)
	if okCreate then
		return created
	end
	return nil
end

function CustomMenus.setControllerKitModels(controller)
	if not ENABLE_PURCHASE_PATCHES then
		return 0
	end
	if type(CP_InstallAARRankHooks) == "function" then
		pcall(CP_InstallAARRankHooks)
	end
	applyFormatOverride()
	applySpendOverrides()
	pcall(ensureChallengeMedalsDatasource)
	pcall(installChallengeAccoladesDatasource)
	pcall(installDatasourcePrepareTracer)
	pcall(installAccoladesMenuHook)
	if type(CP_InstallCPUsermapMissionSelect) == "function" then
		pcall(CP_InstallCPUsermapMissionSelect)
	end
	local kits = CustomMenus.getSavedKits()
	local unlockModel = getControllerKitModel(controller, "unlockTokensCount")
	if unlockModel ~= nil then
		pcall(Engine.SetModelValue, unlockModel, kits)
	end
	local permanentModel = getControllerKitModel(controller, "permanentUnlockTokensCount")
	if permanentModel ~= nil then
		pcall(Engine.SetModelValue, permanentModel, kits)
	end
	return kits
end

local patchedShared = {
	cac = nil,
	prestige = nil,
	menu = nil
}

local function applySharedOverrides()
	patchedShared.cac = nil
	patchedShared.prestige = nil
	patchedShared.menu = nil
end

local patchedMenuCreators = {}

local menuNames = {
	"chooseClass",
	"ChooseClass",
	"ChooseClass_InGame",
	"CustomClass",
	"CybercoreSelectionMenu",
	"CybercoreUpgrade",
	"CreateAClassSettings",
	"CACWaitMenu"
}

local function applyMenuOverrides()
	if LUI == nil or type(LUI.createMenu) ~= "table" then
		return
	end
	for index = 1, #menuNames do
		local name = menuNames[index]
		local markerName = "__cp_test_menu_" .. name
		local marker = getPatch(markerName)
		if marker ~= nil then
			patchedMenuCreators[name] = marker
			LUI.createMenu[name] = marker
		else
			local original = LUI.createMenu[name]
			if type(original) == "function" then
				patchedMenuCreators[name] = function(controller)
					CustomMenus.setControllerKitModels(controller or 0)
					return original(controller)
				end
				LUI.createMenu[name] = patchedMenuCreators[name]
				setPatch(markerName, patchedMenuCreators[name])
			end
		end
	end
end

CustomMenus.installMenuOverrides = applyMenuOverrides
pcall(applyMenuOverrides)

function CustomMenus.refreshAllControllers()
	if not ENABLE_PURCHASE_PATCHES then
		return
	end
	applySharedOverrides()
	pcall(applyCamoKillOverrides)
	for controller = 0, 3 do
		CustomMenus.setControllerKitModels(controller)
	end
end

if ENABLE_PURCHASE_PATCHES then
	applyFormatOverride()
	applySpendOverrides()
	applyWeaponLevelOverrides()
	applySharedOverrides()
end

local challengeCsvPath = "ui/leveling/challenges.csv"
local challengeDefs = nil

local function loadChallengeDefs()
	if challengeDefs ~= nil then
		return challengeDefs
	end
	local defs = {}
	local ok, count = pcall(function()
		return Engine.GetTableRowCount(challengeCsvPath)
	end)
	if (not ok) or type(count) ~= "number" or count <= 0 then
		debugLog("challenge csv unavailable: " .. tostring(challengeCsvPath))
		challengeDefs = defs
		return defs
	end
	for row = 0, count - 1 do
		local rowOk, idValue, countValue, material, name, description, xpValue, tokenValue, weaponValue, isMedalValue, customizationUnlockValue = pcall(function()
			return Engine.TableGetColumnValueForRow(challengeCsvPath, row, 0),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 1),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 2),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 3),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 4),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 5),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 6),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 7),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 8),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 9)
		end)
		if rowOk then
			local id = tonumber(idValue)
			local target = tonumber(countValue)
			if id ~= nil and target ~= nil then
				id = math.floor(id + 0.5)
				target = math.floor(target + 0.5)
				local isHeader = (tostring(idValue) == "id") or (tostring(countValue) == "count")
				if (not isHeader) and id >= 0 and target > 0 then
					local def = {}
					def.id = id
					def.count = target
					def.material = "blacktransparent"
					def.name = "Challenge " .. tostring(id)
					def.description = ""
					def.xp = 0
					def.tokens = 0
					if type(material) == "string" and material ~= "" then def.material = material end
					if type(name) == "string" and name ~= "" then def.name = name end
					if type(description) == "string" and description ~= "" then def.description = description end
					def.xp = math.max(0, math.floor((tonumber(xpValue) or 0) + 0.5))
					def.tokens = math.max(0, math.floor((tonumber(tokenValue) or 0) + 0.5))
					def.weapon = nil
					if type(weaponValue) == "string" and weaponValue ~= "" and weaponValue ~= "weapon" then
						def.weapon = weaponValue
					end
					def.isMedal = (tonumber(isMedalValue) == 1)
					def.customizationUnlock = tostring(customizationUnlockValue or "")
					if def.customizationUnlock == "customization_unlock" then def.customizationUnlock = "" end
					debugLog("challenge def id=" .. tostring(id) .. " isMedal=" .. tostring(isMedalValue) .. " -> " .. tostring(def.isMedal)
						.. " customUnlock=" .. def.customizationUnlock)
					defs[id] = def
				end
			end
		end
	end
	debugLog("challenge csv loaded rows=" .. tostring(count))
	challengeDefs = defs
	return defs
end

local function getChallengeDefById(challengeId)
	local id = tonumber(challengeId)
	if id == nil then return nil end
	id = math.floor(id + 0.5)
	local defs = loadChallengeDefs()
	return defs[id]
end

local function getChallengeCountById(challengeId)
	local leveling = getLevelingModule()
	if leveling == nil or type(leveling.getChallengeCount) ~= "function" then
		return 0
	end
	local ok, value = pcall(leveling.getChallengeCount, challengeId)
	if ok and type(value) == "number" then
		return value
	end
	return 0
end

local function getChallengeCompletionStats()
	local defs = loadChallengeDefs()
	local total, completed = 0, 0
	local totalMedal, completedMedal = 0, 0
	local totalNonMedal, completedNonMedal = 0, 0
	for _, def in pairs(defs) do
		if type(def) == "table" then
			local target = tonumber(def.count) or 0
			local id = tonumber(def.id) or 0
			local count = getChallengeCountById(id)
			local done = (target > 0 and count >= target)
			local isMedal = (def.isMedal == true)
			total = total + 1
			if done then completed = completed + 1 end
			if isMedal then
				totalMedal = totalMedal + 1
				if done then completedMedal = completedMedal + 1 end
			else
				totalNonMedal = totalNonMedal + 1
				if done then completedNonMedal = completedNonMedal + 1 end
			end
		end
	end
	return {
		total = total,
		completed = completed,
		totalMedal = totalMedal,
		completedMedal = completedMedal,
		totalNonMedal = totalNonMedal,
		completedNonMedal = completedNonMedal,
	}
end

-- Challenge-driven customization unlocks.
-- challenges.csv column: customization_unlock
-- Value format: semicolon/pipe/comma separated tokens. A token may be a
-- stock wardrobe item name/icon, or a slot-qualified index such as body:2 or
-- helmet:2. "all" unlocks everything.
local function cpKeys(t)
	local keys = {}
	local k = next(t)
	while k ~= nil do
		keys[#keys + 1] = k
		k = next(t, k)
	end
	return keys
end

local function cpNormalizeCustomizationToken(value)
	local text = tostring(value or "")
	local first, last = 1, #text
	while first <= last and (text:sub(first, first) == " " or text:sub(first, first) == "\t") do
		first = first + 1
	end
	while last >= first and (text:sub(last, last) == " " or text:sub(last, last) == "\t") do
		last = last - 1
	end
	return text:sub(first, last):lower()
end

local function cpSplitCustomizationTokens(value)
	local result = {}
	local text = tostring(value or "")
	local current = ""
	for i = 1, #text do
		local ch = text:sub(i, i)
		if ch == ";" or ch == "|" or ch == "," then
			local normalized = cpNormalizeCustomizationToken(current)
			if normalized ~= "" then result[normalized] = true end
			current = ""
		else
			current = current .. ch
		end
	end
	local normalized = cpNormalizeCustomizationToken(current)
	if normalized ~= "" then result[normalized] = true end
	return result
end

local function cpFormatCustomizationUnlockList(value)
	local text = tostring(value or "")
	if text == "" or text == "customization_unlock" then return "" end
	-- Each name can be a localization key. An outfit and its helmet often share one
	-- name, so the same text is listed once.
	local names, seen = {}, {}
	for token in text:gmatch("[^,;|]+") do
		local name = cpLocalizeText((token:gsub("^%s+", ""):gsub("%s+$", "")))
		if name ~= "" and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	return table.concat(names, ", ")
end

local function cpIsChallengeDefComplete(def)
	if type(def) ~= "table" then return false end
	local target = tonumber(def.count) or 0
	local count = getChallengeCountById(tonumber(def.id) or 0)
	return target > 0 and count >= target
end

local function cpGetCompletedCustomizationTokens()
	local tokens = {}
	local defs = loadChallengeDefs()
	for _, key in ipairs(cpKeys(defs)) do
		local def = defs[key]
		if type(def) == "table" and cpIsChallengeDefComplete(def) then
			for _, token in ipairs(cpKeys(cpSplitCustomizationTokens(def.customizationUnlock))) do
				tokens[token] = true
			end
		end
	end
	return tokens
end

CP_IsCustomizationTokenUnlocked = function(token)
	local normalized = cpNormalizeCustomizationToken(token)
	if normalized == "" then return false end
	local tokens = cpGetCompletedCustomizationTokens()
	if tokens["all"] == true then return true end
	return tokens[normalized] == true
end

-- Faces are free unless a challenge names them in customization_unlock. Outfits and
-- helmets work the other way round: all but the first are locked until unlocked.
CP_IsFaceLocked = function(faceName)
	local normalized = cpNormalizeCustomizationToken(faceName)
	if normalized == "" then return false end
	local named = false
	for _, def in pairs(loadChallengeDefs()) do
		if cpSplitCustomizationTokens(def.customizationUnlock)[normalized] == true then named = true end
	end
	return named and not CP_IsCustomizationTokenUnlocked(faceName)
end

local function cpFindCustomizationUnlockChallenge(token, completedOnly)
	local normalized = cpNormalizeCustomizationToken(token)
	if normalized == "" then return nil end
	local defs = loadChallengeDefs()
	local ids = {}
	for _, id in ipairs(cpKeys(defs)) do ids[#ids + 1] = id end
	table.sort(ids)
	local fallback = nil
	for i = 1, #ids do
		local def = defs[ids[i]]
		local tokens = cpSplitCustomizationTokens(def.customizationUnlock)
		if tokens[normalized] == true or tokens["all"] == true then
			if cpIsChallengeDefComplete(def) then return def end
			if fallback == nil then fallback = def end
		end
	end
	if completedOnly == true then return nil end
	return fallback
end

local function cpCustomizationSlotForArea(area)
	if Enum ~= nil and type(Enum.CharacterItemType) == "table" then
		if area == Enum.CharacterItemType.CHARACTER_ITEM_TYPE_HELMET then
			return "head", "helmets"
		end
		if area == Enum.CharacterItemType.CHARACTER_ITEM_TYPE_BODY then
			return "body", "bodies"
		end
	end
	local text = cpNormalizeCustomizationToken(area)
	if text:find("helmet", 1, true) or text:find("head", 1, true) then
		return "head", "helmets"
	end
	if text:find("body", 1, true) then
		return "body", "bodies"
	end
	return nil, nil
end

local function cpAddCustomizationCandidate(candidates, value)
	local normalized = cpNormalizeCustomizationToken(value)
	if normalized ~= "" then candidates[normalized] = true end
end

local function cpGetStockCustomizationCandidates(area, itemIndex, heroIndex)
	local index = tonumber(itemIndex)
	local candidates = {}
	if index == nil then return candidates end
	local indexText = cpNormalizeCustomizationToken(index)
	local slotName, tableName = cpCustomizationSlotForArea(area)
	cpAddCustomizationCandidate(candidates, indexText)
	cpAddCustomizationCandidate(candidates, "option:" .. indexText)
	if slotName ~= nil then
		cpAddCustomizationCandidate(candidates, slotName .. ":" .. indexText)
		cpAddCustomizationCandidate(candidates, slotName .. "option:" .. indexText)
		if slotName == "head" then
			cpAddCustomizationCandidate(candidates, "helmet:" .. indexText)
		end
	end
	if CoD ~= nil and type(CoD.CCUtility) == "table" and type(CoD.CCUtility.Heroes) == "table"
		and type(CoD.CCUtility.Heroes.heroCustomizationTable) == "table" and tableName ~= nil then
		local list = CoD.CCUtility.Heroes.heroCustomizationTable[tableName]
		local entry = (type(list) == "table") and list[index] or nil
		if type(entry) == "table" then
			cpAddCustomizationCandidate(candidates, entry.name)
			cpAddCustomizationCandidate(candidates, entry.icon)
			cpAddCustomizationCandidate(candidates, entry.xmodel)
			cpAddCustomizationCandidate(candidates, entry.assetName)
			cpAddCustomizationCandidate(candidates, entry.styleName)
		end
	end
	-- Never call Engine.GetHeroItemInfo here: it dereferences campaign hero data
	-- that is not initialized during map load and can crash the engine. Asset
	-- names are matched from heroCustomizationTable above, and index tokens
	-- (body:N / helmet:N) cover stock items without any native call.
	return candidates
end

CP_GetStockCustomizationCandidates = cpGetStockCustomizationCandidates

CP_IsStockCustomizationOptionUnlocked = function(area, itemIndex, heroIndex)
	local tokens = cpGetCompletedCustomizationTokens()
	if tokens["all"] == true then return true end
	local candidates = cpGetStockCustomizationCandidates(area, itemIndex, heroIndex)
	for _, token in ipairs(cpKeys(candidates)) do
		if tokens[token] == true then return true end
	end
	return false
end

CP_FindStockCustomizationUnlockChallenge = function(area, itemIndex, heroIndex)
	local candidates = cpGetStockCustomizationCandidates(area, itemIndex, heroIndex)
	local defs = loadChallengeDefs()
	local ids = {}
	for _, id in ipairs(cpKeys(defs)) do ids[#ids + 1] = id end
	table.sort(ids)
	local fallback = nil
	for i = 1, #ids do
		local def = defs[ids[i]]
		local defTokens = cpSplitCustomizationTokens(def.customizationUnlock)
		if defTokens["all"] == true then
			if cpIsChallengeDefComplete(def) then return def end
			if fallback == nil then fallback = def end
		else
			for _, token in ipairs(cpKeys(candidates)) do
				if defTokens[token] == true then
					if cpIsChallengeDefComplete(def) then return def end
					if fallback == nil then fallback = def end
					break
				end
			end
		end
	end
	return fallback
end

CP_IsStockCustomizationDefaultOption = function(area, itemIndex)
	local index = tonumber(itemIndex)
	if index == nil then return false end
	local defaultIndex = 1
	if CoD ~= nil and type(CoD.CCUtility) == "table" and type(CoD.CCUtility.Heroes) == "table" then
		defaultIndex = tonumber(CoD.CCUtility.Heroes.DefaultHelmetBodyOption) or defaultIndex
	end
	return index <= defaultIndex
end

CP_ShouldStockCustomizationOptionBeLocked = function(area, itemIndex, heroIndex)
	if CP_IsStockCustomizationDefaultOption(area, itemIndex) then return false end
	return not CP_IsStockCustomizationOptionUnlocked(area, itemIndex, heroIndex)
end

CP_IsCampaignWardrobeContext = function()
	if Engine ~= nil and type(Engine.IsCampaignGame) == "function" then
		local ok, campaign = pcall(Engine.IsCampaignGame)
		if ok and campaign == true then return true end
	end
	if CoD ~= nil and type(CoD.CCUtility) == "table" and CoD.CCUtility.customizationMode ~= nil
		and Enum ~= nil and type(Enum.eModes) == "table"
		and CoD.CCUtility.customizationMode == Enum.eModes.MODE_CAMPAIGN then
		return true
	end
	if CoD ~= nil and CoD.isSafehouse == true then return true end
	return false
end

-- This mod is campaign-only. Keep every stock wardrobe row visible even when
-- its campaign mission has not been completed; the row's locked state is still
-- challenge-driven. This is pure Lua and never touches save data.
CP_WardrobeUIActive = false

CP_InstallWardrobeVisibility = function()
	if CoD == nil or type(CoD.CCUtility) ~= "table"
		or type(CoD.CCUtility.IsBodyOrHelmetAccessible) ~= "function" then
		return false
	end
	if CoD.CCUtility.__cp_wardrobe_visibility_patch == true then return true end
	CoD.CCUtility.IsBodyOrHelmetAccessible = function(controller, category, itemIndex, ...)
		-- Visibility only. Never call the original campaign mission gate: it
		-- hides locked items instead of showing them with a lock reason.
		return true
	end
	CoD.CCUtility.__cp_wardrobe_visibility_patch = true
	debugLog("campaign wardrobe visibility override installed")
	return true
end

pcall(CP_InstallWardrobeVisibility)

-- The engine calls IsCharacterCustomizationItemLocked during map load, before
-- the save system is ready. Never run challenge/save lookups from the wrapper
-- outside of wardrobe UI preparation; doing so caused an access violation on
-- safehouse load. Only the wardrobe UI prepare window is safe.
CP_InstallChallengeCustomizationUnlocks = function()
	if Engine == nil or type(Engine.IsCharacterCustomizationItemLocked) ~= "function" then
		return false
	end
	if Engine.__cp_challenge_customization_unlock_patch == true then return true end
	local original = Engine.IsCharacterCustomizationItemLocked
	Engine.IsCharacterCustomizationItemLocked = function(controller, heroIndex, area, itemIndex, ...)
		if CP_WardrobeUIActive ~= true then
			return original(controller, heroIndex, area, itemIndex, ...)
		end
		local ok, shouldLock = pcall(CP_ShouldStockCustomizationOptionBeLocked, area, itemIndex, heroIndex)
		if ok and shouldLock ~= nil then return shouldLock == true end
		return original(controller, heroIndex, area, itemIndex, ...)
	end
	Engine.__cp_challenge_customization_unlock_patch = true
	debugLog("challenge customization unlock override installed")
	return true
end

pcall(CP_InstallChallengeCustomizationUnlocks)

-- Publish challenge completion counts to the Leveling UI model so CSC can read
-- them (persistence_ui::get_completed_challenge_count / get_challenge_total).
-- Medal flags for the physical medal entities. One "1"/"0"
-- per isMedal == 1 challenge, in ascending id order. Accolades are excluded.
-- Missing entries are treated as not unlocked by the GSC side.
local function cpPublishMedalFlags()
	local defs = loadChallengeDefs()
	local ids = {}
	for _, key in ipairs(cpKeys(defs)) do
		local def = defs[key]
		if type(def) == "table" and def.isMedal == true then
			ids[#ids + 1] = def.id
		end
	end
	table.sort(ids)
	local flags = {}
	for i = 1, #ids do
		flags[i] = tostring(ids[i]) .. ":" .. (cpIsChallengeDefComplete(defs[ids[i]]) and "1" or "0")
	end
	local joined = table.concat(flags, ",")
	return joined
end

function CP_GetMedalFlags()
	local ok, joined = pcall(cpPublishMedalFlags)
	if ok and type(joined) == "string" then
		return joined
	end
	return ""
end

function CP_PublishChallengeCompletion()
	pcall(cpPublishMedalFlags)
	local ok, stats = pcall(getChallengeCompletionStats)
	if not ok or type(stats) ~= "table" then
		return false
	end
	local ok2 = pcall(function()
		local leveling = getLevelingModule()
		local model = nil
		if leveling ~= nil and type(leveling.getModel) == "function" then
			model = leveling.getModel()
		end
		if model == nil and Engine ~= nil and type(Engine.GetModelForController) == "function"
			and type(Engine.GetPrimaryController) == "function" and type(Engine.CreateModel) == "function" then
			local root = Engine.GetModelForController(Engine.GetPrimaryController())
			if root ~= nil then
				model = Engine.CreateModel(root, "Leveling")
			end
		end
		if model == nil or Engine == nil then
			return
		end
		local function setNum(name, value)
			local m = Engine.GetModel(model, name)
			if m == nil and type(Engine.CreateModel) == "function" then
				m = Engine.CreateModel(model, name)
			end
			if m ~= nil and type(Engine.SetModelValue) == "function" then
				Engine.SetModelValue(m, tonumber(value) or 0)
			end
		end
		setNum("challengeCompleted", stats.completed)
		setNum("challengeTotal", stats.total)
		setNum("challengeCompletedMedal", stats.completedMedal)
		setNum("challengeTotalMedal", stats.totalMedal)
		setNum("challengeCompletedNonMedal", stats.completedNonMedal)
		setNum("challengeTotalNonMedal", stats.totalNonMedal)
	end)
	return ok2
end




local challengeByWeapon = nil

cpChallengeGateForRef = function(ref)
	local ok, result = pcall(function()
		if type(cpInstallChallengeUnlockText) == "function" then
			pcall(cpInstallChallengeUnlockText)
		end
		if type(ref) ~= "string" or ref == "" then
			return nil
		end
		if challengeByWeapon == nil then
			local byWeapon = {}
			local defs = loadChallengeDefs()
			if type(defs) == "table" then
				for _, def in pairs(defs) do
					if type(def) == "table" and type(def.weapon) == "string" and def.weapon ~= "" then
						byWeapon[def.weapon] = def
					end
				end
			end
			challengeByWeapon = byWeapon
		end
		local def = challengeByWeapon[ref]
		if type(def) ~= "table" then
			return nil
		end
		local count = tonumber(getChallengeCountById(def.id)) or 0
		local target = tonumber(def.count) or 0
		return {
			def = def,
			complete = count >= target
		}
	end)
	if ok then
		return result
	end
	return nil
end

cpInstallChallengeUnlockText = function()
	if type(CoD) ~= "table" then
		return false
	end
	if CoD.__cp_challenge_unlock_text == true then
		return true
	end

	local function refForItem(item)
		if type(item) == "string" and item ~= "" then
			return item
		end
		if type(item) == "number" and type(Engine) == "table" and type(Engine.GetItemRef) == "function" then
			local okRef, ref = pcall(Engine.GetItemRef, item)
			if okRef and type(ref) == "string" and ref ~= "" then
				return ref
			end
		end
		return nil
	end

	local function challengeTextForItem(item)
		local ref = refForItem(item)
		if ref == nil or cpChallengeGateForRef == nil then
			return nil
		end
		local ok, gate = pcall(cpChallengeGateForRef, ref)
		if ok and type(gate) == "table" and gate.complete == false and type(gate.def) == "table" and gate.def.name ~= nil then
			local challengeName = tostring(gate.def.name)
			if Engine ~= nil and type(Engine.Localize) == "function" and string.match(challengeName, "^[A-Z0-9_]+$") then
				local okL, localized = pcall(Engine.Localize, challengeName)
				if okL and type(localized) == "string" and localized ~= "" then
					challengeName = localized
				end
			end
			return "Complete the challenge ^3" .. challengeName .. " ^7to unlock"
		end
		return nil
	end

	local installed = false

	if type(CoD.GetUnlockLevelString) == "function" then
		local original = CoD.GetUnlockLevelString
		CoD.GetUnlockLevelString = function(controller, itemRef, ...)
			local ok, text = pcall(challengeTextForItem, itemRef)
			if ok and type(text) == "string" and text ~= "" then
				return text
			end
			return original(controller, itemRef, ...)
		end
		installed = true
	end

	if type(CoD.GetUnlockStringForItemIndex) == "function" then
		local original = CoD.GetUnlockStringForItemIndex
		CoD.GetUnlockStringForItemIndex = function(controller, itemIndex, mode, ...)
			local ok, text = pcall(challengeTextForItem, itemIndex)
			if ok and type(text) == "string" and text ~= "" then
				return text
			end
			return original(controller, itemIndex, mode, ...)
		end
		installed = true
	end

	if not installed then
		return false
	end
	CoD.__cp_challenge_unlock_text = true
	debugLog("challenge unlock text installed")
	return true
end

cpInstallChallengeUnlockText()

CP_ChallengeNotifyQueue = CP_ChallengeNotifyQueue or {}

function CP_PushChallengeNotification(challengeId, name, icon)
	local displayName = tostring(name or "Challenge Complete")
	if Engine ~= nil and type(Engine.Localize) == "function" and string.match(displayName, "^[A-Z0-9_]+$") then
		local ok, localized = pcall(Engine.Localize, displayName)
		if ok and type(localized) == "string" and localized ~= "" then
			displayName = localized
		end
	end
	local entry = {
		id = tonumber(challengeId) or 0,
		name = displayName,
		icon = tostring(icon or "uie_t7_hud_notficationhighlight")
	}
	table.insert(CP_ChallengeNotifyQueue, entry)
end

function CP_PopChallengeNotification()
	if type(CP_ChallengeNotifyQueue) ~= "table" then
		return nil
	end
	if #CP_ChallengeNotifyQueue < 1 then
		return nil
	end
	return table.remove(CP_ChallengeNotifyQueue, 1)
end

function CP_GrantChallengeReward(challengeId, previousCount, newCount)
	local id = tonumber(challengeId)
	if id == nil then return false end
	id = math.floor(id + 0.5)
	local prev = math.floor(tonumber(previousCount) or 0)
	local now = math.floor(tonumber(newCount) or 0)
	local def = getChallengeDefById(id)
	if type(def) ~= "table" then
		return false
	end
	local target = tonumber(def.count) or 0
	if target <= 0 or prev >= target or now < target then
		return false
	end
	debugLog("challenge completed id=" .. tostring(id) .. " " .. tostring(now) .. "/" .. tostring(target))
	pcall(CP_PushChallengeNotification, id, def.name, def.material)

	local leveling = getLevelingModule()
	if leveling == nil then
		debugLog("challenge reward skipped: leveling unavailable")
		return false
	end

	local xpReward = tonumber(def.xp) or 0
	if xpReward > 0 and type(leveling.addXp) == "function" then
		pcall(leveling.addXp, xpReward)
		debugLog("challenge reward xp id=" .. tostring(id) .. " +" .. tostring(xpReward))
	end

	local tokenReward = tonumber(def.tokens) or 0
	if tokenReward > 0 then
		pcall(CustomMenus.addKits, tokenReward, "challenge:" .. tostring(id))
		debugLog("challenge reward tokens id=" .. tostring(id) .. " +" .. tostring(tokenReward))
	end
	return true
end

local CP_CHALLENGE_MEDAL_BASE = 900000

local function cpChallengeIdFromMedalIndex(index)
	local n = tonumber(index)
	if n == nil then return nil end
	n = math.floor(n + 0.5)
	if n < CP_CHALLENGE_MEDAL_BASE then return nil end
	return n - CP_CHALLENGE_MEDAL_BASE
end

local function cpGetChallengeDefByMedalIndex(index)
	local id = cpChallengeIdFromMedalIndex(index)
	if id == nil then return nil end
	return getChallengeDefById(id)
end

local function cpInstallChallengeMedalNameOverrides()
	local oldName = GetAARMedalName
	if type(oldName) == "function" then
		GetAARMedalName = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then return def.name end
			return oldName(index, ...)
		end
	end

	local oldDesc = GetAARMedalDesc
	if type(oldDesc) == "function" then
		GetAARMedalDesc = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then
				local target = tonumber(def.count) or 0
				local xp = tonumber(def.xp) or 0
				local tokens = tonumber(def.tokens) or 0
				local suffix = "Reward: " .. tostring(xp) .. " XP / " .. tostring(tokens) .. " Unlock Token(s)"
				local desc = tostring(def.description or "")
				if desc ~= "" then
					return cpLocalizeText(desc) .. "  [" .. suffix .. "]"
				end
				return suffix
			end
			return oldDesc(index, ...)
		end
	end

	local oldImgS = GetAARMedalImageSmall
	if type(oldImgS) == "function" then
		GetAARMedalImageSmall = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then return def.material end
			return oldImgS(index, ...)
		end
	end

	local oldImgL = GetAARMedalImageLarge
	if type(oldImgL) == "function" then
		GetAARMedalImageLarge = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then return def.material end
			return oldImgL(index, ...)
		end
	end

	local oldBackS = GetAARMedalImageBackingSmall
	if type(oldBackS) == "function" then
		GetAARMedalImageBackingSmall = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then return "blacktransparent" end
			return oldBackS(index, ...)
		end
	end

	local oldBackL = GetAARMedalImageBackingLarge
	if type(oldBackL) == "function" then
		GetAARMedalImageBackingLarge = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then return "blacktransparent" end
			return oldBackL(index, ...)
		end
	end

	local oldHit = GetAARMedalHitCount
	if type(oldHit) == "function" then
		GetAARMedalHitCount = function(index, ...)
			local def = cpGetChallengeDefByMedalIndex(index)
			if def ~= nil then
				local count = getChallengeCountById(def.id)
				local target = tonumber(def.count) or 0
				return tostring(count) .. " / " .. tostring(target)
			end
			return oldHit(index, ...)
		end
	end
end

pcall(cpInstallChallengeMedalNameOverrides)

local function installChallengeMedalsDatasource()
	if type(DataSources) ~= "table" then return false end
	local ds = DataSources.AARMedalsList
	if type(ds) ~= "table" then return false end
	-- Always (re)assign: stock datasource registration may replace the
	-- table object after our first patch, losing the marker on the new one.

	ds.prepare = function(controller, list, filter)
		local defs = loadChallengeDefs()
		local ids = {}
		for id, def in pairs(defs) do
			if type(def) == "table" and def.isMedal == true then
				ids[#ids + 1] = id
			end
		end
		table.sort(ids)
		debugLog("challenge medals prepare ids=" .. table.concat(ids, ","))
		list.cpChallengeIds = ids
		list.count = #ids

		local okRoot, root = pcall(Engine.GetModelForController, controller)
		if (not okRoot) or root == nil then return end
		local listModel = Engine.GetModel(root, "aarMedalsList")
		if listModel == nil then
			local okCreate, created = pcall(Engine.CreateModel, root, "aarMedalsList")
			if okCreate then listModel = created end
		end
		if listModel == nil then return end

		for i = 1, #ids do
			local id = ids[i]
			local def = defs[id]
			local model = Engine.GetModel(listModel, tostring(i))
			if model == nil then
				local okCreate, created = pcall(Engine.CreateModel, listModel, tostring(i))
				if okCreate then model = created end
			end
			if model ~= nil and type(def) == "table" then
				local count = getChallengeCountById(id)
				local target = tonumber(def.count) or 0
				local reward = ""
				local xp = tonumber(def.xp) or 0
				local tokens = tonumber(def.tokens) or 0
				if xp > 0 then reward = "+" .. tostring(xp) .. " XP" end
				if tokens > 0 then
					if reward ~= "" then reward = reward .. "  " end
					reward = reward .. "+" .. tostring(tokens) .. " Token"
					if tokens > 1 then reward = reward .. "s" end
				end
				if target > 0 and count >= target then
					if reward ~= "" then reward = reward .. "  " end
					reward = reward .. "(Completed)"
				end
				local unlockList = cpFormatCustomizationUnlockList(def.customizationUnlock)
				if unlockList ~= "" then
					if reward ~= "" then reward = reward .. "  " end
					reward = reward .. "[Customization: " .. unlockList .. "]"
				end
				local medalIndexModel = Engine.CreateModel(model, "medalIndex")
				if medalIndexModel ~= nil then
					Engine.SetModelValue(medalIndexModel, CP_CHALLENGE_MEDAL_BASE + id)
				end
				local timesModel = Engine.CreateModel(model, "medalTimesObtained")
				if timesModel ~= nil then
					Engine.SetModelValue(timesModel, count)
				end
				local xpModel = Engine.CreateModel(model, "medalXP")
				if xpModel ~= nil then
					Engine.SetModelValue(xpModel, reward)
				end
			end
		end
	end

	ds.getCount = function(list)
		if type(list) ~= "table" or type(list.count) ~= "number" then return 0 end
		return list.count
	end

	ds.getItem = function(controller, list, index)
		local ok, model = pcall(function()
			local root = Engine.GetModelForController(controller)
			if root == nil then return nil end
			return Engine.GetModel(root, "aarMedalsList." .. tostring(index))
		end)
		if ok then return model end
		return nil
	end

	ds.__cp_challenge_override = true
	debugLog("challenge medals datasource override installed")
	return true
end

pcall(installChallengeMedalsDatasource)
ensureChallengeMedalsDatasource = installChallengeMedalsDatasource

-- Safehouse Service Record "Medals" menu (InspectMedalCase -> MedalCaseList).
-- Stock datasource is ListHelper-shaped but the list argument is engine userdata,
-- so do NOT mutate list internals. Replace the full contract consistently and
-- serve only isMedal challenges via a parallel controller-root model path.
local function installMedalCaseDatasource()
	if type(DataSources) ~= "table" then return false end
	local ds = DataSources.MedalCaseList
	if type(ds) ~= "table" then return false end

	ds.prepare = function(controller, list, filter)
		local defs = loadChallengeDefs()
		local ids = {}
		for id, def in pairs(defs) do
			if type(def) == "table" and def.isMedal == true then
				ids[#ids + 1] = id
			end
		end
		table.sort(ids)
		ds.__cp_count = #ids

		local okRoot, root = pcall(Engine.GetModelForController, controller)
		if (not okRoot) or root == nil then return end
		local listModel = Engine.GetModel(root, "medalCaseList")
		if listModel == nil then
			local okCreate, created = pcall(Engine.CreateModel, root, "medalCaseList")
			if okCreate then listModel = created end
		end
		if listModel == nil then return end

		for i = 1, #ids do
			local id = ids[i]
			local def = defs[id] or {}
			local model = Engine.GetModel(listModel, tostring(i))
			if model == nil then
				local okCreate, created = pcall(Engine.CreateModel, listModel, tostring(i))
				if okCreate then model = created end
			end
			if model ~= nil then
				local count = getChallengeCountById(id)
				local target = tonumber(def.count) or 0
				local completed = target > 0 and count >= target
				local xp = tonumber(def.xp) or 0
				local material = tostring(def.material or "blacktransparent")
				local name = tostring(def.name or ("Challenge " .. tostring(id)))
				local desc = tostring(def.description or "")
				local unlockList = cpFormatCustomizationUnlockList(def.customizationUnlock)
				if unlockList ~= "" then
					if desc ~= "" then desc = cpLocalizeText(desc) .. "  " end
					desc = desc .. "[Customization: " .. unlockList .. "]"
				end
				local function setField(key, value)
					local okM, fieldModel = pcall(Engine.CreateModel, model, key)
					if okM and fieldModel ~= nil then
						pcall(Engine.SetModelValue, fieldModel, value)
					end
				end
				-- Confirmed MedalCaseList fields (from stock probe).
				setField("name", name)
				setField("largeIcon", material)
				setField("smallIcon", material)
				setField("unlocked", completed)
				setField("xpBonus", xp)
				-- Common extra fields used by inspection widgets.
				setField("description", desc)
				setField("icon", material)
				setField("image", material)
				setField("title", name)
				-- Bottom-right "unlock requirement" text in InspectMedalCase.
				setField("requirement", desc)
				setField("requirements", desc)
				setField("unlockRequirement", desc)
				setField("howToUnlock", desc)
			end
		end
	end

	ds.getCount = function(list)
		return tonumber(ds.__cp_count) or 0
	end

	ds.getItem = function(controller, list, index)
		local ok, model = pcall(function()
			local root = Engine.GetModelForController(controller)
			if root == nil then return nil end
			return Engine.GetModel(root, "medalCaseList." .. tostring(index))
		end)
		if ok then return model end
		return nil
	end

	-- Must stay consistent with our getItem/getCount (stock expects its own
	-- list structure; returning nil is safe).
	ds.getCustomPropertiesForItem = function(list, index)
		return nil
	end

	ds.cleanup = function(list)
		-- Models are under controller root; nothing to unsubscribe here.
	end

	ds.__cp_challenge_override = true
	return true
end

CP_InstallMedalCaseDatasource = installMedalCaseDatasource
pcall(installMedalCaseDatasource)


local cpAccoladeItemsById = {}

local cpChallengeInfoDatasource = nil

local function installChallengeAccoladesDatasource()
	if type(DataSources) ~= "table" then return false end
	if DataSources.__cp_challenge_accolades_override == true then
		-- Stock datasource registration may have replaced our table object;
		-- restore ours so menu bindings keep hitting the override.
		if cpChallengeInfoDatasource ~= nil then
			DataSources.MissionRecordVaultChallengeInfo = cpChallengeInfoDatasource
			DataSources.AARAccolades = cpChallengeInfoDatasource
		end
		return true
	end

	local function buildList(medalOnly)
		local defs = loadChallengeDefs()
		local ids = {}
		for id, _ in pairs(defs) do
			ids[#ids + 1] = id
		end
		table.sort(ids)
		local items = {}
		for i = 1, #ids do
			local id = ids[i]
			local def = defs[id]
			local isMedal = (type(def) == "table" and def.isMedal == true)
			local skip = false
			if medalOnly == true and not isMedal then
				skip = true -- medals-only datasource
			elseif medalOnly == false and isMedal then
				skip = true -- accolades datasource: exclude medals
			end
			if not skip then
			local count = getChallengeCountById(id)
			local target = tonumber(def.count) or 0
			local xp = tonumber(def.xp) or 0
			local tokens = tonumber(def.tokens) or 0
			local reward = ""
			if xp > 0 then reward = "+" .. tostring(xp) .. " XP" end
			if tokens > 0 then
				if reward ~= "" then reward = reward .. "  " end
				reward = reward .. "+" .. tostring(tokens) .. " Unlock Token"
				if tokens > 1 then reward = reward .. "s" end
			end
			local completed = (target > 0 and count >= target)
			if completed then
				if reward ~= "" then reward = reward .. "  " end
				reward = reward .. "(Completed)"
			end
			local progress = tostring(count) .. " / " .. tostring(target)
			local percent = 0
			if target > 0 then
				percent = math.floor((count / target) * 100 + 0.5)
				if percent < 0 then percent = 0 end
				if percent > 100 then percent = 100 end
			end
			local progressPercent = tostring(percent) .. "%"
			local details = tostring(def.description or "")
			if reward ~= "" then
				if details ~= "" then
					details = cpLocalizeText(details) .. "  [" .. reward .. "]"
				else
					details = reward
				end
			end
			local unlockList = cpFormatCustomizationUnlockList(def.customizationUnlock)
			if unlockList ~= "" then
				if details ~= "" then details = cpLocalizeText(details) .. "  " end
				details = details .. "[Customization: " .. unlockList .. "]"
			end
			local item = {}
			item.models = {}
			item.models.challengeName = def.name
			item.models.challengeDetails = details
			item.models.challengeDescription = details
			item.models.challengeImage = def.material
			item.models.image = def.material
			item.models.icon = def.material
			item.models.centerText = progress
			item.models.challengeProgressQuantity = progressPercent
			item.models.progressPercent = progressPercent
			-- Use percent for highestValue too because stock widgets bind/display it.
			item.models.highestValue = progressPercent
			item.models.currentValue = tostring(count)
			item.models.progressText = progress
			item.models.targetValue = tostring(target)
			item.models.rewardName = reward
			item.models.rewardImage = "blacktransparent"
			item.models.challengeWidget = "Accuracy"
			item.models.completed = completed
			item.models.isCompleted = completed
			item.models.isLocked = false
			item.models.statName = "challenge_" .. tostring(id)
			item.models.statType = "challenges"
			item.models.cpChallengeId = id
			item.models.challengeImage = def.material
			item.models.challengeWidget = "Accuracy"
			item.properties = {}
			item.properties.cpChallengeId = id
			cpAccoladeItemsById[id] = item
			items[#items + 1] = item
			end
		end
		return items
	end

	local function setModelValue(model, key, value)
		if model == nil then return end
		local sub = Engine.GetModel(model, key)
		if sub == nil then
			local okC, created = pcall(Engine.CreateModel, model, key)
			if okC then sub = created end
		end
		if sub ~= nil then
			pcall(Engine.SetModelValue, sub, value)
		end
	end

	local function writeItemModel(model, item)
		if model == nil or type(item) ~= "table" or type(item.models) ~= "table" then
			return
		end
		for k, v in pairs(item.models) do
			setModelValue(model, k, v)
		end
	end

	local function makeChallengeInfoDatasource(medalOnly)
		local ds = {
		getCount = function(controller)
			local items = buildList(medalOnly)
			return #items
		end,
		getItem = function(controller, index, listOrFilter)
			local ok, result = pcall(function()
				local items = buildList(medalOnly)
				local actualIndex = index
				local listRootCandidate = listOrFilter
				-- Handle possible (controller, list, index) signature.
				if type(index) == "userdata" and type(listOrFilter) == "number" then
					listRootCandidate = index
					actualIndex = listOrFilter
				elseif type(index) == "table" and type(listOrFilter) == "number" then
					listRootCandidate = index
					actualIndex = listOrFilter
				end
				local item = items[actualIndex]
				if type(listRootCandidate) == "userdata" then
					local model = Engine.GetModel(listRootCandidate, tostring(actualIndex))
					if model == nil then
						model = Engine.CreateModel(listRootCandidate, tostring(actualIndex))
					end
					writeItemModel(model, item)
					return model
				end
				local root = Engine.GetModelForController(controller)
				if root == nil then return item end
				local listRoot = Engine.GetModel(root, "cpChallengeAccolades")
				if listRoot == nil then
					listRoot = Engine.CreateModel(root, "cpChallengeAccolades")
				end
				local model = Engine.GetModel(listRoot, tostring(actualIndex))
				if model == nil then
					model = Engine.CreateModel(listRoot, tostring(actualIndex))
				end
				writeItemModel(model, item)
				return model
			end)
			if ok then return result end
			return nil
		end,
		prepare = function(controller, list, filter)
			local ok, result = pcall(function()
				-- The AAR accolade tab preparing the list means the CPAAR menu is
				-- opening; make sure the rank/XP hooks are installed by then.
				if type(CP_InstallAARRankHooks) == "function" then
					pcall(CP_InstallAARRankHooks)
				end
				local items = buildList(medalOnly)
				local root = Engine.GetModelForController(controller)
				local listRoot = nil
				if root ~= nil then
					listRoot = Engine.GetModel(root, "cpChallengeAccolades")
					if listRoot == nil then
						listRoot = Engine.CreateModel(root, "cpChallengeAccolades")
					end
				end
				for i = 1, #items do
					if listRoot ~= nil then
						local model = Engine.GetModel(listRoot, tostring(i))
						if model == nil then
							model = Engine.CreateModel(listRoot, tostring(i))
						end
						writeItemModel(model, items[i])
						if type(list) == "table" then
							list[i] = { model = model, properties = items[i].properties, models = items[i].models }
						end
					elseif type(list) == "table" then
						list[i] = items[i]
					end
				end
				if type(list) == "table" then
					list.count = #items
				end
				return true
			end)
			if ok then return result end
			return true
		end
		}
		return ds
	end

	cpChallengeInfoDatasource = makeChallengeInfoDatasource(false)
	CP_ChallengeInfoDatasource = cpChallengeInfoDatasource
	DataSources.MissionRecordVaultChallengeInfo = cpChallengeInfoDatasource
	DataSources.CPMedalChallengeInfo = makeChallengeInfoDatasource(true)

	-- The campaign after-action report's accolade tab rebinds the same widget to the
	-- "AARAccolades" datasource, so serve the challenge CSV rows there too.
	DataSources.AARAccolades = DataSources.MissionRecordVaultChallengeInfo

	DataSources.__cp_challenge_accolades_override = true
	debugLog("challenge accolades datasource override installed")
	return true
end

CP_InstallChallengeAccoladesDatasource = installChallengeAccoladesDatasource
CP_ChallengeInfoDatasource = cpChallengeInfoDatasource
pcall(installChallengeAccoladesDatasource)

local function installAccoladeIconOverride()
	pcall(require, "ui.uieditor.widgets.MissionRecordVault.MissionRecordVault_AccoladesAccuracy")
	if CoD == nil or type(CoD.MissionRecordVault_AccoladesAccuracy) ~= "table" then
		return false
	end
	local oldNew = CoD.MissionRecordVault_AccoladesAccuracy.new
	if type(oldNew) ~= "function" or CoD.MissionRecordVault_AccoladesAccuracy.__cp_icon_override == true then
		return false
	end
	CoD.MissionRecordVault_AccoladesAccuracy.new = function(menu, controller)
		local selfObj = oldNew(menu, controller)
		pcall(function()
			if selfObj == nil then return end
			local function resolveModelValue(modelOrEvent)
				if modelOrEvent == nil then return nil end
				local okV, val = pcall(Engine.GetModelValue, modelOrEvent)
				if okV and val ~= nil and val ~= "" then
					return val
				end
				return nil
			end
			local function applyImage(modelOrEvent)
				local val = resolveModelValue(modelOrEvent)
				if (val == nil or val == "") and type(selfObj.getModel) == "function" then
					local okM, m = pcall(selfObj.getModel, selfObj)
					if okM and m ~= nil then
						local imgModel = Engine.GetModel(m, "challengeImage")
						if imgModel ~= nil then
							val = Engine.GetModelValue(imgModel)
						end
					end
				end
				if val ~= nil and val ~= "" and selfObj.image ~= nil and type(selfObj.image.setImage) == "function" then
					pcall(selfObj.image.setImage, selfObj.image, RegisterImage(val))
				end
			end
			if type(selfObj.linkToElementModel) == "function" then
				selfObj:linkToElementModel(selfObj, "challengeImage", true, function(model)
					applyImage(model)
				end)
			end
			if type(selfObj.subscribeToModel) == "function" and type(selfObj.getModel) == "function" then
				local okM2, m2 = pcall(selfObj.getModel, selfObj)
				if okM2 and m2 ~= nil then
					local imgModel = Engine.GetModel(m2, "challengeImage")
					if imgModel ~= nil then
						pcall(selfObj.subscribeToModel, selfObj, imgModel, function(model)
							applyImage(model)
						end)
					end
				end
			end
			local oldSetModel = selfObj.setModel
			if type(oldSetModel) == "function" then
				selfObj.setModel = function(element, model, ctrl)
					local r = oldSetModel(element, model, ctrl)
					pcall(function()
						if model ~= nil then
							local imgModel = Engine.GetModel(model, "challengeImage")
							if imgModel ~= nil then
								applyImage(imgModel)
							end
						end
					end)
					return r
				end
			end
			pcall(applyImage, nil)
		end)
		return selfObj
	end
	CoD.MissionRecordVault_AccoladesAccuracy.__cp_icon_override = true
	debugLog("challenge accolade icon override installed")
	return true
end

pcall(installAccoladeIconOverride)

local function installYourBestOverride()
	pcall(require, "ui.uieditor.widgets.MissionRecordVault.MissionRecordVault_YourBest")
	if CoD == nil or type(CoD.MissionRecordVault_YourBest) ~= "table" then
		return false
	end
	local oldNew = CoD.MissionRecordVault_YourBest.new
	if type(oldNew) ~= "function" or CoD.MissionRecordVault_YourBest.__cp_progress_override == true then
		return false
	end
	CoD.MissionRecordVault_YourBest.new = function(menu, controller)
		local selfObj = oldNew(menu, controller)
		pcall(function()
			if selfObj == nil then return end
			if selfObj.title ~= nil and type(selfObj.title.setText) == "function" then
				selfObj.title:setText("PROGRESS")
			end
			if selfObj.value ~= nil then
				if type(selfObj.value.setAlpha) == "function" then selfObj.value:setAlpha(1) end
				local oldSetAlpha = selfObj.value.setAlpha
				if type(oldSetAlpha) == "function" and selfObj.value.__cp_alpha_patched ~= true then
					selfObj.value.__cp_alpha_patched = true
					selfObj.value.setAlpha = function(elem, alpha, ...)
						if selfObj.__cp_showProgress == true then
							return oldSetAlpha(elem, 1, ...)
						end
						return oldSetAlpha(elem, alpha, ...)
					end
				end
				local oldSetText = selfObj.value.setText
				if type(oldSetText) == "function" and selfObj.value.__cp_text_patched ~= true then
					selfObj.value.__cp_text_patched = true
					selfObj.value.setText = function(elem, text, ...)
						if selfObj.__cp_showProgress == true and selfObj.__cp_progressText ~= nil then
							return oldSetText(elem, selfObj.__cp_progressText, ...)
						end
						return oldSetText(elem, text, ...)
					end
				end
			end
			selfObj.__cp_showProgress = true
			local function applyPercent(model)
				local pct = nil
				local m = model
				if m == nil and type(selfObj.getModel) == "function" then
					local okM, gm = pcall(selfObj.getModel, selfObj)
					if okM then m = gm end
				end
				if m ~= nil then
					local pModel = Engine.GetModel(m, "progressPercent")
					if pModel ~= nil then pct = Engine.GetModelValue(pModel) end
					if pct == nil or pct == "" then
						local cModel = Engine.GetModel(m, "currentValue")
						local hModel = Engine.GetModel(m, "highestValue")
						local cur = tonumber(cModel and Engine.GetModelValue(cModel) or 0) or 0
						local maxv = tonumber(hModel and Engine.GetModelValue(hModel) or 0) or 0
						local p = 0
						if maxv > 0 then
							p = math.floor((cur / maxv) * 100 + 0.5)
						end
						if p < 0 then p = 0 end
						if p > 100 then p = 100 end
						pct = tostring(p) .. "%"
					end
				end
				if pct ~= nil and selfObj.value ~= nil and type(selfObj.value.setText) == "function" then
					selfObj.__cp_progressText = tostring(pct)
					pcall(selfObj.value.setText, selfObj.value, selfObj.__cp_progressText)
					if type(selfObj.value.setAlpha) == "function" then
						pcall(selfObj.value.setAlpha, selfObj.value, 1)
					end
				end
			end
			if type(selfObj.linkToElementModel) == "function" then
				selfObj:linkToElementModel(selfObj, "progressPercent", true, function(_)
					applyPercent(nil)
				end)
				selfObj:linkToElementModel(selfObj, "currentValue", true, function(_)
					applyPercent(nil)
				end)
				selfObj:linkToElementModel(selfObj, "highestValue", true, function(_)
					applyPercent(nil)
				end)
			end
			local oldSetModel = selfObj.setModel
			if type(oldSetModel) == "function" then
				selfObj.setModel = function(element, model, ctrl)
					local r = oldSetModel(element, model, ctrl)
					pcall(applyPercent, model)
					return r
				end
			end
			pcall(applyPercent, nil)
		end)
		return selfObj
	end
	CoD.MissionRecordVault_YourBest.__cp_progress_override = true
	debugLog("challenge yourbest override installed")
	return true
end

pcall(installYourBestOverride)

local function installScoreWidgetOverride()
	pcall(require, "ui.uieditor.widgets.MissionRecordVault.MissionRecordVault_ScoreWidget")
	if CoD == nil or type(CoD.MissionRecordVault_ScoreWidget) ~= "table" then
		return false
	end
	local oldNew = CoD.MissionRecordVault_ScoreWidget.new
	if type(oldNew) ~= "function" or CoD.MissionRecordVault_ScoreWidget.__cp_progress_override == true then
		return false
	end
	CoD.MissionRecordVault_ScoreWidget.new = function(menu, controller)
		local selfObj = oldNew(menu, controller)
		pcall(function()
			if selfObj == nil then return end
			selfObj.__cp_showProgress = true
			selfObj.__cp_progressText = "0%"

			local function patchLabel(widget)
				if widget == nil or type(widget.setText) ~= "function" or widget.__cp_text_patched == true then
					return
				end
				widget.__cp_text_patched = true
				local oldSetText = widget.setText
				widget.setText = function(elem, text, ...)
					if selfObj.__cp_showProgress == true then
						return oldSetText(elem, "PROGRESS", ...)
					end
					return oldSetText(elem, text, ...)
				end
			end

			local function patchValue(widget)
				if widget == nil or widget.__cp_value_patched == true then
					return
				end
				widget.__cp_value_patched = true
				if type(widget.setText) == "function" then
					local oldSetText = widget.setText
					widget.setText = function(elem, text, ...)
						if selfObj.__cp_showProgress == true and selfObj.__cp_progressText ~= nil then
							return oldSetText(elem, selfObj.__cp_progressText, ...)
						end
						return oldSetText(elem, text, ...)
					end
				end
				if type(widget.setAlpha) == "function" then
					local oldSetAlpha = widget.setAlpha
					widget.setAlpha = function(elem, alpha, ...)
						if selfObj.__cp_showProgress == true then
							return oldSetAlpha(elem, 1, ...)
						end
						return oldSetAlpha(elem, alpha, ...)
					end
				end
			end

			patchLabel(selfObj.TextBox40)
			patchValue(selfObj.currentScore)
			patchValue(selfObj.highestScore)

			local function applyPercent(model)
				local m = model
				if m == nil and type(selfObj.getModel) == "function" then
					local okM, gm = pcall(selfObj.getModel, selfObj)
					if okM then m = gm end
				end
				local pct = nil
				if m ~= nil then
					local pModel = Engine.GetModel(m, "progressPercent")
					if pModel ~= nil then pct = Engine.GetModelValue(pModel) end
					if pct == nil or pct == "" then
						local cModel = Engine.GetModel(m, "currentValue")
						local hModel = Engine.GetModel(m, "highestValue")
						local cur = tonumber(cModel and Engine.GetModelValue(cModel) or 0) or 0
						local maxv = tonumber(hModel and Engine.GetModelValue(hModel) or 0) or 0
						local p = 0
						if maxv > 0 then
							p = math.floor((cur / maxv) * 100 + 0.5)
						end
						if p < 0 then p = 0 end
						if p > 100 then p = 100 end
						pct = tostring(p) .. "%"
					end
				end
				if pct ~= nil then
					selfObj.__cp_progressText = tostring(pct)
					if selfObj.TextBox40 ~= nil and type(selfObj.TextBox40.setText) == "function" then
						pcall(selfObj.TextBox40.setText, selfObj.TextBox40, "PROGRESS")
					end
					if selfObj.currentScore ~= nil and type(selfObj.currentScore.setText) == "function" then
						pcall(selfObj.currentScore.setText, selfObj.currentScore, selfObj.__cp_progressText)
						if type(selfObj.currentScore.setAlpha) == "function" then pcall(selfObj.currentScore.setAlpha, selfObj.currentScore, 1) end
					end
					if selfObj.highestScore ~= nil and type(selfObj.highestScore.setText) == "function" then
						pcall(selfObj.highestScore.setText, selfObj.highestScore, selfObj.__cp_progressText)
					end
				end
			end

			if type(selfObj.linkToElementModel) == "function" then
				selfObj:linkToElementModel(selfObj, "progressPercent", true, function(_) applyPercent(nil) end)
				selfObj:linkToElementModel(selfObj, "currentValue", true, function(_) applyPercent(nil) end)
				selfObj:linkToElementModel(selfObj, "highestValue", true, function(_) applyPercent(nil) end)
				selfObj:linkToElementModel(selfObj, "challengeProgressQuantity", true, function(_) applyPercent(nil) end)
			end
			local oldSetModel = selfObj.setModel
			if type(oldSetModel) == "function" then
				selfObj.setModel = function(element, model, ctrl)
					local r = oldSetModel(element, model, ctrl)
					pcall(applyPercent, model)
					return r
				end
			end
			pcall(applyPercent, nil)
		end)
		return selfObj
	end
	CoD.MissionRecordVault_ScoreWidget.__cp_progress_override = true
	debugLog("challenge score widget override installed")
	return true
end

pcall(installScoreWidgetOverride)

local function installChallengeSelectedInfoOverride()
	pcall(require, "ui.uieditor.widgets.MissionRecordVault.MissionRecordVault_ChallengeSelectedInfo")
	if CoD == nil or type(CoD.MissionRecordVault_ChallengeSelectedInfo) ~= "table" then
		return false
	end
	local oldNew = CoD.MissionRecordVault_ChallengeSelectedInfo.new
	if type(oldNew) ~= "function" or CoD.MissionRecordVault_ChallengeSelectedInfo.__cp_progress_override == true then
		return false
	end
	CoD.MissionRecordVault_ChallengeSelectedInfo.new = function(menu, controller)
		pcall(installYourBestOverride)
		pcall(installScoreWidgetOverride)
		local selfObj = oldNew(menu, controller)
		pcall(function()
			if selfObj == nil then return end
			local yb = selfObj.MissionRecordVaultYourBest
			if yb ~= nil then
				yb.__cp_showProgress = true
				yb.__cp_progressText = yb.__cp_progressText or "0%"
				if yb.title ~= nil and type(yb.title.setText) == "function" then
					yb.title:setText("PROGRESS")
				end
				if yb.value ~= nil and type(yb.value.setAlpha) == "function" then
					yb.value:setAlpha(1)
				end
				if yb.value ~= nil and type(yb.value.setAlpha) == "function" and yb.value.__cp_alpha_patched ~= true then
					yb.value.__cp_alpha_patched = true
					local oldSetAlpha = yb.value.setAlpha
					yb.value.setAlpha = function(elem, alpha, ...)
						if yb.__cp_showProgress == true then
							return oldSetAlpha(elem, 1, ...)
						end
						return oldSetAlpha(elem, alpha, ...)
					end
				end
			end
			local score = selfObj.MissionRecordVaultScoreWidget0
			if score ~= nil then
				score.__cp_showProgress = true
				score.__cp_progressText = score.__cp_progressText or "0%"
				if score.TextBox40 ~= nil and type(score.TextBox40.setText) == "function" then
					pcall(score.TextBox40.setText, score.TextBox40, "PROGRESS")
				end
				if score.currentScore ~= nil and type(score.currentScore.setAlpha) == "function" then
					pcall(score.currentScore.setAlpha, score.currentScore, 1)
				end
			end
		end)
		return selfObj
	end
	CoD.MissionRecordVault_ChallengeSelectedInfo.__cp_progress_override = true
	debugLog("challenge selected info override installed")
	return true
end

pcall(installChallengeSelectedInfoOverride)

local function installAccoladesMenuHook()
	if LUI == nil or LUI.createMenu == nil or LUI.__cp_accolades_menu_hooked == true then
		return false
	end
	local original = LUI.createMenu.CombatRecordAccolades
	if type(original) ~= "function" then
		return false
	end
	LUI.createMenu.CombatRecordAccolades = function(controller, ...)
		debugLog("accolades menu hook wrapper fired")
		pcall(installYourBestOverride)
		pcall(installScoreWidgetOverride)
		pcall(installChallengeAccoladesDatasource)
		local menu = original(controller, ...)
		local ok = pcall(function()
			if menu == nil or menu.AccoladeList == nil then
				return
			end
			pcall(installYourBestOverride)
			pcall(installScoreWidgetOverride)
			-- Accolades list should show non-medal challenges only.
			-- (Medals are the separate InspectMedalCase/MedalCaseList menu.)
			if type(DataSources) == "table" and DataSources.MissionRecordVaultChallengeInfo ~= nil then
				pcall(function()
					menu.AccoladeList:setDataSource("MissionRecordVaultChallengeInfo")
					menu.AccoladeList:updateDataSource()
				end)
			end
			menu.AccoladeList:registerEventHandler("list_item_gain_focus", function(element, event)
				pcall(MRV_SelectAccolade, menu, element, controller)
				return nil
			end)
			menu.AccoladeList:registerEventHandler("gain_focus", function(element, event)
				pcall(MRV_SelectAccolade, menu, element, controller)
				return nil
			end)
			-- Also update when datasource/model changes.
			local list = menu.AccoladeList
			if type(list.getFirstSelectableItem) == "function" then
				local okFirst, first = pcall(list.getFirstSelectableItem, list)
				if okFirst and first ~= nil then
					pcall(MRV_SelectAccolade, menu, first, controller)
				end
			end
		end)
		if not ok then
			debugLog("challenge accolades menu hook failed")
		end
		return menu
	end
	LUI.__cp_accolades_menu_hooked = true
	debugLog("challenge accolades menu hook installed")
	return true
end

pcall(installAccoladesMenuHook)
CP_InstallAccoladesMenuHook = installAccoladesMenuHook



function MRV_SelectAccolade(menu, element, controller)
	if menu == nil or element == nil then
		return
	end
	local elementModel = nil
	if type(element.getModel) == "function" then
		local okM, m = pcall(element.getModel, element, controller)
		if okM then elementModel = m end
	end

	local function readField(fieldName)
		if elementModel == nil then return nil end
		local src = Engine.GetModel(elementModel, fieldName)
		if src == nil then
			return nil
		end
		return Engine.GetModelValue(src)
	end

	local challengeId = readField("cpChallengeId")
	local item = nil
	if challengeId ~= nil then
		local idNum = tonumber(challengeId)
		if idNum ~= nil then
			item = cpAccoladeItemsById[math.floor(idNum + 0.5)]
		end
	end
	if item == nil and type(element) == "table" and type(element.cpChallengeId) == "number" then
		item = cpAccoladeItemsById[element.cpChallengeId]
	end

	local challengeName = readField("challengeName")
	local challengeDetails = readField("challengeDetails")
	local progress = readField("challengeProgressQuantity")
	local rewardName = readField("rewardName")
	local rewardImage = readField("rewardImage")
	local challengeImage = readField("challengeImage")
	local completed = readField("completed")
	local progressPercent = readField("progressPercent")
	local currentValue = readField("currentValue")
	local highestValue = readField("highestValue")

	if item ~= nil and type(item.models) == "table" then
		if challengeName == nil then challengeName = item.models.challengeName end
		if challengeDetails == nil then challengeDetails = item.models.challengeDetails end
		if progress == nil then progress = item.models.challengeProgressQuantity end
		if rewardName == nil then rewardName = item.models.rewardName end
		if rewardImage == nil then rewardImage = item.models.rewardImage end
		if challengeImage == nil then challengeImage = item.models.challengeImage end
		if completed == nil then completed = item.models.completed end
		if progressPercent == nil then progressPercent = item.models.progressPercent end
		if currentValue == nil then currentValue = item.models.currentValue end
		if highestValue == nil then highestValue = item.models.highestValue end
	end

	if (progressPercent == nil or progressPercent == "") then
		local cur = tonumber(currentValue) or 0
		local maxv = tonumber(highestValue) or 0
		local pct = 0
		if maxv > 0 then
			pct = math.floor((cur / maxv) * 100 + 0.5)
			if pct < 0 then pct = 0 end
			if pct > 100 then pct = 100 end
		end
		progressPercent = tostring(pct) .. "%"
	end

	-- Directly populate the selected-info widget (most reliable path).
	local info = menu.MissionRecordVaultChallengeSelectedInfo
	if info ~= nil then
		if info.TextBox1 ~= nil and type(info.TextBox1.setText) == "function" and challengeName ~= nil then
			local okT, text = pcall(LocalizeToUpperString, challengeName)
			if not okT then text = tostring(challengeName) end
			pcall(info.TextBox1.setText, info.TextBox1, text)
		end
		if info.TextBox2 ~= nil and type(info.TextBox2.setText) == "function" and challengeDetails ~= nil then
			pcall(info.TextBox2.setText, info.TextBox2, tostring(challengeDetails))
		end
		if info.TextBox0 ~= nil and type(info.TextBox0.setText) == "function" then
			local rewardText = rewardName
			if rewardText == nil and item ~= nil and item.models ~= nil then
				rewardText = item.models.rewardName
			end
			if rewardText ~= nil and rewardText ~= "" then
				pcall(info.TextBox0.setAlpha, info.TextBox0, 1)
				pcall(info.TextBox0.setText, info.TextBox0, tostring(rewardText))
			end
		end
		if info.Image0 ~= nil and type(info.Image0.setImage) == "function" then
			local img = rewardImage
			if (img == nil or img == "") and item ~= nil and item.models ~= nil then
				img = item.models.rewardImage
			end
			if img ~= nil and img ~= "" then
				pcall(info.Image0.setAlpha, info.Image0, 1)
				pcall(info.Image0.setImage, info.Image0, RegisterImage(img))
			end
		end
		if info.MissionRecordVaultScoreWidget0 ~= nil then
			local score = info.MissionRecordVaultScoreWidget0
			score.__cp_showProgress = true
			score.__cp_progressText = tostring(progressPercent or "0%")

			if score.TextBox40 ~= nil and type(score.TextBox40.setText) == "function" then
				if score.TextBox40.__cp_text_patched ~= true then
					score.TextBox40.__cp_text_patched = true
					local oldSetText = score.TextBox40.setText
					score.TextBox40.setText = function(elem, text, ...)
						if score.__cp_showProgress == true then
							return oldSetText(elem, "PROGRESS", ...)
						end
						return oldSetText(elem, text, ...)
					end
				end
				pcall(score.TextBox40.setText, score.TextBox40, "PROGRESS")
			end

			local function patchValueWidget(widget)
				if widget == nil then return end
				if type(widget.setText) == "function" and widget.__cp_text_patched ~= true then
					widget.__cp_text_patched = true
					local oldSetText = widget.setText
					widget.setText = function(elem, text, ...)
						if score.__cp_showProgress == true and score.__cp_progressText ~= nil then
							return oldSetText(elem, score.__cp_progressText, ...)
						end
						return oldSetText(elem, text, ...)
					end
				end
				if type(widget.setAlpha) == "function" and widget.__cp_alpha_patched ~= true then
					widget.__cp_alpha_patched = true
					local oldSetAlpha = widget.setAlpha
					widget.setAlpha = function(elem, alpha, ...)
						if score.__cp_showProgress == true then
							return oldSetAlpha(elem, 1, ...)
						end
						return oldSetAlpha(elem, alpha, ...)
					end
				end
			end

			patchValueWidget(score.currentScore)
			patchValueWidget(score.highestScore)

			if score.currentScore ~= nil and type(score.currentScore.setText) == "function" then
				pcall(score.currentScore.setText, score.currentScore, score.__cp_progressText)
			end
			if score.currentScore ~= nil and type(score.currentScore.setAlpha) == "function" then
				pcall(score.currentScore.setAlpha, score.currentScore, 1)
			end
			if score.highestScore ~= nil and type(score.highestScore.setText) == "function" then
				pcall(score.highestScore.setText, score.highestScore, score.__cp_progressText)
			end
			if score.highestScore ~= nil and type(score.highestScore.setAlpha) == "function" then
				pcall(score.highestScore.setAlpha, score.highestScore, 1)
			end
		end

		-- Replace "Your Best" with "Progress" and show percent.
		if info.MissionRecordVaultYourBest ~= nil then
			local yb = info.MissionRecordVaultYourBest
			yb.__cp_showProgress = true
			yb.__cp_progressText = tostring(progressPercent or "0%")

			if yb.title ~= nil then
				if type(yb.title.setText) == "function" and yb.title.__cp_text_patched ~= true then
					yb.title.__cp_text_patched = true
					local oldTitleSetText = yb.title.setText
					yb.title.setText = function(elem, text, ...)
						if yb.__cp_showProgress == true then
							return oldTitleSetText(elem, "PROGRESS", ...)
						end
						return oldTitleSetText(elem, text, ...)
					end
				end
				if type(yb.title.setText) == "function" then
					pcall(yb.title.setText, yb.title, "PROGRESS")
				end
			end

			if yb.value ~= nil then
				if type(yb.value.setAlpha) == "function" and yb.value.__cp_alpha_patched ~= true then
					yb.value.__cp_alpha_patched = true
					local oldSetAlpha = yb.value.setAlpha
					yb.value.setAlpha = function(elem, alpha, ...)
						if yb.__cp_showProgress == true then
							return oldSetAlpha(elem, 1, ...)
						end
						return oldSetAlpha(elem, alpha, ...)
					end
				end
				if type(yb.value.setText) == "function" and yb.value.__cp_text_patched ~= true then
					yb.value.__cp_text_patched = true
					local oldSetText = yb.value.setText
					yb.value.setText = function(elem, text, ...)
						if yb.__cp_showProgress == true and yb.__cp_progressText ~= nil then
							return oldSetText(elem, yb.__cp_progressText, ...)
						end
						return oldSetText(elem, text, ...)
					end
				end
				if type(yb.value.setText) == "function" then
					pcall(yb.value.setText, yb.value, yb.__cp_progressText)
				end
				if type(yb.value.setAlpha) == "function" then
					pcall(yb.value.setAlpha, yb.value, 1)
				end
			end
		end
		-- Direct icon fallback for selected info (accolade widget uses hardcoded image by default).
		local iconName = challengeImage
		if (iconName == nil or iconName == "") and item ~= nil and item.models ~= nil then
			iconName = item.models.challengeImage
		end
		if iconName ~= nil and iconName ~= "" then
			local accoladeWidget = info.MissionRecordVaultAccolade
			if accoladeWidget ~= nil and accoladeWidget.image ~= nil and type(accoladeWidget.image.setImage) == "function" then
				pcall(accoladeWidget.image.setImage, accoladeWidget.image, RegisterImage(iconName))
			end
		end
		if elementModel ~= nil and type(info.setModel) == "function" then
			pcall(info.setModel, info, elementModel, controller)
		end
		-- Re-apply after model swap/update.
		if iconName ~= nil and iconName ~= "" then
			local accoladeWidget = info.MissionRecordVaultAccolade
			if accoladeWidget ~= nil and accoladeWidget.image ~= nil and type(accoladeWidget.image.setImage) == "function" then
				pcall(accoladeWidget.image.setImage, accoladeWidget.image, RegisterImage(iconName))
			end
		end
	end

	if elementModel == nil then
		return
	end

	local menuModel = nil
	if type(menu.getModel) == "function" then
		local okMM, mm = pcall(menu.getModel, menu)
		if okMM then menuModel = mm end
	end
	if menuModel == nil and controller ~= nil and Engine ~= nil and type(Engine.GetModelForController) == "function" then
		local okR, root = pcall(Engine.GetModelForController, controller)
		if okR and root ~= nil and type(Engine.GetModel) == "function" then
			menuModel = Engine.GetModel(root, "CombatRecordAccolades")
		end
	end
	if menuModel == nil then
		return
	end
	local selectedAccolade = nil
	if type(Engine.GetModel) == "function" then
		selectedAccolade = Engine.GetModel(menuModel, "selectedAccolade")
	end
	if selectedAccolade == nil and type(Engine.CreateModel) == "function" then
		local okC, created = pcall(Engine.CreateModel, menuModel, "selectedAccolade")
		if okC then selectedAccolade = created end
	end
	if selectedAccolade == nil then
		return
	end

	local function copyField(fieldName)
		local src = Engine.GetModel(elementModel, fieldName)
		if src == nil then
			return
		end
		local value = Engine.GetModelValue(src)
		local dst = Engine.GetModel(selectedAccolade, fieldName)
		if dst == nil and type(Engine.CreateModel) == "function" then
			local okD, createdD = pcall(Engine.CreateModel, selectedAccolade, fieldName)
			if okD then dst = createdD end
		end
		if dst ~= nil and type(Engine.SetModelValue) == "function" then
			pcall(Engine.SetModelValue, dst, value)
		end
	end

	copyField("challengeName")
	copyField("challengeDetails")
	copyField("challengeDescription")
	copyField("challengeImage")
	copyField("centerText")
	copyField("challengeProgressQuantity")
	copyField("highestValue")
	copyField("rewardName")
	copyField("rewardImage")
	copyField("challengeWidget")
	copyField("completed")
	copyField("isCompleted")
	copyField("isLocked")
end

local function installChallengeRewardHook()
	local leveling = getLevelingModule()
	if type(leveling) ~= "table" then
		return false
	end
	if leveling.__cp_challenge_reward_hooked == true then
		return true
	end
	if type(leveling.addChallengeProgress) ~= "function" then
		return false
	end
	local original = leveling.addChallengeProgress
	leveling.addChallengeProgress = function(challengeId, amount)
		local previous = 0
		if type(leveling.getChallengeCount) == "function" then
			local okPrev, prevValue = pcall(leveling.getChallengeCount, challengeId)
			if okPrev and type(prevValue) == "number" then
				previous = prevValue
			end
		end
		local result = original(challengeId, amount)
		pcall(CP_GrantChallengeReward, challengeId, previous, result)
		pcall(CP_PublishChallengeCompletion)
		return result
	end
	leveling.__cp_challenge_reward_hooked = true
	debugLog("challenge reward hook installed")
	return true
end

pcall(installChallengeRewardHook)

-- ---------------------------------------------------------------------------
-- Frontend/lobby campaign rank override (pre-GSC menu flow).
-- The campaign pregame lobby reads player rank from DStats/models. This mod's
-- XP is stored in cp_test_leveling.txt (Lua/native), so we expose that XP and
-- map it to a CP rank using the cp_rank table (via Leveling.getInfo).
-- ---------------------------------------------------------------------------
local function getModCampaignRankSnapshot()
	local leveling = getLevelingModule()
	if type(leveling) ~= "table" then
		debugLog("frontend rank snapshot: Leveling module unavailable")
		return nil
	end

	-- Ensure native save path is set (frontend context may load modules in odd order).
	pcall(function()
		if CampaignRank ~= nil then
			if type(CampaignRank.SetSavePath) == "function" then
				CampaignRank.SetSavePath(SAVE_PATH)
			end
			if type(CampaignRank.Enable) == "function" then
				CampaignRank.Enable()
			end
		end
	end)

	local xp = 0
	local xpSource = "default"
	if type(leveling.loadXp) == "function" then
		local ok, value = pcall(leveling.loadXp)
		if ok and type(value) == "number" and value >= 0 then
			xp = value
			xpSource = "leveling.loadXp"
		else
			debugLog("frontend rank snapshot: leveling.loadXp failed ok=" .. tostring(ok) .. " value=" .. tostring(value))
		end
	end

	-- Direct native fallback.
	if xp <= 0 and CampaignRank ~= nil and type(CampaignRank.LoadXP) == "function" then
		local ok, value = pcall(CampaignRank.LoadXP)
		if ok and type(value) == "number" and value > xp then
			xp = math.floor(value + 0.5)
			xpSource = "CampaignRank.LoadXP"
		end
	end

	if type(leveling.getInfo) ~= "function" then
		debugLog("frontend rank snapshot: Leveling.getInfo unavailable")
		return nil
	end
	local okInfo, info = pcall(leveling.getInfo, xp)
	if not okInfo or type(info) ~= "table" then
		debugLog("frontend rank snapshot: getInfo failed for xp=" .. tostring(xp))
		return nil
	end

	local level = tonumber(info.level) or 1
	if level < 1 then level = 1 end
	local rank = math.floor(level - 1 + 0.5)
	if rank < 0 then rank = 0 end
	debugLog("frontend rank snapshot source=" .. xpSource .. " xp=" .. tostring(xp) .. " level=" .. tostring(level) .. " rank=" .. tostring(rank))
	return {
		xp = math.floor((tonumber(info.xp) or xp) + 0.5),
		level = math.floor(level + 0.5),
		rank = rank
	}
end

local modRankCache = { at = 0, snapshot = nil, logged = false }
local function getCachedModCampaignRankSnapshot()
	local now = 0
	if Engine ~= nil and type(Engine.milliseconds) == "function" then
		local ok, ms = pcall(Engine.milliseconds)
		if ok and tonumber(ms) ~= nil then
			now = tonumber(ms)
		end
	end
	if modRankCache.snapshot ~= nil and (now - (modRankCache.at or 0)) < 500 then
		return modRankCache.snapshot
	end
	local snapshot = getModCampaignRankSnapshot()
	if snapshot ~= nil then
		debugLog("frontend rank snapshot xp=" .. tostring(snapshot.xp) .. " rank=" .. tostring(snapshot.rank) .. " level=" .. tostring(snapshot.level))
		if not modRankCache.logged and Engine ~= nil and type(Engine.SetDvar) == "function" then
			pcall(Engine.SetDvar, "cp_test_frontend_rank_level", tostring(snapshot.level))
			pcall(Engine.SetDvar, "cp_test_frontend_rank_xp", tostring(snapshot.xp))
			modRankCache.logged = true
		end
	elseif not modRankCache.logged then
		debugLog("frontend rank snapshot nil")
		if Engine ~= nil and type(Engine.SetDvar) == "function" then
			pcall(Engine.SetDvar, "cp_test_frontend_rank_level", "nil")
		end
		modRankCache.logged = true
	end
	modRankCache.snapshot = snapshot
	modRankCache.at = now
	return snapshot
end

-- ---------------------------------------------------------------------------
-- Campaign after-action report (CPAAR)
--
-- The stock AAR reads native campaign stats (RANK / RANKXP) for its level and
-- XP panel, and the per-map accolade asset list for its accolade tab. Both are
-- redirected here at the model/datasource level so the screen reflects the mod
-- save file (cp_test_leveling.txt) and ui/leveling/challenges.csv instead.
-- ---------------------------------------------------------------------------

local function isCampaignAarContext(menu)
	if Engine ~= nil and type(Engine.IsCampaignGame) == "function" then
		local ok, value = pcall(Engine.IsCampaignGame)
		if ok and value == true then
			return true
		end
	end
	-- The frontend can report a non-campaign game while the CP AAR is on screen;
	-- the widget id is a reliable campaign marker in that case.
	if menu ~= nil and menu.id == "PerformanceTabWidgetCP" then
		return true
	end
	return false
end

local function getAarRankIcon(level)
	local levelNum = math.floor(tonumber(level) or 1)
	if levelNum < 1 then
		levelNum = 1
	end
	local rank = levelNum - 1
	local maxRank = tonumber(CoD and CoD.MAX_RANK) or 55
	if rank > maxRank - 1 then
		rank = maxRank - 1
	end
	local iconTable = CoD and CoD.rankIconTable
	local rankIdCol = (CoD and CoD.XPBar and CoD.XPBar.RankIdCol) or 0
	if type(iconTable) == "string" and iconTable ~= "" then
		-- Campaign has no prestige, so the icon lives in column 1.
		local ok, icon = pcall(Engine.TableLookup, 0, iconTable, rankIdCol, rank, 1)
		if ok and type(icon) == "string" and icon ~= "" then
			return icon
		end
	end
	local ok, icon = pcall(Engine.GetRankIcon, rank, 0, Enum.eModes.MODE_CAMPAIGN)
	if ok and type(icon) == "string" and icon ~= "" then
		return icon
	end
	ok, icon = pcall(Engine.GetRankIcon, rank, 1, Enum.eModes.MODE_CAMPAIGN)
	if ok and type(icon) == "string" then
		return icon
	end
	return ""
end

local function getAarModRank()
	local snapshot = getCachedModCampaignRankSnapshot()
	if snapshot == nil then
		return nil
	end
	local leveling = getLevelingModule()
	if type(leveling) ~= "table" or type(leveling.getInfo) ~= "function" then
		return nil
	end
	local ok, info = pcall(leveling.getInfo, snapshot.xp)
	if not ok or type(info) ~= "table" then
		return nil
	end
	local level = math.floor((tonumber(info.level) or tonumber(snapshot.level) or 1) + 0.5)
	if level < 1 then
		level = 1
	end
	local isMax = info.isMax == true
	local nextLevel = isMax and level or (level + 1)
	return {
		xp = math.floor((tonumber(info.xp) or tonumber(snapshot.xp) or 0) + 0.5),
		level = level,
		nextLevel = nextLevel,
		remaining = math.floor((tonumber(info.remaining) or 0) + 0.5),
		progress = tonumber(info.progress) or 0,
		isMax = isMax,
		currIcon = getAarRankIcon(level),
		nextIcon = getAarRankIcon(nextLevel)
	}
end

local function getAarStatsModel(controller)
	if controller == nil then
		controller = 0
	end
	local okRoot, root = pcall(Engine.GetModelForController, controller)
	if not okRoot or root == nil then
		return nil
	end
	local okModel, stats = pcall(Engine.CreateModel, root, "aarStats.performanceTabStats")
	if not okModel then
		return nil
	end
	return stats
end

local function getAarChildModel(parent, name)
	if parent == nil then
		return nil
	end
	local ok, model = pcall(Engine.CreateModel, parent, name)
	if not ok then
		return nil
	end
	return model
end

local function setAarChildValue(parent, name, value)
	local model = getAarChildModel(parent, name)
	if model == nil then
		return false
	end
	pcall(Engine.SetModelValue, model, value)
	return true
end

local function setAarSubTitle(element, text)
	if element == nil then
		return
	end
	local subTitle = element.SubTitle
	if subTitle ~= nil and type(subTitle.setText) == "function" then
		pcall(subTitle.setText, subTitle, text)
	end
end

-- XpBarContainer subscribes to aarStats.performanceTabStats.xpBarInfo, so the
-- model names must be created one level at a time (dotted names are literal in
-- this engine, they do not walk a hierarchy).
local function applyAarModRankModels(controller)
	local mod = getAarModRank()
	if mod == nil then
		return nil
	end
	local stats = getAarStatsModel(controller)
	if stats == nil then
		return nil
	end
	local levelText = tostring(mod.level)
	local nextLevelText = tostring(mod.nextLevel)
	local xpBarInfo = getAarChildModel(stats, "xpBarInfo")
	if xpBarInfo ~= nil then
		setAarChildValue(xpBarInfo, "currLevel", levelText)
		setAarChildValue(xpBarInfo, "currLevelIcon", mod.currIcon)
		setAarChildValue(xpBarInfo, "nextLevel", nextLevelText)
		setAarChildValue(xpBarInfo, "nextLevelIcon", mod.nextIcon)
	end
	-- SetupUIModels also writes the next level on performanceTabStats itself.
	setAarChildValue(stats, "nextLevel", nextLevelText)
	setAarChildValue(stats, "nextLevelIcon", mod.nextIcon)
	setAarChildValue(stats, "xpNeededToLevelUpStringRefValue", mod.remaining)
	-- Stock mirrors the XP-needed value to the default controller in the frontend.
	if controller ~= 0 and CoD ~= nil and CoD.isFrontend == true then
		local stats0 = getAarStatsModel(0)
		if stats0 ~= nil then
			setAarChildValue(stats0, "xpNeededToLevelUpStringRefValue", mod.remaining)
		end
	end
	return mod
end

local function applyAarModXpBar(menu, controller)
	local mod = applyAarModRankModels(controller)
	if mod == nil then
		if not applyAarModXpBar.failLogged then
			applyAarModXpBar.failLogged = true
			debugLog("campaign AAR mod rank unavailable")
		end
		return false
	end
	if menu == nil or menu.XpBarContainer == nil then
		return true
	end
	local container = menu.XpBarContainer
	-- Replace the stock localized labels with the real saved-file numbers;
	-- GetAARXpEarned/GetAARXPNextLevel ignore their arguments and just localize.
	setAarSubTitle(container.XPEarnedDisplay, "TOTAL XP: " .. tostring(mod.xp))
	setAarSubTitle(container.NextLevelDisplay, tostring(mod.remaining) .. " XP NEEDED")

	if mod.isMax then
		-- Same end state as the stock cap branch: hide everything next-level.
		local hide = {
			"RankIconAndNumberWidgetNextTop",
			"RankIconAndNumberWidgetNextBase",
			"NextLevelDisplay",
			"XpBar",
			"XpBarFrame",
			"MeterGlow",
			"XPEarnedDisplay"
		}
		for i = 1, #hide do
			local element = container[hide[i]]
			if element ~= nil then
				pcall(function()
					element:setAlpha(0)
				end)
			end
		end
		return true
	end

	local progress = tonumber(mod.progress) or 0
	if progress < 0 then progress = 0 end
	if progress > 1 then progress = 1 end
	local bar = container.XpBar
	if bar ~= nil and bar.XpBarCurrXPBg ~= nil and bar.XpBarEarnedXPBg ~= nil then
		pcall(function()
			if container.__cp_aar_bar_animated ~= true then
				-- First paint: fill from the start of the current level to the
				-- saved progress, the same wipe animation the stock AAR uses.
				container.__cp_aar_bar_animated = true
				bar.XpBarCurrXPBg:setShaderVector(0, 0, 0, 0, 0)
				bar.XpBarEarnedXPBg:setShaderVector(0, 0, 0, 0, 0)
				bar.XpBarEarnedXPBg:beginAnimation("animate_bar", (CoD.AARUtility and CoD.AARUtility.XPBarAnimTime) or 1000, true, true)
				bar.XpBarEarnedXPBg:setShaderVector(0, progress, 0, 0, 0)
			else
				-- Refresh ticks must not restart the wipe every second.
				bar.XpBarCurrXPBg:setShaderVector(0, progress, 0, 0, 0)
				bar.XpBarEarnedXPBg:setShaderVector(0, 0, 0, 0, 0)
			end
		end)
	end
	return true
end

local aarUtilityHooked = false
local aarCpHooked = false
local aarWidgetHooked = false
local aarMenuHooked = false
local aarInstallAttempts = 0
local CP_DISABLE_AAR_HOOKS = true

local function installAARRankHooks()
	if CP_DISABLE_AAR_HOOKS then
		return false
	end
	if aarUtilityHooked and aarCpHooked and aarWidgetHooked and aarMenuHooked then
		return true
	end
	if type(CoD) ~= "table" then
		return false
	end

	aarInstallAttempts = aarInstallAttempts + 1
	if aarInstallAttempts <= 6 then
		local hasUtil = type(CoD.AARUtility) == "table"
		local hasCp = type(CoD.AARUtilityCP) == "table"
		debugLog("campaign AAR install attempt " .. tostring(aarInstallAttempts)
			.. " util=" .. tostring(hasUtil)
			.. " doxp=" .. tostring(hasUtil and type(CoD.AARUtility.DoXPBarAnimation))
			.. " cp=" .. tostring(hasCp)
			.. " cpsetup=" .. tostring(hasCp and type(CoD.AARUtilityCP.SetupUIModels))
			.. " widget=" .. tostring(type(CoD.PerformanceTabWidgetCP) == "table")
			.. " menufn=" .. tostring(LUI ~= nil and type(LUI.createMenu) == "table" and type(LUI.createMenu.CPAAR)))
	end

	local aarUtility = CoD.AARUtility

	-- Stage 1: the shared AAR utility drives the level/icon models and the XP
	-- bar for both MP and CP, so hook it as soon as it exists.
	if not aarUtilityHooked and type(aarUtility) == "table" and type(aarUtility.DoXPBarAnimation) == "function" then
		local function wrapRankModelWriter(name)
			local original = aarUtility[name]
			if type(original) ~= "function" or original.__cp_aar_wrapped == true then
				return
			end
			local patched = function(controller, rank, ...)
				local okCall, err = pcall(original, controller, rank, ...)
				if isCampaignAarContext(nil) then
					pcall(applyAarModRankModels, controller)
				end
				if not okCall then
					error(err, 0)
				end
			end
			patched.__cp_aar_wrapped = true
			aarUtility[name] = patched
		end

		wrapRankModelWriter("SetCurrLevelModels")
		wrapRankModelWriter("SetNextLevelModels")

		local originalDoXPBar = aarUtility.DoXPBarAnimation
		if originalDoXPBar.__cp_aar_wrapped ~= true then
			local patched = function(menu, controller, ...)
				if isCampaignAarContext(menu) then
					local okApply, applied = pcall(applyAarModXpBar, menu, controller)
					if okApply and applied == true then
						return
					end
				end
				return originalDoXPBar(menu, controller, ...)
			end
			patched.__cp_aar_wrapped = true
			aarUtility.DoXPBarAnimation = patched
		end
		aarUtilityHooked = true
		debugLog("campaign AAR utility hooks installed")
	end

	-- Stage 2: the CP setup entry point loads with the CP AAR; retry later if it
	-- is not up yet.
	if not aarCpHooked and type(CoD.AARUtilityCP) == "table"
		and type(CoD.AARUtilityCP.SetupUIModels) == "function" then
		local originalSetup = CoD.AARUtilityCP.SetupUIModels
		if originalSetup.__cp_aar_wrapped ~= true then
			local patched = function(controller, ...)
				local okCall, err = pcall(originalSetup, controller, ...)
				-- This entry point is campaign-only, so always paint mod values.
				pcall(applyAarModRankModels, controller)
				if not okCall then
					error(err, 0)
				end
			end
			patched.__cp_aar_wrapped = true
			CoD.AARUtilityCP.SetupUIModels = patched
		end
		aarCpHooked = true
		debugLog("campaign AAR CP setup hook installed")
	end

	-- Belt and braces: if the widget is already loaded, make sure it is painted
	-- with the mod values even if a stock entry point ran first.
	if not aarWidgetHooked and type(CoD.PerformanceTabWidgetCP) == "table"
		and type(CoD.PerformanceTabWidgetCP.new) == "function"
		and CoD.PerformanceTabWidgetCP.__cp_aar_wrapped ~= true then
		local originalNew = CoD.PerformanceTabWidgetCP.new
		CoD.PerformanceTabWidgetCP.new = function(menu, controller, ...)
			local element = originalNew(menu, controller, ...)
			pcall(applyAarModXpBar, element, controller)
			return element
		end
		CoD.PerformanceTabWidgetCP.__cp_aar_wrapped = true
		aarWidgetHooked = true
	end

	if not aarMenuHooked and LUI ~= nil and type(LUI.createMenu) == "table"
		and type(LUI.createMenu.CPAAR) == "function"
		and LUI.__cp_aar_menu_wrapped ~= true then
		local originalCreate = LUI.createMenu.CPAAR
		LUI.createMenu.CPAAR = function(controller, ...)
			pcall(applyAarModRankModels, controller)
			local okCall, menu = pcall(originalCreate, controller, ...)
			if okCall and menu ~= nil then
				pcall(applyAarModXpBar, menu, controller)
				return menu
			end
			if not okCall then
				error(menu, 0)
			end
			return menu
		end
		LUI.__cp_aar_menu_wrapped = true
		aarMenuHooked = true
	end

	if aarUtilityHooked and aarCpHooked and aarWidgetHooked and aarMenuHooked then
		debugLog("campaign AAR rank/XP hook installed")
	end
	return aarUtilityHooked and aarCpHooked
end

CP_InstallAARRankHooks = installAARRankHooks
pcall(installAARRankHooks)

-- Deterministic entry point used by the mod's copy of
-- ui.uieditor.widgets.AAR.CP.PerformanceTab.PerformanceTabWidgetCP. The widget
-- calls this from its PreLoad/PostLoad, so the level/XP panel is painted even if
-- the stock hook install above never found CoD.AARUtility at module load.
local aarApplyCount = 0
CP_AAR_ApplyWidget = function(widget, controller)
	local ok, applied = pcall(applyAarModXpBar, widget, controller)
	if not ok then
		debugLog("campaign AAR widget apply error: " .. tostring(applied))
		return false
	end
	if applied ~= true then
		return false
	end
	aarApplyCount = aarApplyCount + 1
	if aarApplyCount <= 3 then
		local mod = getAarModRank()
		debugLog("campaign AAR widget apply level=" .. tostring(mod and mod.level)
			.. " xp=" .. tostring(mod and mod.xp)
			.. " remaining=" .. tostring(mod and mod.remaining)
			.. " progress=" .. tostring(mod and mod.progress)
			.. " isMax=" .. tostring(mod and mod.isMax)
			.. " container=" .. tostring(widget ~= nil and widget.XpBarContainer ~= nil))
	end
	return true
end

local function normalizeStatKey(value)
	if type(value) ~= "string" then
		return nil
	end
	return string.lower(value)
end

local function isCampaignRankStat(args)
	-- Common shapes:
	-- (controller, "PlayerStatsList", "RANK", "StatValue")
	-- (controller, "PlayerStatsList", "RANKXP", "StatValue")
	-- (controller, "PlayerStatsByGameTypeGroup", "cp", "RANK", "StatValue") (defensive)
	local n = #args
	local a1 = normalizeStatKey(args[1])
	local a2 = normalizeStatKey(args[2])
	local a3 = normalizeStatKey(args[3])
	local a4 = normalizeStatKey(args[4])
	local a5 = normalizeStatKey(args[5])

	-- With controller as arg1
	if a2 == "playerstatslist" and (a3 == "rank" or a3 == "rankxp" or a3 == "plevel") then
		return a3
	end
	if a2 == "playerstatsbygametypegroup" and a3 == "cp" and (a4 == "rank" or a4 == "rankxp" or a4 == "plevel") then
		return a4
	end
	if a2 == "rank" or a2 == "rankxp" then
		return a2
	end

	-- Without controller as arg1
	if a1 == "playerstatslist" and (a2 == "rank" or a2 == "rankxp" or a2 == "plevel") then
		return a2
	end
	if a1 == "playerstatsbygametypegroup" and a2 == "cp" and (a3 == "rank" or a3 == "rankxp" or a3 == "plevel") then
		return a3
	end
	if a1 == "rank" or a1 == "rankxp" then
		return a1
	end

	-- Scan any arg for RANK/RANKXP tokens (defensive catch-all for unknown signatures).
	local hasPlayerStatsList = false
	for i = 1, math.min(n, 8) do
		local v = normalizeStatKey(args[i])
		if v == "playerstatslist" or v == "playercareerstats" or v == "playerstatsbygametypegroup" then
			hasPlayerStatsList = true
		end
	end
	for i = 1, math.min(n, 8) do
		local v = normalizeStatKey(args[i])
		if v == "rankxp" then
			if hasPlayerStatsList or normalizeStatKey(args[i - 1]) == "cp" or normalizeStatKey(args[i - 1]) == "playerstatslist" then
				return "rankxp"
			end
		end
		if v == "rank" then
			local prev = normalizeStatKey(args[i - 1])
			local nxt = normalizeStatKey(args[i + 1])
			if hasPlayerStatsList or prev == "cp" or prev == "playerstatslist" or nxt == "statvalue" or prev == "playercareerstats" then
				return "rank"
			end
		end
		if v == "plevel" then
			local prev = normalizeStatKey(args[i - 1])
			if hasPlayerStatsList or prev == "cp" or prev == "playerstatslist" then
				return "plevel"
			end
		end
	end
	return nil
end

local function applyFrontendCampaignRankDStatOverride()
	if Engine == nil then
		return
	end
	local marker = getPatch("__cp_test_frontend_rank_dstat_patch")
	if marker ~= nil then
		return
	end

	local function install(name)
		local original = Engine[name]
		if type(original) ~= "function" then
			return nil
		end
		local patched = function(...)
			local args = { ... }
			local stat = nil
			if isFrontendRankContext() then
				stat = isCampaignRankStat(args)
			end
			if stat ~= nil then
				local snapshot = getCachedModCampaignRankSnapshot()
				if snapshot ~= nil then
					if stat == "rankxp" then
						debugLog("frontend rank override " .. name .. " stat=rankxp xp=" .. tostring(snapshot.xp))
						return snapshot.xp
					end
					if stat == "rank" then
						debugLog("frontend rank override " .. name .. " stat=rank rank=" .. tostring(snapshot.rank) .. " level=" .. tostring(snapshot.level))
						return snapshot.rank
					end
					if stat == "plevel" then
						debugLog("frontend rank override " .. name .. " stat=plevel -> 0")
						return 0
					end
				else
					debugLog("frontend rank override " .. name .. " matched stat=" .. tostring(stat) .. " but snapshot=nil")
				end
			elseif isFrontendRankContext() then
				-- Diagnostic: log rank-like DStat reads once-ish so we can identify the lobby's actual key.
				local hasRankWord = false
				for i = 1, math.min(#args, 8) do
					local v = normalizeStatKey(args[i])
					if v == "rank" or v == "rankxp" or v == "plevel" then
						hasRankWord = true
						break
					end
				end
				if hasRankWord then
					local parts = { name }
					for i = 1, math.min(#args, 6) do
						parts[#parts + 1] = tostring(args[i])
					end
					debugLog("frontend rank-miss " .. table.concat(parts, "|"))
				end
			end
			local ok, result = pcall(original, ...)
			if ok then
				return result
			end
			-- Fail open: preserve original behavior as best we can.
			return original(...)
		end
		Engine[name] = patched
		return patched
	end

	local function installRankForXp(name)
		local original = Engine[name]
		if type(original) ~= "function" then
			return nil
		end
		local patched = function(...)
			if isFrontendRankContext() then
				local snapshot = getCachedModCampaignRankSnapshot()
				if snapshot ~= nil then
					debugLog("frontend rank override " .. name .. " -> " .. tostring(snapshot.rank))
					return snapshot.rank
				end
			end
			return original(...)
		end
		Engine[name] = patched
		return patched
	end

	local function installRankDisplayLevel(name)
		local original = Engine[name]
		if type(original) ~= "function" then
			return nil
		end
		local patched = function(...)
			if isFrontendRankContext() then
				local snapshot = getCachedModCampaignRankSnapshot()
				if snapshot ~= nil then
					debugLog("frontend rank override " .. name .. " -> " .. tostring(snapshot.level))
					return snapshot.level
				end
			end
			return original(...)
		end
		Engine[name] = patched
		return patched
	end

	local installed = {
		GetDStat = install("GetDStat"),
		GetDStatInt = install("GetDStatInt"),
		GetDStatFloat = install("GetDStatFloat"),
		GetDStatBool = install("GetDStatBool"),
		GetRankForXP = installRankForXp("GetRankForXP"),
		GetRankForXp = installRankForXp("GetRankForXp"),
		GetRankDisplayLevel = installRankDisplayLevel("GetRankDisplayLevel")
	}
	setPatch("__cp_test_frontend_rank_dstat_patch", installed)
	debugLog("frontend campaign rank dstat override installed")
end

pcall(applyFrontendCampaignRankDStatOverride)

-- Collectibles live in the text save (own "collectibles" key); the pause
-- menu and collectibles UI read native dstats
-- (PlayerStatsByMap.<map>.collectibles.<index>) which GSC cannot write
-- reliably here. Answer those reads from the text-file masks instead,
-- mirroring the frontend rank override above.
local function collectibleMaskBit(mapName, index)
	local leveling = getLevelingModule()
	if leveling == nil or type(leveling.getCollectiblesMask) ~= "function" then
		return false
	end
	local ok, mask = pcall(leveling.getCollectiblesMask, mapName)
	if not ok or type(mask) ~= "number" then
		return false
	end
	local pow2 = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512 }
	local bit = pow2[(tonumber(index) or 0) + 1]
	if bit == nil then
		return false
	end
	return mask >= bit and (math.floor(mask / bit) % 2) == 1
end

local function applyCollectiblesDStatOverride()
	local marker = getPatch("__cp_test_collectibles_dstat_patch")
	if marker ~= nil then
		return
	end
	local installed = {}

	if Engine ~= nil then
		for _, name in ipairs({ "GetDStat", "GetDStatInt", "GetDStatFloat", "GetDStatBool" }) do
			local original = Engine[name]
			if type(original) == "function" then
				local patched = function(...)
					local args = { ... }
					local mapName = nil
					local index = nil
					for i = 1, #args - 2 do
						if args[i] == "PlayerStatsByMap" and args[i + 2] == "collectibles" then
							mapName = args[i + 1]
							index = tonumber(args[i + 3])
							break
						end
					end
					if mapName ~= nil and index ~= nil and collectibleMaskBit(tostring(mapName), index) then
						if name == "GetDStatBool" then
							return true
						end
						return 1
					end
					return original(...)
				end
				Engine[name] = patched
				installed[name] = patched
			end
		end
	end

	if Engine ~= nil and type(Engine.ClientHasCollectible) == "function" then
		local originalClientHas = Engine.ClientHasCollectible
		local patchedClientHas = function(controller, mapName, index, ...)
			if collectibleMaskBit(tostring(mapName), tonumber(index)) then
				return true
			end
			return originalClientHas(controller, mapName, index, ...)
		end
		Engine.ClientHasCollectible = patchedClientHas
		installed.ClientHasCollectible = patchedClientHas
	end

	if CoD ~= nil and type(CoD.GetCombatRecordStatForPath) == "function" then
		local originalPath = CoD.GetCombatRecordStatForPath
		local patchedPath = function(controller, path, ...)
			if type(path) == "string" then
				local tokens = {}
				for token in string.gmatch(path, "[%w_]+") do
					tokens[#tokens + 1] = token
				end
				if #tokens == 4 and tokens[1] == "PlayerStatsByMap" and tokens[3] == "collectibles" then
					local index = tonumber(tokens[4])
					if index ~= nil and collectibleMaskBit(tokens[2], index) then
						return 1
					end
				end
			end
			return originalPath(controller, path, ...)
		end
		CoD.GetCombatRecordStatForPath = patchedPath
		installed.GetCombatRecordStatForPath = patchedPath
	end

	setPatch("__cp_test_collectibles_dstat_patch", installed)
	debugLog("collectibles dstat override installed")
end

pcall(applyCollectiblesDStatOverride)

-- Same idea for map completion: answer PlayerStatsByMap.<map>.hasBeenCompleted
-- and .highestStats.HIGHEST_DIFFICULTY reads from the text save.
local function mapCompletionStat(path)
	for i = 1, #path - 2 do
		if path[i] == "PlayerStatsByMap" then
			local isCompleted = path[i + 2] == "hasBeenCompleted"
			local isDifficulty = path[i + 2] == "highestStats" and path[i + 3] == "HIGHEST_DIFFICULTY"
			if not isCompleted and not isDifficulty then return nil end
			local leveling = getLevelingModule()
			if leveling == nil or type(leveling.getCompletedDifficulty) ~= "function" then return nil end
			local ok, difficulty = pcall(leveling.getCompletedDifficulty, path[i + 1])
			if not ok then return nil end
			if isCompleted then return difficulty ~= nil and 1 or 0 end
			return difficulty or 0
		end
	end
	return nil
end

local function applyMapCompletionDStatOverride()
	if getPatch("__cp_test_map_completion_dstat_patch") ~= nil then
		return
	end
	local installed = {}
	for _, name in ipairs({ "GetDStat", "GetDStatInt", "GetDStatFloat", "GetDStatBool" }) do
		local original = Engine ~= nil and Engine[name] or nil
		if type(original) == "function" then
			local patched = function(...)
				local value = mapCompletionStat({ ... })
				if value == nil then return original(...) end
				if name == "GetDStatBool" then return value ~= 0 end
				return value
			end
			Engine[name] = patched
			installed[name] = patched
		end
	end
	if CoD ~= nil and type(CoD.GetCombatRecordStatForPath) == "function" then
		local originalPath = CoD.GetCombatRecordStatForPath
		local patchedPath = function(controller, path, ...)
			if type(path) == "string" then
				local tokens = {}
				for token in string.gmatch(path, "[%w_]+") do
					tokens[#tokens + 1] = token
				end
				local value = mapCompletionStat(tokens)
				if value ~= nil then return value end
			end
			return originalPath(controller, path, ...)
		end
		CoD.GetCombatRecordStatForPath = patchedPath
		installed.GetCombatRecordStatForPath = patchedPath
	end
	setPatch("__cp_test_map_completion_dstat_patch", installed)
	debugLog("map completion dstat override installed")
end

pcall(applyMapCompletionDStatOverride)

-- TEMP diagnostic: log which medal/accolade/challenge datasources prepare.
local function installDatasourcePrepareTracer()
	if type(DataSources) ~= "table" then
		return false
	end
	for name, ds in pairs(DataSources) do
		if type(ds) == "table" and ds.__cp_prepare_traced ~= true and type(name) == "string"
			and (string.find(name, "Medal", 1, true) ~= nil or string.find(name, "Accolade", 1, true) ~= nil or string.find(name, "Challenge", 1, true) ~= nil) then
			ds.__cp_prepare_traced = true
			-- Log datasource shape once for MedalCaseList.
			if name == "MedalCaseList" and DataSources.__cp_medalcase_ds_logged ~= true then
				DataSources.__cp_medalcase_ds_logged = true
				local keys = {}
				for k, v in pairs(ds) do
					keys[#keys + 1] = tostring(k) .. ":" .. type(v)
				end
				debugLog("medalcase ds keys=" .. table.concat(keys, ","))
			end
			if type(ds.prepare) == "function" then
				local original = ds.prepare
				ds.prepare = function(...)
					debugLog("datasource prepare: " .. name)
					local result = original(...)
					if name == "MedalCaseList" and DataSources.__cp_medalcase_structure_logged ~= true then
						DataSources.__cp_medalcase_structure_logged = true
						local args = { ... }
						debugLog("medalcase prepare argc=" .. tostring(#args))
						for i = 1, math.min(#args, 4) do
							debugLog("medalcase arg" .. i .. " type=" .. type(args[i]))
						end
						local list = args[2]
						debugLog("medalcase list type=" .. type(list))
						if type(list) == "table" then
							local lkeys = {}
							for k, _ in pairs(list) do
								lkeys[#lkeys + 1] = tostring(k)
							end
							debugLog("medalcase list keys=" .. table.concat(lkeys, ",") .. " count=" .. tostring(list.count))
						end
						debugLog("medalcase prepare result type=" .. type(result))
					end
					return result
				end
			end
			if type(ds.getCount) == "function" then
				local originalCount = ds.getCount
				ds.getCount = function(...)
					local args = { ... }
					local c = originalCount(...)
					if name == "MedalCaseList" and DataSources.__cp_medalcase_count_logged ~= true then
						DataSources.__cp_medalcase_count_logged = true
						debugLog("medalcase getCount argc=" .. tostring(#args) .. " result=" .. tostring(c))
						for i = 1, math.min(#args, 4) do
							debugLog("medalcase getCount arg" .. i .. " type=" .. type(args[i]))
						end
						if type(ds.getItem) == "function" then
							local okItem, item = pcall(ds.getItem, args[1], args[2] or args[1], 1)
							debugLog("medalcase getItem ok=" .. tostring(okItem) .. " type=" .. type(item))
							if okItem and item ~= nil then
								local fields = { "name", "title", "description", "desc", "icon", "image", "largeIcon", "smallIcon", "backingLarge", "backing", "unlocked", "timesEarned", "count", "medalIndex", "medalName", "medalRef", "sortKey", "isLocked", "medal", "imageName", "xpBonus", "currentValue", "maxValue" }
								for _, field in ipairs(fields) do
									local okM, m = pcall(Engine.GetModel, item, field)
									if okM and m ~= nil then
										local okV, v = pcall(Engine.GetModelValue, m)
										if okV then
											debugLog("medalcase item1." .. field .. "=" .. tostring(v) .. " (" .. type(v) .. ")")
										end
									end
								end
								local okRoot, root = pcall(Engine.GetModelForController, args[1])
								if okRoot and root ~= nil then
									for _, path in ipairs({ "medalCaseList.1.name", "medalCaseList.1.largeIcon", "medalCaseList.1.description", "medalCaseList.1.timesEarned", "MedalCaseList.count" }) do
										local okM, m = pcall(Engine.GetModel, root, path)
										if okM and m ~= nil then
											local okV, v = pcall(Engine.GetModelValue, m)
											debugLog("medalcase root " .. path .. "=" .. tostring(v))
										end
									end
								end
							end
						end
					end
					debugLog("datasource getCount: " .. name)
					return c
				end
			end
		end
	end
	return true
end

CP_InstallDatasourcePrepareTracer = installDatasourcePrepareTracer

pcall(installDatasourcePrepareTracer)

-- ---------------------------------------------------------------------------
-- Campaign mission select: add usermaps whose zone/internal name starts with
-- "cp_" to the stock CPMapsList. The stock datasource only walks CoD.mapsTable,
-- which mod/usermaps are not guaranteed to populate, so the list never showed
-- them. This mirrors the usermap scan the zombies lobby already does.
-- ---------------------------------------------------------------------------
local cpUsermapExtraState = setmetatable({}, { __mode = "k" })
local cpUsermapPrepareSeen = setmetatable({}, { __mode = "k" })
local cpUsermapLogged = {}
-- mapId -> { name, description, image } for the cp_ usermaps we appended.
-- The in-game Mission Record Vault looks maps up in CoD.mapsTable, which does
-- not contain usermaps, so its select/click handlers need our own data.
local cpUsermapData = {}

local function cpUsermapDebug(message)
	debugLog("[cp usermap] " .. tostring(message))
end

local function cpUsermapDumpEntry(entry)
	local parts = {}
	local count = 0
	for key, value in pairs(entry) do
		if type(value) ~= "table" then
			parts[#parts + 1] = tostring(key) .. "=" .. tostring(value)
			count = count + 1
			if count >= 14 then break end
		end
	end
	cpUsermapDebug("entry fields: " .. table.concat(parts, " "))
end

local function cpUsermapInternalName(entry)
	if type(entry) ~= "table" then return nil end
	return entry.internalName or entry.internalname or entry.ugcName or entry.name or nil
end

local function cpUsermapStartsWith(value, prefix)
	if type(value) ~= "string" then return false end
	if type(LUI) == "table" and type(LUI.startswith) == "function" then
		return LUI.startswith(value, prefix)
	end
	return string.sub(value, 1, #prefix) == prefix
end

local function cpUsermapIsCampaign(entry)
	if type(entry) ~= "table" then return false end
	return cpUsermapStartsWith(entry.internalName, "cp_")
		or cpUsermapStartsWith(entry.internalname, "cp_")
		or cpUsermapStartsWith(entry.ugcName, "cp_")
end

local function cpUsermapEntries()
	if type(Engine) ~= "table" then return nil end
	if type(Engine.Mods_Lists_GetInfoEntries) ~= "function" then
		if cpUsermapLogged.__api ~= true then
			cpUsermapLogged.__api = true
			cpUsermapDebug("Engine.Mods_Lists_GetInfoEntries unavailable")
		end
		return nil
	end
	if type(LuaEnums) ~= "table" or LuaEnums.USERMAP_BASE_PATH == nil then
		if cpUsermapLogged.__base ~= true then
			cpUsermapLogged.__base = true
			cpUsermapDebug("LuaEnums.USERMAP_BASE_PATH unavailable")
		end
		return nil
	end
	local base = LuaEnums.USERMAP_BASE_PATH
	if cpUsermapLogged.__refresh ~= true then
		cpUsermapLogged.__refresh = true
		-- The lobby normally refreshes this index on startup, but make sure the
		-- usermap list is populated before we read it.
		if type(Engine.Mods_Lists_UpdateUsermaps) == "function" then
			pcall(Engine.Mods_Lists_UpdateUsermaps)
		end
	end
	local ok, count = pcall(Engine.Mods_Lists_GetInfoEntriesCount, base)
	if not ok or type(count) ~= "number" then
		if cpUsermapLogged.__count ~= true then
			cpUsermapLogged.__count = true
			cpUsermapDebug("GetInfoEntriesCount failed: " .. tostring(count))
		end
		return nil
	end
	local okList, entries = pcall(Engine.Mods_Lists_GetInfoEntries, base, 0, count)
	if not okList or type(entries) ~= "table" then
		if cpUsermapLogged.__list ~= true then
			cpUsermapLogged.__list = true
			cpUsermapDebug("GetInfoEntries failed: " .. tostring(entries))
		end
		return nil
	end
	if cpUsermapLogged.__scan ~= true then
		cpUsermapLogged.__scan = true
		cpUsermapDebug("scan count=" .. tostring(count) .. " len=" .. tostring(#entries))
	end
	return entries, count
end

local function cpCreateModelsFromTable(model, values)
	if model == nil or type(values) ~= "table" then return end
	for key, value in pairs(values) do
		if type(value) == "table" then
			local okChild, child = pcall(Engine.CreateModel, model, key)
			if okChild and child ~= nil then
				cpCreateModelsFromTable(child, value)
			end
		else
			local okSet, child = pcall(Engine.CreateModel, model, key)
			if okSet and child ~= nil then
				pcall(Engine.SetModelValue, child, value)
			end
		end
	end
end

local function cpStockTemplate(list)
	local first = list[1]
	if first == nil or first.model == nil then return nil end
	local function read(field)
		local okModel, model = pcall(Engine.GetModel, first.model, field)
		if not okModel or model == nil then return nil end
		local okValue, value = pcall(Engine.GetModelValue, model)
		if okValue then return value end
		return nil
	end
	return { image = read("Image") }
end

local function cpUsermapItem(entry, index, template)
	local internalName = cpUsermapInternalName(entry)
	if internalName == nil or internalName == "" then return nil end
	local mapId = entry.ugcName or entry.internalName or entry.internalname or internalName
	local displayName = entry.name or internalName
	if type(displayName) ~= "string" or displayName == "" then
		displayName = internalName
	end
	-- A usermap has no preview image of its own; reuse a stock one, since an
	-- unregistered image name breaks the MRV briefing panel's image callback.
	local image = template and template.image or nil
	local description = entry.description or ""
	cpUsermapData[tostring(mapId)] = {
		name = tostring(displayName),
		description = tostring(description),
		image = image
	}
	local difficultyIcon = ""
	local difficultyText = ""
	if type(CoD) == "table" then
		if type(CoD.DIFFICULTY_ICON) == "table" and CoD.DIFFICULTY_ICON[0] ~= nil then
			difficultyIcon = CoD.DIFFICULTY_ICON[0]
		end
		if type(CoD.DIFFICULTY) == "table" and CoD.DIFFICULTY[0] ~= nil then
			difficultyText = CoD.DIFFICULTY[0]
		end
	end
	return {
		models = {
			displayText = string.sub(tostring(displayName), 1, 32),
			Image = image,
			name = internalName,
			mapName = tostring(displayName),
			rootMapName = internalName,
			mapLocation = "",
			mapDescription = tostring(description),
			mapNameCaps = string.upper(tostring(displayName)),
			previewImage = image,
			bestTime = 0,
			stat = "--",
			bestScore = 0,
			completedDifficultyAlpha = 0,
			completedDifficulty = difficultyIcon,
			completedDifficultyText = difficultyText,
			classified = false,
			collectiblesFound = 0,
			collectiblesTotal = 0,
			accoladesTotal = 0,
			accoladesFound = 0,
			completedOutOfOrder = false,
			completed = false,
			isCurrentMap = false,
			unique_id = 100000 + index
		},
		properties = {
			mapId = mapId,
			classified = false
		}
	}
end

local function cpSetModelValue(parent, field, value)
	local okModel, model = pcall(Engine.CreateModel, parent, field)
	if okModel and model ~= nil then
		pcall(Engine.SetModelValue, model, value)
	end
end

-- The in-game Mission Record Vault (pause menu / safehouse mission board) is
-- the other CPMapsList consumer. MRV_SelectReplayMission / MRV_ClickReplayMission
-- require the map to exist in CoD.mapsTable (usermaps do not) plus
-- PlayerStatsByMap data, so a usermap entry is ignored. Those actions may also
-- not be loaded yet when this module runs, and LUI button/handler tables are
-- rebuilt when the menu is created, so patch the list instance itself: keep the
-- stock focus handler for real missions and handle cp_ usermaps ourselves.

local function cpMRVSetSelectedMission(menuObj, data)
	local okModel, selected = pcall(function()
		return Engine.GetModel(menuObj:getModel(), "selectedMission")
	end)
	if not okModel or selected == nil then return end
	cpSetModelValue(selected, "mapName", data.name)
	cpSetModelValue(selected, "mapNameCaps", data.name)
	if data.image ~= nil then
		cpSetModelValue(selected, "previewImage", data.image)
	end
	cpSetModelValue(selected, "mapLocation", "")
	cpSetModelValue(selected, "mapDescription", data.description or "")
	cpSetModelValue(selected, "collectiblesFound", 0)
	cpSetModelValue(selected, "collectiblesTotal", 0)
	cpSetModelValue(selected, "completionDifficulty", 0)
	cpSetModelValue(selected, "highestScore", 0)
end

local function cpMRVClickUsermap(mapId, controller)
	local nextMap = Engine.GetModel(Engine.GetGlobalModel(), "nextMap")
	if nextMap == nil then return false end
	Engine.SetModelValue(nextMap, mapId)
	if type(SendMenuResponseExpression) == "function" then
		pcall(SendMenuResponseExpression, controller, "MissionRecordVaultMenu", mapId)
	end
	pcall(Engine.LockInput, controller, false)
	if type(SendMenuResponse) == "function" then
		pcall(SendMenuResponse, nil, "MissionRecordVaultMenu", "closed", controller)
	end
	cpUsermapDebug("MRV click usermap mapId=" .. tostring(mapId))
	return true
end

local function cpMRVMapIdForElement(element)
	if element == nil then return nil end
	local mapId = element.mapId
	if mapId == nil then
		-- Button callbacks may be handed the list instead of the focused item.
		local ok, active = pcall(function() return element.activeWidget end)
		if ok and active ~= nil then
			mapId = active.mapId
		end
	end
	return mapId
end

local function cpApplyMRVListHooks(list)
	if list == nil then return end
	local okFlag, already = pcall(function() return list.__cp_mrv_list_hooks == true end)
	if okFlag and already then return end
	local handlers = nil
	pcall(function() handlers = list.m_eventHandlers end)
	if type(handlers) ~= "table" then
		cpUsermapDebug("MRV list hooks skipped: m_eventHandlers unavailable")
		return
	end
	pcall(function() list.__cp_mrv_list_hooks = true end)

	local focusKey = "list_item_gain_focus"
	local originalFocus = handlers[focusKey]
	handlers[focusKey] = function(element, event)
		local result = nil
		if type(originalFocus) == "function" then
			local ok, res = pcall(originalFocus, element, event)
			if ok then result = res end
		end
		local mapId = cpMRVMapIdForElement(element)
		local data = mapId and cpUsermapData[tostring(mapId)]
		if data ~= nil then
			if cpUsermapLogged.__mrvfocus ~= true then
				cpUsermapLogged.__mrvfocus = true
				cpUsermapDebug("MRV focus usermap mapId=" .. tostring(mapId))
			end
			local menuObj = nil
			pcall(function() menuObj = list.menu end)
			if menuObj ~= nil then
				cpMRVSetSelectedMission(menuObj, data)
			end
			pcall(Engine.SetDvar, "cp_test_custom_map", tostring(mapId))
		else
			pcall(Engine.SetDvar, "cp_test_custom_map", "")
		end
		return result
	end

	local funcs = nil
	pcall(function() funcs = list.buttonFunctions end)
	if type(funcs) ~= "table" then
		cpUsermapDebug("MRV button hook skipped: buttonFunctions unavailable")
		return
	end
	-- AddButtonCallbackFunction stores the callback under the button enum and,
	-- when a key shortcut is passed, under the shortcut string too.
	local wrapped = false
	local function makeClickWrapper(originalClick)
		return function(element, menuObj, controller, buttonEvent)
			local mapId = cpMRVMapIdForElement(element)
			if mapId ~= nil and cpUsermapData[tostring(mapId)] ~= nil then
				return cpMRVClickUsermap(mapId, controller)
			end
			if type(originalClick) == "function" then
				return originalClick(element, menuObj, controller, buttonEvent)
			end
			return false
		end
	end
	local function wrapKey(key)
		local originalClick = funcs[key]
		if type(originalClick) == "function" then
			funcs[key] = makeClickWrapper(originalClick)
			wrapped = true
		end
	end
	pcall(wrapKey, Enum.LUIButton.LUI_KEY_XBA_PSCROSS)
	pcall(wrapKey, "ENTER")
	if wrapped then
		cpUsermapDebug("MRV list hooks installed")
	else
		cpUsermapDebug("MRV button hook skipped: no ENTER callback")
	end
end

local function cpScheduleMRVListHooks(list)
	local okFlag, scheduled = pcall(function() return list.__cp_mrv_list_hooks_scheduled == true end)
	if okFlag and scheduled then return end
	pcall(function() list.__cp_mrv_list_hooks_scheduled = true end)
	local timer = LUI.UITimer.newElementTimer(0, true, function()
		cpApplyMRVListHooks(list)
	end)
	list:addElement(timer)
end

local function cpAddUsermapItems(controller, menu)
	if menu == nil then
		cpUsermapDebug("prepare skipped: menu is nil")
		return
	end
	-- LUI elements are engine userdata with __index/__newindex metamethods, so
	-- do not type-check the element itself; only the list it exposes.
	local okList, list = pcall(function() return menu.CPMapsList end)
	if not okList or type(list) ~= "table" then
		cpUsermapDebug("prepare skipped: menu.CPMapsList missing (menuType="
			.. type(menu) .. " listType=" .. type(list) .. ")")
		return
	end

	local helperModel = nil
	if type(ListHelper_GetListHelperModel) == "function" then
		local ok, model = pcall(ListHelper_GetListHelperModel, menu, true)
		if ok then helperModel = model end
	end
	if helperModel == nil then
		local okRoot, root = pcall(Engine.GetModelForController, controller)
		if not okRoot or root == nil then
			cpUsermapDebug("prepare skipped: no controller model")
			return
		end
		local okCreate, created = pcall(Engine.CreateModel, root, "CPMapsList")
		if okCreate then helperModel = created end
	end
	if helperModel == nil then
		cpUsermapDebug("prepare skipped: no CPMapsList helper model")
		return
	end

	local stockCount = #list
	local previous = cpUsermapExtraState[menu]
	if previous ~= nil and (previous.extraCount or 0) > 0 then
		-- Stock prepare only frees models 1..its own item count. The models we
		-- appended last time sit past that, so free them explicitly first.
		local first = (previous.stockCount or 0) + 1
		local last = (previous.stockCount or 0) + (previous.extraCount or 0)
		for i = first, last do
			local old = Engine.GetModel(helperModel, i)
			if old ~= nil then
				pcall(Engine.UnsubscribeAndFreeModel, old)
			end
		end
	end

	local seen = {}
	for i = 1, #list do
		local item = list[i]
		local properties = item and item.properties
		if properties ~= nil and properties.mapId ~= nil then
			seen[tostring(properties.mapId)] = true
		end
	end

	local template = cpStockTemplate(list)
	local entries, entryCount = cpUsermapEntries()
	if type(entries) ~= "table" then
		cpUsermapExtraState[menu] = { stockCount = stockCount, extraCount = 0 }
		return
	end

	local nextIndex = stockCount
	local added = 0
	local matched = 0
	-- The in-game Mission Record Vault list widget is different from the
	-- frontend mission select widget. Usermaps are always appended at the bottom
	-- of the list; on the MRV list that means scrolling down to reach them, and
	-- its stock focus/select handlers need our usermap-aware hooks.
	local isMRVList = false
	if type(CoD) == "table" and CoD.StartMenu_list1buttonGameOptions ~= nil then
		local okWidget, widgetType = pcall(function() return menu.widgetType end)
		isMRVList = okWidget and widgetType == CoD.StartMenu_list1buttonGameOptions
	end
	if isMRVList then
		cpUsermapDebug("list uses MRV widget; usermaps appended at bottom")
	end
	-- Engine.Mods_Lists_GetInfoEntries is 0-indexed (the stock zombies list
	-- iterates 0..#entries), so do not use ipairs here. Cover both the reported
	-- count and the table length in case the count includes a hole.
	local lastEntry = #entries
	if type(entryCount) == "number" and entryCount > lastEntry then
		lastEntry = entryCount
	end
	for i = 0, lastEntry do
		local entry = entries[i]
		if type(entry) == "table" then
			local internalName = cpUsermapInternalName(entry)
			if internalName ~= nil then
				if cpUsermapLogged[internalName] ~= true then
					cpUsermapLogged[internalName] = true
					cpUsermapDebug("entry internal=" .. tostring(internalName)
						.. " name=" .. tostring(entry.name)
						.. " ugc=" .. tostring(entry.ugcName))
					cpUsermapDumpEntry(entry)
				end
				if cpUsermapIsCampaign(entry) then
					matched = matched + 1
					local item = cpUsermapItem(entry, i, template)
					if item ~= nil then
						local mapId = tostring(item.properties.mapId)
						if seen[mapId] ~= true then
							seen[mapId] = true
							nextIndex = nextIndex + 1
							local existing = Engine.GetModel(helperModel, nextIndex)
							if existing ~= nil then
								pcall(Engine.UnsubscribeAndFreeModel, existing)
							end
							local okModel, itemModel = pcall(Engine.CreateModel, helperModel, nextIndex)
							if okModel and itemModel ~= nil then
								cpCreateModelsFromTable(itemModel, item.models)
								local entryItem = {
									model = itemModel,
									properties = item.properties
								}
								table.insert(list, entryItem)
								added = added + 1
								cpUsermapDebug("added mapId=" .. mapId
									.. " display=" .. tostring(item.models.displayText)
									.. " index=" .. tostring(nextIndex)
									.. " position=bottom")
							else
								cpUsermapDebug("CreateModel failed at index " .. tostring(nextIndex))
							end
						else
							cpUsermapDebug("duplicate skipped mapId=" .. mapId)
						end
					end
				end
			end
		end
	end
	cpUsermapExtraState[menu] = { stockCount = stockCount, extraCount = added }
	if isMRVList and added > 0 then
		local okSchedule, scheduleErr = pcall(cpScheduleMRVListHooks, menu)
		if not okSchedule then
			cpUsermapDebug("MRV hook scheduling failed: " .. tostring(scheduleErr))
		end
	end
	if added > 0 then
		cpUsermapDebug("appended " .. tostring(added) .. "/" .. tostring(matched)
			.. " cp_ usermap(s), stock=" .. tostring(stockCount))
	elseif cpUsermapLogged.__none ~= true then
		cpUsermapLogged.__none = true
		cpUsermapDebug("no cp_ usermaps appended (stock=" .. tostring(stockCount)
			.. " matched=" .. tostring(matched) .. ")")
	end
end

-- Map completion comes from the text save ("maps" key); see
-- Leveling.loadCompletedMaps.
local function completedMapDifficulty(mapName)
	local leveling = getLevelingModule()
	if leveling == nil or type(leveling.getCompletedDifficulty) ~= "function" then
		return nil
	end
	local ok, difficulty = pcall(leveling.getCompletedDifficulty, mapName)
	return ok and difficulty or nil
end

-- Mirror the text save into the stock stats that the campaign UI reads directly:
--   allMapsUnlocked  -> keeps every mission selectable
--   hasBeenCompleted -> per-map completion
--   HIGHEST_DIFFICULTY -> per-map completion difficulty
CP_SyncCampaignLevelStats = function(controller)
	if type(Engine) ~= "table" or type(Engine.GetPlayerStats) ~= "function" then
		return
	end
	local mode = (Enum ~= nil and Enum.eModes ~= nil) and Enum.eModes.MODE_CAMPAIGN or nil
	local okStats, stats = pcall(Engine.GetPlayerStats, controller, CoD.STATS_LOCATION_NORMAL, mode)
	if not okStats or stats == nil then return end

	local function setStat(getNode, value)
		pcall(function()
			local node = getNode()
			if node:get() ~= value then node:set(value) end
		end)
	end

	setStat(function() return stats.allMapsUnlocked end, 1)
	if type(CoD.mapsTable) ~= "table" then return end
	for mapId, map in pairs(CoD.mapsTable) do
		local root = type(map) == "table" and map.rootMapName or mapId
		if cpUsermapStartsWith(root, "cp_mi_") then
			local difficulty = completedMapDifficulty(root)
			setStat(function() return stats.PlayerStatsByMap[root].hasBeenCompleted end, difficulty ~= nil and 1 or 0)
			setStat(function() return stats.PlayerStatsByMap[root].highestStats.HIGHEST_DIFFICULTY end, difficulty or 0)
		end
	end
end

-- Overwrite the completion fields of every mission row with the text save.
-- Every mission stays selectable; the first unfinished one is the current one.
local nextCampaignMission -- assigned further down

CP_SyncMissionSelectList = function(menu)
	if menu == nil or type(Engine) ~= "table" then return end
	local okList, list = pcall(function() return menu.CPMapsList end)
	if not okList or type(list) ~= "table" then return end

	local function readField(model, field)
		local ok, value = pcall(function()
			return Engine.GetModelValue(Engine.GetModel(model, field))
		end)
		return ok and value or nil
	end

	local nextMission = nextCampaignMission()
	local currentFound = false
	for i = 1, #list do
		local item = list[i]
		if type(item) == "table" and item.model ~= nil then
			local mapId = type(item.properties) == "table" and item.properties.mapId or nil
			local stockMap = mapId ~= nil and type(CoD.mapsTable) == "table" and CoD.mapsTable[mapId] or nil
			local root = type(stockMap) == "table" and stockMap.rootMapName
				or readField(item.model, "rootMapName") or mapId
			local difficulty = completedMapDifficulty(root)
			local isCurrent = stockMap ~= nil and difficulty == nil and not currentFound
			if isCurrent then currentFound = true end

			cpSetModelValue(item.model, "classified", false)
			cpSetModelValue(item.model, "completed", difficulty ~= nil)
			cpSetModelValue(item.model, "completedOutOfOrder", false)
			cpSetModelValue(item.model, "isCurrentMap", isCurrent)
			cpSetModelValue(item.model, "completedDifficultyAlpha", difficulty ~= nil and 1 or 0)
			if difficulty ~= nil then
				local icon = type(CoD.DIFFICULTY_ICON) == "table" and CoD.DIFFICULTY_ICON[difficulty] or nil
				local text = type(CoD.DIFFICULTY) == "table" and CoD.DIFFICULTY[difficulty] or nil
				if icon ~= nil then cpSetModelValue(item.model, "completedDifficulty", icon) end
				if text ~= nil then cpSetModelValue(item.model, "completedDifficultyText", text) end
			end
			if type(item.properties) == "table" then
				item.properties.classified = false
				-- Highlight the next mission when the list opens.
				item.properties.selectIndex = mapId == nextMission
			end
		end
	end
end

function CP_InstallCPUsermapMissionSelect()
	if type(DataSources) ~= "table" then
		cpUsermapDebug("patch deferred: DataSources unavailable")
		return false
	end
	local ds = DataSources.CPMapsList
	if type(ds) ~= "table" or type(ds.prepare) ~= "function" then
		cpUsermapDebug("patch deferred: DataSources.CPMapsList unavailable")
		return false
	end
	if ds.__cp_usermap_patch == true then return true end
	local originalPrepare = ds.prepare
	ds.prepare = function(controller, menu, filter)
		if menu ~= nil and cpUsermapPrepareSeen[menu] ~= true then
			cpUsermapPrepareSeen[menu] = true
			cpUsermapDebug("CPMapsList.prepare invoked (menuType=" .. type(menu) .. ")")
		end
		-- Pick up completions saved since the last build, then update the stats
		-- before stock prepare reads them.
		local leveling = getLevelingModule()
		if leveling ~= nil and type(leveling.loadCompletedMaps) == "function" then
			pcall(leveling.loadCompletedMaps, true)
		end
		pcall(CP_SyncCampaignLevelStats, controller)
		local ok, err = pcall(originalPrepare, controller, menu, filter)
		if not ok then
			cpUsermapDebug("stock CPMapsList prepare failed: " .. tostring(err))
			return
		end
		local okAdd, addErr = pcall(cpAddUsermapItems, controller, menu)
		if not okAdd then
			cpUsermapDebug("append failed: " .. tostring(addErr))
		end
		pcall(CP_SyncMissionSelectList, menu)
	end
	ds.__cp_usermap_patch = true
	cpUsermapDebug("CPMissionSelect usermap patch installed")
	return true
end

pcall(CP_InstallCPUsermapMissionSelect)

-- ---------------------------------------------------------------------------
-- Campaign lobby "Go to Safehouse" button. Stock shows it when
-- HighestMapReachedGreaterThan(controller, 1), i.e. once the first mission is
-- done, but that stat is not saved with mods loaded. Any completed map in the
-- text save counts instead.
-- ---------------------------------------------------------------------------
-- Stock campaign order, used only when the map table gives no missions.
-- Built in a function to keep these names out of this file's top-level constants.
-- The mod tools allow a limited number there; past it the linker crashes silently.
local FALLBACK_MISSION_ORDER = (function()
	return {
		"cp_mi_eth_prologue",
		"cp_mi_zurich_newworld",
		"cp_mi_sing_blackstation",
		"cp_mi_sing_biodomes",
		"cp_mi_sing_sgen",
		"cp_mi_sing_vengeance",
		"cp_mi_cairo_ramses",
		"cp_mi_cairo_infection",
		"cp_mi_cairo_aquifer",
		"cp_mi_cairo_lotus",
		"cp_mi_zurich_coalescence",
	}
end)()

-- Missions in story order from the map table asset (CoD.mapsTable), filtered and
-- sorted like the stock mission select, so a mod's own map table is followed.
local missionOrder = nil
local function getMissionOrder()
	if missionOrder ~= nil then
		return missionOrder
	end
	local maps = type(CoD.mapsTable) == "table" and CoD.mapsTable or {}
	local order = {}
	for mapId, map in pairs(maps) do
		if type(map) == "table" and type(map.unique_id) == "number" and
			map.session_mode == Enum.eModes.MODE_CAMPAIGN and
			map.campaign_mode == Enum.CampaignMode.CAMPAIGNMODE_DEFAULT and
			map.dlc_pack ~= -1 and map.isSubLevel == false and not map.isSafeHouse and
			mapId ~= "cp_doa_bo3" and mapId ~= "cp_codfu" then
			table.insert(order, mapId)
		end
	end
	if #order == 0 then
		debugLog("mission order: nothing in the map table, using the stock order")
		return FALLBACK_MISSION_ORDER
	end
	table.sort(order, function(a, b) return maps[a].unique_id < maps[b].unique_id end)
	debugLog("mission order from map table: " .. table.concat(order, ", "))
	missionOrder = order
	return order
end

local function missionCompleted(mapId)
	local map = type(CoD.mapsTable) == "table" and CoD.mapsTable[mapId] or nil
	local root = type(map) == "table" and map.rootMapName or nil
	return completedMapDifficulty(mapId) ~= nil or
		(root ~= nil and root ~= "" and completedMapDifficulty(root) ~= nil)
end

local function anyMapCompleted()
	local leveling = getLevelingModule()
	if leveling == nil or type(leveling.loadCompletedMaps) ~= "function" then
		return false
	end
	local ok, maps = pcall(leveling.loadCompletedMaps, false)
	return ok and type(maps) == "table" and next(maps) ~= nil
end

-- The mission after the furthest completed one, read fresh from the text save.
nextCampaignMission = function()
	local leveling = getLevelingModule()
	if leveling ~= nil and type(leveling.loadCompletedMaps) == "function" then
		pcall(leveling.loadCompletedMaps, true)
	end
	local order = getMissionOrder()
	local nextIndex = 1
	for i = 1, #order do
		if missionCompleted(order[i]) then
			nextIndex = i + 1
		end
	end
	return order[math.min(nextIndex, #order)]
end

local safehouseGate = nil
local safehouseAction = nil

-- Safe to call repeatedly: the stock files may load after this one.
CP_InstallSafehouseButton = function()
	-- The campaign menu shows the Prologue outfit until a mission is done, see
	-- show_prologue_body() in _character_customization.csc.
	if type(Engine.SetDvar) == "function" then
		pcall(Engine.SetDvar, "cp_test_show_prologue_body", anyMapCompleted() and "0" or "1")
	end

	if type(HighestMapReachedGreaterThan) == "function" and HighestMapReachedGreaterThan ~= safehouseGate then
		local original = HighestMapReachedGreaterThan
		safehouseGate = function(controller, mapIndex, ...)
			if (tonumber(mapIndex) or 0) <= 1 and anyMapCompleted() then
				return true
			end
			return original(controller, mapIndex, ...)
		end
		HighestMapReachedGreaterThan = safehouseGate
		debugLog("safehouse button gate installed")
	end

	local button = type(CoD.LobbyButtons) == "table" and CoD.LobbyButtons.CP_GOTO_SAFEHOUSE or nil
	if type(button) == "table" and type(button.action) == "function" and button.action ~= safehouseAction then
		local original = button.action
		safehouseAction = function(...)
			-- Stock opens the safehouse of the saved game's map. With no saved game,
			-- or one on a custom map, there is no safehouse to look up, so act as if
			-- the next mission was queued.
			local target = Engine.GetSavedMapQueuedMap()
			if target == nil or target == "" then
				target = Engine.GetSavedMap()
			end
			if target ~= nil and CoD.mapsTable[target] ~= nil then
				return original(...)
			end
			local mission = nextCampaignMission()
			debugLog("safehouse: no stock saved map (" .. tostring(target) .. "), using " .. mission)
			local getQueuedMap = Engine.GetSavedMapQueuedMap
			Engine.GetSavedMapQueuedMap = function() return mission end
			local ok, err = pcall(original, ...)
			Engine.GetSavedMapQueuedMap = getQueuedMap
			if not ok then error(err, 0) end
		end
		button.action = safehouseAction
		debugLog("safehouse button action installed")
	end
end

pcall(CP_InstallSafehouseButton)

-- ---------------------------------------------------------------------------
-- Campaign menu "Start Game" and "Resume Story". With a mod loaded, stock crashes with "exceeded
-- limit of 1024 scriptbundle" when this is pressed first: it sets the map and
-- launches at once. Picking a mission works, because that moves to the mission
-- lobby before launching. Take that same route here, and start the latest
-- mission instead of always the first.
-- Resume Story follows the stock campaign save, which does not move on when a
-- mission is finished with mods loaded. If that mission is already completed in
-- the text save, start the latest one; otherwise resume the checkpoint.
-- ---------------------------------------------------------------------------
local START_POLL_MS = 250
local START_SETTLE_POLLS = 4
local START_MAX_POLLS = 60

local function launchFromMissionLobby(menu, controller, mission)
	-- Mission select blocks checkpoint saves (replays); a normal start does not.
	Engine.SetDvar("cp_queued_level", "")
	Engine.SetDvar("ui_useloadingmovie", "1")
	Engine.SetDvar("skipto", "")
	Engine.SetDvar("sv_saveGameSkipto", "")
	Engine.SetDvar("ui_blocksaves", "0")
	debugLog("start game: launching " .. mission)
	CoD.LobbyBase.LaunchGame(menu, controller, Enum.LobbyType.LOBBY_TYPE_GAME)
end

local function startLatestMission(menu, element, controller)
	if menu.cpStartPending then
		return
	end
	if CheckNavRestrictions(menu, element, controller, menu) then
		return
	end

	local lan = Engine.GetLobbyNetworkMode() == Enum.LobbyNetworkMode.LOBBY_NETWORKMODE_LAN
	local targets = LobbyData.UITargets
	local target = lan and targets.UI_CPLOBBYLANCUSTOMGAME or targets.UI_CPLOBBYONLINECUSTOMGAME
	local mission = nextCampaignMission()
	local root = Engine.GetGlobalModel()

	debugLog("start game: selecting " .. mission .. ", moving to " .. tostring(target.name))
	Dvar.lobby_maxLocalPlayers:set(2)
	Engine.SetModelValue(Engine.CreateModel(root, "cpLobby"), lan and "lan" or "custom")
	SetMap(controller, mission, false)
	NavigateToLobby(menu, target.name, false, controller)

	menu.cpStartPending = true
	local polls, settled = 0, 0
	local function poll()
		polls = polls + 1
		local nav = Engine.GetModelValue(Engine.CreateModel(Engine.GetGlobalModel(), "lobbyRoot.lobbyNav"))
		settled = nav == target.id and settled + 1 or 0
		if settled >= START_SETTLE_POLLS then
			menu.cpStartPending = nil
			launchFromMissionLobby(menu, controller, mission)
		elseif polls >= START_MAX_POLLS then
			menu.cpStartPending = nil
			debugLog("start game: mission lobby did not open, not launching (nav " .. tostring(nav) .. ")")
		else
			menu:addElement(LUI.UITimer.newElementTimer(START_POLL_MS, true, poll))
		end
	end
	menu:addElement(LUI.UITimer.newElementTimer(START_POLL_MS, true, poll))
end

-- The stock saved map (or the one queued from a safehouse), and whether there is
-- nothing left to resume on it.
local function savedMission()
	local saved = Engine.GetSavedMapQueuedMap()
	if saved == nil or saved == "" then
		saved = Engine.GetSavedMap()
	end
	local stockMap = saved ~= nil and CoD.mapsTable[saved] or nil
	local mission = type(stockMap) == "table" and stockMap.rootMapName or saved
	local finished = saved == nil or saved == "" or completedMapDifficulty(mission) ~= nil
	return saved, finished
end

local function resumeStory(original, menu, element, controller, ...)
	local latest = nextCampaignMission()
	local saved, finished = savedMission()
	debugLog("resume story: saved " .. tostring(saved) .. " finished=" ..
		tostring(finished) .. " latest=" .. latest)
	if finished then
		return startLatestMission(menu, element, controller)
	end
	return original(menu, element, controller, ...)
end

local startActions = {}

-- Safe to call repeatedly: the stock files may load after this one.
CP_InstallStartGameButton = function()
	if type(CoD.LobbyButtons) ~= "table" then
		return
	end
	for _, name in ipairs({ "CP_START_GAME", "CP_LAN_START_GAME", "CP_RESUME_GAME", "CP_RESUME_GAME_LAN" }) do
		local button = CoD.LobbyButtons[name]
		if type(button) == "table" and type(button.action) == "function" and button.action ~= startActions[name] then
			local original = button.action
			startActions[name] = function(menu, element, controller, ...)
				-- Stock shows a warning for more than two local players.
				if Engine.IsCampaignModeZombies() or
					Engine.GetLobbyLocalClientCount(Enum.LobbyType.LOBBY_TYPE_PRIVATE) > 2 then
					return original(menu, element, controller, ...)
				end
				if string.find(name, "RESUME", 1, true) then
					return resumeStory(original, menu, element, controller, ...)
				end
				return startLatestMission(menu, element, controller)
			end
			button.action = startActions[name]
			debugLog("start game button installed: " .. name)
		end
	end
end

pcall(CP_InstallStartGameButton)

-- ---------------------------------------------------------------------------
-- Preselect the next mission when the campaign menu opens. Stock selects its own
-- saved map on every entry, just before it closes the lobby spinner, so wait for
-- the spinner. Done once per entry, so it never fights a later selection.
-- ---------------------------------------------------------------------------
CP_WatchCampaignLobby = function(menu)
	local PRESELECT_DELAY_MS = 100
	local navModel = Engine.CreateModel(Engine.GetGlobalModel(), "lobbyRoot.lobbyNav")
	local spinnerModel = Engine.CreateModel(Engine.GetGlobalModel(), "lobbyRoot.spinnerActive")
	local pending, scheduled = false, false

	local function preselectNextMission()
		if Engine.IsCampaignModeZombies() or not IsLobbyHost() then
			return
		end
		local mission = nextCampaignMission()
		if Engine.IsCPInProgress() then
			-- Resume Story continues an unfinished mission, so leave that one selected.
			local saved, finished = savedMission()
			if not finished then
				debugLog("preselect: keeping unfinished " .. tostring(saved))
				return
			end
		end
		-- Same calls stock makes on entry. SetMap would also save it to the profile.
		Engine.GameLobbySetMap(mission)
		Engine.SetModelValue(Engine.CreateModel(Engine.GetGlobalModel(), "lobbyRoot.selectedMapId"), mission)
		debugLog("preselect: " .. mission)
	end

	local function inCampaignMenu()
		local nav = Engine.GetModelValue(navModel)
		local targets = LobbyData.UITargets
		return nav ~= nil and (nav == targets.UI_CPLOBBYONLINE.id or nav == targets.UI_CPLOBBYLANGAME.id)
	end

	local function check()
		scheduled = false
		local spinner = Engine.GetModelValue(spinnerModel)
		local busy = spinner ~= nil and spinner ~= false and spinner ~= 0
		if not pending or busy or menu.cpStartPending or not inCampaignMenu() then
			return
		end
		pending = false
		local ok, err = pcall(preselectNextMission)
		if not ok then
			debugLog("preselect failed: " .. tostring(err))
		end
	end

	local function schedule()
		if pending and not scheduled then
			scheduled = true
			menu:addElement(LUI.UITimer.newElementTimer(PRESELECT_DELAY_MS, true, check))
		end
	end

	menu:subscribeToModel(navModel, function()
		pending = inCampaignMenu()
		schedule()
	end)
	menu:subscribeToModel(spinnerModel, schedule)
end

-- Exposed so the leveling module can grant tokens without re-requiring this file.
CPCustomMenus = CustomMenus

return CustomMenus
