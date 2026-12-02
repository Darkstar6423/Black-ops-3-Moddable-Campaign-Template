require("ui.util.T7Overcharged")

local SAVE_PATH = [[change me]]

InitializeT7OverchargedLuaOnly({
	debug = true,
	modname = "cp_test",
	filespath = [[.\mods\cp_test\]],
	workshopid = "3849441429",
	showExternalConsole = false
})
pcall(function()
	if CampaignRank ~= nil then
		if CampaignRank.SetSavePath ~= nil then
			CampaignRank.SetSavePath(SAVE_PATH)
		end
		if CampaignRank.Enable ~= nil then
			CampaignRank.Enable()
		end
	end
end)

local Leveling = {}
Leveling.SAVE_PATH = SAVE_PATH
CPLeveling = Leveling

local BASE_XP = 250
local STEP_XP = 50
local LEVEL_CAP = 1000
local MAX_XP = ((LEVEL_CAP - 1) * BASE_XP) + ((STEP_XP * (LEVEL_CAP - 1) * (LEVEL_CAP - 2)) / 2)

Leveling.BASE_XP = BASE_XP
Leveling.STEP_XP = STEP_XP
Leveling.LEVEL_CAP = LEVEL_CAP
Leveling.MAX_XP = MAX_XP
Leveling.EVENT_UPDATE = "leveling_update"
Leveling.EVENT_LEVEL_UP = "leveling_level_up"

-- Weapon progression: per-weapon dedicated curve, capped at level 7.
-- XP required for next level: ((level - 1) * 500) + 1000 => 1000, 1500, 2000, ...
local WEAPON_XP_BASE = 1000
local WEAPON_XP_INCREMENT = 500
local WEAPON_LEVEL_CAP = 7

local function toInteger(value, fallback)
	local number = tonumber(value)
	if number == nil then
		return fallback
	end
	return math.floor(number + 0.5)
end

local function debugLog(message)
	local campaignRank = CampaignRank
	if campaignRank ~= nil and type(campaignRank.Debug) == "function" then
		pcall(campaignRank.Debug, tostring(message))
	end
end

local function weaponXpForLevelValue(level)
	local target = toInteger(level, 1)
	if target < 1 then
		target = 1
	end
	if target > WEAPON_LEVEL_CAP then
		target = WEAPON_LEVEL_CAP
	end
	local steps = target - 1
	return math.floor((steps * WEAPON_XP_BASE) + (WEAPON_XP_INCREMENT * steps * (steps - 1) / 2))
end

local WEAPON_LEVEL_MAX_XP = weaponXpForLevelValue(WEAPON_LEVEL_CAP)

Leveling.WEAPON_XP_BASE = WEAPON_XP_BASE
Leveling.WEAPON_XP_INCREMENT = WEAPON_XP_INCREMENT
Leveling.WEAPON_XP_STEP = WEAPON_XP_BASE
Leveling.WEAPON_LEVEL_CAP = WEAPON_LEVEL_CAP
Leveling.WEAPON_LEVEL_MAX_XP = WEAPON_LEVEL_MAX_XP

local state = {
	persistedXp = 0,
	lastServerXp = nil,
	lastLevel = nil,
	levelCurveKnown = false,
	weaponXpByItem = {},
	weaponXpLoaded = false,
	applying = false,
	attached = false,
	weaponAwardArmed = false
}

local RANK_CURVE_DVAR = "cp_test_leveling_curve"
local rankCurve = nil

