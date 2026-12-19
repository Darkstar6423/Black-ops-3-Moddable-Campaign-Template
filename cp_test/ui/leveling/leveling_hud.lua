local BAR_W = 292
local BAR_X = -(BAR_W / 2)
local BAR_Y = -45
local BAR_H = 7

local Leveling = CPLeveling
if type(Leveling) ~= "table" then
	local ok = pcall(require, "ui.leveling.leveling")
	if ok then
		Leveling = CPLeveling
	end
end
if type(Leveling) ~= "table" then
	return false
end

require("ui.leveling.custom_menus")

local ENABLE_HUD_INJECTION = false
local ENABLE_HUD_INJECTION_CALLS = false
local ENABLE_MENU_CREATE_WRAPPERS = false
local ENABLE_MENU_BUILDER_WRAPPERS = false
local ENABLE_DEMOUTILITY_WRAPPER = false
local ENABLE_PAUSE_OVERRIDES = true
local lastDebugXp = nil
local lastModelXp = nil
local lastDvarXp = nil
local lastKitCount = nil

local function debugHud(message)
	if CampaignRank ~= nil and type(CampaignRank.Debug) == "function" then
		pcall(CampaignRank.Debug, "hud " .. tostring(message))
	end
end

debugHud("loaded")

local function getOrCreateControllerModel(name)
	local okController, controller = pcall(Engine.GetModelForController, 0)
	if not okController or controller == nil then
		return nil
	end
	local okModel, model = pcall(Engine.GetModel, controller, name)
	if okModel and model ~= nil then
		return model
	end
	local okCreate, created = pcall(Engine.CreateModel, controller, name)
	if okCreate then
		return created
	end
	return nil
end

local function refreshTokenModel(value)
	local unlockModel = getOrCreateControllerModel("unlockTokensCount")
	if unlockModel ~= nil then
		pcall(Engine.SetModelValue, unlockModel, value)
	end

	local permanentModel = getOrCreateControllerModel("permanentUnlockTokensCount")
	if permanentModel ~= nil then
		pcall(Engine.SetModelValue, permanentModel, value)
	end
end

local function syncFabricationKits()
	if CampaignRank == nil or type(CampaignRank.LoadKits) ~= "function" then
		return
	end

	local okSaved, saved = pcall(CampaignRank.LoadKits)
	if not okSaved or saved == nil then
		return
	end
	local kits = math.floor(tonumber(saved) or 0)
	if kits < 0 then
		kits = 0
	end

	refreshTokenModel(kits)

	if kits ~= lastKitCount then
		lastKitCount = kits
		if type(CampaignRank.Debug) == "function" then
			pcall(CampaignRank.Debug, "kits saved=" .. kits)
		end
	end
end

local MENU_NAMES = {
	"StartMenu_Main",
	"chooseClass",
	"ChooseClass",
	"ChooseClass_InGame",
	"CustomClass",
	"CybercoreSelectionMenu",
	"CybercoreUpgrade",
	"CreateAClassSettings",
	"CACWaitMenu"
}

local menuOverlayActive = false
local menuOverlayKits = nil
local menuOverlaySettleTicks = 0
local getLevelingValue
local applyMenuXpModels = function(controller)
end

local function savedKitCount()
	if CampaignRank == nil or type(CampaignRank.LoadKits) ~= "function" then
		return nil
	end
	local ok, saved = pcall(CampaignRank.LoadKits)
	if not ok or saved == nil then
		return nil
	end
	local kits = math.floor(tonumber(saved) or 0)
	if kits < 0 then
		kits = 0
	end
	return kits
end

local function findActiveMenu()
	if LUI == nil or LUI.roots == nil then
		return nil
	end
	local okRoot, root = pcall(function()
		return LUI.roots["UIRoot0"]
	end)
	if not okRoot or root == nil then
		return nil
	end

	local stack = {}
	table.insert(stack, { root, 0 })
	local visited = 0
	while #stack > 0 and visited < 256 do
		local entry = table.remove(stack)
		local node = entry[1]
		local depth = entry[2]
		visited = visited + 1

		local okId, id = pcall(function()
			return node.id
		end)
		local okName, name = pcall(function()
			return node.menuName
		end)
		for index = 1, #MENU_NAMES do
			local target = MENU_NAMES[index]
			local idMatch = okId and type(id) == "string" and (id == target or id == "Menu." .. target)
			local nameMatch = okName and type(name) == "string" and name == target
			if idMatch or nameMatch then
				return target
			end
		end

		if depth < 5 then
			local okChild, child = pcall(function()
				return node:getFirstChild()
			end)
			if okChild then
				local sibling = child
				local siblingCount = 0
				while sibling ~= nil and siblingCount < 64 do
					siblingCount = siblingCount + 1
					table.insert(stack, { sibling, depth + 1 })
					local okNext, nextSibling = pcall(function()
						return sibling:getNextSibling()
					end)
					if not okNext then
						break
					end
					sibling = nextSibling
				end
			end
		end
	end
	return nil
end

local function modelKitCount()
	local model = getOrCreateControllerModel("unlockTokensCount")
	if model == nil then
		return nil
	end
	local ok, value = pcall(Engine.GetModelValue, model)
	if not ok or value == nil then
		return nil
	end
	return math.floor(tonumber(value) or 0)
end

