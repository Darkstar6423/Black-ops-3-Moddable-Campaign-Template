#using scripts\shared\system_shared;
#using scripts\shared\clientfield_shared;
#using scripts\shared\callbacks_shared;
#using scripts\shared\rank_shared;
#using scripts\shared\util_shared;
#using scripts\cp\cp_custom_cores;
#insert scripts\shared\shared.gsh;

#namespace persistence;

#precache( "eventstring", "cp_xp_notify" );
#precache( "eventstring", "cp_challenge_notify" );
#precache( "eventstring", "cp_collectible_notify" );
#precache( "eventstring", "cp_map_complete_notify" );

REGISTER_SYSTEM_EX( "persistence", &__init__, &__init__system__, undefined )

function __init__()
{
	// XP uses per-player dvars + 1-bit counter signal (same pattern as kills/challenges).
	// cp_test_xp_p1..p4 = xp increase (delta only)
	// cp_test_xp_w1..p4 = weapon item index for the increase, -1 = no weapon
	// Per-player dvars carry IDs/amounts; 1-bit counters are just increment signals.
	// cp_test_challenge_p1..p4 = packed challenge payload (seq/id/amount)
	// cp_test_kill_p1..p4 = kill amount
	callback::on_start_gametype( &on_start_gametype );
	callback::on_connect( &on_player_connect );
	callback::on_spawned( &on_player_spawned );
	callback::on_actor_killed(&on_actor_killed);
	callback::on_vehicle_killed(&on_actor_killed);
}

function __init__system__()
{
	if ( isdefined( level.levelinginitialized ) )
	{
		return;
	}
	level.levelinginitialized = 1;
}

function on_start_gametype()
{
	level.levelingbaseconfig = 250;
	level.levelingstepconfig = 50;
	level.levelingaikillconfig = 50;
	thread ensure_rank_curve();
	level thread watch_map_completion();
	if ( isdefined( level.rankTable ) && isdefined( level.maxRank ) )
	{
		//iprintln( "cp_test rank table cap=" + ( level.maxRank + 1 ) + " maxxp=" + rank::getRankInfoMaxXp( level.maxRank ) );
	}
}

// The stock skipto script sets level.level_ending when the last objective of a map
// is finished, before the fade out and the after action report.
function watch_map_completion()
{
	if ( isdefined( level.cp_completion_map ) || !sessionmodeiscampaigngame() || sessionmodeiscampaignzombiesgame() )
	{
		return;
	}
	// Read at map start: the next map can be preloaded before this one ends.
	map_name = tolower( getdvarstring( "ui_mapname" ) );
	if ( getsubstr( map_name, 0, 3 ) != "cp_" )
	{
		map_name = level.script;
	}
	level.cp_completion_map = map_name;
	if ( issubstr( map_name, "cp_sh_" ) )
	{
		return;
	}
	while ( !( isdefined( level.level_ending ) && level.level_ending ) )
	{
		wait( 0.05 );
	}
	complete_current_map();
}

// Saves the current map as completed for every player. Custom maps that do not end
// through the stock skipto flow can call persistence::complete_current_map().
function complete_current_map()
{
	if ( !isdefined( level.cp_completion_map ) )
	{
		return;
	}
	mission = completed_mission_name( level.cp_completion_map );
	if ( mission == "" )
	{
		return;
	}
	difficulty = 0;
	if ( isdefined( level.gameskilllowest ) )
	{
		difficulty = int( level.gameskilllowest );
	}
	else if ( isdefined( level.gameskill ) )
	{
		difficulty = int( level.gameskill );
	}
	// 0 means "not a stock map"; the UI then uses its own ui_mapname.
	id = coll_map_id( mission );
	// Repeated in case a client is rebuilding its HUD; saving twice is harmless.
	for ( i = 0; i < 3; i++ )
	{
		foreach ( player in getplayers() )
		{
			player LUINotifyEvent( &"cp_map_complete_notify", 2, id, difficulty );
		}
		wait( 0.5 );
	}
}

// Some stock missions span several maps. Only the last one completes the mission,
// which the UI lists under the first map's name.
function completed_mission_name( map_name )
{
	switch ( map_name )
	{
		case "cp_mi_sing_biodomes":
		case "cp_mi_cairo_ramses":
		case "cp_mi_cairo_infection":
		case "cp_mi_cairo_infection2":
		case "cp_mi_cairo_lotus":
		case "cp_mi_cairo_lotus2":
			return "";
		case "cp_mi_sing_biodomes2":
			return "cp_mi_sing_biodomes";
		case "cp_mi_cairo_ramses2":
			return "cp_mi_cairo_ramses";
		case "cp_mi_cairo_infection3":
			return "cp_mi_cairo_infection";
		case "cp_mi_cairo_lotus3":
			return "cp_mi_cairo_lotus";
	}
	return map_name;
}

