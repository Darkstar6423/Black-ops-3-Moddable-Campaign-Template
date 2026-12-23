#using scripts\shared\system_shared;
#using scripts\shared\clientfield_shared;
#using scripts\shared\callbacks_shared;
#insert scripts\shared\shared.gsh;

#namespace persistence_ui;

REGISTER_SYSTEM_EX( "persistence", &__init__, &__init__system__, undefined )

function __init__()
{
	// 1-bit counter signal; XP total/delta + weapon index come from per-player dvars.
	// cp_test_xp_p1..p4 = amount (delta) or total (when cp_test_xp_wN == -100)
	// cp_test_xp_w1..p4 = weapon item index for delta, -1 none, -100 absolute-total sync
	// 1-bit counters (signals only). Per-player dvars carry ID/amount.
	// Challenge: cp_test_challenge_p1..p4 (packed seq/id/amount)
	// Kills: cp_test_kill_p1..p4 (amount)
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
	set_value( "hudRefresh", 0 );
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

function cp_test_lui_load_leveling_hud()
{
	load_hud();
}

// Returns completed challenge count published by Lua (leveling/custom_menus).
// isMedal: 1 = medals only (isMedal == 1)
//          0 = non-medal challenges only (isMedal == 0)
//          undefined / -1 = all challenges
function get_completed_challenge_count( isMedal )
{
	init_model();
	name = "challengeCompleted";
	if ( isdefined( isMedal ) )
	{
		flag = int( isMedal );
		if ( flag == 1 )
		{
			name = "challengeCompletedMedal";
		}
		else if ( flag == 0 )
		{
			name = "challengeCompletedNonMedal";
		}
	}
	model = undefined;
	if ( isdefined( level.levelingmodel ) )
	{
		model = GetUIModel( level.levelingmodel, name );
	}
	if ( !isdefined( model ) )
	{
		return 0;
	}
	value = GetUIModelValue( model );
	if ( !isdefined( value ) )
	{
		return 0;
	}
	return int( value );
}

// Returns total challenge count published by Lua.
// isMedal: 1 = medals only, 0 = non-medal only, undefined/-1 = all.
function get_challenge_total( isMedal )
{
	init_model();
	name = "challengeTotal";
	if ( isdefined( isMedal ) )
	{
		flag = int( isMedal );
		if ( flag == 1 )
		{
			name = "challengeTotalMedal";
		}
		else if ( flag == 0 )
		{
			name = "challengeTotalNonMedal";
		}
	}
	model = undefined;
	if ( isdefined( level.levelingmodel ) )
	{
		model = GetUIModel( level.levelingmodel, name );
	}
	if ( !isdefined( model ) )
	{
		return 0;
	}
	value = GetUIModelValue( model );
	if ( !isdefined( value ) )
	{
		return 0;
	}
	return int( value );
}

function on_player_spawned( localClientNum )
{
	show_leveling_hud( localClientNum );
}

function load_hud()
{
	init_model();
	LuiLoad( "ui.leveling.leveling_hud" );
	LuiLoad( "ui.uieditor.menus.cppurchasesync" );

}

function show_leveling_hud( localClientNum )
{

	if ( !isdefined( localClientNum ) )
	{
		localClientNum = 0;
	}
	init_model();
	wait 2;
	if ( !isdefined( level.cpsyncMenu ) )
	{
		level.cpsyncMenu = CreateLUIMenu( localClientNum, "CPPurchaseSync" );
		OpenLUIMenu( localClientNum, level.cpsyncMenu );
	}
	if ( isdefined( level.levelinghudmenu ) )
	{
		CloseLUIMenu( localClientNum, level.levelinghudmenu );
	}
	level.levelinghudmenu = CreateLUIMenu( localClientNum, "LevelingHUD" );
	OpenLUIMenu( localClientNum, level.levelinghudmenu );
	level thread cp_kick_hud_refresh( localClientNum );
}

function cp_kick_hud_refresh( localClientNum )
{
	wait 1;
	init_model();
	count = 0;
	model = GetUIModel( level.levelingmodel, "hudRefresh" );
	if ( isdefined( model ) )
	{
		count = GetUIModelValue( model );
		if ( !isdefined( count ) )
		{
			count = 0;
		}
	}
	set_value( "hudRefresh", count + 1 );
}

