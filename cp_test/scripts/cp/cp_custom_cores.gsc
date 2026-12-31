// Custom cyber cores: equips and runs the abilities listed in
// ui/leveling/custom_cores.csv. The menu side is ui/leveling/custom_cores.lua.
//
// The game only knows the three stock core types, so a custom ability is a
// plain gadget weapon. It takes the place of the stock ability weapon in
// self.cybercom.activecybercomweapon; stock takes that weapon away again when
// a stock ability is picked on the wheel.
//
// To add an ability, add its row and weapons, then its case in ability_on()
// and ability_off().

#namespace cp_custom_cores;

#define CORES_TABLE "ui/leveling/custom_cores.csv"
#define COL_ABILITY 0
#define COL_ID 1
#define COL_CORE 2
#define COL_WEAPON 9
#define COL_WEAPON_PRO 10
#define UPGRADE_OFFSET 10000

function on_player_connect()
{
	self thread watch_menu_responses();
}

function on_player_spawned()
{
	if ( isdefined( self.cp_custom_active ) )
	{
		self ability_off( self.cp_custom_active );
	}
	self.cp_custom_watched = undefined;
	self thread watch_menu_responses();
	self thread keep_ability();
	self thread restore_ability();
}

// The wheel answers "ability,button". Stock ignores names it does not know.
// The UI also sends the core equipped in the loadout, see set_core().
function watch_menu_responses()
{
	if ( isdefined( self.cp_custom_listening ) )
	{
		return;
	}
	self.cp_custom_listening = 1;
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", str_menu, response );
		if ( !isdefined( response ) )
		{
			continue;
		}
		if ( str_menu == "FullscreenMovie" && getsubstr( response, 0, 3 ) == "ccr" )
		{
			self set_core( response );
			continue;
		}
		if ( str_menu != "AbilityWheel" )
		{
			continue;
		}
		parts = strtok( response, "," );
		if ( parts.size < 2 )
		{
			continue;
		}
		if ( ability_id( parts[0] ) > 0 )
		{
			self equip_ability( parts[0] );
		}
		else
		{
			self.pers["cp_custom_ability"] = undefined;
		}
	}
}

// "ccr", 1 for a new pick or 0 for a repeat, the core and its owned ids, for
// example "ccr0cybercore_custom1,2001,12001". No core means a stock one.
// keep_ability() then equips the ability.
function set_core( response )
{
	picked = getsubstr( response, 3, 4 ) == "1";
	parts = strtok( getsubstr( response, 4 ), "," );
	core = "";
	if ( parts.size > 0 )
	{
		core = parts[0];
	}
	if ( !picked && isdefined( self.cp_custom_core ) && self.cp_custom_core == core )
	{
		return;
	}
	self.cp_custom_core = core;
	if ( core == "" )
	{
		self.pers["cp_custom_ability"] = undefined;
		return;
	}
	self.cp_custom_owned = parts;
	current = self.pers["cp_custom_ability"];
	if ( isdefined( current ) && tablelookup( CORES_TABLE, COL_ABILITY, current, COL_CORE ) == core )
	{
		return;
	}
	self.pers["cp_custom_ability"] = undefined;
	rows = tablelookuprowcount( CORES_TABLE );
	for ( row = 0; row < rows; row++ )
	{
		if ( tablelookupcolumnforrow( CORES_TABLE, row, COL_CORE ) != core )
		{
			continue;
		}
		if ( self is_owned( int( tablelookupcolumnforrow( CORES_TABLE, row, COL_ID ) ) ) )
		{
			self.pers["cp_custom_ability"] = tablelookupcolumnforrow( CORES_TABLE, row, COL_ABILITY );
			return;
		}
	}
}

// Stock gives an ability of the real core when a mission starts, again when the
// loadout changes, and when a mission turns abilities back on. Swap it for the
// chosen custom one each time. While a mission has abilities turned off, stock
// clears both weapon fields, so nothing is given then.
function keep_ability()
{
	self notify( "cp_custom_cores_keep" );
	self endon( "cp_custom_cores_keep" );
	self endon( "disconnect" );
	self endon( "death" );
	for ( ;; )
	{
		wait( 0.05 );
		if ( !isdefined( self.pers["cp_custom_ability"] ) || !isdefined( self.cybercom ) )
		{
			continue;
		}
		weapon = self ability_weapon( self.pers["cp_custom_ability"] );
		if ( !isdefined( weapon ) )
		{
			continue;
		}
		active = self.cybercom.activecybercomweapon;
		if ( isdefined( active ) )
		{
			if ( active != weapon && self hasweapon( active ) )
			{
				self equip_ability( self.pers["cp_custom_ability"] );
			}
		}
		else if ( isdefined( self.cybercom.activecybercommeleeweapon ) )
		{
			// The stock ability is a melee one, which has no wheel weapon.
			self equip_ability( self.pers["cp_custom_ability"] );
		}
	}
}