local function effectiveXp()
	local modelValue = tonumber(getLevelingValue("xp", nil))
	local modelXp = nil
	if modelValue ~= nil and modelValue >= 0 then
		modelXp = math.floor(modelValue)
	end
	local lastXp = nil
	if type(Leveling.getLastXp) == "function" then
		local ok, value = pcall(Leveling.getLastXp)
		if ok and type(value) == "number" and value >= 0 then
			lastXp = math.floor(value)
		end
	end
	-- The server mirrors its live XP into this dvar. Reading it here keeps saving
	-- working even if a clientfield update is missed.
	local dvarXp = nil
	if Engine ~= nil then
		if type(Engine.DvarInt) == "function" then
			local ok, value = pcall(Engine.DvarInt, nil, "cp_test_leveling_xp")
			if ok then
				local number = tonumber(value)
				if number ~= nil and number >= 0 then
					dvarXp = math.floor(number)
				end
			end
		end
		if type(Engine.DvarString) == "function" then
			local ok, value = pcall(Engine.DvarString, nil, "cp_test_leveling_xp")
			if ok then
				local number = tonumber(value)
				if number ~= nil and number >= 0 and (dvarXp == nil or number > dvarXp) then
					dvarXp = math.floor(number)
				end
			end
		end
		if dvarXp ~= nil and dvarXp ~= lastDvarXp then
			lastDvarXp = dvarXp
			debugHud("dvar xp=" .. dvarXp)
		end
	end
	local bestXp = modelXp
	if lastXp ~= nil and (bestXp == nil or lastXp > bestXp) then
		bestXp = lastXp
	end
	if dvarXp ~= nil and (bestXp == nil or dvarXp > bestXp) then
		bestXp = dvarXp
	end
	modelXp = bestXp
	if modelXp ~= nil then
		if modelXp ~= lastModelXp then
			lastModelXp = modelXp
			debugHud("model xp=" .. modelXp)
		end
		return modelXp
	end
	if lastXp ~= nil then
		return lastXp
	end
	if type(Leveling.loadXp) == "function" then
		local ok, value = pcall(Leveling.loadXp)
		if ok and type(value) == "number" and value >= 0 then
			return math.floor(value)
		end
	end
	return 0
end

local function menuInfoXp()
	return effectiveXp()
end

local function levelCap()
	if type(Leveling.getLevelCap) == "function" then
		local ok, value = pcall(Leveling.getLevelCap)
		if ok and type(value) == "number" and value > 0 then
			return value
		end
	end
	return Leveling.LEVEL_CAP
end

local function updateMenuOverlay(HudRef)
	local activeMenu = findActiveMenu()
	if activeMenu == nil then
		if menuOverlayActive then
			menuOverlayActive = false
			menuOverlayKits = nil
			debugHud("menu overlay off")
		end
		if HudRef ~= nil and HudRef.Leveling ~= nil and HudRef.Leveling.menuInfo ~= nil then
			pcall(function()
				HudRef.Leveling.menuInfo:setAlpha(0)
			end)
		end
		return
	end

	if not menuOverlayActive then
		menuOverlayActive = true
		menuOverlayKits = savedKitCount()
		menuOverlaySettleTicks = 4
		if menuOverlayKits ~= nil then
			pcall(refreshTokenModel, menuOverlayKits)
		end
		debugHud("menu overlay on " .. activeMenu)
	end

	pcall(applyMenuXpModels, 0)

	if menuOverlaySettleTicks > 0 then
		menuOverlaySettleTicks = menuOverlaySettleTicks - 1
		if menuOverlayKits ~= nil then
			pcall(refreshTokenModel, menuOverlayKits)
		end
	else
		local liveKits = modelKitCount()
		if liveKits ~= nil and menuOverlayKits ~= nil and liveKits ~= menuOverlayKits then
			if liveKits < menuOverlayKits then
				pcall(CampaignRank.SaveKits, liveKits)
				debugHud("kits spent=" .. liveKits)
			end
			menuOverlayKits = liveKits
		end
	end

	if HudRef ~= nil and HudRef.Leveling ~= nil and HudRef.Leveling.menuInfo ~= nil then
		local xp = menuInfoXp()
		local info = Leveling.getInfo(xp)
		local kits = menuOverlayKits or savedKitCount() or 0
		pcall(function()
			HudRef.Leveling.menuInfo:setText("LEVEL " .. info.level .. "  XP " .. xp .. "  KITS " .. kits)
			HudRef.Leveling.menuInfo:setAlpha(1)
		end)
	end
end

local function getLevelingModel(name)
	local root = Leveling.getModel()
	if root == nil then
		return nil
	end
	local ok, model = pcall(Engine.GetModel, root, name)
	if not ok then
		return nil
	end
	return model
end

getLevelingValue = function(name, fallback)
	local model = getLevelingModel(name)
	if model == nil then
		return fallback
	end
	local ok, value = pcall(Engine.GetModelValue, model)
	if not ok or value == nil then
		return fallback
	end
	return value
end

local function subscribeElement(element, model, callback)
	element:subscribeToModel(model, callback)
end

local function watchLevelingValue(element, name, callback)
	local model = getLevelingModel(name)
	if model == nil then
		return false
	end
	return pcall(subscribeElement, element, model, callback)
end