function on_player_connect()
{

	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	self.levelinggranted = 0;

	self thread cp_purchase_listener();
	self cp_custom_cores::on_player_connect();
	self.pers["rankxp"] = 0;
	self.pers["rank"] = 0;
	ensure_rank_curve();
	self thread bootstrap_saved_xp();
}

function bootstrap_saved_xp()
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	// Keep pers aligned with the mod's saved XP (GetDStat/SetDStat are disabled in GSC). The stock campaign rank
	// system writes its own mission/accolade XP into these fields through the
	// engine's AddRankXPValue. Without this clamp that stock XP leaks into
	// get_xp(), gets credited during the mission, and is then lost at the AAR
	// boundary because it was never written to cp_test_leveling.txt.
	while ( isdefined( self ) && isplayer( self ) )
	{
		savedXp = get_xp();
		if ( isdefined( savedXp ) && savedXp >= 0 )
		{
			curXp = 0;
			if ( isdefined( self.pers["rankxp"] ) )
			{
				curXp = int( self.pers["rankxp"] );
			}
			if ( curXp != savedXp )
			{
				self.pers["rankxp"] = savedXp;
				info = get_info();
				rankid = info.levelnum - 1;
				if ( rankid < 0 )
				{
					rankid = 0;
				}
				prestige = 0;
				if ( isdefined( self.pers["plevel"] ) )
				{
					prestige = int( self.pers["plevel"] );
				}
				self.pers["rank"] = rankid;
				self.cur_ranknum = rankid;
				self.levelingnativerank = rankid;
				// Force the rank back: the stock XP add may have changed it.
				self setrank( rankid, prestige );
			}
		}
		wait 0.25;
	}
}

function on_actor_killed( params )
{
		if ( !sessionmodeiscampaigngame() )
		{
			return;
		}
		attacker = params.eattacker;
		amount = level.levelingaikillconfig;


		amount = amount * (self.maxhealth / 100);
		

		if ( !isdefined( amount ) || amount < 50 )
		{
			amount = 50;
		}
		if(!isplayer(attacker) && isdefined(attacker.owner))
		{
			attacker = attacker.owner;
		}

		weapon = undefined;
		if ( isplayer( attacker ) && isdefined( params.weapon ) && params.weapon == attacker GetCurrentWeapon() )
		{
			weapon = params.weapon;
		}
	attacker thread award_challenge( 10 );
	attacker award_kill( weapon );
}


function cp_medals_loop()
{
	self endon( "disconnect" );
	if ( !isdefined( level.script ) || !isSubStr( level.script, "_sh_" ) )
	{
		return;
	}
	n_player = self GetEntityNumber();
	{
		ents = GetEntArray( "medals", "script_noteworthy" );
		bunk = [];
		for ( i = 0; i < ents.size; i++ )
		{
			if ( isdefined( ents[i].targetname ) && ents[i].targetname == "player_bunk_" + n_player )
			{
				bunk[bunk.size] = ents[i];
			}
		}
		medalRaw = "";
		if ( isdefined( self.cp_medals_raw ) )
		{
			medalRaw = self.cp_medals_raw;
		}
		flags = StrTok( medalRaw, "," );
		for ( i = 0; i < bunk.size; i++ )
		{
			if ( isdefined( flags[i] ) )
			{
				parts = StrTok( flags[i], ":" );
				id = int( parts[0] );
				suffix = "" + id;
				if ( id < 10 )
				{
					suffix = "0" + id;
				}
				if ( isdefined( parts[1] ) && parts[1] == "1" )
				{
					bunk[i] SetModel( "p7_medal_achievements_safehouse_" + suffix );
					bunk[i] show();
					continue;
				}
			}
			bunk[i] Hide();
		}
	}
}

function watch_upgraded_rigs()
{
	self endon( "disconnect" );
	self endon( "death" );
	for ( ;; )
	{
		wait( 1 );
		if ( !isdefined( level._cybercom_rig_ability ) )
		{
			continue;
		}
		
		indexes = owned_item_indexes();
		foreach ( ability in level._cybercom_rig_ability )
		{
			proindex = getitemindexfromref( ability.name + "_pro" );
			if ( proindex == -1 || !is_owned_item( indexes, proindex ) )
			{
				continue;
			}
			if ( self hascybercomrig( ability.name ) == 1 )
			{
				slots = [];
				slots[0] = "cybercom_tacrig1";
				slots[1] = "cybercom_tacrig2";
				for ( slot = 0; slot < slots.size; slot++ )
				{
					rig = self getloadoutitemref( self.class_num, slots[slot] );
					if ( isdefined( rig ) && rig.size > 4 && getsubstr( rig, rig.size - 4 ) == "_pro" )
					{
						rig = getsubstr( rig, 0, rig.size - 4 );
					}
					if ( isdefined( rig ) && rig == ability.name )
					{
						self setcybercomrig( ability.name, 1, slot );
					}
				}
			}
		}
	}
}

