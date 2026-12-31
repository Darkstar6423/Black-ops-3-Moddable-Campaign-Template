-- Custom cyber cores, filled from ui/leveling/custom_cores.csv.
-- One row per ability:
--   ability       unique script name (scripts/cp/cp_custom_cores.gsc uses it)
--   id            unique number from 1001 to 9999. Purchases are saved under it,
--                 so never change or reuse one. The upgrade is saved as id + 10000.
--   core          unique core name; every new name adds a tab, in table order
--   core_name     text shown on the tab and the ability wheel
--   slot          root, L1, L2, L3, R1, R2 or R3
--   name, desc, upgrade_desc   text or localized string names (no commas)
--   icon          image name
--   weapon, weapon_pro         gadget weapons for the ability and its upgrade
--                 (empty for a placeholder that does nothing when picked)
--   preview       model shown in the purchase menu, such as
--                 p7_core_t7_cp_hud_ability_icon_overdrive. A model of your own
--                 also needs an xmodel line in core_mod.zone
--   core_icon, core_desc       shown in the loadout's core menu; only the first
--                 row of a core is read
--   outline       button colour in the purchase menu, also from the first row:
--                 control, martial, chaos, or red green blue from 0 to 255,
--                 such as 170 80 255
-- A core shows up in the loadout once one of its abilities is owned.
-- The ability wheel has six buttons, so a seventh ability in a core cannot be
-- picked there.

local Cores = {}

local TABLE_PATH = "ui/leveling/custom_cores.csv"
local FIRST_ID = 1001
local UPGRADE_OFFSET = 10000
local STOCK_CORES = 3
-- The save only holds numbers, so the core equipped in the loadout is kept in
-- its challenge list: this id, with the id of the core's first ability.
local EQUIPPED_KEY = 9001
-- Stands in for a core wherever the loadout menus pass item indexes around.
local CORE_INDEX_OFFSET = 100000
-- Button colours of the stock cores in the purchase menu.
local STOCK_OUTLINES = {
	cybercore_control = { 0.07, 0.78, 0.96 },
	cybercore_martial = { 0.33, 0.76, 0.1 },
	cybercore_chaos = { 0.96, 0.36, 0.07 },
}
local HUD_SENDS = 10
local HUD_SEND_MS = 500
local WHEEL_BUTTONS = 6
local EMPTY_IMAGE = "blacktransparent"
local SLOTS = { "root", "L1", "L2", "L3", "R1", "R2", "R3" }
local PREREQ = { L1 = "root", L2 = "L1", L3 = "L2", R1 = "root", R2 = "R1", R3 = "R2" }

local function debugLog(message)
	if CampaignRank ~= nil and type(CampaignRank.Debug) == "function" then
		pcall(CampaignRank.Debug, message)
	end
end

local function owned(id)
	if CampaignRank == nil or type(CampaignRank.IsPurchasedItem) ~= "function" then
		return false
	end
	local ok, result = pcall(CampaignRank.IsPurchasedItem, id)
	return ok and result == true
end

local function set(parent, name, value)
	local model = Engine.CreateModel(parent, name)
	Engine.SetModelValue(model, value)
	return model
end

local function controllerModel(controller, path)
	return Engine.CreateModel(Engine.GetModelForController(controller), path)
end

