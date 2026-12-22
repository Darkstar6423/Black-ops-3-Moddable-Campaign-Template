#using scripts\shared\system_shared;
#using scripts\shared\callbacks_shared;
#using scripts\shared\util_shared;

#insert scripts\shared\shared.gsh;

#namespace cp_test_rigs;

REGISTER_SYSTEM_EX( "cp_test_rigs", &__init__, &__init__system__, undefined )

function __init__()
{
	callback::on_spawned( &on_player_spawned );
}

function __init__system__()
{
}

function on_player_spawned()
{
	self thread fix_rigs();
	self thread watch_loadout_changes();
}

// Re-selecting a class at the mobile armory reapplies the loadout through
// stock giveloadout (which resets rigs from the native purchase state)
// without respawning. The armory UI answers with a "menuresponse" notify
// (menu "ChooseClass_InGame", response = chosen class or "cancel"); wait
// for that, give stock a few seconds to finish reapplying, then re-apply
// the upgraded rig flags.
function watch_loadout_changes()
{
	if ( isdefined( self.cp_test_rigswatch ) && self.cp_test_rigswatch )
	{
		return;
	}
	self.cp_test_rigswatch = 1;
	self thread watch_loadout_cleanup();
	self endon( "death" );
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", str_menu, response );
		if ( str_menu == "ChooseClass_InGame" && response != "cancel" )
		{
			wait( 1 );
			if ( isdefined( self ) && isplayer( self ) && isalive( self ) )
			{
				self thread fix_rigs();
			}
		}
	}
}

function watch_loadout_cleanup()
{
	self waittill( "death" );
	self.cp_test_rigswatch = 0;
}

// Tactical rig upgrades: stock derives the upgraded flag from the native
// purchase state (and persists it to savegame), so a mod purchase (native
// state false) grants the rig unupgraded. Set the rig upgraded this spawn
// when its "_pro" item is in the purchased-items list published by the Lua
// side (sent as cp_purchase_raw). Only engine builtins are used
// (setcybercomrig / hascybercomrig): the stock script symbols are hashed in
// this build and only resolve in CP missions, which breaks this script's
// load in the frontend.
function fix_rigs()
{
	waittillframeend;
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	indexes = owned_item_indexes();
	// The published list can be empty right after a map transition (dvars
	// reset on level load, Lua republishes from the HUD). Retry briefly.
	attempts = 0;
	while ( indexes.size == 0 && attempts < 10 && isdefined( self ) && isalive( self ) )
	{
		wait( 1 );
		indexes = owned_item_indexes();
		attempts++;
	}
	slots = [];
	slots[0] = "cybercom_tacrig1";
	slots[1] = "cybercom_tacrig2";
	for ( slot = 0; slot < slots.size; slot++ )
	{
		rig = self getloadoutitemref( self.class_num, slots[slot] );
		if ( !isdefined( rig ) || rig == "" || rig == "_none" )
		{
			continue;
		}
		if ( rig.size > 4 && getsubstr( rig, rig.size - 4 ) == "_pro" )
		{
			rig = getsubstr( rig, 0, rig.size - 4 );
		}
		baseindex = getitemindexfromref( rig );
		proindex = getitemindexfromref( rig + "_pro" );
		if ( proindex <= 0 )
		{
			continue;
		}
		owned = is_owned_item( indexes, baseindex ) || is_owned_item( indexes, proindex );
		if ( !owned && baseindex > 0 && self isitempurchased( baseindex ) )
		{
			owned = true;
		}
		if ( !owned )
		{
			continue;
		}
		upgraded = is_owned_item( indexes, proindex );
		if ( !upgraded && self isitempurchased( proindex ) )
		{
			upgraded = true;
		}
		if ( upgraded )
		{
			if ( self hascybercomrig( rig ) != 2 )
			{
				self setcybercomrig( rig, 1, slot );
			}
		}
	}
}

function owned_item_indexes()
{
	indexes = [];
	raw = "";
	if ( isdefined( self ) && isplayer( self ) && isdefined( self.cp_purchase_raw ) )
	{
		raw = self.cp_purchase_raw;
	}
	if ( raw == "" )
	{
		return indexes;
	}
	tokens = strtok( raw, "," );
	if ( !isdefined( tokens ) )
	{
		return indexes;
	}
	for ( i = 0; i < tokens.size; i++ )
	{
		token = tokens[i];
		if ( !isdefined( token ) || token == "" )
		{
			continue;
		}
		index = int( token );
		if ( index > 0 )
		{
			indexes[indexes.size] = index;
		}
	}
	return indexes;
}

function is_owned_item( indexes, index )
{
	if ( !isdefined( indexes ) || !isdefined( index ) || index <= 0 )
	{
		return false;
	}
	for ( i = 0; i < indexes.size; i++ )
	{
		if ( indexes[i] == index )
		{
			return true;
		}
	}
	return false;
}