-- The server publishes the real campaign rank table once (cumulative min XP per
-- rank, then the max XP). Until it arrives, fall back to the local formula below.
local function loadRankCurve()
	if rankCurve ~= nil then
		return rankCurve
	end
	if Engine == nil or type(Engine.DvarString) ~= "function" then
		return nil
	end
	local ok, raw = pcall(Engine.DvarString, nil, RANK_CURVE_DVAR)
	if not ok or type(raw) ~= "string" or raw == "" then
		return nil
	end
	local values = {}
	for token in string.gmatch(raw, "%-?%d+") do
		local number = tonumber(token)
		if number ~= nil then
			values[#values + 1] = number
		end
	end
	if #values < 3 then
		return nil
	end
	rankCurve = values
	local campaignRank = CampaignRank
	if campaignRank ~= nil and type(campaignRank.Debug) == "function" then
		pcall(campaignRank.Debug, "curve levels=" .. (#values - 1) .. " firstAmt=" .. (values[2] - values[1]) .. " max=" .. values[#values])
	end
	return rankCurve
end

local function gameLevelCap()
	local curve = loadRankCurve()
	if curve ~= nil then
		return #curve - 1
	end
	return LEVEL_CAP
end

local function gameMaxXp()
	local curve = loadRankCurve()
	if curve ~= nil then
		return curve[#curve]
	end
	return MAX_XP
end

function Leveling.getLevelCap()
	return gameLevelCap()
end

function Leveling.getMaxXp()
	return gameMaxXp()
end

local function clampXp(value)
	local xp = toInteger(value, 0)
	if xp < 0 then
		return 0
	end
	if xp > gameMaxXp() then
		return gameMaxXp()
	end
	return xp
end

local function clampWeaponXp(value)
	local xp = toInteger(value, 0)
	if xp < 0 then
		return 0
	end
	if xp > WEAPON_LEVEL_MAX_XP then
		return WEAPON_LEVEL_MAX_XP
	end
	return xp
end

function Leveling.getWeaponLevelCap()
	return WEAPON_LEVEL_CAP
end

function Leveling.getWeaponMaxXp()
	return WEAPON_LEVEL_MAX_XP
end

function Leveling.weaponXpForLevel(level)
	return weaponXpForLevelValue(level)
end

function Leveling.weaponXpToNext(level)
	local current = toInteger(level, 1)
	if current < 1 then
		current = 1
	end
	if current >= WEAPON_LEVEL_CAP then
		return 0
	end
	return math.floor(WEAPON_XP_BASE + (WEAPON_XP_INCREMENT * (current - 1)))
end

function Leveling.weaponLevelForXp(value)
	local xp = clampWeaponXp(value)
	local level = 1
	while level < WEAPON_LEVEL_CAP do
		local nextXp = Leveling.weaponXpForLevel(level + 1)
		if xp < nextXp then
			return level
		end
		level = level + 1
	end
	return WEAPON_LEVEL_CAP
end

function Leveling.weaponProgressForXp(value)
	local xp = clampWeaponXp(value)
	local level = Leveling.weaponLevelForXp(xp)
	if level >= WEAPON_LEVEL_CAP and xp >= WEAPON_LEVEL_MAX_XP then
		return 1
	end
	local into = xp - Leveling.weaponXpForLevel(level)
	local needed = Leveling.weaponXpToNext(level)
	if needed <= 0 then
		return 1
	end
	if into < 0 then
		into = 0
	end
	return math.min(1, into / needed)
end

local function normalizeItemIndex(itemIndex)
	local value = toInteger(itemIndex, -1)
	if value < 0 then
		return nil
	end
	return value
end

local function parseWeaponXpPayload(payload)
	local map = {}
	if type(payload) == "number" then
		map[-1] = clampWeaponXp(payload)
		return map
	end
	if type(payload) ~= "string" or payload == "" then
		return map
	end
	if not string.find(payload, ":", 1, true) then
		local legacy = clampWeaponXp(payload)
		if legacy >= 0 then
			map[-1] = legacy
		end
		return map
	end
	for itemText, xpText in string.gmatch(payload, "(%d+):(%-?%d+)") do
		local item = normalizeItemIndex(itemText)
		if item ~= nil then
			map[item] = clampWeaponXp(xpText)
		end
	end
	return map
end

local function getLegacyWeaponXpFallback()
	if Engine ~= nil and type(Engine.DvarString) == "function" then
		local ok, raw = pcall(Engine.DvarString, nil, "cp_test_leveling_weaponxp")
		if ok and type(raw) == "string" and raw ~= "" and not string.find(raw, ":", 1, true) then
			return clampWeaponXp(raw)
		end
	end
	if Engine ~= nil and type(Engine.DvarInt) == "function" then
		local ok, value = pcall(Engine.DvarInt, nil, "cp_test_leveling_weaponxp")
		if ok and type(value) == "number" and value >= 0 then
			return clampWeaponXp(value)
		end
	end
	return nil
end

function Leveling.loadWeaponXpTable(force)
	if state.weaponXpLoaded and not force then
		return state.weaponXpByItem
	end
	local campaignRank = CampaignRank
	local map = {}
	if campaignRank ~= nil and type(campaignRank.LoadWeaponXP) == "function" then
		local ok, value = pcall(campaignRank.LoadWeaponXP)
		if ok then
			map = parseWeaponXpPayload(value)
		end
	end
	if next(map) == nil then
		local legacy = getLegacyWeaponXpFallback()
		if legacy ~= nil then
			map[-1] = legacy
		end
	end
	state.weaponXpByItem = map
	state.weaponXpLoaded = true
	return state.weaponXpByItem
end

function Leveling.loadWeaponXp(itemIndex)
	local item = normalizeItemIndex(itemIndex)
	local map = Leveling.loadWeaponXpTable(false)
	if item == nil then
		if map[-1] ~= nil then
			return clampWeaponXp(map[-1])
		end
		for _, xp in pairs(map) do
			return clampWeaponXp(xp)
		end
		return 0
	end
	local value = map[item]
	if value == nil then
		return 0
	end
	return clampWeaponXp(value)
end

function Leveling.saveWeaponXp(value, itemIndex)
	local xp = clampWeaponXp(value)
	local item = normalizeItemIndex(itemIndex)
	local campaignRank = CampaignRank
	if campaignRank == nil or type(campaignRank.SaveWeaponXP) ~= "function" then
		debugLog("save weaponxp skipped: native SaveWeaponXP unavailable")
		return false
	end
	local ok, written
	if item ~= nil then
		ok, written = pcall(campaignRank.SaveWeaponXP, xp, item)
	else
		ok, written = pcall(campaignRank.SaveWeaponXP, xp)
	end
	debugLog("save weaponxp=" .. xp .. " item=" .. tostring(item) .. " written=" .. tostring(written))
	if ok and written == true then
		if item ~= nil then
			state.weaponXpByItem[item] = xp
		else
			state.weaponXpByItem[-1] = xp
		end
		state.weaponXpLoaded = true
		return true
	end
	return false
end

local refreshWeaponOverrides

function Leveling.addWeaponXp(amount, itemIndex)
	local gain = toInteger(amount, 0)
	local item = normalizeItemIndex(itemIndex)
	if item == nil then
		return Leveling.loadWeaponXp(nil)
	end
	if gain <= 0 then
		return Leveling.loadWeaponXp(item)
	end
	local current = Leveling.loadWeaponXp(item)
	local nextValue = clampWeaponXp(current + gain)
	if nextValue == current then
		return current
	end
	local saved = Leveling.saveWeaponXp(nextValue, item)
	if saved then
		refreshWeaponOverrides()
	end
	return Leveling.loadWeaponXp(item)
end

function Leveling.getWeaponXp(itemIndex)
	return Leveling.loadWeaponXp(itemIndex)
end

refreshWeaponOverrides = function()
	local menus = CPCustomMenus
	if type(menus) ~= "table" or type(menus.applyWeaponLevelOverrides) ~= "function" then
		local okRequire, loaded = pcall(require, "ui.leveling.custom_menus")
		if okRequire and type(loaded) == "table" then
			menus = loaded
			CPCustomMenus = loaded
		end
	end
	if type(menus) == "table" and type(menus.applyWeaponLevelOverrides) == "function" then
		pcall(menus.applyWeaponLevelOverrides)
	end
end

local function getGlobalLevelingModel()
	local root = Engine.GetGlobalModel()
	if root == nil then
		return nil
	end
	return Engine.GetModel(root, "Leveling")
end

local function createModel(root, name)
	return Engine.CreateModel(root, name)
end

local function setDisplayValues(model, info)
	Engine.SetModelValue(Engine.CreateModel(model, "playerLevel"), info.level)
	Engine.SetModelValue(Engine.CreateModel(model, "levelXp"), info.levelXp)
	Engine.SetModelValue(Engine.CreateModel(model, "into"), info.into)
	Engine.SetModelValue(Engine.CreateModel(model, "needed"), info.needed)
	Engine.SetModelValue(Engine.CreateModel(model, "remaining"), info.remaining)
	Engine.SetModelValue(Engine.CreateModel(model, "progress"), info.progress)
	Engine.SetModelValue(Engine.CreateModel(model, "isMax"), info.isMax and 1 or 0)
end

local function setModelValues(model, info)
	Engine.SetModelValue(Engine.CreateModel(model, "xp"), info.xp)
	setDisplayValues(model, info)
end

local function getXpModel(model)
	return Engine.GetModel(model, "xp")
end

local function onXpModelUpdated(modelRef)
	if state.applying then
		return
	end
	local readOk, serverValue = pcall(Engine.GetModelValue, modelRef)
	if not readOk then
		return
	end
	local serverXp = toInteger(serverValue, 0)
	if state.persistedXp ~= nil and serverXp < state.persistedXp then
		-- Don't regress the display when the client model transiently resets to 0.
		serverXp = state.persistedXp
	end
	state.lastServerXp = serverXp
	local model = Leveling.getModel()
	if model ~= nil then
		local info = Leveling.getInfo(serverXp)
		pcall(setDisplayValues, model, info)
	end
	if type(Leveling.reportXp) == "function" then
		pcall(Leveling.reportXp, serverXp)
	end
end

function Leveling.xpToNext(level)
	local current = toInteger(level, 1)
	if current < 1 then
		current = 1
	end
	local cap = gameLevelCap()
	if current >= cap then
		return 0
	end
	local curve = loadRankCurve()
	if curve ~= nil and curve[current] ~= nil and curve[current + 1] ~= nil then
		local amount = curve[current + 1] - curve[current]
		if amount >= 0 then
			return amount
		end
	end
	return math.floor(BASE_XP + ((current - 1) * STEP_XP))
end

function Leveling.xpForLevel(level)
	local target = toInteger(level, 1)
	if target < 1 then
		target = 1
	end
	local cap = gameLevelCap()
	if target > cap then
		target = cap
	end
	local curve = loadRankCurve()
	if curve ~= nil and curve[target] ~= nil then
		return curve[target]
	end
	local steps = target - 1
	return math.floor((steps * BASE_XP) + ((STEP_XP * steps * (steps - 1)) / 2))
end

function Leveling.levelForXp(value)
	local xp = clampXp(value)
	local cap = gameLevelCap()
	local curve = loadRankCurve()
	if curve ~= nil then
		local level = 1
		while level < cap and curve[level + 1] ~= nil and xp >= curve[level + 1] do
			level = level + 1
		end
		return level
	end
	local level = 1
	local total = 0
	while level < cap do
		local minimum = total + Leveling.xpToNext(level)
		if xp < minimum then
			return level
		end
		total = minimum
		level = level + 1
	end
	return cap
end

function Leveling.getInfo(value)
	local xp = clampXp(value)
	local level = Leveling.levelForXp(xp)
	local levelXp = Leveling.xpForLevel(level)
	local needed = Leveling.xpToNext(level)
	local into = xp - levelXp
	if needed > 0 then
		into = math.min(into, needed)
	end
	if into < 0 then
		into = 0
	end
	return {
		level = level,
		xp = xp,
		levelXp = levelXp,
		needed = needed,
		into = into,
		remaining = needed > 0 and math.max(0, needed - into) or 0,
		progress = needed > 0 and math.min(1, into / needed) or 1,
		isMax = level >= gameLevelCap()
	}
end

function Leveling.awardXp(value, amount)
	local gain = toInteger(amount, 0)
	if gain < 0 then
		gain = 0
	end
	return clampXp(clampXp(value) + gain)
end

function Leveling.loadXp(path)
	local campaignRank = CampaignRank
	if campaignRank == nil or type(campaignRank.LoadXP) ~= "function" then
		return nil
	end
	local ok, value = pcall(campaignRank.LoadXP)
	if not ok or type(value) ~= "number" or value < 0 then
		return nil
	end
	return clampXp(value)
end

function Leveling.saveXp(value, path)
	local campaignRank = CampaignRank
	if campaignRank == nil or type(campaignRank.SaveXP) ~= "function" then
		return false
	end
	local xp = clampXp(value)
	-- Only XP is authoritative here. Passing no rank lets the native bridge keep
	-- whatever rank it already has, instead of rewriting it from a local formula.
	local ok, written = pcall(campaignRank.SaveXP, xp)
	debugLog("save xp=" .. xp .. " written=" .. tostring(written))
	return ok and written == true
end

function Leveling.getModel()
	local ok, model = pcall(getGlobalLevelingModel)
	if ok then
		return model
	end
	return nil
end

function Leveling.createModel(root, name)
	local ok, model = pcall(createModel, root, name)
	if ok then
		return model
	end
	return nil
end

function Leveling.updateModel(model, value)
	local info = Leveling.getInfo(value)
	if model == nil then
		return info
	end
	pcall(setModelValues, model, info)
	return info
end

function Leveling.applyXp(value)
	local model = Leveling.getModel()
	if model == nil then
		return nil
	end
	state.applying = true
	local info = Leveling.updateModel(model, value)
	state.applying = false
	return info
end

function Leveling.attachPersistence(element)
	if state.attached then
		return true
	end
	if element == nil or type(element.subscribeToModel) ~= "function" then
		return false
	end
	local model = Leveling.getModel()
	if model == nil then
		return false
	end
	local okGet, xpModel = pcall(getXpModel, model)
	if not okGet or xpModel == nil then
		return false
	end
	local currentOk, currentValue = pcall(Engine.GetModelValue, xpModel)
	local hasCurrent = false
	if currentOk then
		state.lastServerXp = toInteger(currentValue, 0)
		hasCurrent = true
	else
		state.lastServerXp = 0
	end
	local currentXp = hasCurrent and state.lastServerXp or 0
	if currentXp < 0 then
		currentXp = 0
	end
	local fileXp = Leveling.loadXp()
	if currentXp <= 0 and fileXp ~= nil then
		currentXp = fileXp
	end
	Leveling.loadWeaponXpTable(true)
	refreshWeaponOverrides()
	debugLog("attach hasCurrent=" .. tostring(hasCurrent) .. " current=" .. toInteger(currentValue, 0) .. " file=" .. tostring(fileXp))
	-- Baseline the "already saved" value from the file, not the live model: the model can
	-- transiently reset to 0 at spawn before the server resends the saved XP.
	state.persistedXp = fileXp ~= nil and fileXp or currentXp
	Leveling.applyXp(currentXp)
	state.lastServerXp = currentXp
	state.weaponAwardArmed = (fileXp ~= nil) or (currentXp > 0)
	local subscribed = pcall(element.subscribeToModel, element, xpModel, onXpModelUpdated)

	local weaponModel = Engine.GetModel(model, "weaponItemIndex")
	if weaponModel ~= nil then
		local function onWeaponModelUpdated()
			refreshWeaponOverrides()
		end
		pcall(element.subscribeToModel, element, weaponModel, onWeaponModelUpdated)
	end

	debugLog("attach subscribed=" .. tostring(subscribed))
	state.attached = subscribed
	return subscribed
end

-- One unlock token (fabrication kit) per level gained. The baseline is captured
-- silently the first time the real rank curve is available, so loading a save
-- never grants retroactive tokens, and the first level-up after the curve lands
-- grants exactly one.
local function noteLevelForTokens(xp)
	local level = Leveling.levelForXp(xp)
	if loadRankCurve() == nil then
		-- Thresholds are still the local fallback. Don't award tokens against a
		-- guessed curve, but keep a baseline so the first check is not inflated.
		state.lastLevel = level
		state.levelCurveKnown = false
		return
	end
	if state.lastLevel == nil or not state.levelCurveKnown then
		-- First observation with the real curve (or the real curve just replaced the
		-- fallback). Baseline here without awarding; saves never grant retroactively.
		state.lastLevel = level
		state.levelCurveKnown = true
		debugLog("token baseline level=" .. level)
		return
	end
	if level <= state.lastLevel then
		-- Equal level, or a transient XP dip. Never lower the baseline, otherwise a
		-- dip-and-recover would grant the same level twice.
		return
	end
	local gained = level - state.lastLevel
	debugLog("level up level=" .. level .. " tokens=" .. gained)
	local menus = CPCustomMenus
	if type(menus) ~= "table" then
		-- Normally already loaded by the HUD, but load it here if a level-up arrives
		-- before that require ran so the grant is never dropped.
		local okRequire, loaded = pcall(require, "ui.leveling.custom_menus")
		if okRequire and type(loaded) == "table" then
			menus = loaded
			CPCustomMenus = loaded
		end
	end
	if type(menus) == "table" and type(menus.addKits) == "function" then
		local okCall, newTotal = pcall(menus.addKits, gained, "levelup")
		if okCall and newTotal ~= nil then
			state.lastLevel = level
		else
			-- Keep the old baseline so the grant is retried on the next update.
			debugLog("token grant failed; will retry")
		end
	else
		state.lastLevel = level
		debugLog("token grant skipped: CustomMenus unavailable")
	end
end

function Leveling.reportXp(value)
	if state.applying then
		return
	end
	local current = clampXp(value)
	noteLevelForTokens(current)
	if state.persistedXp ~= nil and current < state.persistedXp then
		-- Ignore transient drops (e.g. the client model resetting to 0 at spawn before
		-- the server resends the saved XP). Never overwrite a higher saved value.
		state.lastServerXp = current
		return
	end
	if state.persistedXp == current then
		state.lastServerXp = current
		return
	end
	if state.persistedXp ~= nil and current > state.persistedXp then
		local gain = current - state.persistedXp
		if state.weaponAwardArmed then
			local weaponItem = nil
			local model = Leveling.getModel()
			if model ~= nil then
				local okModel, weaponModel = pcall(Engine.GetModel, model, "weaponItemIndex")
				if okModel and weaponModel ~= nil then
					local okValue, weaponValue = pcall(Engine.GetModelValue, weaponModel)
					if okValue then
						local number = tonumber(weaponValue)
						if number ~= nil then
							number = math.floor(number + 0.5)
							if number >= 0 then
								weaponItem = number
							end
						end
					end
				end
			end
			if weaponItem ~= nil then
				debugLog("weapon xp gain=" .. gain .. " item=" .. weaponItem .. " xp=" .. tostring(state.persistedXp) .. "->" .. current)
				Leveling.addWeaponXp(gain, weaponItem)
			else
				debugLog("weapon xp gain skipped: no weapon item index")
			end
		else
			state.weaponAwardArmed = true
			debugLog("weapon xp baseline armed at xp=" .. current)
		end
	end
	state.persistedXp = current
	state.lastServerXp = current
	Leveling.saveXp(current)
end

function Leveling.getLastXp()
	if state.lastServerXp ~= nil then
		return state.lastServerXp
	end
	return state.persistedXp or 0
end

Leveling.init = Leveling.attachPersistence

return Leveling