function on_player_spawned()
{
	if ( !sessionmodeiscampaigngame() )
	{
		return;
	}
	self sync_client();

	self thread cp_purchase_listener();
	self thread cp_reapply_on_loadout_change();
	self thread cp_request_purchase_sync();
	self thread give_purchased_cybercores();
	self thread watch_upgraded_rigs();
	self thread watch_loadout_changes();
	self thread collectible_sync_loop();
	self cp_custom_cores::on_player_spawned();
}

// Re-selecting a class at the mobile armory reapplies the loadout through
// stock giveloadout (which resets cybercores from the native purchase
// state) without respawning. The armory UI answers with a "menuresponse"
// notify (menu "ChooseClass_InGame", response = chosen class or "cancel");
// wait for that, give stock a few seconds to finish reapplying, then
// re-apply the purchased grants.
function watch_loadout_changes()
{
	if ( isdefined( self.levelingloadoutwatch ) && self.levelingloadoutwatch )
	{
		return;
	}
	self.levelingloadoutwatch = 1;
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
				self thread give_purchased_cybercores();
			}
		}
	}
}

function watch_loadout_cleanup()
{
	self waittill( "death" );
	self.levelingloadoutwatch = 0;
}


function get_xp()
{
	// The saved XP comes from the owning client (cp_xp_override, sent through the
	// purchase sync). Until it arrives, pers["rankxp"] is the only value. The
	// bootstrap loop keeps pers equal to this value, which also clamps the stock
	// AddRankXPValue writes out of the mission total.
	if ( isdefined( self ) && isplayer( self ) && isdefined( self.cp_xp_override ) )
	{
		return self.cp_xp_override;
	}
	xp = 0;
	if ( isdefined( self ) && isdefined( self.pers["rankxp"] ) )
	{
		xp = self.pers["rankxp"];
	}
	if ( xp < 0 )
	{
		xp = 0;
	}
	return xp;
}

function load_saved_xp()
{
	return get_xp();
}

function save_saved_xp( value )
{
	if ( !isdefined( self ) )
	{
		return;
	}
	self.pers["rankxp"] = value;
	if ( isdefined( self.cp_xp_override ) )
	{
		self.cp_xp_override = value;
	}
	rankid = get_info().levelnum - 1;
	if ( rankid < 0 )
	{
		rankid = 0;
	}
	self.pers["rank"] = rankid;
}

function game_level_cap()
{
	if ( isdefined( level.maxRank ) )
	{
		return level.maxRank + 1;
	}
	return 1000;
}

function game_rank_value( prefix, rankid )
{
	if ( rankid < 0 || !isdefined( level.rankTable ) )
	{
		return -1;
	}
	if ( prefix == "min" )
	{
		return rank::getRankInfoMinXP( rankid );
	}
	if ( prefix == "amt" )
	{
		return rank::getRankInfoXPAmt( rankid );
	}
	if ( prefix == "max" )
	{
		return rank::getRankInfoMaxXp( rankid );
	}
	return -1;
}

function xp_to_next( levelnum )
{
	cap = game_level_cap();
	if ( levelnum >= cap )
	{
		return 0;
	}
	amount = game_rank_value( "amt", levelnum - 1 );
	if ( amount >= 0 )
	{
		return amount;
	}
	base = level.levelingbaseconfig;
	step = level.levelingstepconfig;
	if ( !isdefined( base ) || base < 1 )
	{
		base = 250;
	}
	if ( !isdefined( step ) || step < 0 )
	{
		step = 50;
	}
	return base + ( ( levelnum - 1 ) * step );
}

function xp_for_level( levelnum )
{
	minimum = game_rank_value( "min", levelnum - 1 );
	if ( minimum >= 0 )
	{
		return minimum;
	}
	total = 0;
	for ( rankid = 1; rankid < levelnum; rankid++ )
	{
		total += xp_to_next( rankid );
	}
	return total;
}

function get_max_xp()
{
	cap = game_level_cap();
	maximum = game_rank_value( "max", cap - 1 );
	if ( maximum >= 0 )
	{
		return maximum;
	}
	total = 0;
	for ( levelnum = 1; levelnum < cap; levelnum++ )
	{
		total += xp_to_next( levelnum );
	}
	return total;
}

