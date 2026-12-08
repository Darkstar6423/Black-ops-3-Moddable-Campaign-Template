#using scripts\shared\system_shared;
#using scripts\shared\persistence;
#insert scripts\shared\shared.gsh;

#namespace cp_mod;

REGISTER_SYSTEM_EX( "cp_mod", &__init__, &__init__system__, undefined )

function __init__()
{
}

function __init__system__()
{
	init();
}

function init()
{
	persistence_ui::load_hud();
}