-- Returns the stock core whose look to use, and a colour to put over it or nil.
local function parseOutline(text)
	text = string.lower(text)
	if STOCK_OUTLINES["cybercore_" .. text] ~= nil then
		return "cybercore_" .. text, nil
	end
	local color = {}
	for number in string.gmatch(text, "%d+") do
		color[#color + 1] = math.min(tonumber(number), 255) / 255
	end
	if #color == 3 then
		return "cybercore_control", color
	end
	if text ~= "" then
		debugLog("custom core outline not understood: " .. text)
	end
	return "cybercore_control", nil
end

local loaded = nil

function Cores.load()
	if loaded ~= nil then
		return loaded
	end
	local data = { list = {}, byRef = {}, byId = {} }
	local ok, count = pcall(Engine.GetTableRowCount, TABLE_PATH)
	count = ok and tonumber(count) or 0
	if count == 0 then
		-- Not cached: the table may not be loaded yet.
		return data
	end
	for row = 0, count - 1 do
		local function cell(column)
			local okCell, value = pcall(Engine.TableGetColumnValueForRow, TABLE_PATH, row, column)
			return okCell and value ~= nil and tostring(value) or ""
		end
		local item = {
			ability = cell(0), id = tonumber(cell(1)), core = cell(2), coreName = cell(3), slot = cell(4),
			name = cell(5), desc = cell(6), upgradeDesc = cell(7), icon = cell(8), preview = cell(11),
		}
		if item.id ~= nil then
			local validSlot = false
			for _, slot in ipairs(SLOTS) do
				validSlot = validSlot or slot == item.slot
			end
			local core = data.byRef[item.core]
			if item.id < FIRST_ID or item.id >= UPGRADE_OFFSET or data.byId[item.id] ~= nil then
				debugLog("custom core row skipped, bad or repeated id=" .. tostring(item.id))
			elseif item.ability == "" or item.core == "" or not validSlot then
				debugLog("custom core row skipped, bad ability, core or slot id=" .. tostring(item.id))
			elseif core ~= nil and core.slots[item.slot] ~= nil then
				debugLog("custom core row skipped, slot already used id=" .. tostring(item.id))
			else
				if core == nil then
					core = { ref = item.core, name = item.coreName, slots = {}, firstId = item.id, icon = cell(12), desc = cell(13) }
					if core.icon == "" then
						core.icon = item.icon
					end
					core.look, core.color = parseOutline(cell(14))
					data.byRef[item.core] = core
					data.list[#data.list + 1] = core
					core.type = STOCK_CORES + #data.list - 1
				end
				core.slots[item.slot] = item
				data.byId[item.id] = item
			end
		end
	end
	loaded = data
	debugLog("custom cores loaded cores=" .. tostring(#data.list))
	return data
end

-- True for every index the engine knows nothing about. Those must never reach
-- a native item function.
function Cores.isCustomIndex(index)
	index = tonumber(index)
	return index ~= nil and (index < 0 or index >= FIRST_ID)
end

function Cores.itemForIndex(index)
	index = tonumber(index)
	if index == nil then
		return nil
	end
	local byId = Cores.load().byId
	if byId[index] ~= nil then
		return byId[index], false
	end
	return byId[index - UPGRADE_OFFSET], byId[index - UPGRADE_OFFSET] ~= nil
end

local function prereqFor(core, slot)
	local parent = PREREQ[slot]
	while parent ~= nil and core.slots[parent] == nil do
		parent = PREREQ[parent]
	end
	return parent ~= nil and core.slots[parent].id or -1
end

function Cores.canPurchase(index)
	local item, upgrade = Cores.itemForIndex(index)
	if item == nil then
		return false
	end
	if upgrade then
		return owned(item.id)
	end
	local prereq = prereqFor(Cores.load().byRef[item.core], item.slot)
	return prereq == -1 or owned(prereq)
end

function Cores.appendOwned(indexes)
	for id in pairs(Cores.load().byId) do
		for _, index in ipairs({ id, id + UPGRADE_OFFSET }) do
			if owned(index) then
				indexes[index] = true
			end
		end
	end
end

-- An error in a menu callback only shows the player a random number, so log the
-- real message and carry on with the stock function.
local function guarded(id, fn, fallback)
	return function(...)
		local ok, result = pcall(fn, ...)
		if ok then
			return result
		end
		debugLog(id .. " err=" .. tostring(result))
		if fallback ~= nil then
			return fallback(...)
		end
	end
end

-- Wraps a function once. The wrapper is remembered next to the other patch
-- markers, which outlive a script reload.
local function wrapped(id, current, make)
	local markers = CP_TEST_PATCH_MARKERS
	if type(current) ~= "function" or type(markers) ~= "table" then
		return current
	end
	if markers[id] == nil or markers[id] ~= current then
		markers[id] = guarded(id, make(current), current)
		debugLog("installed " .. id)
	end
	return markers[id]
end

local function buildTree(controller, core)
	local root = controllerModel(controller, "CybercoreAbilityUpgradeTree")
	set(root, "leftBranchHeader", "")
	set(root, "rightBranchHeader", "")
	for _, slot in ipairs(SLOTS) do
		local item = core.slots[slot]
		local model = Engine.CreateModel(root, slot == "root" and "abilityRoot" or "ability" .. slot)
		if item == nil then
			-- -2 is never owned, so an empty slot stays locked.
			set(model, "prereqItemIndex", -2)
			set(model, "upgradeItemIndex", -2)
			set(model, "baseItemIndex", -2)
			set(model, "name", "")
			set(model, "desc", "")
			set(model, "upgdesc", "")
			set(model, "image", EMPTY_IMAGE)
			set(model, "purchased", false)
		else
			set(model, "prereqItemIndex", prereqFor(core, slot))
			set(model, "upgradeItemIndex", item.id + UPGRADE_OFFSET)
			set(model, "baseItemIndex", item.id)
			set(model, "name", item.name)
			set(model, "desc", item.desc)
			set(model, "upgdesc", item.upgradeDesc)
			set(model, "image", item.icon)
			set(model, "purchased", owned(item.id))
		end
		set(model, "cost", 1)
		-- The buttons only know the looks of the stock cores.
		set(model, "core", core.look)
	end
	return root
end

-- The core picked on the purchase menu's tabs, or nil for a stock core.
local function selectedCustomCore(controller)
	local menuModel = Engine.GetModel(Engine.GetModelForController(controller), "CybercoreUpgradeMenu")
	local selected = menuModel ~= nil and Engine.GetModel(menuModel, "selectedCore") or nil
	local ref = selected ~= nil and Engine.GetModelValue(selected) or nil
	return ref ~= nil and Cores.load().byRef[ref] or nil
end

-- The engine returns blanks for custom ids, and the stock menus ask it for the
-- texts and image of whatever is selected.
function Cores.installItemInfo()
	local function wrapInfo(name, getValue)
		Engine[name] = wrapped("custom_cores_" .. name, Engine[name], function(original)
			return function(index, ...)
				if not Cores.isCustomIndex(index) then
					return original(index, ...)
				end
				return getValue(Cores.itemForIndex(index))
			end
		end)
	end
	wrapInfo("GetItemName", function(item)
		return item ~= nil and item.name or ""
	end)
	wrapInfo("GetItemDesc", function(item, upgrade)
		return item ~= nil and (upgrade and item.upgradeDesc or item.desc) or ""
	end)
	wrapInfo("GetItemImage", function(item)
		return item ~= nil and item.icon or EMPTY_IMAGE
	end)
	wrapInfo("GetItemCost", function()
		return 1
	end)
end

-- The stock clips set the outline colour of a button and of the lines between
-- the buttons when their look changes, so paint over it after each clip too.
local TREE_BUTTONS = { "abilityRoot", "abilityL1", "abilityL2", "abilityL3", "abilityR1", "abilityR2", "abilityR3" }
local TREE_LINES = { "nodeLinkLH", "nodeLinkL1", "nodeLinkL2", "nodeLinkL3", "nodeLinkRH", "nodeLinkR1", "nodeLinkR2", "nodeLinkR3" }

local function installOutlines(tree, controller)
	local painted = {}
	local function currentColor()
		local core = selectedCustomCore(controller)
		if core ~= nil then
			return core.color or STOCK_OUTLINES[core.look]
		end
		local model = Engine.GetModel(Engine.GetModelForController(controller), "CybercoreUpgradeMenu.selectedCore")
		return model ~= nil and STOCK_OUTLINES[Engine.GetModelValue(model)] or nil
	end
	local function add(widget, names)
		if widget == nil then
			return
		end
		local function paint()
			local color = currentColor()
			for _, name in ipairs(names) do
				if color ~= nil and widget[name] ~= nil then
					widget[name]:setRGB(color[1], color[2], color[3])
				end
			end
		end
		painted[#painted + 1] = paint
		for _, clips in pairs(type(widget.clipsPerState) == "table" and widget.clipsPerState or {}) do
			for clipName, clip in pairs(clips) do
				if type(clip) == "function" then
					clips[clipName] = function(...)
						clip(...)
						paint()
					end
				end
			end
		end
	end
	for _, name in ipairs(TREE_BUTTONS) do
		add(tree[name] ~= nil and tree[name].AbilityWheelColorPanel0 or nil, { "PanelGlow", "CyberFrame" })
	end
	for _, name in ipairs(TREE_LINES) do
		add(tree[name], { "ActiveImage" })
	end
	local function paintAll()
		for _, paint in ipairs(painted) do
			paint()
		end
	end
	paintAll()
	return paintAll
end

function Cores.installPurchaseMenu()
	local data = Cores.load()
	local groups = CoD ~= nil and CoD.CACUtility ~= nil and CoD.CACUtility.CybercoreGroupNames or nil
	if #data.list == 0 or type(groups) ~= "table" then
		return
	end
	local present = {}
	for _, group in ipairs(groups) do
		present[group.itemRef] = true
	end
	for _, core in ipairs(data.list) do
		if not present[core.ref] then
			groups[#groups + 1] = { itemRef = core.ref, name = core.name }
		end
	end
	local tree = DataSources.CybercoreAbilityUpgradeTree
	tree.getModel = wrapped("custom_cores_tree", tree.getModel, function(original)
		return function(controller, ...)
			local core = selectedCustomCore(controller)
			if core == nil then
				return original(controller, ...)
			end
			return buildTree(controller, core)
		end
	end)
	-- On a tab change the widget fills the tree through its own copy of the
	-- stock function. That copy does nothing for a core it does not know, so
	-- fill the tree first and let it refresh the buttons.
	local widget = CoD.CybercoreUpgradeTreeWidget
	widget.new = wrapped("custom_cores_tree_widget", widget.new, function(original)
		return function(menu, menuController, ...)
			local element = original(menu, menuController, ...)
			local okPaint, paintAll = pcall(installOutlines, element, menuController)
			if not okPaint then
				debugLog("custom cores outline err=" .. tostring(paintAll))
			end
			local updateTree = element.updateTree
			element.updateTree = function(self, controller, ...)
				local core = selectedCustomCore(controller)
				if core ~= nil then
					buildTree(controller, core)
				end
				local result = updateTree(self, controller, ...)
				if okPaint then
					paintAll()
				end
				return result
			end
			return element
		end
	end)
	-- The stock preview function gets the model's name from here.
	local util = CoD.CACUtility
	util.GetCybercoreXModel = wrapped("custom_cores_xmodel", util.GetCybercoreXModel, function(original)
		return function(index, ...)
			local item = Cores.isCustomIndex(index) and Cores.itemForIndex(index) or nil
			if item ~= nil then
				return item.preview
			end
			return original(index, ...)
		end
	end)
	UpdateShownCybercoreXmodel = wrapped("custom_cores_preview", UpdateShownCybercoreXmodel, function(original)
		return function(element, controller, ...)
			local model = element:getModel(controller, "baseItemIndex")
			local index = model ~= nil and Engine.GetModelValue(model) or nil
			if not Cores.isCustomIndex(index) then
				return original(element, controller, ...)
			end
			-- Nothing to show for an empty slot or a row without a model.
			local item = Cores.itemForIndex(index)
			if item == nil or item.preview == "" then
				return
			end
			return original(element, controller, ...)
		end
	end)
end

local function wheelItems(core)
	local items = {}
	for _, slot in ipairs(SLOTS) do
		if core.slots[slot] ~= nil and #items < WHEEL_BUTTONS then
			items[#items + 1] = core.slots[slot]
		end
	end
	return items
end

local function buildWheel(controller, core, coreType)
	local root = controllerModel(controller, "AbilityWheel")
	set(root, "name", core.name)
	Engine.CreateModel(root, "selectedAbilityDisplayName")
	Engine.CreateModel(root, "selectedAbilityDisplayDesc")
	Engine.CreateModel(root, "selectedAbilityDisplayIcon")
	local items = wheelItems(core)
	local firstEnabled = nil
	for i = 1, WHEEL_BUTTONS do
		local button = CoD.CACUtility.abilityButtonNumMapping[i]
		local model = Engine.CreateModel(root, "AbilityWheelWeapon" .. button)
		local item = items[i]
		local enabled = item ~= nil and owned(item.id)
		set(model, "name", item ~= nil and item.ability or "")
		set(model, "displayName", item ~= nil and item.name or "")
		set(model, "description", item ~= nil and item.desc or "")
		set(model, "image", item ~= nil and item.icon or EMPTY_IMAGE)
		set(model, "abilityFlag", 0)
		set(model, "enemyTypeIcon", EMPTY_IMAGE)
		set(model, "enabled", enabled)
		if enabled and (firstEnabled == nil or button < firstEnabled) then
			firstEnabled = button
		end
	end
	for i = 1, tonumber(CoD.CACUtility.maxContextualAbilityItems) or 0 do
		local model = Engine.CreateModel(root, "AbilityWheelContextualWeapon" .. i)
		set(model, "name", "")
		set(model, "displayName", "")
		set(model, "image", EMPTY_IMAGE)
		set(model, "enabled", false)
	end
	local selected = Engine.CreateModel(root, "Selected" .. (coreType + 1))
	if Engine.GetModelValue(selected) == nil then
		Engine.SetModelValue(selected, firstEnabled or 1)
	end
	return root
end

function Cores.installWheel()
	if #Cores.load().list == 0 then
		return
	end
	local function requestedType(controller)
		return controllerModel(controller, "hudItems.cybercomRequestedType")
	end
	local wheel = DataSources.AbilityWheel
	wheel.getModel = wrapped("custom_cores_wheel", wheel.getModel, function(original)
		return function(controller, ...)
			-- Without Multi-Core the wheel only shows the equipped core. It opens
			-- on the engine's active core, which is always a stock one.
			local equipped = Cores.equippedCore()
			if equipped ~= nil and not IsMulticoreActivated(controller) then
				Engine.SetModelValue(requestedType(controller), equipped.type)
			end
			local coreType = tonumber(Engine.GetModelValue(requestedType(controller))) or 0
			local core = Cores.load().list[coreType - STOCK_CORES + 1]
			if core == nil then
				return original(controller, ...)
			end
			return buildWheel(controller, core, coreType)
		end
	end)
	ChangeAbilityWheelItems = wrapped("custom_cores_cycle", ChangeAbilityWheelItems, function()
		return function(controller, menu, direction)
			local total = STOCK_CORES + #Cores.load().list
			local model = requestedType(controller)
			local coreType = ((tonumber(Engine.GetModelValue(model)) or 0) + direction + total) % total
			Engine.SetModelValue(model, coreType)
			DataSources.AbilityWheel.getModel(controller)
			menu.updateButtonStates(nil, coreType + 1)
		end
	end)
end

local function hasOwnedAbility(core)
	for _, item in pairs(core.slots) do
		if owned(item.id) then
			return true
		end
	end
	return false
end

local function levelingModule()
	if type(CPLeveling) == "table" then
		return CPLeveling
	end
	local ok, module = pcall(require, "ui.leveling.leveling")
	return ok and type(module) == "table" and module or nil
end

-- The custom core equipped in the loadout, or nil when a stock one is.
function Cores.equippedCore()
	local leveling = levelingModule()
	if leveling == nil or type(leveling.getChallengeCount) ~= "function" then
		return nil
	end
	local ok, id = pcall(leveling.getChallengeCount, EQUIPPED_KEY)
	local data = Cores.load()
	local item = ok and data.byId[tonumber(id) or 0] or nil
	local core = item ~= nil and data.byRef[item.core] or nil
	return core ~= nil and hasOwnedAbility(core) and core or nil
end

-- Tells the server which core to start with, as "ccr", 1 for a new pick or 0
-- for a repeat, the core ("" for a stock one) and its owned ids. The ids are
-- included because the full owned list arrives seconds later.
function Cores.sendEquippedCore(controller, picked)
	local core = Cores.equippedCore()
	local parts = { "ccr" .. (picked and "1" or "0") .. (core ~= nil and core.ref or "") }
	if core ~= nil then
		for _, slot in ipairs(SLOTS) do
			local item = core.slots[slot]
			for _, id in ipairs(item ~= nil and { item.id, item.id + UPGRADE_OFFSET } or {}) do
				if owned(id) then
					parts[#parts + 1] = tostring(id)
				end
			end
		end
	end
	pcall(Engine.SendMenuResponse, controller or 0, "FullscreenMovie", table.concat(parts, ","))
end

-- Sends the core as soon as the HUD exists. The first message can arrive before
-- the server listens for this player, so it is repeated for a few seconds.
function Cores.onHudCreate(hud)
	local sends = 0
	local function send()
		sends = sends + 1
		Cores.sendEquippedCore(0)
		if sends < HUD_SENDS then
			hud:addElement(LUI.UITimer.newElementTimer(HUD_SEND_MS, true, send))
		end
	end
	send()
end

function Cores.equipCore(controller, core)
	local leveling = levelingModule()
	local current = Cores.equippedCore()
	if leveling == nil or type(leveling.saveChallengeCount) ~= "function" then
		return
	end
	if core ~= nil or current ~= nil then
		pcall(leveling.saveChallengeCount, EQUIPPED_KEY, core ~= nil and core.firstId or 0)
	end
	debugLog("custom core equipped " .. tostring(core ~= nil and core.ref or "none"))
	Cores.sendEquippedCore(controller, true)
end

local function coreForIndex(index)
	local item = Cores.load().byId[(tonumber(index) or 0) - CORE_INDEX_OFFSET]
	return item ~= nil and Cores.load().byRef[item.core] or nil
end

local function loadoutRow(core, equipped)
	local mapping = CoD.CACUtility.abilityButtonNumMapping
	local models = {
		name = core.name, icon = core.icon, desc = core.desc, ref = core.ref,
		itemIndex = CORE_INDEX_OFFSET + core.firstId, gscIndex = core.type,
	}
	local items = wheelItems(core)
	for i = 1, WHEEL_BUTTONS do
		local item = items[i]
		models["AbilityWheelWeapon" .. mapping[i]] = {
			name = item ~= nil and item.ability or "",
			displayName = item ~= nil and item.name or "",
			image = item ~= nil and item.icon or EMPTY_IMAGE,
			enabled = item ~= nil and owned(item.id),
		}
	end
	for i = 1, tonumber(CoD.CACUtility.maxContextualAbilityItems) or 0 do
		models["AbilityWheelContextualWeapon" .. mapping[i]] = { name = "", displayName = "", image = EMPTY_IMAGE, enabled = false }
	end
	-- Same steps as the stock row action, without the native equip.
	local function action(self, element, controller, _, menu)
		Engine.SetModelValue(controllerModel(controller, "hudItems.cybercomRequestedType"), core.type)
		Cores.equipCore(controller, core)
		local previous = GoBack(self, controller)
		ClearMenuSavedState(menu)
		if previous ~= nil then
			previous:processEvent({ name = "update_state", controller = controller })
		end
	end
	return { models = models, properties = { selectIndex = equipped, action = guarded("custom_cores_row_action", action) } }
end

function Cores.installLoadoutMenu()
	local list = DataSources ~= nil and DataSources.CybercoreList or nil
	if type(list) ~= "table" or #Cores.load().list == 0 then
		return
	end
	-- The stock list hands its rows to ListHelper_Prepare, so add ours there.
	list.prepare = wrapped("custom_cores_loadout_list", list.prepare, function(original)
		return function(...)
			local prepare = ListHelper_Prepare
			ListHelper_Prepare = function(element, controller, name, getRows, ...)
				return prepare(element, controller, name, function(...)
					local rows = getRows(...)
					local equipped = Cores.equippedCore()
					for _, row in ipairs(rows) do
						if equipped ~= nil and row.properties ~= nil then
							row.properties.selectIndex = false
						end
					end
					for _, core in ipairs(Cores.load().list) do
						if hasOwnedAbility(core) then
							rows[#rows + 1] = loadoutRow(core, core == equipped)
						end
					end
					return rows
				end, ...)
			end
			local ok, err = pcall(original, ...)
			ListHelper_Prepare = prepare
			if not ok then
				debugLog("custom cores loadout list err=" .. tostring(err))
			end
		end
	end)
	IsCybercoreItemEquipped = wrapped("custom_cores_is_equipped", IsCybercoreItemEquipped, function(original)
		return function(menu, element, controller, ...)
			local equipped = Cores.equippedCore()
			if equipped == nil then
				return original(menu, element, controller, ...)
			end
			local model = element:getModel(controller, "itemIndex")
			return model ~= nil and Engine.GetModelValue(model) == CORE_INDEX_OFFSET + equipped.firstId
		end
	end)
	GetEquippedCybercoreItemIndex = wrapped("custom_cores_equipped_index", GetEquippedCybercoreItemIndex, function(original)
		return function(...)
			local equipped = Cores.equippedCore()
			return equipped ~= nil and CORE_INDEX_OFFSET + equipped.firstId or original(...)
		end
	end)
	GetItemImageFromIndex = wrapped("custom_cores_index_image", GetItemImageFromIndex, function(original)
		return function(index, ...)
			local core = coreForIndex(index)
			if core ~= nil then
				return core.icon
			end
			return original(index, ...)
		end
	end)
	GetItemNameFromIndex = wrapped("custom_cores_index_name", GetItemNameFromIndex, function(original)
		return function(index, ...)
			local core = coreForIndex(index)
			if core ~= nil then
				return core.name
			end
			return original(index, ...)
		end
	end)
	Engine.EquipCybercore = wrapped("custom_cores_equip", Engine.EquipCybercore, function(original)
		return function(controller, ...)
			Cores.equipCore(controller, nil)
			return original(controller, ...)
		end
	end)
end

function Cores.onMenuBuild(name)
	Cores.installItemInfo()
	Cores.installLoadoutMenu()
	if name == "CybercoreUpgrade" then
		Cores.installPurchaseMenu()
	elseif name == "AbilityWheel" then
		Cores.installWheel()
	end
end

CPCustomCores = Cores

return Cores