function get_info()
{
	xp = load_saved_xp();
	if ( xp < 0 )
	{
		xp = 0;
	}
	maxxp = get_max_xp();
	if ( xp > maxxp )
	{
		xp = maxxp;
	}
	cap = game_level_cap();
	levelnum = 1;
	while ( levelnum < cap )
	{
		minimum = game_rank_value( "min", levelnum );
		if ( minimum < 0 )
		{
			minimum = xp_for_level( levelnum + 1 );
		}
		if ( xp < minimum )
		{
			break;
		}
		levelnum++;
	}
	levelxp = xp_for_level( levelnum );
	needed = xp_to_next( levelnum );
	maximum = game_rank_value( "max", levelnum - 1 );
	if ( maximum < 0 )
	{
		maximum = levelxp + needed;
	}
	into = xp - levelxp;
	if ( into < 0 )
	{
		into = 0;
	}
	if ( !isdefined( needed ) || needed < 0 )
	{
		needed = 0;
	}
	info = SpawnStruct();
	info.levelnum = levelnum;
	info.xp = xp;
	info.levelxp = levelxp;
	info.into = into;
	info.needed = needed;
	info.remaining = maximum - xp;
	if ( info.remaining < 0 )
	{
		info.remaining = 0;
	}
	if ( needed > 0 )
	{
		info.progress = into / needed;
	}
	else
	{
		info.progress = 1;
	}
	if ( levelnum >= cap )
	{
		info.levelxp = 0;
		info.into = 0;
		info.needed = 0;
		info.remaining = 0;
		info.progress = 1;
	}
	info.ismax = levelnum >= cap;
	return info;
}

function has_clientnum()
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return false;
	}
	// Playerstate clientfields are set on the player entity itself, so no separate
	// client number is required. Only entity validity matters here.
	return true;
}

function sync_native_rank( info )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	rankid = info.levelnum - 1;
	if ( rankid < 0 )
	{
		rankid = 0;
	}
	prestige = 0;
	if ( isdefined( self.pers["plevel"] ) )
	{
		prestige = int( self.pers["plevel"] );
	}
	self.pers["rankxp"] = info.xp;
	self.pers["rank"] = rankid;
	self.cur_ranknum = rankid;
	if ( !isdefined( self.levelingnativerank ) || self.levelingnativerank != rankid )
	{
		self.levelingnativerank = rankid;
		self setrank( rankid, prestige );
	}
	//iprintln( "[cp_test native rank synced rankid=" + rankid + "] [level=" + info.levelnum + "] [xp=" + info.xp + "]" );
}

// The UI derives every display value from XP, so it needs the real campaign rank
// thresholds. Publish them once as:
//   minXP(rank 0), minXP(rank 1), ..., minXP(last rank), maxXP(last rank)
// Lua reads index L as the cumulative XP needed for level L (L = rank + 1), and
// the final number as the total XP cap. cp_test_leveling_curve is registered in
// mod.cfg because GSC SetDvar cannot create a dvar that does not already exist.
function ensure_rank_curve()
{
	if ( isdefined( level.levelingcurvepublished ) && level.levelingcurvepublished )
	{
		return;
	}
	if ( !isdefined( level.rankTable ) )
	{
		return;
	}
	lastRank = 0;
	while ( lastRank < 200 && isdefined( level.rankTable[lastRank + 1] ) )
	{
		lastRank++;
	}
	if ( lastRank < 1 )
	{
		return;
	}
	curve = "" + rank::getRankInfoMinXP( 0 );
	for ( rankid = 1; rankid <= lastRank; rankid++ )
	{
		curve = curve + "," + rank::getRankInfoMinXP( rankid );
	}
	curve = curve + "," + rank::getRankInfoMaxXp( lastRank );
	setdvar( "cp_test_leveling_curve", curve );
	// Confirm the write landed. The dvar is registered in mod.cfg; if that did not
	// run, SetDvar is a no-op and the UI keeps its fallback curve.
	if ( getdvarstring( "cp_test_leveling_curve", "" ) != curve )
	{
		iprintln( "cp_test curve dvar unavailable" );
		return;
	}
	level.levelingcurvepublished = 1;
	//iprintln( "cp_test rank curve published levels=" + ( lastRank + 1 ) + " firstAmt=" + ( rank::getRankInfoMinXP( 1 ) - rank::getRankInfoMinXP( 0 ) ) + " maxxp=" + rank::getRankInfoMaxXp( lastRank ) );
}

function sync_client()
{
	if ( !isdefined( self ) || !self has_clientnum() )
	{
		return;
	}
	info = get_info();
	rankid = info.levelnum - 1;
	if ( rankid < 0 )
	{
		rankid = 0;
	}
	self.pers["rank"] = rankid;
	sync_native_rank( info );
	//iprintln( "cp_test published xp=" + info.xp );
	// Publish the rank thresholds after XP so a dvar problem cannot block delivery.
	ensure_rank_curve();
}

