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
	set_ready_dvars( 0, 0, 0, "" );
	thread door_think();
}

// While a cp_ usermap is selected in the MRV list, the stock door trigger
// (trig_start_level) is disabled and a usable replacement trigger in the same spot
// marks each player ready. Ready state is published through dvars that the
// leveling HUD polls: cp_test_ready_state (0 none, 1 waiting, 2 all ready),
// cp_test_ready_count, cp_test_ready_total and cp_test_ready_map.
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

function set_ready_dvars( state, count, total, map_name )
{
	SetDvar( "cp_test_ready_state", state );
	SetDvar( "cp_test_ready_count", count );
	SetDvar( "cp_test_ready_total", total );
	SetDvar( "cp_test_ready_map", map_name );
}

function clear_ready()
{
	foreach ( player in GetPlayers() )
	{
		player.cp_test_ready = false;
	}
	set_ready_dvars( 0, 0, GetPlayers().size, "" );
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
		set_ready_dvars( 0, 0, players.size, "" );
		return;
	}
	if ( ready < players.size )
	{
		set_ready_dvars( 1, ready, players.size, map_name );
		return;
	}
	set_ready_dvars( 2, ready, players.size, map_name );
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
