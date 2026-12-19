#using scripts\shared\system_shared;
#using scripts\shared\clientfield_shared;
#using scripts\shared\callbacks_shared;
#using scripts\shared\rank_shared;
#using scripts\shared\util_shared;
#insert scripts\shared\shared.gsh;

#namespace persistence;

REGISTER_SYSTEM_EX( "persistence", &__init__, &__init__system__, undefined )

function __init__()
{
	// XP uses per-player dvars + 1-bit counter signal (same pattern as kills/challenges).
	// cp_test_xp_p1..p4 = xp amount (delta for awards, total for sync)
	// cp_test_xp_w1..p4 = weapon item index for delta awards, -1 = no weapon, -100 = absolute-total sync
	clientfield::register( "toplayer", "levelingxp", 1, 1, "counter" );
	clientfield::register( "toplayer", "levelingweapon", 1, 12, "int" );
	// Per-player dvars carry IDs/amounts; 1-bit counters are just increment signals.
	// cp_test_challenge_p1..p4 = packed challenge payload (seq/id/amount)
	// cp_test_kill_p1..p4 = kill amount
	clientfield::register( "toplayer", "ChallengeInc", 1, 1, "counter" );
	clientfield::register( "toplayer", "levelingkill", 1, 1, "counter" );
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
	if ( isdefined( level.rankTable ) && isdefined( level.maxRank ) )
	{
		//iprintln( "cp_test rank table cap=" + ( level.maxRank + 1 ) + " maxxp=" + rank::getRankInfoMaxXp( level.maxRank ) );
	}
}

function on_player_connect()
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	self.levelinggranted = 0;
	self.pers["rankxp"] = 0;
	self.pers["rank"] = 0;
	ensure_rank_curve();
	self thread bootstrap_saved_xp();
	self thread xp_keepalive_sync();
	self thread cp_medals_loop();
}