function award_kill( weapon )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}

	itemIndex = -1;
	if ( isdefined( weapon ) )
	{
		itemIndex = getbaseweaponitemindex( weapon );
	}
	self.levelingKillWeapon = itemIndex + 1;

	self queue_kill_increment();
	//iprintln( "cp_test kill weapon=" + itemIndex );
}

function queue_kill_increment()
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	if ( !isdefined( self.levelingKillQueue ) )
	{
		self.levelingKillQueue = 0;
	}
	self.levelingKillQueue++;

	if ( isdefined( self.levelingKillFlush ) && self.levelingKillFlush )
	{
		return;
	}
	self.levelingKillFlush = 1;
	self thread flush_kill_increment();
}

function flush_kill_increment()
{
	self endon( "disconnect" );

	waittillframeend;

	while ( isdefined( self ) && isdefined( self.levelingKillQueue ) && self.levelingKillQueue > 0 )
	{
		amount = self.levelingKillQueue;
		if ( amount > 7 )
		{
			amount = 7;
		}
		self.levelingKillQueue -= amount;

		slot = self getentitynumber() + 1;
		if ( slot < 1 )
		{
			slot = 1;
		}
		if ( slot > 4 )
		{
			slot = 4;
		}
		self send_challenge_info( true, 1, amount );
		self send_xp_increment( amount );

		if ( isdefined( self.levelingKillQueue ) && self.levelingKillQueue > 0 )
		{
			waittillframeend;
		}
	}

	self.levelingKillFlush = 0;
}

// Increment a challenge/medal by numeric ID.
// ID/amount are packed into per-player dvar cp_test_challenge_p1..p4.
// ChallengeInc is a 1-bit counter signal; same-frame awards are batched by ID.
// Progress is persisted in cp_test_leveling.txt by Lua/native on the client.
function award_challenge( challengeId )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	id = int( challengeId );
	if ( !isdefined( id ) || id <= 0 )
	{
		return;
	}

	self queue_challenge_increment( id );
}

function queue_challenge_increment( challengeId )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	id = int( challengeId );
	if ( !isdefined( id ) || id <= 0 )
	{
		return;
	}

	if ( !isdefined( self.levelingChallengeQueue ) )
	{
		self.levelingChallengeQueue = [];
	}

	// Merge same-ID increments (same-frame batching) but keep different IDs as separate entries.
	merged = 0;
	foreach ( entry in self.levelingChallengeQueue )
	{
		if ( isdefined( entry ) && isdefined( entry.id ) && entry.id == id )
		{
			if ( !isdefined( entry.count ) )
			{
				entry.count = 0;
			}
			entry.count++;
			merged = 1;
			break;
		}
	}
	if ( !merged )
	{
		entry = spawnstruct();
		entry.id = id;
		entry.count = 1;
		self.levelingChallengeQueue[self.levelingChallengeQueue.size] = entry;
	}

	if ( isdefined( self.levelingChallengeFlush ) && self.levelingChallengeFlush )
	{
		return;
	}
	self.levelingChallengeFlush = 1;
	self thread flush_challenge_increment();
}

function send_challenge_info( isEvent, id, amount )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	if ( isEvent )
	{
		return;
	}
	self LUINotifyEvent( &"cp_challenge_notify", 2, id, amount );
}

function flush_challenge_increment()
{
	self endon( "disconnect" );

	waittillframeend;

	while ( isdefined( self ) && isdefined( self.levelingChallengeQueue ) && self.levelingChallengeQueue.size > 0 )
	{
		entry = self.levelingChallengeQueue[0];
		if ( !isdefined( entry ) || !isdefined( entry.id ) || !isdefined( entry.count ) || entry.count <= 0 )
		{
			newQueue = [];
			for ( i = 1; i < self.levelingChallengeQueue.size; i++ )
			{
				newQueue[newQueue.size] = self.levelingChallengeQueue[i];
			}
			self.levelingChallengeQueue = newQueue;
			continue;
		}

		slot = self getentitynumber() + 1;
		if ( slot < 1 )
		{
			slot = 1;
		}
		if ( slot > 4 )
		{
			slot = 4;
		}

		id = int( entry.id );
		amount = entry.count;
		if ( amount > 7 )
		{
			amount = 7;
		}

		self send_challenge_info( false, id, amount );

		entry.count -= amount;
		if ( entry.count <= 0 )
		{
			newQueue = [];
			for ( i = 1; i < self.levelingChallengeQueue.size; i++ )
			{
				newQueue[newQueue.size] = self.levelingChallengeQueue[i];
			}
			self.levelingChallengeQueue = newQueue;
		}

		if ( isdefined( self.levelingChallengeQueue ) && self.levelingChallengeQueue.size > 0 )
		{
			// Extra spacing so the client processes this payload before we overwrite it.
			wait 0.2;
		}
	}

	self.levelingChallengeFlush = 0;
}

