require("ui.util.T7Overcharged")

local SAVE_PATH = [[.\players\311210\3849441429\cp_test_leveling.txt]]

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

-- Camo progression: kill totals tracked per weapon in save file. Lua owns totals.
-- Combined tab shows Campaign + Multiplayer categories. Diamond unlocks after all base camos.
Leveling.CAMO_CATEGORIES = {
	{
		id = "campaign",
		name = "CAMPAIGN",
		camos = {
			{ id = "cp_camo_01", name = "Campaign 1",  kills = 5 },
			{ id = "cp_camo_02", name = "Campaign 2",  kills = 15 },
			{ id = "cp_camo_03", name = "Campaign 3",  kills = 30 },
			{ id = "cp_camo_04", name = "Campaign 4",  kills = 50 },
		}
	},
	{
		id = "multiplayer",
		name = "MULTIPLAYER",
		camos = {
			{ id = "mp_camo_01", name = "Multiplayer 1", kills = 5 },
			{ id = "mp_camo_02", name = "Multiplayer 2", kills = 15 },
			{ id = "mp_camo_03", name = "Multiplayer 3", kills = 30 },
			{ id = "mp_camo_04", name = "Multiplayer 4", kills = 50 },
		}
	}
}
Leveling.CAMO_DIAMOND = { id = "diamond", name = "Diamond", kills = 0 }

local state = {
	persistedXp = 0,
	lastServerXp = nil,
	lastSavedToDiskXp = nil,
	lastLevel = nil,
	levelCurveKnown = false,
	weaponXpByItem = {},
	weaponXpLoaded = false,
	weaponKillsByItem = {},
	weaponKillsLoaded = false,
	challengeCounts = {},
	challengesLoaded = false,
	lastKillCounter = nil,
	lastChallengeCounter = nil,
	lastWeaponItem = nil,
	applying = false,
	attached = false,
	weaponAwardArmed = false
}

local RANK_CURVE_DVAR = "cp_test_leveling_curve"
local CP_RANK_TABLE = "gamedata/tables/cp/cp_ranktable.csv"
local rankCurve = nil
local rankCurveSource = nil

