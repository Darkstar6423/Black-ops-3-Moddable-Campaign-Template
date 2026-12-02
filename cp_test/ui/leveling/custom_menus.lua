require("ui.util.T7Overcharged")

local DEFAULT_SAVE_PATH = [[.\players\mods\cp_test\cp_test_leveling.txt]]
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
		debug = true,
		modname = "cp_test",
		filespath = [[.\mods\cp_test\]],
		workshopid = "45131545",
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
local consumePendingKits
local cachedKits = nil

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
	if cachedKits ~= nil then
		return cachedKits
	end
	if CampaignRank == nil or type(CampaignRank.LoadKits) ~= "function" then
		return 0
	end
	local ok, saved = pcall(CampaignRank.LoadKits)
	if not ok then
		return 0
	end
	return setSavedKits(saved)
end

function CustomMenus.spendSavedKit(controller)
	consumePendingKits()
	local kits = CustomMenus.getSavedKits()
	if kits <= 0 or CampaignRank == nil or type(CampaignRank.SaveKits) ~= "function" then
		return false
	end
	local remaining = kits - 1
	local ok = pcall(CampaignRank.SaveKits, remaining)
	if not ok then
		return false
	end
	setSavedKits(remaining)
	CustomMenus.setControllerKitModels(controller or 0)
	debugLog("kits spent=1 remaining=" .. remaining)
	return true
end

consumePendingKits = function()
	local ok, pending = pcall(Engine.DvarInt, nil, "cp_test_leveling_kits_add")
	if not ok then
		return
	end
	local amount = toNonNegativeInteger(pending, 0)
	if amount <= 0 then
		return
	end
	local total = CustomMenus.getSavedKits() + amount
	if CampaignRank == nil or type(CampaignRank.SaveKits) ~= "function" then
		return
	end
	local okSave = pcall(CampaignRank.SaveKits, total)
	if okSave then
		setSavedKits(total)
		pcall(Engine.SetDvar, "cp_test_leveling_kits_add", "0")
	end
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
	CustomMenus.setControllerKitModels(0)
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

local function getSavedLevel()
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
			local unlockLevel = info ~= nil and info.level or nil
			local savedLevel = getSavedLevel()
			debugLog("saved unlock check index=" .. tostring(itemIndex) .. " saved=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel) .. " slot=" .. tostring(info ~= nil and info.slot) .. " ref=" .. tostring(info ~= nil and info.ref))
			if isWeaponUnlock(info) and unlockLevel ~= nil and savedLevel ~= nil and savedLevel >= unlockLevel then
				debugLog("saved unlock item=" .. tostring(itemIndex) .. " level=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel))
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
		local unlockLevel = info ~= nil and info.level or nil
		debugLog("native lock check item=" .. tostring(item) .. " index=" .. tostring(itemIndex) .. " saved=" .. tostring(savedLevel) .. " need=" .. tostring(unlockLevel) .. " slot=" .. tostring(info ~= nil and info.slot) .. " ref=" .. tostring(info ~= nil and info.ref))
		if isWeaponUnlock(info) and unlockLevel ~= nil and savedLevel ~= nil and savedLevel >= unlockLevel then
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

local function applyActionLogging()
	if type(TryPurchaseCybercoreAbility) == "function" then
		local original = TryPurchaseCybercoreAbility
		TryPurchaseCybercoreAbility = function(element, item, controller, ...)
			local okValues, prereq, base, upgrade = pcall(function()
				if element == nil or type(element.getModel) ~= "function" then
					return nil, nil, nil
				end
				local model = element:getModel()
				if model == nil then
					return nil, nil, nil
				end
				local function value(name)
					local child = Engine.GetModel(model, name)
					if child == nil then
						return nil
					end
					return Engine.GetModelValue(child)
				end
				return value("prereqItemIndex"), value("baseItemIndex"), value("upgradeItemIndex")
			end)
			if okValues then
				debugLog("cybercore purchase action prereq=" .. tostring(prereq) .. " base=" .. tostring(base) .. " upgrade=" .. tostring(upgrade))
				local function state(index)
					if index == nil then
						return "nil"
					end
					return tostring(index) .. "/saved=" .. tostring(savedItemPurchased(index))
				end
				debugLog("cybercore purchase states prereq=" .. state(prereq) .. " base=" .. state(base) .. " upgrade=" .. state(upgrade))
			else
				debugLog("cybercore purchase action")
			end
			return original(element, item, controller, ...)
		end
	end
	if type(PurchaseItem) == "function" then
		local original = PurchaseItem
		PurchaseItem = function(...)
			debugLog("purchase action")
			return original(...)
		end
	end
end

local function applySpendOverrides()
	applyPurchaseStateOverride()
	applySavedLevelUnlocks()
	applyNativeIsItemLockedOverride()
	applyWeaponLevelOverrides()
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
			consumePendingKits()
			local index = tonumber(itemIndex)
			debugLog("purchase call item=" .. tostring(itemIndex) .. " saved=" .. CustomMenus.getSavedKits() .. " args=" .. tostring(select("#", ...)))
			if index ~= nil and savedItemPurchased(index) then
				debugLog("purchase already saved item=" .. tostring(itemIndex))
				return true
			end
			if index ~= nil and CustomMenus.getSavedKits() > 0 then
				local savedBefore = CustomMenus.getSavedKits()
				if CustomMenus.spendSavedKit(controller) then
					if savePurchasedItem(index) then
						CustomMenus.setControllerKitModels(controller or 0)
						debugLog("purchase saved item=" .. tostring(itemIndex) .. " remaining=" .. CustomMenus.getSavedKits())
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
				consumePendingKits()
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
	applyFormatOverride()
	applySpendOverrides()
	consumePendingKits()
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

function CustomMenus.refreshAllControllers()
	if not ENABLE_PURCHASE_PATCHES then
		return
	end
	applySharedOverrides()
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

-- Exposed so the leveling module can grant tokens without re-requiring this file.
CPCustomMenus = CustomMenus

return CustomMenus