function award_xp( amount, weapon )
{
	if ( !isdefined( amount ) || amount <= 0 || !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}

	weaponItem = -1;
	if ( isdefined( weapon ) )
	{
		itemIndex = getbaseweaponitemindex( weapon );
		if ( isdefined( itemIndex ) && itemIndex >= 0 )
		{
			weaponItem = itemIndex;
		}
	}

	amountInt = int( amount );
	if ( !isdefined( amountInt ) || amountInt <= 0 )
	{
		return;
	}

	oldxp = get_xp();
	maxxp = get_max_xp();
	delta = amountInt;
	if ( ( oldxp + delta ) > maxxp )
	{
		delta = maxxp - oldxp;
	}
	if ( !isdefined( delta ) || delta <= 0 )
	{
		return;
	}

	xp = oldxp + delta;
	save_saved_xp( xp );
	newinfo = get_info();
	sync_native_rank( newinfo );
	ensure_rank_curve();

}

function send_xp_increment( amount )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	weaponValue = 0;
	if ( isdefined( self.levelingKillWeapon ) && self.levelingKillWeapon > 0 )
	{
		weaponValue = self.levelingKillWeapon;
	}
	if ( !isdefined( self.levelingKillTotal ) )
	{
		self.levelingKillTotal = 0;
	}
	self.levelingKillTotal += amount;
	self LUINotifyEvent( &"cp_xp_notify", 2, weaponValue, self.levelingKillTotal );
}


function cp_purchase_listener()
{
	self endon( "disconnect" );
	if ( isdefined( self.cp_purchase_listening ) && self.cp_purchase_listening )
	{
		return;
	}
	self.cp_purchase_listening = 1;
	for ( ;; )
	{
		self waittill( "menuresponse", str_menu, response );
		if ( str_menu != "FullscreenMovie" || !isdefined( response ) )
		{
			continue;
		}
		if ( getsubstr( response, 0, 3 ) == "mdl" )
		{
			self.cp_medals_raw = getsubstr( response, 3 );
			self thread cp_medals_loop();
		}
		if ( getsubstr( response, 0, 3 ) == "col" )
		{
			self.cp_collectibles_raw = getsubstr( response, 3 );
		}
		if ( getsubstr( response, 0, 2 ) == "xp" )
		{
			//iprintln( "CP DEBUG xp response [" + response + "]" );
		}
		if ( getsubstr( response, 0, 2 ) == "xp" && response.size > 2 )
		{
			self.cp_xp_sent = int( getsubstr( response, 2 ) );
			self thread cp_apply_sent_xp();
		}
		if ( getsubstr( response, 0, 4 ) == "part" )
		{
			idx = int( getsubstr( response, 4, 5 ) );
			total = int( getsubstr( response, 5, 6 ) );
			if ( idx == 1 )
			{
				self.cp_purchase_parts = [];
			}
			self.cp_purchase_parts[ idx ] = getsubstr( response, 6 );
			if ( idx == total )
			{
				raw = "";
				complete = 1;
				for ( i = 1; i <= total; i++ )
				{
					if ( !isdefined( self.cp_purchase_parts[ i ] ) )
					{
						complete = 0;
						break;
					}
					raw = raw + self.cp_purchase_parts[ i ];
				}
				if ( complete )
				{
					self.cp_purchase_raw = raw;
					//self iPrintLn( "cp parts " + total + " len " + raw.size );
					self thread give_purchased_cybercores();
				}
			}
		}
	}
}

function cp_reapply_on_loadout_change()
{
	self endon( "disconnect" );
	if ( isdefined( self.cp_reapply_watching ) && self.cp_reapply_watching )
	{
		return;
	}
	self.cp_reapply_watching = 1;
	for ( ;; )
	{
		self waittill( "loadout_changed" );
		wait( 1 );
		if ( isdefined( self ) && isalive( self ) && isdefined( self.cp_purchase_raw ) )
		{
			self thread give_purchased_cybercores();
		}
	}
}

function cp_apply_sent_xp()
{
	if ( !isdefined( self ) || !isplayer( self ) || !isdefined( self.cp_xp_sent ) )
	{
		return;
	}
	self.cp_xp_override = self.cp_xp_sent;
	self.pers["rankxp"] = self.cp_xp_override;
	self sync_client();
}