local function buildRankCurveFromTable()
	if Engine == nil or type(Engine.TableLookup) ~= "function" then
		return nil
	end
	local maxRank = nil
	local okMax, maxValue = pcall(Engine.TableLookup, nil, CP_RANK_TABLE, 0, "maxrank", 1)
	if okMax and tonumber(maxValue) ~= nil then
		maxRank = math.floor(tonumber(maxValue) + 0.5)
	end
	if maxRank == nil then
		-- Fallback: scan until rank name is missing/empty.
		maxRank = -1
		for rankId = 0, 255 do
			local okName, name = pcall(Engine.TableLookup, nil, CP_RANK_TABLE, 0, tostring(rankId), 1)
			if not okName or name == nil or name == "" then
				break
			end
			maxRank = rankId
		end
	end
	if maxRank == nil or maxRank < 0 then
		return nil
	end

	local values = {}
	for rankId = 0, maxRank do
		local okMin, minXp = pcall(Engine.TableLookup, nil, CP_RANK_TABLE, 0, tostring(rankId), 2)
		local number = okMin and tonumber(minXp) or nil
		if number == nil then
			if rankId == 0 then
				number = 0
			else
				return nil
			end
		end
		values[#values + 1] = math.floor(number + 0.5)
	end

	-- Append total/max XP cap as final element (same shape as GSC-published curve).
	local okMaxXp, maxXp = pcall(Engine.TableLookup, nil, CP_RANK_TABLE, 0, tostring(maxRank), 7)
	local maxXpNumber = okMaxXp and tonumber(maxXp) or nil
	if maxXpNumber == nil then
		-- Derive from last minXp + last xp-to-next if maxXp column unavailable.
		local okLastAmt, lastAmt = pcall(Engine.TableLookup, nil, CP_RANK_TABLE, 0, tostring(maxRank), 3)
		local amt = okLastAmt and tonumber(lastAmt) or 0
		maxXpNumber = values[#values] + math.max(0, math.floor((amt or 0) + 0.5))
	end
	values[#values + 1] = math.floor(maxXpNumber + 0.5)

	if #values < 3 then
		return nil
	end
	return values
end

-- Prefers GSC-published curve (exact runtime), then cp_ranktable (frontend/pre-GSC),
-- then falls back to the local formula below.
local function loadRankCurve()
	if rankCurve ~= nil then
		return rankCurve
	end
	if Engine == nil then
		return nil
	end

	if type(Engine.DvarString) == "function" then
		local ok, raw = pcall(Engine.DvarString, nil, RANK_CURVE_DVAR)
		if ok and type(raw) == "string" and raw ~= "" then
			local values = {}
			for token in string.gmatch(raw, "%-?%d+") do
				local number = tonumber(token)
				if number ~= nil then
					values[#values + 1] = number
				end
			end
			if #values >= 3 then
				rankCurve = values
				rankCurveSource = "dvar"
				local campaignRank = CampaignRank
				if campaignRank ~= nil and type(campaignRank.Debug) == "function" then
					pcall(campaignRank.Debug, "curve[dvar] levels=" .. (#values - 1) .. " firstAmt=" .. (values[2] - values[1]) .. " max=" .. values[#values])
				end
				return rankCurve
			end
		end
	end

	local tableCurve = buildRankCurveFromTable()
	if tableCurve ~= nil then
		rankCurve = tableCurve
		rankCurveSource = "table"
		local campaignRank = CampaignRank
		if campaignRank ~= nil and type(campaignRank.Debug) == "function" then
			pcall(campaignRank.Debug, "curve[cp_ranktable] levels=" .. (#tableCurve - 1) .. " max=" .. tableCurve[#tableCurve])
		end
		return rankCurve
	end

	return nil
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

local function clampWeaponKills(value)
	local kills = toInteger(value, 0)
	if kills < 0 then
		return 0
	end
	return kills
end

local function parseWeaponKillsPayload(payload)
	local map = {}
	if type(payload) ~= "string" or payload == "" then
		return map
	end
	for itemText, killsText in string.gmatch(payload, "(%d+):(%-?%d+)") do
		local item = normalizeItemIndex(itemText)
		if item ~= nil then
			map[item] = clampWeaponKills(killsText)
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

function Leveling.loadWeaponKillsTable(force)
	if state.weaponKillsLoaded and not force then
		return state.weaponKillsByItem
	end
	local campaignRank = CampaignRank
	local map = {}
	if campaignRank ~= nil and type(campaignRank.LoadWeaponKills) == "function" then
		local ok, value = pcall(campaignRank.LoadWeaponKills)
		if ok then
			map = parseWeaponKillsPayload(value)
		end
	end
	state.weaponKillsByItem = map
	state.weaponKillsLoaded = true
	return state.weaponKillsByItem
end

function Leveling.getWeaponKills(itemIndex)
	local item = normalizeItemIndex(itemIndex)
	if item == nil then
		return 0
	end
	local map = Leveling.loadWeaponKillsTable(false)
	return clampWeaponKills(map[item])
end

function Leveling.saveWeaponKills(value, itemIndex)
	local kills = clampWeaponKills(value)
	local item = normalizeItemIndex(itemIndex)
	local campaignRank = CampaignRank
	if item == nil then
		return false
	end
	if campaignRank == nil or type(campaignRank.SaveWeaponKills) ~= "function" then
		debugLog("save weaponkills skipped: native SaveWeaponKills unavailable")
		return false
	end
	local ok, written = pcall(campaignRank.SaveWeaponKills, kills, item)
	debugLog("save weaponkills=" .. kills .. " item=" .. tostring(item) .. " written=" .. tostring(written))
	if ok and written == true then
		state.weaponKillsByItem[item] = kills
		state.weaponKillsLoaded = true
		return true
	end
	return false
end

function Leveling.addWeaponKill(itemIndex)
	local item = normalizeItemIndex(itemIndex)
	if item == nil then
		return 0
	end
	local current = Leveling.getWeaponKills(item)
	local nextValue = clampWeaponKills(current + 1)
	if nextValue ~= current then
		Leveling.saveWeaponKills(nextValue, item)
	end
	return Leveling.getWeaponKills(item)
end

function Leveling.getCamoCategories()
	return Leveling.CAMO_CATEGORIES or {}
end

function Leveling.getCamoDiamond()
	return Leveling.CAMO_DIAMOND
end

function Leveling.getAllBaseCamos()
	local all = {}
	for _, cat in ipairs(Leveling.getCamoCategories()) do
		if type(cat.camos) == "table" then
			for _, camo in ipairs(cat.camos) do
				all[#all + 1] = camo
			end
		end
	end
	return all
end

function Leveling.isCamoUnlocked(itemIndex, camoId)
	local kills = Leveling.getWeaponKills(itemIndex)
	if camoId == "diamond" then
		for _, camo in ipairs(Leveling.getAllBaseCamos()) do
			if kills < toInteger(camo.kills, 0) then
				return false, kills, camo.kills
			end
		end
		local base = Leveling.getAllBaseCamos()
		local req = base[#base] and toInteger(base[#base].kills, 0) or 0
		return true, kills, req
	end
	for _, cat in ipairs(Leveling.getCamoCategories()) do
		if type(cat.camos) == "table" then
			for _, camo in ipairs(cat.camos) do
				if camo.id == camoId then
					local req = toInteger(camo.kills, 0)
					return kills >= req, kills, req
				end
			end
		end
	end
	return false, kills, 0
end

function Leveling.getCamoProgress(itemIndex, camoId)
	local unlocked, kills, req = Leveling.isCamoUnlocked(itemIndex, camoId)
	return {
		unlocked = unlocked,
		kills = kills,
		required = req
	}
end

local function clampChallengeCount(value)
	local count = toInteger(value, 0)
	if count < 0 then
		return 0
	end
	return count
end

local function parseChallengePayload(payload)
	local map = {}
	if type(payload) ~= "string" or payload == "" then
		return map
	end
	for idText, countText in string.gmatch(payload, "(%d+):(%-?%d+)") do
		local id = toInteger(idText, -1)
		if id >= 0 then
			map[id] = clampChallengeCount(countText)
		end
	end
	return map
end

function Leveling.loadChallengeTable(force)
	if state.challengesLoaded and not force then
		return state.challengeCounts
	end
	local campaignRank = CampaignRank
	local map = {}
	if campaignRank ~= nil and type(campaignRank.LoadChallenge) == "function" then
		local ok, value = pcall(campaignRank.LoadChallenge)
		if ok then
			map = parseChallengePayload(value)
		end
	end
	state.challengeCounts = map
	state.challengesLoaded = true
	return state.challengeCounts
end

function Leveling.getChallengeCount(challengeId)
	local id = toInteger(challengeId, -1)
	if id < 0 then
		return 0
	end
	local map = Leveling.loadChallengeTable(false)
	return clampChallengeCount(map[id])
end

function Leveling.saveChallengeCount(challengeId, value)
	local id = toInteger(challengeId, -1)
	local count = clampChallengeCount(value)
	local campaignRank = CampaignRank
	if id < 0 then
		return false
	end
	if campaignRank == nil or type(campaignRank.SaveChallenge) ~= "function" then
		debugLog("save challenge skipped: native SaveChallenge unavailable")
		return false
	end
	local ok, written = pcall(campaignRank.SaveChallenge, id, count)
	debugLog("save challenge id=" .. tostring(id) .. " count=" .. tostring(count) .. " written=" .. tostring(written))
	if ok and written == true then
		state.challengeCounts[id] = count
		state.challengesLoaded = true
		return true
	end
	return false
end

-- Collectibles are stored under their own "collectibles" key in the text
-- save (native CampaignRank.SaveCollectible/LoadCollectibles), as a comma
-- list of "mapname.index" entries. The GSC side mirrors them into the
-- stock non-checkpoint storage for the pause UI/room.
local COLLECTIBLE_POW2 = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512 }
local collectibleSet = nil

local function loadCollectibleSet(force)
	if collectibleSet ~= nil and not force then
		return collectibleSet
	end
	local set = {}
	local campaignRank = CampaignRank
	if campaignRank ~= nil and type(campaignRank.LoadCollectibles) == "function" then
		local ok, value = pcall(campaignRank.LoadCollectibles)
		if ok and type(value) == "string" then
			for mapName, indexText in string.gmatch(value, "([^,%.]+)%.(%d+)") do
				set[mapName .. "|" .. indexText] = true
			end
		end
	end
	collectibleSet = set
	return set
end

function Leveling.getCollectiblesMask(mapName)
	local mask = 0
	local set = loadCollectibleSet(false)
	for index = 0, 9 do
		if set[tostring(mapName) .. "|" .. tostring(index)] == true then
			mask = mask + COLLECTIBLE_POW2[index + 1]
		end
	end
	return mask
end

function Leveling.saveCollectible(mapName, index)
	local campaignRank = CampaignRank
	if campaignRank == nil or type(campaignRank.SaveCollectible) ~= "function" then
		debugLog("save collectible skipped: native SaveCollectible unavailable")
		return false
	end
	local ok, written = pcall(campaignRank.SaveCollectible, mapName, index)
	debugLog("save collectible map=" .. tostring(mapName) .. " index=" .. tostring(index) .. " written=" .. tostring(written))
	if ok and written == true then
		loadCollectibleSet(false)[tostring(mapName) .. "|" .. tostring(index)] = true
		return true
	end
	return false
end

function Leveling.addChallengeProgress(challengeId, amount)
	local id = toInteger(challengeId, -1)
	if id < 0 then
		return 0
	end
	local gain = toInteger(amount, 1)
	if gain <= 0 then
		return Leveling.getChallengeCount(id)
	end
	local campaignRank = CampaignRank
	if campaignRank ~= nil and type(campaignRank.IncrementChallenge) == "function" then
		local ok, value = pcall(campaignRank.IncrementChallenge, id, gain)
		if ok and type(value) == "number" then
			local count = clampChallengeCount(value)
			state.challengeCounts[id] = count
			state.challengesLoaded = true
			return count
		end
	end
	local nextValue = clampChallengeCount(Leveling.getChallengeCount(id) + gain)
	Leveling.saveChallengeCount(id, nextValue)
	return Leveling.getChallengeCount(id)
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
		pcall(function()
			local km = Engine.GetModel(model, "killCounter")
			local wm = Engine.GetModel(model, "weaponItemIndex")
			if km ~= nil then
				local kv = tonumber(Engine.GetModelValue(km))
				if kv ~= nil then
					kv = math.floor(kv + 0.5)
					if state.lastKillCounter == nil then
						state.lastKillCounter = kv
					elseif kv > state.lastKillCounter then
						local delta = kv - state.lastKillCounter
						state.lastKillCounter = kv
						local weaponItem = nil
						if wm ~= nil then
							local wv = tonumber(Engine.GetModelValue(wm))
							if wv ~= nil then wv = math.floor(wv + 0.5); if wv >= 0 then weaponItem = wv end end
						end
						if weaponItem ~= nil then
							for _ = 1, delta do Leveling.addWeaponKill(weaponItem) end
							debugLog("kill poll +" .. tostring(delta) .. " weapon=" .. tostring(weaponItem) .. " kills=" .. tostring(Leveling.getWeaponKills(weaponItem)))
						else
							local wi = state.lastWeaponItem; if wi ~= nil then for _ = 1, delta do Leveling.addWeaponKill(wi) end debugLog("kill poll +" .. tostring(delta) .. " weapon=" .. tostring(wi) .. " kills=" .. tostring(Leveling.getWeaponKills(wi)) .. " src=last") else debugLog("kill poll +" .. tostring(delta) .. " weapon=nil") end
						end
					end
				end
			end
		end)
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

local function readDvarXp()
	if Engine == nil then
		return nil
	end
	local best = nil
	if type(Engine.DvarInt) == "function" then
		local ok, value = pcall(Engine.DvarInt, nil, "cp_test_leveling_xp")
		if ok then
			local number = tonumber(value)
			if number ~= nil and number >= 0 then
				best = math.floor(number)
			end
		end
	end
	if type(Engine.DvarString) == "function" then
		local ok, value = pcall(Engine.DvarString, nil, "cp_test_leveling_xp")
		if ok then
			local number = tonumber(value)
			if number ~= nil and number >= 0 then
				local n = math.floor(number)
				if best == nil or n > best then
					best = n
				end
			end
		end
	end
	if best == nil then
		return nil
	end
	return clampXp(best)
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
	-- Read the live dvar BEFORE LoadXP: native LoadXP republishes the saved file
	-- value into the dvar, which would erase any award that only reached the live
	-- dvar before a level transition.
	local dvarXp = readDvarXp()
	local fileXp = Leveling.loadXp()

	-- If the runtime dvar is ahead of the saved file (missed mission-end save),
	-- adopt it and persist it back to the save file.
	if dvarXp ~= nil and (fileXp == nil or dvarXp > fileXp) then
		local okSave, saved = pcall(Leveling.saveXp, dvarXp)
		local savedOk = (okSave and saved == true)
		debugLog("attach dvar xp ahead dvar=" .. tostring(dvarXp) .. " file=" .. tostring(fileXp) .. " saved=" .. tostring(savedOk))
		if savedOk then
			fileXp = dvarXp
		end
	end

	local baselineXp = fileXp
	if baselineXp == nil then
		baselineXp = currentXp
	end
	if dvarXp ~= nil and dvarXp > baselineXp then
		baselineXp = dvarXp
	end

	if currentXp <= 0 and baselineXp ~= nil then
		currentXp = baselineXp
	end
	Leveling.loadWeaponXpTable(true)
	Leveling.loadWeaponKillsTable(true)
	Leveling.loadChallengeTable(true)
	refreshWeaponOverrides()
	debugLog("attach hasCurrent=" .. tostring(hasCurrent) .. " current=" .. toInteger(currentValue, 0) .. " file=" .. tostring(fileXp) .. " dvar=" .. tostring(dvarXp) .. " baseline=" .. tostring(baselineXp))
	-- Baseline the "already saved" value from the file, not the live model: the model can
	-- transiently reset to 0 at spawn before the server resends the saved XP.
	state.persistedXp = fileXp ~= nil and fileXp or (baselineXp or currentXp)
	state.lastSavedToDiskXp = fileXp
	Leveling.applyXp(currentXp)
	state.lastServerXp = currentXp
	state.weaponAwardArmed = (fileXp ~= nil) or (currentXp > 0)
	local subscribed = pcall(element.subscribeToModel, element, xpModel, onXpModelUpdated)

	local weaponModel = Engine.GetModel(model, "weaponItemIndex")
	if weaponModel ~= nil then
		local okWv, wv = pcall(Engine.GetModelValue, weaponModel)
		if okWv and wv ~= nil then
			wv = toInteger(wv, -1)
			if wv >= 0 then state.lastWeaponItem = wv end
		end
		pcall(element.subscribeToModel, element, weaponModel, function(wm)
			local ok2, value = pcall(Engine.GetModelValue, wm)
			if ok2 and value ~= nil then
				value = toInteger(value, -1)
				if value >= 0 then state.lastWeaponItem = value end
			end
		end)
	end

	local killOk = false
	pcall(function()
		local killModel = Engine.GetModel(model, "killCounter")
		if killModel == nil and type(Engine.CreateModel) == "function" then
			local okC, created = pcall(Engine.CreateModel, model, "killCounter")
			if okC then killModel = created end
		end
		if killModel ~= nil then
			local currentKill = tonumber(Engine.GetModelValue(killModel))
			if currentKill == nil and type(Engine.SetModelValue) == "function" then
				pcall(Engine.SetModelValue, killModel, 0)
				currentKill = 0
			end
			state.lastKillCounter = currentKill and math.floor(currentKill + 0.5) or 0
			local function onKillCounterUpdated()
				local ok2, err2 = pcall(function()
					local value = tonumber(Engine.GetModelValue(killModel))
					if value == nil then return end
					value = math.floor(value + 0.5)
					if state.lastKillCounter == nil then state.lastKillCounter = value return end
					if value <= state.lastKillCounter then state.lastKillCounter = value return end
					local delta = value - state.lastKillCounter
					state.lastKillCounter = value
					local weaponItem = nil
					local wm = weaponModel or Engine.GetModel(model, "weaponItemIndex")
					if wm ~= nil then
						local wv = tonumber(Engine.GetModelValue(wm))
						if wv ~= nil then wv = math.floor(wv + 0.5); if wv >= 0 then weaponItem = wv end end
					end
					if weaponItem ~= nil then
						for _ = 1, delta do Leveling.addWeaponKill(weaponItem) end
						debugLog("kill +" .. tostring(delta) .. " weapon=" .. tostring(weaponItem) .. " kills=" .. tostring(Leveling.getWeaponKills(weaponItem)))
					else
						local wi = state.lastWeaponItem
						if wi ~= nil then
							for _ = 1, delta do Leveling.addWeaponKill(wi) end
							debugLog("kill +" .. tostring(delta) .. " weapon=" .. tostring(wi) .. " kills=" .. tostring(Leveling.getWeaponKills(wi)) .. " src=last")
						else
							debugLog("kill +" .. tostring(delta) .. " weapon=nil")
						end
					end
				end)
				if not ok2 then debugLog("kill cb err=" .. tostring(err2)) end
			end
			local subOk = pcall(element.subscribeToModel, element, killModel, onKillCounterUpdated)
			debugLog("kill sub value=" .. tostring(state.lastKillCounter) .. " subOk=" .. tostring(subOk))
			killOk = subOk and true or false
		else
			debugLog("kill model missing")
		end
	end)

	local challengeOk = false
	pcall(function()
		local challengeCounterModel = Engine.GetModel(model, "challengeCounter")
		if challengeCounterModel == nil and type(Engine.CreateModel) == "function" then
			local okC, created = pcall(Engine.CreateModel, model, "challengeCounter")
			if okC then challengeCounterModel = created end
		end
		local challengeIdModel = Engine.GetModel(model, "challengeId")
		if challengeIdModel == nil and type(Engine.CreateModel) == "function" then
			local okC, created = pcall(Engine.CreateModel, model, "challengeId")
			if okC then challengeIdModel = created end
		end
		if challengeCounterModel ~= nil then
			local currentCount = tonumber(Engine.GetModelValue(challengeCounterModel))
			if currentCount == nil and type(Engine.SetModelValue) == "function" then
				pcall(Engine.SetModelValue, challengeCounterModel, 0)
				currentCount = 0
			end
			state.lastChallengeCounter = currentCount and math.floor(currentCount + 0.5) or 0
			local function onChallengeCounterUpdated()
				local ok2, err2 = pcall(function()
					local value = tonumber(Engine.GetModelValue(challengeCounterModel))
					if value == nil then return end
					value = math.floor(value + 0.5)
					if state.lastChallengeCounter == nil then state.lastChallengeCounter = value return end
					if value <= state.lastChallengeCounter then state.lastChallengeCounter = value return end
					local delta = value - state.lastChallengeCounter
					state.lastChallengeCounter = value
					local challengeId = 0
					if challengeIdModel ~= nil then
						local okId, rawId = pcall(Engine.GetModelValue, challengeIdModel)
						if okId and rawId ~= nil then
							challengeId = toInteger(rawId, 0)
						end
					end
					if challengeId > 0 then
						local newCount = Leveling.addChallengeProgress(challengeId, delta)
						debugLog("challenge +" .. tostring(delta) .. " id=" .. tostring(challengeId) .. " count=" .. tostring(newCount))
					else
						debugLog("challenge +" .. tostring(delta) .. " id missing")
					end
				end)
				if not ok2 then debugLog("challenge cb err=" .. tostring(err2)) end
			end
			local subOk = pcall(element.subscribeToModel, element, challengeCounterModel, onChallengeCounterUpdated)
			debugLog("challenge sub value=" .. tostring(state.lastChallengeCounter) .. " subOk=" .. tostring(subOk))
			challengeOk = subOk and true or false
		else
			debugLog("challenge model missing")
		end
	end)
	debugLog("attach subscribed=" .. tostring(subscribed) .. " killSub=" .. tostring(killOk) .. " challengeSub=" .. tostring(challengeOk))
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
			debugLog("token grant failed; will retry err=" .. tostring(newTotal))
		end
	else
		state.lastLevel = level
		debugLog("token grant skipped: CustomMenus unavailable")
	end
end

function Leveling.reportXp(value, opts)
	if state.applying then
		return
	end
	-- opts.skipWeaponXp: persist a mission-end/total reconciliation without
	-- treating the whole jump as weapon XP (campaign completion bonuses are not
	-- earned with the equipped weapon).
	local skipWeaponXp = type(opts) == "table" and opts.skipWeaponXp == true
	local current = clampXp(value)
	pcall(noteLevelForTokens, current)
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

	local previous = state.persistedXp
	local gain = 0
	if previous ~= nil and current > previous then
		gain = current - previous
	end

	-- Persist XP first. Do not advance persistedXp unless save succeeds; otherwise
	-- the next poll/model update can retry (mission-end timing can miss a save).
	local savedOk = false
	if state.lastSavedToDiskXp == current then
		savedOk = true
	else
		local okSave, saved = pcall(Leveling.saveXp, current)
		savedOk = (okSave and saved == true)
		if not savedOk then
			local okRetry, retrySaved = pcall(Leveling.saveXp, current)
			savedOk = (okRetry and retrySaved == true)
			debugLog("report xp retry " .. tostring(previous) .. "->" .. tostring(current) .. " saved=" .. tostring(savedOk))
		end
		if savedOk then
			state.lastSavedToDiskXp = current
		end
	end
	debugLog("report xp=" .. tostring(previous) .. "->" .. tostring(current) .. " saved=" .. tostring(savedOk))

	if not savedOk then
		-- Keep previous persistedXp so future refreshes retry.
		state.lastServerXp = current
		return
	end

	state.persistedXp = current
	state.lastServerXp = current

	if gain > 0 and not skipWeaponXp then
		if state.weaponAwardArmed then
			local weaponItem = nil
			pcall(function()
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
			end)
			if weaponItem ~= nil then
				debugLog("weapon xp gain=" .. gain .. " item=" .. weaponItem)
				pcall(Leveling.addWeaponXp, gain, weaponItem)
			else
				debugLog("weapon xp gain skipped: no weapon item index")
			end
		else
			state.weaponAwardArmed = true
			debugLog("weapon xp baseline armed at xp=" .. current)
		end

		-- Save XP again after weapon XP work. Some native save paths rewrite the
		-- whole save file; a later weaponXP save must not leave XP stale.
		local okSave2, saved2 = pcall(Leveling.saveXp, current)
		if okSave2 and saved2 == true then
			state.lastSavedToDiskXp = current
		else
			local okRetry2, retrySaved2 = pcall(Leveling.saveXp, current)
			if okRetry2 and retrySaved2 == true then
				state.lastSavedToDiskXp = current
			else
				debugLog("report xp post-weapon save failed xp=" .. tostring(current))
			end
		end
	end
end

function Leveling.getLastXp()
	if state.lastServerXp ~= nil then
		return state.lastServerXp
	end
	return state.persistedXp or 0
end

Leveling.init = Leveling.attachPersistence

return Leveling
