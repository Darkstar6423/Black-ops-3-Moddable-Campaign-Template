#using scripts\shared\system_shared;
#using scripts\shared\callbacks_shared;
#using scripts\shared\persistence;
#insert scripts\shared\shared.gsh;

#namespace persistance_challenge;

REGISTER_SYSTEM_EX( "persistance_challenge", &__init__, &__init__system__, undefined )

function __init__()
{
	callback::on_actor_killed( &on_actor_killed );
}

function __init__system__()
{
}

// Shock&Awe (challenge 2): kill 6 enemies with one Concussive Wave use.
// Concussive Wave kills arrive over ~0-2.5s: instant kills carry no weapon,
// delayed robot kills carry the gadget weapon. Record recent attributed and
// weaponless kills; the first attributed kill anchors a window starting 1s
// earlier (to include the instant kills from that same use) lasting 4.5s.
// Award once when the in-window count reaches 6.
function on_actor_killed( params )
{
	if ( !sessionmodeiscampaigngame() )
	{
		return;
	}
	attacker = params.eattacker;
	if ( !isdefined( attacker ) )
	{
		return;
	}
	if ( !isplayer( attacker ) && isdefined( attacker.owner ) )
	{
		attacker = attacker.owner;
	}
	if ( !isplayer( attacker ) )
	{
		return;
	}
	attacker thread shock_awe_kill( params );
}

function shock_awe_kill( params )
{
	weapon_name = "";
	if ( isdefined( params.weapon ) && isdefined( params.weapon.name ) )
	{
		weapon_name = params.weapon.name;
	}
	attributed = IsSubStr( weapon_name, "concussive" ) || IsSubStr( weapon_name, "gravityspikes_cybercom" );
	no_weapon = ( weapon_name == "" );

	if ( !attributed && !no_weapon )
	{
		return;
	}

	now = gettime();
	if ( !isdefined( self.cp_shockawerecent ) )
	{
		self.cp_shockawerecent = [];
	}
	self.cp_shockawerecent[self.cp_shockawerecent.size] = now;
	pruned = [];
	foreach ( t in self.cp_shockawerecent )
	{
		if ( now - t <= 5000 )
		{
			pruned[pruned.size] = t;
		}
	}
	self.cp_shockawerecent = pruned;

	window_active = isdefined( self.cp_shockawestart ) && ( now - self.cp_shockawestart <= 4500 );
	if ( attributed && !window_active )
	{
		self.cp_shockawestart = now - 1000;
		self.cp_shockaweawarded = false;
		window_active = true;
	}
	if ( !window_active )
	{
		return;
	}
	if ( isdefined( self.cp_shockaweawarded ) && self.cp_shockaweawarded )
	{
		return;
	}
	self.cp_shockawecount = 0;
	foreach ( t in self.cp_shockawerecent )
	{
		if ( t >= self.cp_shockawestart )
		{
			self.cp_shockawecount++;
		}
	}
	if ( self.cp_shockawecount >= 5 )
	{
		self.cp_shockaweawarded = true;
		self persistence::award_challenge( 20 );
	}
}