function cp_request_purchase_sync()
{
	self endon( "disconnect" );
	if ( isdefined( self.cp_sync_map ) && self.cp_sync_map == level.script )
	{
		return;
	}
	wait( 5 );
	if ( isdefined( self ) && isalive( self ) )
	{
		self.cp_sync_map = level.script;
		self openmenu( "CPPurchaseSync" );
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
	if ( !isdefined( raw ) || raw == "" )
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

function is_melee_cybercore( type, flag )
{
	if ( type == 1 && flag == 64 )
	{
		return true;
	}
	if ( type == 2 && flag == 2 )
	{
		return true;
	}
	if ( type == 0 && flag == 16 )
	{
		return true;
	}
	return false;
}

function give_purchased_cybercores()
{
	waittillframeend;
	if ( !isdefined( self ) || !isplayer( self ) || !sessionmodeiscampaigngame() )
	{
		return;
	}
	self endon( "death" );
	// Re-checked on every spawn: the purchased-items dvar is published by the
	// Lua side, and the HUD may not have published yet on the very first spawn.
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
	types = [];
	types[types.size] = 0;
	types[types.size] = 1;
	types[types.size] = 2;
	flags = [];
	flags[flags.size] = 1;
	flags[flags.size] = 2;
	flags[flags.size] = 4;
	flags[flags.size] = 8;
	flags[flags.size] = 16;
	flags[flags.size] = 32;
	flags[flags.size] = 64;
	for ( typeindex = 0; typeindex < types.size; typeindex++ )
	{
		type = types[typeindex];
		for ( flagindex = 0; flagindex < flags.size; flagindex++ )
		{
			flag = flags[flagindex];
			name = getcybercomabilityname( type, flag );
			if ( !isdefined( name ) || name == "" )
			{
				continue;
			}
			index = getitemindexfromref( name );
			proindex = getitemindexfromref( name + "_pro" );
			upgraded = is_owned_item( indexes, proindex );
			if ( !upgraded && !is_owned_item( indexes, index ) && index != 100 && index != 114 && index != 128 )
			{
				continue;
			}
			self setcybercomability( name, upgraded );
			//iprintln( "cp_test cybercore grant " + name + " upgraded=" + upgraded );
			if ( is_melee_cybercore( type, flag ) )
			{
				if ( upgraded )
				{
					weapon = getcybercomweapon( type, flag, 1 );
				}
				else
				{
					weapon = getcybercomweapon( type, flag, 0 );
				}
				if ( upgraded && isdefined( weapon ) )
				{
					baseweapon = getcybercomweapon( type, flag, 0 );
					if ( isdefined( baseweapon ) && baseweapon != weapon && self hasweapon( baseweapon ) )
					{
						self takeweapon( baseweapon );
					}
				}
				if ( isdefined( weapon ) && !self hasweapon( weapon ) )
				{
					self giveweapon( weapon );
					//iprintln( "cp_test cybercore weapon " + name );
				}
			}
		}
	}
}

// Collectibles: the text save (via Lua) is the source of truth. Lua
// publishes owned masks per map in cp_test_collectibles_published
// ("map=mask,...", mask bit i = collectible i owned); mirror them into the
// stock non-checkpoint storage the player room reads, and hide this map's
// already-collected models. Dstat functions are not used (unreliable here);
// pickups are detected by reading back the non-checkpoint flag stock sets in
// its pickup handler, and signalled to Lua through
// cp_test_collectible_pickup ("map|index|seq") for saving.
function collectible_sync_loop()
{
	if ( isdefined( self.cp_collsyncwatch ) && self.cp_collsyncwatch )
	{
		return;
	}
	self.cp_collsyncwatch = 1;
	self thread collectible_sync_cleanup();
	self endon( "death" );
	self endon( "disconnect" );
	if ( isdefined( level.collectibles ) )
	{
		foreach ( collectible in level.collectibles )
		{
			self thread watch_collectible_trigger( collectible );
		}
	}
	for ( ;; )
	{
		apply_published_collectibles();
		detect_collectible_pickups();
		wait( 1 );
	}
}

function watch_collectible_trigger( collectible )
{
	self endon( "death" );
	self endon( "disconnect" );
	if ( !isdefined( collectible ) || !isdefined( collectible.index ) || !isdefined( collectible.trigger ) )
	{
		return;
	}
	for ( ;; )
	{
		collectible.trigger waittill( "trigger", activator );
		if ( !isdefined( activator ) || activator != self )
		{
			continue;
		}
		signal_collectible_pickup( collectible.index );
	}
}

function signal_collectible_pickup( index )
{
	map_name = getrootmapname();
	key = coll_sent_key( map_name, index );
	if ( coll_is_sent( key ) )
	{
		return;
	}
	coll_mark_sent( key );
	if ( !isdefined( self.cp_collseq ) )
	{
		self.cp_collseq = 0;
	}
	self.cp_collseq++;
	if ( index < 0 || index > 9 )
	{
		return;
	}
	self LUINotifyEvent( &"cp_collectible_notify", 1, index );
}

function coll_map_names()
{
	names = [];
	names[names.size] = "cp_mi_eth_prologue";
	names[names.size] = "cp_mi_cairo_aquifer";
	names[names.size] = "cp_mi_cairo_infection";
	names[names.size] = "cp_mi_cairo_infection2";
	names[names.size] = "cp_mi_cairo_infection3";
	names[names.size] = "cp_mi_cairo_lotus";
	names[names.size] = "cp_mi_cairo_lotus2";
	names[names.size] = "cp_mi_cairo_lotus3";
	names[names.size] = "cp_mi_cairo_ramses";
	names[names.size] = "cp_mi_sing_sgen";
	names[names.size] = "cp_mi_sing_vengeance";
	names[names.size] = "cp_mi_sing_blackstation";
	names[names.size] = "cp_mi_sing_biodomes";
	names[names.size] = "cp_mi_zurich_newworld";
	names[names.size] = "cp_mi_zurich_coalescence";
	names[names.size] = "cp_sh_mobile";
	return names;
}

function coll_map_id( map_name )
{
	names = coll_map_names();
	for ( i = 0; i < names.size; i++ )
	{
		if ( names[i] == map_name )
		{
			return i + 1;
		}
	}
	return 0;
}

function coll_map_name( id )
{
	names = coll_map_names();
	if ( id < 1 || id > names.size )
	{
		return "";
	}
	return names[id - 1];
}

function collectible_sync_cleanup()
{
	self waittill( "death" );
	self.cp_collsyncwatch = 0;
}

function coll_sent_key( map_name, index )
{
	return map_name + "|" + index;
}

function coll_is_sent( key )
{
	if ( !isdefined( self.cp_collsent ) )
	{
		return false;
	}
	foreach ( sent in self.cp_collsent )
	{
		if ( sent == key )
		{
			return true;
		}
	}
	return false;
}

function coll_mark_sent( key )
{
	if ( !isdefined( self.cp_collsent ) )
	{
		self.cp_collsent = [];
	}
	if ( !coll_is_sent( key ) )
	{
		self.cp_collsent[self.cp_collsent.size] = key;
	}
}

function apply_published_collectibles()
{
	raw = "";
	if ( isdefined( self.cp_collectibles_raw ) )
	{
		raw = self.cp_collectibles_raw;
	}
	if ( raw == "" )
	{
		return;
	}
	if ( isdefined( self.cp_collappliedraw ) && self.cp_collappliedraw == raw )
	{
		return;
	}
	self.cp_collappliedraw = raw;
	current_map = getrootmapname();
	entries = strtok( raw, "," );
	foreach ( entry in entries )
	{
		parts = strtok( entry, ":" );
		if ( parts.size != 2 )
		{
			continue;
		}
		map_name = coll_map_name( int( parts[0] ) );
		if ( map_name == "" )
		{
			continue;
		}
		mask = int( parts[1] );
		if ( !missionhascollectibles( map_name ) )
		{
			continue;
		}
		remaining = mask;
		for ( i = 0; i < 10; i++ )
		{
			bit = remaining % 2;
			remaining = int( remaining / 2 );
			if ( bit != 1 )
			{
				continue;
			}
			if ( map_name == current_map )
			{
				self setnoncheckpointdata( "collectibles" + i + "value", 1 );
				hide_collected_model( i );
			}
			coll_mark_sent( coll_sent_key( map_name, i ) );
		}
	}
}

function hide_collected_model( index )
{
	if ( !isdefined( level.collectibles ) )
	{
		return;
	}
	foreach ( collectible in level.collectibles )
	{
		if ( !isdefined( collectible ) || !isdefined( collectible.index ) || collectible.index != index )
		{
			continue;
		}
		if ( isdefined( collectible.mdl_collectible ) )
		{
			collectible.mdl_collectible setinvisibletoplayer( self );
		}
		if ( isdefined( collectible.trigger ) )
		{
			collectible.trigger setinvisibletoplayer( self );
		}
	}
}

function detect_collectible_pickups()
{
	map_name = getrootmapname();
	if ( !missionhascollectibles( map_name ) || !isdefined( level.collectibles ) )
	{
		return;
	}
	foreach ( collectible in level.collectibles )
	{
		if ( !isdefined( collectible ) || !isdefined( collectible.index ) )
		{
			continue;
		}
		if ( !self getnoncheckpointdata( "collectibles" + collectible.index + "value" ) )
		{
			continue;
		}
		signal_collectible_pickup( collectible.index );
	}
}