local function setBarProgress(HudRef, progress)
	local bar = HudRef.Leveling.barFill
	if bar == nil then
		return
	end
	local ratio = tonumber(progress) or 0
	if ratio < 0 then
		ratio = 0
	elseif ratio > 1 then
		ratio = 1
	end
	bar:setLeftRight(false, false, BAR_X, BAR_X + (BAR_W * ratio))
end

local function popChallengeNotification()
	if type(CP_PopChallengeNotification) == "function" then
		local ok, item = pcall(CP_PopChallengeNotification)
		if ok then
			return item
		end
	end
	return nil
end

local function showChallengeBanner(HudRef, item)
	if HudRef == nil or HudRef.Leveling == nil or HudRef.Leveling.challengeBanner == nil then
		return
	end
	local banner = HudRef.Leveling.challengeBanner
	local line = HudRef.Leveling.challengeBannerText
	local sub = HudRef.Leveling.challengeBannerSubText
	local icon = HudRef.Leveling.challengeBannerIcon
	local name = "Challenge Complete"
	local image = "uie_t7_hud_notficationhighlight"
	if type(item) == "table" then
		if item.name ~= nil then name = tostring(item.name) end
		if item.icon ~= nil and tostring(item.icon) ~= "" then image = tostring(item.icon) end
	elseif item ~= nil then
		name = tostring(item)
	end
	pcall(function()
		line:setText(name)
		sub:setText("CHALLENGE COMPLETE")
		if HudRef.Leveling.challengeBannerBg ~= nil then
			HudRef.Leveling.challengeBannerBg:setAlpha(0.75)
		end
		if icon ~= nil and RegisterImage ~= nil then
			icon:setImage(RegisterImage(image))
		end
		-- Slide/fade in from slightly offscreen right (BO3-style linear tween).
		banner:completeAnimation()
		banner:setLeftRight(false, true, -390, 10)
		banner:setAlpha(0)
		banner:beginAnimation("cp_challenge_in", 180, false, false, CoD.TweenType.Linear)
		banner:setLeftRight(false, true, -430, -30)
		banner:setAlpha(1)
	end)
	if HudRef.Leveling.bannerTimer ~= nil then
		pcall(HudRef.Leveling.bannerTimer.close, HudRef.Leveling.bannerTimer)
		HudRef.Leveling.bannerTimer = nil
	end
	pcall(function()
		local t = LUI.UITimer.new(3000, "cp_challenge_banner_hide")
		HudRef.Leveling.bannerTimer = t
		HudRef:addElement(t)
	end)
end

local function pollChallengeBanner(HudRef)
	if HudRef == nil or HudRef.Leveling == nil then
		return
	end
	if HudRef.Leveling.challengeBanner ~= nil then
		local alpha = 0
		pcall(function()
			alpha = tonumber(HudRef.Leveling.challengeBanner:getAlpha()) or 0
		end)
		if alpha > 0 then
			return
		end
	end
	local item = popChallengeNotification()
	if type(item) == "table" and item.name ~= nil then
		showChallengeBanner(HudRef, item)
	end
end

-- Collectibles: GSC signals pickups through the cp_test_collectible_pickup
-- dvar; Lua persists them in the text save (pseudo-challenge ids) and
-- publishes per-map ownership masks for GSC to mirror into stock storage.
local lastCollectibleSeq = nil

local STOCK_CP_MAPS = {
	"cp_mi_eth_prologue",
	"cp_mi_cairo_aquifer",
	"cp_mi_cairo_infection",
	"cp_mi_cairo_infection2",
	"cp_mi_cairo_infection3",
	"cp_mi_cairo_lotus",
	"cp_mi_cairo_lotus2",
	"cp_mi_cairo_lotus3",
	"cp_mi_cairo_ramses",
	"cp_mi_sing_sgen",
	"cp_mi_sing_vengeance",
	"cp_mi_sing_blackstation",
	"cp_mi_sing_biodomes",
	"cp_mi_zurich_newworld",
	"cp_mi_zurich_coalescence",
	"cp_sh_mobile",
}

local function collectibleMapNames()
	local names = {}
	local seen = {}
	local function add(name)
		if type(name) == "string" and name ~= "" and seen[name] ~= true then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	for i = 1, #STOCK_CP_MAPS do
		add(STOCK_CP_MAPS[i])
	end
	if Engine ~= nil and type(Engine.GetCurrentMap) == "function" then
		local ok, current = pcall(Engine.GetCurrentMap)
		if ok then
			add(current)
		end
	end
	if Engine ~= nil and type(Engine.Mods_Lists_GetInfoEntries) == "function" and LuaEnums ~= nil and LuaEnums.USERMAP_BASE_PATH ~= nil then
		local okCount, count = pcall(Engine.Mods_Lists_GetInfoEntriesCount, LuaEnums.USERMAP_BASE_PATH)
		if okCount and type(count) == "number" and count > 0 then
			local okList, entries = pcall(Engine.Mods_Lists_GetInfoEntries, LuaEnums.USERMAP_BASE_PATH, 0, count)
			if okList and type(entries) == "table" then
				for i = 1, #entries do
					local entry = entries[i]
					if type(entry) == "table" then
						local nm = entry.internalName or entry.internalname or entry.ugcName or entry.name
						if type(nm) == "string" and string.sub(nm, 1, 3) == "cp_" then
							add(nm)
						end
					end
				end
			end
		end
	end
	return names