// After a respawn stock still counts the custom ability as equipped, but its
// weapon is gone.
function restore_ability()
{
	self notify( "cp_custom_cores_restore" );
	self endon( "cp_custom_cores_restore" );
	self endon( "disconnect" );
	self endon( "death" );
	wait( 2 );
	name = self.pers["cp_custom_ability"];
	if ( !isdefined( name ) || !isdefined( self.cybercom ) || !isdefined( self.cybercom.activecybercomweapon ) )
	{
		return;
	}
	self equip_ability( name );
}

function ability_id( name )
{
	id = tablelookup( CORES_TABLE, COL_ABILITY, name, COL_ID );
	if ( !isdefined( id ) || id == "" )
	{
		return 0;
	}
	return int( id );
}

// The owned ids come from set_core(), and from the full comma separated list
// the UI sends a few seconds after spawning.
function is_owned( id )
{
	if ( isdefined( self.cp_custom_owned ) && has_id( self.cp_custom_owned, id ) )
	{
		return true;
	}
	return isdefined( self.cp_purchase_raw ) && has_id( strtok( self.cp_purchase_raw, "," ), id );
}

function has_id( tokens, id )
{
	for ( i = 0; i < tokens.size; i++ )
	{
		if ( int( tokens[i] ) == id )
		{
			return true;
		}
	}
	return false;
}

// The weapon of an owned ability, upgraded if that is owned too.
function ability_weapon( name )
{
	id = ability_id( name );
	if ( id == 0 || !self is_owned( id ) )
	{
		return undefined;
	}
	column = COL_WEAPON;
	if ( self is_owned( id + UPGRADE_OFFSET ) )
	{
		column = COL_WEAPON_PRO;
	}
	weapon_name = tablelookup( CORES_TABLE, COL_ABILITY, name, column );
	if ( !isdefined( weapon_name ) || weapon_name == "" )
	{
		// A placeholder row: picking it keeps the current ability.
		return undefined;
	}
	weapon = getweapon( weapon_name );
	if ( !isdefined( weapon ) || weapon == level.weaponnone )
	{
		return undefined;
	}
	return weapon;
}

function equip_ability( name )
{
	weapon = self ability_weapon( name );
	if ( !isdefined( weapon ) || !isdefined( self.cybercom ) )
	{
		return;
	}
	if ( isdefined( self.cp_custom_watched ) && self.cp_custom_watched == weapon && self hasweapon( weapon ) )
	{
		// Already equipped: leave a running ability alone.
		self.pers["cp_custom_ability"] = name;
		return;
	}
	power = 100;
	old = self.cybercom.activecybercomweapon;
	if ( isdefined( old ) && old != weapon && self hasweapon( old ) )
	{
		old_slot = self gadgetgetslot( old );
		if ( old_slot >= 0 )
		{
			power = self gadgetpowerget( old_slot );
		}
		self takeweapon( old );
		self notify( "weapon_taken", old );
		level notify( "weapon_taken", old, self );
	}
	if ( !self hasweapon( weapon ) )
	{
		self giveweapon( weapon );
		self notify( "weapon_given", weapon );
		level notify( "weapon_given", weapon, self );
		slot = self gadgetgetslot( weapon );
		if ( slot >= 0 )
		{
			self gadgetpowerset( slot, power );
		}
	}
	self.cybercom.activecybercomweapon = weapon;
	self.pers["cp_custom_ability"] = name;
	self thread watch_ability( name, weapon );
}

function watch_ability( name, weapon )
{
	self notify( "cp_custom_cores_ability" );
	self endon( "cp_custom_cores_ability" );
	self endon( "disconnect" );
	self endon( "death" );
	if ( isdefined( self.cp_custom_active ) )
	{
		self ability_off( self.cp_custom_active );
	}
	self.cp_custom_watched = weapon;
	while ( self hasweapon( weapon ) )
	{
		slot = self gadgetgetslot( weapon );
		active = slot >= 0 && self gadgetisactive( slot );
		if ( active && !isdefined( self.cp_custom_active ) )
		{
			self ability_on( name );
		}
		else if ( !active && isdefined( self.cp_custom_active ) )
		{
			self ability_off( name );
		}
		wait( 0.05 );
	}
	self.cp_custom_watched = undefined;
	if ( isdefined( self.cp_custom_active ) )
	{
		self ability_off( name );
	}
}

function ability_on( name )
{
	self.cp_custom_active = name;
	switch ( name )
	{
		case "cp_speed_boost":
		{
			self setmovespeedscale( 1.5 );
			break;
		}
	}
}

function ability_off( name )
{
	self.cp_custom_active = undefined;
	switch ( name )
	{
		case "cp_speed_boost":
		{
			self setmovespeedscale( 1 );
			break;
		}
	}
}
