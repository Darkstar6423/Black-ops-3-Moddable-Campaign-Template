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
	clientfield::register( "toplayer", "levelingxp", 1, 1, "counter", &leveling_value_callback, 0, 0 );
	clientfield::register( "toplayer", "levelingweapon", 1, 12, "int", &leveling_weapon_callback, 0, 1 );
	// 1-bit counters (signals only). Per-player dvars carry ID/amount.
	// Challenge: cp_test_challenge_p1..p4 (packed seq/id/amount)
	// Kills: cp_test_kill_p1..p4 (amount)
	clientfield::register( "toplayer", "ChallengeInc", 1, 1, "counter", &challenge_callback, 0, 0 );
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
	set_value( "challengeCounter", 0 );
	set_value( "challengeId", 0 );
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

function challenge_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	init_model();

	// Challenge payload is communicated via one per-player dvar (set by GSC):
	// cp_test_challenge_p1..p4 = seq*100000 + id*100 + amount
	slot = localClientNum + 1;
	if ( !isdefined( slot ) || slot < 1 || slot > 4 )
	{
		slot = 1;
	}
	packed = GetDvarInt( "cp_test_challenge_p" + slot );
	if ( !isdefined( packed ) || packed <= 0 )
	{
		return;
	}

	seq = int( packed / 100000 );
	rem = packed - (seq * 100000);
	challengeId = int( rem / 100 );
	delta = rem - (challengeId * 100 );

	if ( !isdefined( challengeId ) || challengeId <= 0 )
	{
		return;
	}
	if ( !isdefined( delta ) || delta <= 0 )
	{
		delta = 1;
	}
	if ( !isdefined( seq ) )
	{
		seq = 0;
	}

	// Ignore duplicate/stale deliveries of the same payload (prevents double increment).
	if ( isdefined( level.cp_last_challenge_seq ) && isdefined( level.cp_last_challenge_seq[slot] ) )
	{
		lastSeq = level.cp_last_challenge_seq[slot];
		if ( isdefined( lastSeq ) && seq > 0 && lastSeq == seq )
		{
			return;
		}
	}
	if ( !isdefined( level.cp_last_challenge_seq ) )
	{
		level.cp_last_challenge_seq = [];
	}
	level.cp_last_challenge_seq[slot] = seq;

	set_value( "challengeId", challengeId );
	count = 0;
	model = GetUIModel( level.levelingmodel, "challengeCounter" );
	if ( isdefined( model ) )
	{
		count = GetUIModelValue( model );
		if ( !isdefined( count ) )
		{
			count = 0;
		}
	}
	set_value( "challengeCounter", count + delta );
}

function leveling_kill_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	init_model();

	// Per-player batched amount (set by GSC): cp_test_kill_p1..p4.
	slot = localClientNum + 1;
	if ( !isdefined( slot ) || slot < 1 || slot > 4 )
	{
		slot = 1;
	}
	delta = GetDvarInt( "cp_test_kill_p" + slot );
	if ( !isdefined( delta ) || delta <= 0 )
	{
		delta = 1;
	}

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
	set_value( "killCounter", count + delta );
}

function cp_test_show_leveling_hud()
{
	show_leveling_hud( 0 );
}

function cp_test_lui_load_leveling_hud()
{
	load_hud();
}

// Award challenge progress from CSC.
// Updates the Leveling UI model that Lua (leveling.lua) watches, so progress is
// persisted to cp_test_leveling.txt and challenge rewards/banners still fire.
// Usage: persistence_ui::award_challenge_progress( challengeId, amount );
// amount defaults to 1.
function award_challenge_progress( challengeId, amount )
{
	init_model();
	if ( !isdefined( challengeId ) )
	{
		return;
	}
	id = int( challengeId );
	if ( !isdefined( id ) || id <= 0 )
	{
		return;
	}
	delta = 1;
	if ( isdefined( amount ) )
	{
		delta = int( amount );
	}
	if ( !isdefined( delta ) || delta <= 0 )
	{
		return;
	}

	// Set id first, then increment counter (Lua reads id on counter change).
	set_value( "challengeId", id );
	count = 0;
	model = undefined;
	if ( isdefined( level.levelingmodel ) )
	{
		model = GetUIModel( level.levelingmodel, "challengeCounter" );
	}
	if ( isdefined( model ) )
	{
		count = GetUIModelValue( model );
		if ( !isdefined( count ) )
		{
			count = 0;
		}
	}
	set_value( "challengeCounter", count + delta );
}

// Back-compat alias.
function award_challenge( challengeId, amount )
{
	award_challenge_progress( challengeId, amount );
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
}

function show_leveling_hud( localClientNum )
{
	if ( !isdefined( localClientNum ) )
	{
		localClientNum = 0;
	}
	init_model();
	if ( !isdefined( level.levelinghudmenu ) )
	{
		level.levelinghudmenu = CreateLUIMenu( localClientNum, "LevelingHUD" );
	}
	if ( isdefined( level.levelinghudmenu ) )
	{
		OpenLUIMenu( localClientNum, level.levelinghudmenu );
	}
}

// XP is signaled via 1-bit counter; per-player dvars carry amount + weapon item.
// cp_test_xp_pN: delta amount, or absolute total when cp_test_xp_wN == -100
// cp_test_xp_wN: weapon item index for delta awards, -1 none, -100 absolute-total sync
function leveling_value_callback( localClientNum, oldVal, newVal, bNewEnt, bInitialSnap, fieldName, bWasTimeJump )
{
	init_model();

	slot = localClientNum + 1;
	if ( !isdefined( slot ) || slot < 1 || slot > 4 )
	{
		slot = 1;
	}

	amount = GetDvarInt( "cp_test_xp_p" + slot );
	weaponItem = GetDvarInt( "cp_test_xp_w" + slot, -1 );

	if ( !isdefined( amount ) || amount < 0 )
	{
		return;
	}

	current = 0;
	model = GetUIModel( level.levelingmodel, "xp" );
	if ( isdefined( model ) )
	{
		current = GetUIModelValue( model );
		if ( !isdefined( current ) )
		{
			current = 0;
		}
	}

	// Absolute total sync (spawn/load/resync). No weapon attribution.
	if ( isdefined( weaponItem ) && weaponItem == -100 )
	{
		if ( amount >= current )
		{
			set_value( "xp", amount );
		}
		return;
	}

	// Absolute total award (batched on server). Publish weapon item first so Lua
	// can attribute the XP gain to the correct weapon.
	if ( isdefined( weaponItem ) && weaponItem >= 0 )
	{
		set_value( "weaponItemIndex", weaponItem );
	}

	if ( amount >= current )
	{
		set_value( "xp", amount );
	}
}