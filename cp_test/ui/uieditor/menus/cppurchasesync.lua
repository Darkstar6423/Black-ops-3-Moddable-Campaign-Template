local CP_COLLECTIBLE_MAPS = {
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

local function CPCollectibleMasks()
	local parts = {}
	if type( CPLeveling ) ~= "table" or type( CPLeveling.getCollectiblesMask ) ~= "function" then
		return ""
	end
	for i = 1, #CP_COLLECTIBLE_MAPS do
		local okMask, mask = pcall( CPLeveling.getCollectiblesMask, CP_COLLECTIBLE_MAPS[i] )
		if okMask and type( mask ) == "number" and mask > 0 then
			parts[#parts + 1] = tostring( i ) .. ":" .. tostring( mask )
		end
	end
	return table.concat( parts, "," )
end

local function CPPurchaseSyncSend( self, controller )
	local list = ""
	if type( CP_PublishPurchasedItems ) == "function" then
		local okList, result = pcall( CP_PublishPurchasedItems )
		if okList and type( result ) == "string" then
			list = result
		end
	end
	local chunkSize = 200
	local total = math.ceil( #list / chunkSize )
	if total < 1 then
		total = 1
	end
	for i = 1, total do
		local part = string.sub( list, ( i - 1 ) * chunkSize + 1, i * chunkSize )
		pcall( Engine.SendMenuResponse, controller or 0, "FullscreenMovie", "part" .. i .. total .. part )
	end
	if CPCustomCores ~= nil then
		pcall( CPCustomCores.sendEquippedCore, controller )
	end
	local xp = ""
	if type( CPLeveling ) == "table" then
		local best = 0
		local okFile, fileXp = pcall( CPLeveling.loadXp )
		if okFile and type( fileXp ) == "number" and fileXp > best then
			best = fileXp
		end
		local okLast, lastXp = pcall( CPLeveling.getLastXp )
		if okLast and type( lastXp ) == "number" and lastXp > best then
			best = lastXp
		end
		xp = tostring( math.floor( best ) )
	end
	pcall( Engine.SendMenuResponse, controller or 0, "FullscreenMovie", "xp" .. xp )
	local medals = ""
	if type( CP_GetMedalFlags ) == "function" then
		local okMedals, result = pcall( CP_GetMedalFlags )
		if okMedals and type( result ) == "string" then
			medals = result
		end
	end
	pcall( Engine.SendMenuResponse, controller or 0, "FullscreenMovie", "mdl" .. medals )
	local okCollectibles, collectibles = pcall( CPCollectibleMasks )
	if not okCollectibles or type( collectibles ) ~= "string" then
		collectibles = ""
	end
	pcall( Engine.SendMenuResponse, controller or 0, "FullscreenMovie", "col" .. collectibles )
	self:close()
end

LUI.createMenu.CPPurchaseSync = function ( controller )
	local self = CoD.Menu.NewForUIEditor( "CPPurchaseSync" )
	if PreLoadFunc then
		PreLoadFunc( self, controller )
	end
	self.soundSet = "HUD"
	self:setOwner( controller )
	self:setLeftRight( true, true, 0.000000, 0.000000 )
	self:setTopBottom( true, true, 0.000000, 0.000000 )
	self:registerEventHandler( "cp_purchase_send", function ( element, event )
		CPPurchaseSyncSend( element, controller )
	end )
	self:processEvent( { name = "cp_purchase_send", controller = controller } )
	return self
end
