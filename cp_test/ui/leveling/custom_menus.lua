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
		debug = true,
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

	local function readKillsFromFile(weaponItem)
		local idx = normalizeIndex(weaponItem)
		if idx == nil then return nil end
		local ok, content = pcall(function()
			if Engine ~= nil and type(Engine.ReadLocalFile) == "function" then
				return Engine.ReadLocalFile("cp_test_leveling.txt")
			end
			return nil
		end)
		if not ok or type(content) ~= "string" or content == "" then
			return nil
		end
		local list = string.match(content, "weaponkills=([^\r\n]*)")
		if type(list) ~= "string" or list == "" then
			return 0
		end
		for pair in string.gmatch(list, "([^,]+)") do
			local a,b = string.match(pair, "^(%d+):(%d+)$")
			if a ~= nil and b ~= nil and tonumber(a) == idx then
				return tonumber(b) or 0
			end
		end
		return 0
	end

	getKillsForItem = function(weaponItem)
		local item = normalizeIndex(weaponItem)
		if not isValidWeaponItem(item) then return nil, 0 end
		local kills = nil
		if leveling ~= nil and type(leveling.getWeaponKills) == "function" then
			local ok, value = pcall(leveling.getWeaponKills, item)
			if ok then kills = tonumber(value) end
		end
		if kills == nil then
			kills = readKillsFromFile(item)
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

	local function installNewMenuHook()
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
			if name == "GunsmithCamoSelect" or name == "WeaponCustomization" then
				installCamoRuntimeOverrides()
				debugLog("camo menu build " .. name)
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
			debugLog("camo menu open " .. tostring(name))
			return orig(controller)
		end
		LUI.createMenu[name] = patched
		setPatch(markerName, patched)
		debugLog("camo menu hook installed " .. tostring(name))
	end

	local function installAll()
		installCamoRuntimeOverrides()
		pcall(installNewMenuHook)
		pcall(installMenuHook, "GunsmithCamoSelect", "__cp_test_camo_kill_v2_menu_gunsmith")
		pcall(installMenuHook, "WeaponCustomization", "__cp_test_camo_kill_v2_menu_weaponcustomization")
	end

	installAll()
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
	pcall(ensureChallengeMedalsDatasource)
	pcall(installChallengeAccoladesDatasource)
	pcall(installAccoladesMenuHook)
CP_InstallAccoladesMenuHook = installAccoladesMenuHook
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
		local rowOk, idValue, countValue, material, name, description, xpValue, tokenValue = pcall(function()
			return Engine.TableGetColumnValueForRow(challengeCsvPath, row, 0),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 1),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 2),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 3),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 4),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 5),
				Engine.TableGetColumnValueForRow(challengeCsvPath, row, 6)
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

CP_ChallengeNotifyQueue = CP_ChallengeNotifyQueue or {}

function CP_PushChallengeNotification(challengeId, name, icon)
	local entry = {
		id = tonumber(challengeId) or 0,
		name = tostring(name or "Challenge Complete"),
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
	if xpReward > 0 then
		local currentXp = 0
		if type(leveling.loadXp) == "function" then
			local loaded = leveling.loadXp()
			if type(loaded) == "number" then currentXp = loaded end
		end
		local nextXp = currentXp + xpReward
		if type(leveling.saveXp) == "function" then
			pcall(leveling.saveXp, nextXp)
			if type(leveling.applyXp) == "function" then
				pcall(leveling.applyXp, nextXp)
			end
			debugLog("challenge reward xp id=" .. tostring(id) .. " +" .. tostring(xpReward) .. " total=" .. tostring(nextXp))
		end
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
					return desc .. "  [" .. suffix .. "]"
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
	if ds.__cp_challenge_override == true then return true end

	ds.prepare = function(controller, list, filter)
		local defs = loadChallengeDefs()
		local ids = {}
		for id, _ in pairs(defs) do
			ids[#ids + 1] = id
		end
		table.sort(ids)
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
local cpAccoladeItemsById = {}

local function installChallengeAccoladesDatasource()
	if type(DataSources) ~= "table" then return false end
	if DataSources.__cp_challenge_accolades_override == true then return true end

	local function buildList()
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
					details = details .. "  [" .. reward .. "]"
				else
					details = reward
				end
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

	DataSources.MissionRecordVaultChallengeInfo = {
		getCount = function(controller)
			local items = buildList()
			return #items
		end,
		getItem = function(controller, index, listOrFilter)
			local ok, result = pcall(function()
				local items = buildList()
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
				local items = buildList()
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

	DataSources.__cp_challenge_accolades_override = true
	debugLog("challenge accolades datasource override installed")
	return true
end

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
		pcall(installYourBestOverride)
		pcall(installScoreWidgetOverride)
		local menu = original(controller, ...)
		local ok = pcall(function()
			if menu == nil or menu.AccoladeList == nil then
				return
			end
			pcall(installYourBestOverride)
			pcall(installScoreWidgetOverride)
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
		return result
	end
	leveling.__cp_challenge_reward_hooked = true
	debugLog("challenge reward hook installed")
	return true
end

pcall(installChallengeRewardHook)

-- Exposed so the leveling module can grant tokens without re-requiring this file.
CPCustomMenus = CustomMenus

return CustomMenus