end

local function publishCollectibles()
	if type(Leveling.getCollectiblesMask) ~= "function" or Engine == nil or type(Engine.SetDvar) ~= "function" then
		return
	end
	local parts = {}
	local maps = collectibleMapNames()
	for i = 1, #maps do
		local mask = Leveling.getCollectiblesMask(maps[i])
		if mask > 0 then
			parts[#parts + 1] = maps[i] .. "=" .. tostring(mask)
		end
	end
	local joined = table.concat(parts, ",")
	pcall(Engine.SetDvar, "cp_test_collectibles_published", joined)
end

local function pollCollectibles()
	if Engine == nil or type(Engine.DvarString) ~= "function" then
		return
	end
	local raw = nil
	pcall(function() raw = Engine.DvarString(nil, "cp_test_collectible_pickup") end)
	if type(raw) == "string" and raw ~= "" then
		local mapName, indexText, seqText = string.match(raw, "^([^|]+)|(%d+)|(%d+)$")
		local seq = tonumber(seqText)
		if mapName ~= nil and seq ~= nil and seq ~= lastCollectibleSeq then
			lastCollectibleSeq = seq
			local index = tonumber(indexText) or 0
			if type(Leveling.saveCollectible) == "function" then
				local ok = Leveling.saveCollectible(mapName, index)
				if ok then
					publishCollectibles()
				end
			end
		end
	end
	local current = nil
	pcall(function() current = Engine.DvarString(nil, "cp_test_collectibles_published") end)
	if current == nil or current == "" then
		publishCollectibles()
	end
end

local function refresh(HudRef)
	if HudRef.Leveling == nil then
		return
	end
	syncFabricationKits()
	if LUI ~= nil and LUI.__cp_accolades_menu_hooked ~= true and type(CP_InstallAccoladesMenuHook) == "function" then
		pcall(CP_InstallAccoladesMenuHook)
	end
	-- Stock datasource registration (Barracks load) can overwrite our
	-- challenge/medal datasource tables after install; restore them.
	if type(DataSources) == "table" and CP_ChallengeInfoDatasource ~= nil
		and DataSources.MissionRecordVaultChallengeInfo ~= CP_ChallengeInfoDatasource
		and type(CP_InstallChallengeAccoladesDatasource) == "function" then
		pcall(CP_InstallChallengeAccoladesDatasource)
	end
	if type(DataSources) == "table" and type(DataSources.AARMedalsList) == "table"
		and DataSources.AARMedalsList.__cp_challenge_override ~= true
		and type(ensureChallengeMedalsDatasource) == "function" then
		pcall(ensureChallengeMedalsDatasource)
	end
	if type(DataSources) == "table" and type(DataSources.MedalCaseList) == "table"
		and DataSources.MedalCaseList.__cp_challenge_override ~= true
		and type(CP_InstallMedalCaseDatasource) == "function" then
		pcall(CP_InstallMedalCaseDatasource)
	end

	if type(CP_InstallDatasourcePrepareTracer) == "function" then
		pcall(CP_InstallDatasourcePrepareTracer)
	end
	pcall(pollCollectibles)
	-- Dvars reset on level load; keep the purchased-items list published so
	-- the GSC spawn grants (cybercores/rigs) can read it after a transition.
	if type(CP_PublishPurchasedItems) == "function" and Engine ~= nil and type(Engine.DvarString) == "function" then
		local current = nil
		pcall(function() current = Engine.DvarString(nil, "cp_test_purchased_items") end)
		if current == nil or current == "" then
			pcall(CP_PublishPurchasedItems)
		end
	end
	-- Publish challenge completion totals for CSC helpers.
	if type(CP_PublishChallengeCompletion) == "function" then
		pcall(CP_PublishChallengeCompletion)
	end
	local xp = effectiveXp()
	if xp ~= lastDebugXp then
		lastDebugXp = xp
		if CampaignRank ~= nil and type(CampaignRank.Debug) == "function" then
			pcall(CampaignRank.Debug, "hud xp=" .. xp)
		end
	end
	if type(Leveling.reportXp) == "function" then
		pcall(Leveling.reportXp, xp)
	end
	local info = Leveling.getInfo(xp)
	local playerLevel = info.level
	local into = info.into
	local needed = info.needed
	local isMax = info.isMax or playerLevel >= levelCap() or needed <= 0
	if isMax then
		HudRef.Leveling.text:setText("LEVEL " .. playerLevel .. "  MAX")
		setBarProgress(HudRef, 1)
		pcall(pollChallengeBanner, HudRef)
		return
	end

	HudRef.Leveling.text:setText("LEVEL " .. playerLevel)
	setBarProgress(HudRef, into / needed)
	pcall(pollChallengeBanner, HudRef)
end

local function createLevelingElements(HudRef)
	debugHud("elements begin")
	if HudRef == nil or HudRef.Leveling ~= nil then
		return
	end
	HudRef.Leveling = {}

	HudRef.Leveling.background = LUI.UIImage.new()
	HudRef.Leveling.background:setLeftRight(false, false, BAR_X - 10, BAR_X + BAR_W + 10)
	HudRef.Leveling.background:setTopBottom(false, true, -76, -30)
	HudRef.Leveling.background:setRGB(0, 0, 0)
	HudRef.Leveling.background:setAlpha(0)
	HudRef:addElement(HudRef.Leveling.background)

	HudRef.Leveling.text = LUI.UIText.new()
	HudRef.Leveling.text:setLeftRight(false, false, BAR_X, BAR_X + BAR_W)
	HudRef.Leveling.text:setTopBottom(false, true, -70, -50)
	HudRef.Leveling.text:setTTF("fonts/default.ttf")
	HudRef.Leveling.text:setAlignment(Enum.LUIAlignment.LUI_ALIGNMENT_CENTER)
	HudRef.Leveling.text:setText("")
	HudRef.Leveling.text:setAlpha(1)
	HudRef:addElement(HudRef.Leveling.text)

	HudRef.Leveling.barTrack = LUI.UIImage.new()
	HudRef.Leveling.barTrack:setLeftRight(false, false, BAR_X, BAR_X + BAR_W)
	HudRef.Leveling.barTrack:setTopBottom(false, true, BAR_Y, BAR_Y + BAR_H)
	HudRef.Leveling.barTrack:setRGB(0.08, 0.08, 0.08)
	HudRef.Leveling.barTrack:setAlpha(0.85)
	HudRef:addElement(HudRef.Leveling.barTrack)

	HudRef.Leveling.barFill = LUI.UIImage.new()
	HudRef.Leveling.barFill:setLeftRight(false, false, BAR_X, BAR_X)
	HudRef.Leveling.barFill:setTopBottom(false, true, BAR_Y, BAR_Y + BAR_H)
	HudRef.Leveling.barFill:setRGB(1, 0.72, 0.08)
	HudRef.Leveling.barFill:setAlpha(1)
	HudRef:addElement(HudRef.Leveling.barFill)

	HudRef.Leveling.menuInfo = LUI.UIText.new()
	HudRef.Leveling.menuInfo:setLeftRight(false, false, -320, 320)
	HudRef.Leveling.menuInfo:setTopBottom(false, true, -110, -88)
	HudRef.Leveling.menuInfo:setTTF("fonts/default.ttf")
	HudRef.Leveling.menuInfo:setAlignment(Enum.LUIAlignment.LUI_ALIGNMENT_CENTER)
	HudRef.Leveling.menuInfo:setRGB(1, 1, 1)
	HudRef.Leveling.menuInfo:setAlpha(0)
	HudRef.Leveling.menuInfo:setText("")
	HudRef:addElement(HudRef.Leveling.menuInfo)

	-- Simple challenge-complete banner (top-right), fed by custom_menus.lua reward hook queue.
	HudRef.Leveling.challengeBanner = LUI.UIElement.new()
	HudRef.Leveling.challengeBanner:setLeftRight(false, true, -430, -30)
	HudRef.Leveling.challengeBanner:setTopBottom(true, false, 90, 152)
	HudRef.Leveling.challengeBanner:setAlpha(0)
	HudRef:addElement(HudRef.Leveling.challengeBanner)

	HudRef.Leveling.challengeBannerBg = LUI.UIImage.new()
	HudRef.Leveling.challengeBannerBg:setLeftRight(true, true, 0, 0)
	HudRef.Leveling.challengeBannerBg:setTopBottom(true, true, 0, 0)
	HudRef.Leveling.challengeBannerBg:setRGB(0, 0, 0)
	HudRef.Leveling.challengeBannerBg:setAlpha(0.75)
	HudRef.Leveling.challengeBanner:addElement(HudRef.Leveling.challengeBannerBg)

	HudRef.Leveling.challengeBannerIcon = LUI.UIImage.new()
	HudRef.Leveling.challengeBannerIcon:setLeftRight(true, false, 10, 58)
	HudRef.Leveling.challengeBannerIcon:setTopBottom(true, false, 7, 55)
	HudRef.Leveling.challengeBannerIcon:setAlpha(1)
	HudRef.Leveling.challengeBannerIcon:setImage(RegisterImage("uie_t7_hud_notficationhighlight"))
	HudRef.Leveling.challengeBanner:addElement(HudRef.Leveling.challengeBannerIcon)

	HudRef.Leveling.challengeBannerSubText = LUI.UIText.new()
	HudRef.Leveling.challengeBannerSubText:setLeftRight(true, true, 68, -12)
	HudRef.Leveling.challengeBannerSubText:setTopBottom(true, false, 10, 28)
	HudRef.Leveling.challengeBannerSubText:setTTF("fonts/default.ttf")
	HudRef.Leveling.challengeBannerSubText:setAlignment(Enum.LUIAlignment.LUI_ALIGNMENT_LEFT)
	HudRef.Leveling.challengeBannerSubText:setRGB(1, 0.86, 0.2)
	HudRef.Leveling.challengeBannerSubText:setAlpha(1)
	HudRef.Leveling.challengeBannerSubText:setText("CHALLENGE COMPLETE")
	HudRef.Leveling.challengeBanner:addElement(HudRef.Leveling.challengeBannerSubText)

	HudRef.Leveling.challengeBannerText = LUI.UIText.new()
	HudRef.Leveling.challengeBannerText:setLeftRight(true, true, 68, -12)
	HudRef.Leveling.challengeBannerText:setTopBottom(true, false, 30, 52)
	HudRef.Leveling.challengeBannerText:setTTF("fonts/default.ttf")
	HudRef.Leveling.challengeBannerText:setAlignment(Enum.LUIAlignment.LUI_ALIGNMENT_LEFT)
	HudRef.Leveling.challengeBannerText:setRGB(1, 1, 1)
	HudRef.Leveling.challengeBannerText:setAlpha(1)
	HudRef.Leveling.challengeBannerText:setText("")
	HudRef.Leveling.challengeBanner:addElement(HudRef.Leveling.challengeBannerText)

	local function onLevelingChange()
		refresh(HudRef)
	end

	local function onLevelingEvent()
		refresh(HudRef)
	end

	local function addRefreshTimer()
		HudRef:addElement(LUI.UITimer.new(250, "leveling_refresh"))
	end

	local function onMenuPoll()
		updateMenuOverlay(HudRef)
	end

	local function addMenuTimer()
		HudRef:addElement(LUI.UITimer.new(250, "leveling_menu_poll"))
	end

	local function onChallengeBannerHide()
		if HudRef ~= nil and HudRef.Leveling ~= nil and HudRef.Leveling.challengeBanner ~= nil then
			pcall(function()
				local banner = HudRef.Leveling.challengeBanner
				banner:completeAnimation()
				banner:beginAnimation("cp_challenge_out", 180, false, false, CoD.TweenType.Linear)
				banner:setLeftRight(false, true, -390, 10)
				banner:setAlpha(0)
			end)
		end
		if HudRef ~= nil and HudRef.Leveling ~= nil and HudRef.Leveling.bannerTimer ~= nil then
			pcall(HudRef.Leveling.bannerTimer.close, HudRef.Leveling.bannerTimer)
			HudRef.Leveling.bannerTimer = nil
		end
	end

	HudRef:registerEventHandler(Leveling.EVENT_UPDATE, onLevelingEvent)
	HudRef:registerEventHandler("leveling_refresh", onLevelingEvent)
	HudRef:registerEventHandler("leveling_menu_poll", onMenuPoll)
	HudRef:registerEventHandler("cp_challenge_banner_hide", onChallengeBannerHide)
	pcall(addRefreshTimer)
	pcall(addMenuTimer)

	watchLevelingValue(HudRef, "xp", onLevelingChange)
	watchLevelingValue(HudRef, "playerLevel", onLevelingChange)
	watchLevelingValue(HudRef, "into", onLevelingChange)
	watchLevelingValue(HudRef, "needed", onLevelingChange)
	watchLevelingValue(HudRef, "remaining", onLevelingChange)
	watchLevelingValue(HudRef, "progress", onLevelingChange)

	local function onClose(element)
		if element == nil or element.Leveling == nil then
			return
		end
		pcall(function()
			local xp = effectiveXp()
			if type(Leveling.reportXp) == "function" then
				-- Menu close is a reconciliation point, not a weapon-XP award.
				Leveling.reportXp(xp, { skipWeaponXp = true })
			end
		end)
		if element.Leveling.bannerTimer ~= nil then
			pcall(element.Leveling.bannerTimer.close, element.Leveling.bannerTimer)
			element.Leveling.bannerTimer = nil
		end
		local children = {
			element.Leveling.background,
			element.Leveling.text,
			element.Leveling.barTrack,
			element.Leveling.barFill,
			element.Leveling.menuInfo,
			element.Leveling.challengeBanner,
		}
		for i = 1, #children do
			local child = children[i]
			if child ~= nil then
				pcall(child.close, child)
			end
		end
	end
	pcall(LUI.OverrideFunction_CallOriginalSecond, HudRef, "close", onClose)

	Leveling.init(HudRef)
	refresh(HudRef)
	if type(CP_PublishPurchasedItems) == "function" then
		pcall(CP_PublishPurchasedItems)
	end
	debugHud("elements done")
end

function LUI.createMenu.LevelingHUD(InstanceRef)
	debugHud("menu create begin")
	local HudRef = CoD.Menu.NewForUIEditor("LevelingHUD")
	if PreLoadFunc then
		pcall(PreLoadFunc, HudRef, InstanceRef)
	end
	HudRef.soundSet = "HUD"
	HudRef:setOwner(InstanceRef)
	HudRef:setLeftRight(true, true, 0, 0)
	HudRef:setTopBottom(true, true, 0, 0)
	HudRef:playSound("menu_open", InstanceRef)
	local modelRoot = Engine.GetModelForController(InstanceRef)
	HudRef.buttonModel = Engine.CreateModel(modelRoot, "LevelingHUD.buttonPrompts")
	debugHud("menu create elements")
	createLevelingElements(HudRef)
	debugHud("menu create events")
	local event = { name = "menu_loaded", controller = InstanceRef }
	HudRef:processEvent(event)
	event = { name = "update_state", menu = HudRef }
	HudRef:processEvent(event)
	debugHud("menu create done")
	return HudRef
end

local function injectIntoHud(HudRef)
	debugHud("inject enter")
	if not ENABLE_HUD_INJECTION then
		return false
	end
	if HudRef == nil or LUI == nil or LUI.UIElement == nil then
		return false
	end

	local Target = HudRef
	if HudRef.T7HudMenuGameMode ~= nil and type(HudRef.T7HudMenuGameMode.addElement) == "function" then
		Target = HudRef.T7HudMenuGameMode
	end
	if type(Target.addElement) ~= "function" then
		return false
	end
	if HudRef.LevelingInjectedHud ~= nil or Target.LevelingInjectedHud ~= nil or Target.Leveling ~= nil then
		return true
	end

	local Widget = LUI.UIElement.new()
	Widget.id = "LevelingHUDInject"
	Widget.soundSet = "default"
	Widget.anyChildUsesUpdateState = false
	Widget:setLeftRight(true, true, 0, 0)
	Widget:setTopBottom(true, true, 0, 0)
	HudRef.LevelingInjectedHud = Widget
	Target.LevelingInjectedHud = Widget
	Target:addElement(Widget)
	debugHud("inject build")
	createLevelingElements(Widget)
	debugHud("inject done")
	return true
end

local function wrapMenuFunction(container, name)
	if container == nil or type(container) ~= "table" or LUI == nil then
		return false
	end
	local wrapKey = name .. "LevelingWrapped"
	if container[wrapKey] == true then
		return false
	end
	local original = container[name]
	if type(original) ~= "function" then
		return false
	end
	container[name] = function(...)
		debugHud("wrap call " .. tostring(name))
		local menu = original(...)
		debugHud("wrap done " .. tostring(name))
		if ENABLE_HUD_INJECTION_CALLS then
			pcall(injectIntoHud, menu)
		end
		return menu
	end
	container[wrapKey] = true
	return true
end

local function hookMenuBuilders()
	if LUI == nil then
		return
	end
	debugHud("hook start")
	if LUI.LevelingHUDWrappersInstalled == true then
		debugHud("hook skip")
		return
	end
	if ENABLE_MENU_CREATE_WRAPPERS then
		pcall(wrapMenuFunction, LUI.createMenu, "T7Hud_CP")
		pcall(wrapMenuFunction, LUI.createMenu, "T7Hud")
		pcall(wrapMenuFunction, LUI.createMenu, "T7HudMenuGameMode")
	end
	if ENABLE_MENU_BUILDER_WRAPPERS and LUI.MenuBuilder ~= nil then
		pcall(wrapMenuFunction, LUI.MenuBuilder.m_types_build, "T7Hud_CP")
		pcall(wrapMenuFunction, LUI.MenuBuilder.m_types_build, "T7Hud")
		pcall(wrapMenuFunction, LUI.MenuBuilder.m_types_build, "T7HudMenuGameMode")
	end
	debugHud("hook done")
	LUI.LevelingHUDWrappersInstalled = true
end

if ENABLE_HUD_INJECTION then
	pcall(hookMenuBuilders)
end

local originalAddHUDWidgets = nil
if CoD ~= nil and CoD.DemoUtility ~= nil and CoD.DemoUtility.LevelingHUDHooked ~= true then
	originalAddHUDWidgets = CoD.DemoUtility.AddHUDWidgets
end

local function callOriginalAddHUDWidgets(...)
	if originalAddHUDWidgets == nil then
		return
	end
	return originalAddHUDWidgets(...)
end

local hookPauseMenuHooks

local function addHUDWidgets(...)
	debugHud("demo call")
	pcall(hookPauseMenuHooks)
	local result = callOriginalAddHUDWidgets(...)
	if ENABLE_HUD_INJECTION_CALLS then
		pcall(injectIntoHud, select(1, ...))
	end
	return result
end

if ENABLE_DEMOUTILITY_WRAPPER and CoD ~= nil and CoD.DemoUtility ~= nil and type(originalAddHUDWidgets) == "function" and CoD.DemoUtility.LevelingHUDHooked ~= true then
	CoD.DemoUtility.AddHUDWidgets = addHUDWidgets
	CoD.DemoUtility.LevelingHUDHooked = true
end

local pauseMenuControllers = {}

local function pauseMenuXp()
	return effectiveXp()
end

local function setPauseMenuModelValue(model, value)
	if model == nil then
		return
	end
	pcall(Engine.SetModelValue, model, value)
end

local function getPauseMenuRankIcon(level)
	local levelNum = math.floor(tonumber(level) or 1)
	if levelNum < 1 then
		levelNum = 1
	end
	local rank = levelNum - 1
	-- Stock XPProgressionBar uses rankIconTable lookup; ProgressBar_Rank applies GetRankIconLarge.
	local iconTable = CoD and CoD.rankIconTable
	local rankIdCol = (CoD and CoD.XPBar and CoD.XPBar.RankIdCol) or 0
	if type(iconTable) == "string" and iconTable ~= "" then
		local ok, icon = pcall(Engine.TableLookup, nil, iconTable, rankIdCol, rank, 1)
		if ok and type(icon) == "string" and icon ~= "" and string.find(icon, "prestige", 1, true) == nil then
			return icon
		end
	end
	local ok, icon = pcall(Engine.GetRankIcon, rank, 0, Enum.eModes.MODE_CAMPAIGN)
	if ok and type(icon) == "string" and icon ~= "" and string.find(icon, "prestige", 1, true) == nil then
		return icon
	end
	ok, icon = pcall(Engine.GetRankIcon, rank, 1, Enum.eModes.MODE_CAMPAIGN)
	if ok and type(icon) == "string" and icon ~= "" then
		return icon
	end
	return ""
end

local function applyPauseMenuModels(controller)
	local xp = pauseMenuXp()
	-- Mission-end campaign XP is awarded after the leveling HUD timer has already
	-- stopped. This pause/end-of-mission screen keeps polling, so persist any live
	-- XP that is ahead of the save file before the level transition discards it.
	if type(Leveling.reportXp) == "function" then
		pcall(Leveling.reportXp, xp, { skipWeaponXp = true })
	end
	local info = Leveling.getInfo(xp)
	local okRoot, root = pcall(Engine.GetModelForController, controller)
	if not okRoot or root == nil then
		return nil
	end
	local okBar, bar = pcall(Engine.CreateModel, root, "XPProgressionBar")
	if not okBar or bar == nil then
		return nil
	end
	local level = info.level
	local remaining = info.remaining
	local progress = info.progress
	local cap = levelCap()
	local isMax = info.isMax or level >= cap or info.needed <= 0
	local nextLevel = isMax and cap or (level + 1)
	local curIcon = getPauseMenuRankIcon(level)
	local nextIcon = getPauseMenuRankIcon(nextLevel)
	if CampaignRank ~= nil and type(CampaignRank.Debug) == "function" then
		pcall(CampaignRank.Debug, "pause xp=" .. tostring(xp) .. " level=" .. tostring(level) .. " next=" .. tostring(nextLevel) .. " cap=" .. tostring(cap) .. " curIcon=" .. tostring(curIcon) .. " nextIcon=" .. tostring(nextIcon))
	end
	local function setBar(name, value)
		local okM, m = pcall(Engine.CreateModel, bar, name)
		if okM and m ~= nil then
			pcall(Engine.SetModelValue, m, value)
		end
	end
	setBar("currentRank", level)
	setBar("currentRankIcon", curIcon)
	setBar("nextRank", nextLevel)
	setBar("nextRankIcon", nextIcon)
	setBar("currentXP", xp)
	setBar("xpToNextRank", remaining)
	setBar("progress", progress)
	return info
end

applyMenuXpModels = applyPauseMenuModels

local function addPauseMenuTimer(element, controller)
	if element == nil then
		return
	end
	pcall(function()
		element:addElement(LUI.UITimer.new(1000, "leveling_pause_refresh"))
		element:registerEventHandler("leveling_pause_refresh", function()
			pcall(applyPauseMenuModels, controller)
		end)
	end)
end

local function hookPauseMenuDataSource()
	if LUI == nil or LUI.LevelingPauseDataSourceWrapped == true then
		return
	end
	pcall(require, "ui.uieditor.datasources")
	if DataSources == nil or DataSources.XPProgressionBar == nil then
		return
	end
	local original = DataSources.XPProgressionBar.getModel
	if type(original) ~= "function" then
		return
	end
	DataSources.XPProgressionBar.getModel = function(controller, ...)
		local okCall, model = pcall(original, controller, ...)
		if not okCall then
			error(model, 0)
		end
		if controller ~= nil and pauseMenuControllers[controller] == true then
			pcall(applyPauseMenuModels, controller)
		end
		return model
	end
	LUI.LevelingPauseDataSourceWrapped = true
end

local function hookRankProgressBar()
	if LUI == nil or LUI.LevelingPauseRankBarWrapped == true then
		return
	end
	pcall(require, "ui.uieditor.widgets.Utilities.ProgressBar_Rank")
	if CoD == nil or CoD.ProgressBar_Rank == nil then
		return
	end
	local original = CoD.ProgressBar_Rank.new
	if type(original) ~= "function" then
		return
	end
	CoD.ProgressBar_Rank.new = function(dataSource, controller, ...)
		local okCall, bar = pcall(original, dataSource, controller, ...)
		if not okCall then
			error(bar, 0)
		end
		if controller ~= nil and pauseMenuControllers[controller] == true then
			pcall(applyPauseMenuModels, controller)
			pcall(addPauseMenuTimer, bar, controller)
		end
		return bar
	end
	LUI.LevelingPauseRankBarWrapped = true
end

local function hookStartMenuMain()
	if LUI == nil or LUI.createMenu == nil or LUI.LevelingPauseMenuWrapped == true then
		return
	end
	pcall(require, "ui.uieditor.menus.StartMenu.StartMenu_Main")
	local original = LUI.createMenu.StartMenu_Main
	if type(original) ~= "function" then
		return
	end
	LUI.createMenu.StartMenu_Main = function(controller, ...)
		if controller ~= nil then
			pauseMenuControllers[controller] = true
		end
		local okCall, menu = pcall(original, controller, ...)
		if not okCall then
			if controller ~= nil then
				pauseMenuControllers[controller] = nil
			end
			error(menu, 0)
		end
		if controller ~= nil then
			pcall(applyPauseMenuModels, controller)
		end
		pcall(addPauseMenuTimer, menu, controller)
		pcall(function()
			LUI.OverrideFunction_CallOriginalSecond(menu, "close", function()
				if controller ~= nil then
					pauseMenuControllers[controller] = nil
				end
			end)
		end)
		return menu
	end
	LUI.LevelingPauseMenuWrapped = true
end

hookPauseMenuHooks = function()
	if not ENABLE_PAUSE_OVERRIDES then
		return
	end
	pcall(hookPauseMenuDataSource)
	pcall(hookRankProgressBar)
	pcall(hookStartMenuMain)
end

if ENABLE_PAUSE_OVERRIDES then
	pcall(hookPauseMenuHooks)
end
