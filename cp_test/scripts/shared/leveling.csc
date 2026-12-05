#using scripts\shared\system_shared;
#using scripts\shared\clientfield_shared;
#using scripts\shared\callbacks_shared;
#insert scripts\shared\shared.gsh;

#namespace leveling_ui;

REGISTER_SYSTEM_EX( "leveling", &__init__, &__init__system__, undefined )

function __init__()
{
	clientfield::register( "toplayer", "levelingxp", 1, 20, "int", &leveling_value_callback, 0, 1 );
	clientfield::register( "toplayer", "levelingweapon", 1, 12, "int", &leveling_weapon_callback, 0, 1 );
	clientfield::register( "toplayer", "levelingkill", 1, 1, "counter", &leveling_kill_callback, 0, 0 );
	callback::on_spawned( &on_player_spawned );
}

function __init__system__()
{
	if ( isdefined( level.levelinguiinitialized ) )
	{
		return;
	}
	level.levelinguiinitialized = 1;
	init_model();
}

function init_model()
{
	if ( isdefined( level.levelingmodel ) )
	{
		return;
	}
	globalmodel = GetGlobalUIModel();
	if ( !isdefined( globalmodel ) )
	{
		return;
	}
	level.levelingmodel = CreateUIModel( globalmodel, "Leveling" );
	if ( !isdefined( level.levelingmodel ) )
	{
		return;
	}
	set_value( "xp", 0 );
	set_value( "killCounter", 0 );
}

function set_value( name, value )
{
	if ( !isdefined( level.levelingmodel ) )
	{
		return;
	}
	model = GetUIModel( level.levelingmodel, name );
	if ( !isdefined( model ) )
	{
		model = CreateUIModel( level.levelingmodel, name );
	}
	if ( isdefined( model ) )
	{
		SetUIModelValue( model, value );
	}
}

function leveling_weapon_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	init_model();
	// GSC sends itemIndex+1 so 0 means "no weapon"
	if ( isdefined( newVal ) && newVal > 0 )
	{
		set_value( "weaponItemIndex", newVal - 1 );
	}
}

function leveling_kill_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	init_model();
	count = 0;
	model = GetUIModel( level.levelingmodel, "killCounter" );
	if ( isdefined( model ) )
	{
		count = GetUIModelValue( model );
		if ( !isdefined( count ) )
		{
			count = 0;
		}
	}
	set_value( "killCounter", count + 1 );
}

function cp_test_show_leveling_hud()
{
	show_leveling_hud( 0 );
}

function cp_test_lui_load_leveling_hud()
{
	load_hud();
}

function on_player_spawned( localClientNum )
{
	show_leveling_hud( localClientNum );
}

function luiload()
{
	LuiLoad( "ui.leveling.leveling_hud" );
}

function load_hud()
{
	init_model();
	luiload();
}

function show_leveling_hud( localClientNum )
{
	if ( !isdefined( localClientNum ) )
	{
		localClientNum = 0;
	}
	init_model();
	level.levelinghudmenurequested = 1;
	if ( !isdefined( level.levelinghudmenu ) )
	{
		level.levelinghudmenu = CreateLUIMenu( localClientNum, "LevelingHUD" );
	}
	if ( isdefined( level.levelinghudmenu ) )
	{
		OpenLUIMenu( localClientNum, level.levelinghudmenu );
	}
}

// The server's live XP is the only value the UI needs. Write it straight into the
// model; Lua reads the model and is responsible for remembering and persisting it.
function leveling_value_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	set_value( "xp", newVal );
}