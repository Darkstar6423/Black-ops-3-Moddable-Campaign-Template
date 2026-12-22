#using scripts\shared\system_shared;
#using scripts\shared\flag_shared;
#using scripts\shared\util_shared;
#insert scripts\shared\shared.gsh;

#namespace cp_test_door;

REGISTER_SYSTEM_EX( "cp_test_door", &__init__, &__init__system__, undefined )

function __init__()
{
}

function __init__system__()
{
	if ( !util::is_safehouse() )
	{
		return;
	}
	SetDvar( "cp_test_custom_map", "" );
	thread door_think();
}

// While a cp_ usermap is selected in the MRV list, the stock door trigger
// (trig_start_level) is disabled and a usable replacement trigger in the same spot
// marks each player ready.
function door_think()
{
	level flag::wait_till( "first_player_spawned" );
	wait( 6 );

	stock = GetEnt( "trig_start_level", "targetname" );
	if ( !IsDefined( stock ) )
	{
		IPrintLn( "cp_test_door: trig_start_level not found" );
		return;
	}

	origin = stock.origin;
	custom = Spawn( "trigger_radius", origin, 0, 5, 320 );
	if ( !IsDefined( custom ) )
	{
		IPrintLn( "cp_test_door: failed to spawn custom trigger" );
		return;
	}
	custom TriggerIgnoreTeam();
	custom SetVisibleToAll();
	custom UseTriggerRequireLookAt();
	custom SetHintString( "Press [{+activate}] to ready up" );
	custom TriggerEnable( 0 );
	custom thread door_listener();

	stockOn = true;
	for ( ;; )
	{
		selected = GetDvarString( "cp_test_custom_map" );
		if ( selected != "" && stockOn )
		{
			clear_ready();
			stock TriggerEnable( 0 );
			custom TriggerEnable( 1 );
			stockOn = false;
		}
		else if ( selected == "" && !stockOn )
		{
			clear_ready();
			custom TriggerEnable( 0 );
			stock TriggerEnable( 1 );
			stockOn = true;
		}
		wait( 0.25 );
	}
}

function clear_ready()
{
	foreach ( player in GetPlayers() )
	{
		player.cp_test_ready = false;
	}
}

function door_listener()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !IsDefined( player ) || !IsPlayer( player ) )
		{
			continue;
		}
		if ( GetDvarString( "cp_test_custom_map" ) == "" )
		{
			continue;
		}
		if ( IsDefined( player.cp_test_ready ) && player.cp_test_ready )
		{
			continue;
		}
		player.cp_test_ready = true;
		IPrintLnBold( player.name + " is ready" );
		thread check_all_ready();
	}
}

function check_all_ready()
{
	players = GetPlayers();
	ready = 0;
	foreach ( player in players )
	{
		if ( IsDefined( player.cp_test_ready ) && player.cp_test_ready )
		{
			ready++;
		}
	}
	map_name = GetDvarString( "cp_test_custom_map" );
	if ( map_name == "" )
	{
		return;
	}
	if ( ready < players.size )
	{
		return;
	}
	if ( IsDefined( level.cp_test_launching ) && level.cp_test_launching )
	{
		return;
	}
	level.cp_test_launching = true;
	IPrintLnBold( "All players ready - starting " + map_name );
	thread launch_custom_map( map_name );
}

function launch_custom_map( map_name )
{
	wait( 5 );
	Map( map_name );
}