function bootstrap_saved_xp()
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	// Keep pers/DStat aligned with the mod's saved XP. The stock campaign rank
	// system writes its own mission/accolade XP into these fields through the
	// engine's AddRankXPValue. Without this clamp that stock XP leaks into
	// get_xp(), gets credited during the mission, and is then lost at the AAR
	// boundary because it was never written to cp_test_leveling.txt.
	while ( isdefined( self ) && isplayer( self ) )
	{
		savedXp = get_native_saved_xp();
		if ( isdefined( savedXp ) && savedXp >= 0 )
		{
			curXp = 0;
			if ( isdefined( self.pers["rankxp"] ) )
			{
				curXp = int( self.pers["rankxp"] );
			}
			statXp = self GetDStat( "playerstatslist", "RANKXP", "StatValue" );
			if ( !isdefined( statXp ) )
			{
				statXp = -1;
			}
			if ( curXp != savedXp || statXp != savedXp )
			{
				self.pers["rankxp"] = savedXp;
				// Reset the stock stat too, otherwise a reconnect/spawn reseeds
				// pers from it and the stock total comes straight back.
				self SetDStat( "playerstatslist", "RANKXP", "StatValue", savedXp );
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

function xp_keepalive_sync()
{
	self endon( "disconnect" );

	wait 5;
	while ( isdefined( self ) && isplayer( self ) )
	{
		// Periodic authoritative sync keeps Lua/native save path aligned even if a
		// mission-end delta was missed or a save attempt happened too early.
		xp = get_xp();
		if ( isdefined( xp ) && xp > 0 )
		{
			publish_native_xp( xp );
			self notify_xp_total( xp );
		}
		wait 10;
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
	attacker award_xp( amount, weapon );
}


function cp_medals_loop()
{
	self endon( "disconnect" );
	n_player = self GetEntityNumber();
	while ( true )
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
		flags = StrTok( getdvarstring( "cp_test_medals_done", "" ), "," );
		decos = self GetDecorations();
		for ( i = 0; i < bunk.size; i++ )
		{
			if ( isdefined( flags[i] ) && flags[i] == "1" )
			{
				if ( isdefined( decos[i] ) && isdefined( decos[i].model ) )
				{
					bunk[i] SetModel( decos[i].model );
				}
				bunk[i] show();
			}
			else
			{
				bunk[i] Hide();
			}
		}
		wait( 1 );
	}
}

function on_player_spawned()
{
	if ( !sessionmodeiscampaigngame() )
	{
		return;
	}
	self sync_client();
	self thread give_purchased_cybercores();
	self thread watch_loadout_changes();
	self thread collectible_sync_loop();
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


function get_native_saved_xp()
{
	// Native publishes the saved XP here. Depending on how the dvar was first
	// created it can be typed as a string or as an int, so try both.
	raw = getdvarstring( "cp_test_leveling_xp", "" );
	if ( isdefined( raw ) && raw != "" )
	{
		return int( raw );
	}
	return getdvarint( "cp_test_leveling_xp", -1 );
}

function get_xp()
{
	// The native/mod save (published into the dvar) is authoritative. Do not take
	// max(pers, dvar): the stock campaign rank system also writes pers["rankxp"]
	// via AddRankXPValue for mission completion/accolades. Adopting that value
	// credited stock XP during the mission and then lost it at the AAR boundary
	// because it was never written to cp_test_leveling.txt.
	nativeXp = get_native_saved_xp();
	if ( isdefined( nativeXp ) && nativeXp >= 0 )
	{
		return nativeXp;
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
	// Publish immediately: get_xp() trusts the dvar, so a mod award must reach the
	// dvar in the same step or the following get_info() would read the old total.
	publish_native_xp( value );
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
	// Keep the stock rank stat aligned with mod XP so stock campaign awards cannot
	// reseed pers["rankxp"] on a later connect/spawn.
	statXp = self GetDStat( "playerstatslist", "RANKXP", "StatValue" );
	if ( !isdefined( statXp ) )
	{
		statXp = -1;
	}
	if ( statXp != info.xp )
	{
		self SetDStat( "playerstatslist", "RANKXP", "StatValue", info.xp );
	}
	self.cur_ranknum = rankid;
	if ( !isdefined( self.levelingnativerank ) || self.levelingnativerank != rankid )
	{
		self.levelingnativerank = rankid;
		self setrank( rankid, prestige );
	}
	//iprintln( "[cp_test native rank synced rankid=" + rankid + "] [level=" + info.levelnum + "] [xp=" + info.xp + "]" );
}

function publish_native_xp( value )
{
	val = int( value );
	if ( !isdefined( val ) || val < 0 )
	{
		val = 0;
	}

	// Never regress the dvar. If it's already higher than the value we're saving/publishing,
	// leave it alone (protects against stale/native/startup overwrites).
	current = get_native_saved_xp();
	if ( isdefined( current ) && current > val )
	{
		return;
	}

	// cp_test_leveling_xp is created by the native bridge. Preserve its type so
	// setdvar cannot fail on a type mismatch.
	raw = getdvarstring( "cp_test_leveling_xp", "" );
	if ( isdefined( raw ) && raw != "" )
	{
		setdvar( "cp_test_leveling_xp", "" + val );
	}
	else
	{
		setdvar( "cp_test_leveling_xp", val );
	}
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
	self notify_xp_total( info.xp );
	sync_native_rank( info );
	// Mirror the live value into the dvar so the UI can recover it even if the
	// clientfield update is missed.
	publish_native_xp( info.xp );
	//iprintln( "cp_test published xp=" + info.xp );
	// Publish the rank thresholds after XP so a dvar problem cannot block delivery.
	ensure_rank_curve();
}

function notify_xp_total( xpValue )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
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

	val = int( xpValue );
	if ( !isdefined( val ) || val < 0 )
	{
		val = 0;
	}

	// Absolute-total sync marker (used on spawn/load/resync). Client treats w == -100 as "set total".
	setdvar( "cp_test_xp_p" + slot, val );
	setdvar( "cp_test_xp_w" + slot, -100 );
	self clientfield::increment_to_player( "levelingxp" );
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
		if ( isdefined( itemIndex ) && itemIndex >= 0 )
		{
			self clientfield::set_to_player( "levelingweapon", itemIndex + 1 );
		}
	}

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
		if ( amount > 15 )
		{
			amount = 15;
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
		// Per-player dvar carries the batched amount (client reads this on increment).
		setdvar( "cp_test_kill_p" + slot, amount );
		self clientfield::increment_to_player( "levelingkill" );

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
		if ( amount > 15 )
		{
			amount = 15;
		}

		seq = 0;
		if ( isdefined( self.levelingChallengeSeq ) )
		{
			seq = self.levelingChallengeSeq;
		}
		seq++;
		if ( seq > 999 )
		{
			seq = 1;
		}
		self.levelingChallengeSeq = seq;

		// Pack into one per-player dvar (p1..p4): seq*100000 + id*100 + amount
		// Keeps the requested 4-dvar scheme and gives CSC a sequence to dedupe.
		packed = (seq * 100000) + (id * 100) + amount;
		setdvar( "cp_test_challenge_p" + slot, packed );

		// Give the dvar a moment to replicate before the 1-bit counter signal.
		wait 0.1;
		if ( !isdefined( self ) )
		{
			return;
		}
		self clientfield::increment_to_player( "ChallengeInc" );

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
			self clientfield::set_to_player( "levelingweapon", itemIndex + 1 );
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

	// Save authoritative total on server, then signal client.
	self queue_xp_increment( delta, weaponItem );

	xp = oldxp + delta;
	save_saved_xp( xp );
	newinfo = get_info();
	sync_native_rank( newinfo );
	publish_native_xp( newinfo.xp );
	ensure_rank_curve();

	// Immediate authoritative total signal (in addition to queued/batched signal).
	// This reduces mission-transition loss when the level ends right after an award.
	self notify_xp_total( xp );
	self thread schedule_xp_resync();
}

function schedule_xp_resync()
{
	self notify( "leveling_xp_resync" );
	self endon( "leveling_xp_resync" );
	self endon( "disconnect" );

	// Wait for queued delta signals to flush, then send one authoritative total.
	// This heals missed deltas and gives Lua a final absolute value to persist.
	wait 0.25;
	for ( i = 0; i < 20; i++ )
	{
		if ( !( isdefined( self ) && isdefined( self.levelingXpFlush ) && self.levelingXpFlush ) )
		{
			if ( !( isdefined( self ) && isdefined( self.levelingXpQueue ) && self.levelingXpQueue > 0 ) )
			{
				break;
			}
		}
		wait 0.05;
	}

	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}

	self notify_xp_total( get_xp() );

	// Second pass for late/end-of-mission bursts.
	wait 1.0;
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	while ( isdefined( self ) && isdefined( self.levelingXpFlush ) && self.levelingXpFlush )
	{
		wait 0.05;
	}
	self notify_xp_total( get_xp() );
}

function queue_xp_increment( amount, weaponItemIndex )
{
	if ( !isdefined( self ) || !isplayer( self ) )
	{
		return;
	}
	delta = int( amount );
	if ( !isdefined( delta ) || delta <= 0 )
	{
		return;
	}

	if ( !isdefined( self.levelingXpQueue ) )
	{
		self.levelingXpQueue = 0;
	}
	if ( !isdefined( self.levelingXpQueueWeapon ) )
	{
		self.levelingXpQueueWeapon = -1;
	}

	self.levelingXpQueue += delta;
	if ( isdefined( weaponItemIndex ) && weaponItemIndex >= 0 )
	{
		self.levelingXpQueueWeapon = int( weaponItemIndex );
	}

	if ( isdefined( self.levelingXpFlush ) && self.levelingXpFlush )
	{
		return;
	}
	self.levelingXpFlush = 1;
	self thread flush_xp_increment();
}

function flush_xp_increment()
{
	self endon( "disconnect" );

	waittillframeend;

	while ( isdefined( self ) && isdefined( self.levelingXpQueue ) && self.levelingXpQueue > 0 )
	{
		amount = self.levelingXpQueue;
		weaponItem = -1;
		if ( isdefined( self.levelingXpQueueWeapon ) )
		{
			weaponItem = self.levelingXpQueueWeapon;
		}

		// Keep per-signal amount bounded; split large awards across frames.
		if ( amount > 1048575 )
		{
			amount = 1048575;
		}
		self.levelingXpQueue -= amount;
		self.levelingXpQueueWeapon = -1;

		slot = self getentitynumber() + 1;
		if ( slot < 1 )
		{
			slot = 1;
		}
		if ( slot > 4 )
		{
			slot = 4;
		}
		// Send authoritative total (not delta). This makes missed-signal recovery
		// automatic and prevents mission-transition loss when a delta is dropped.
		setdvar( "cp_test_xp_p" + slot, get_xp() );
		setdvar( "cp_test_xp_w" + slot, weaponItem );
		self clientfield::increment_to_player( "levelingxp" );

		if ( isdefined( self.levelingXpQueue ) && self.levelingXpQueue > 0 )
		{
			waittillframeend;
		}
	}

	self.levelingXpFlush = 0;
	self.levelingXpQueue = 0;
	self.levelingXpQueueWeapon = -1;
}

function owned_item_indexes()
{
	indexes = [];
	raw = getdvarstring( "cp_test_purchased_items", "" );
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
			owned = is_owned_item( indexes, index );
			if ( !owned && index > 0 && self isitempurchased( index ) )
			{
				owned = true;
			}
			if ( !owned )
			{
				continue;
			}
			proindex = getitemindexfromref( name + "_pro" );
			upgraded = is_owned_item( indexes, proindex );
			if ( !upgraded && proindex > 0 && self isitempurchased( proindex ) )
			{
				upgraded = true;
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
	setdvar( "cp_test_collectible_pickup", map_name + "|" + index + "|" + self.cp_collseq );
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
	raw = getdvarstring( "cp_test_collectibles_published", "" );
	if ( !isdefined( raw ) || raw == "" )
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
		parts = strtok( entry, "=" );
		if ( parts.size != 2 )
		{
			continue;
		}
		map_name = parts[0];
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
