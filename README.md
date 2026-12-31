# Black ops 3 Campaign Mod Template

This project is aimed at being a good starting point for anyone making a black ops 3 mod for campaign. The biggest feature is the repairing of the campaigns progression system. Players can now level up their character, weapons and purchase things with fabrication tokens that they earn from leveling up.

AI Disclaimer: AI was used for the LUA menus code and t7 overcharge modifications.

project can be demoed [here.](https://steamcommunity.com/sharedfiles/filedetails/?id=3849441429)

## Features

- Weapon Leveling
- Player Leveling
- cyber core unlocks
- fabrication tokens and purchases with it. (1 token is granted per level)
- Camo Progression for weapons, camos can be added to the UI from the CSV <YourMod>/ui/leveling/camo_requirements_cp.csv
- Custom cyber cores, added from the CSV <YourMod>/ui/leveling/custom_cores.csv

## Getting Started

### Prerequisites

The la3k mod is required to use. [la3k](https://wiki.modme.co/wiki/black_ops_3/lua_(lui)/Installation.html)

## Usage

1. Clone this repository:

   ```
   git clone https://github.com/Darkstar6423/Black-ops-3-Moddable-Campaign-Template.git
   ```

2. Copy the `cp_test` folder into the `mods` folder of your Black Ops 3 install and rename it to your mod's name. The steps below call it `<YourMod>`.
3. Set your mod's DLL and save paths. They appear in both `ui/leveling/leveling.lua` and `ui/leveling/custom_menus.lua`, and must be the same in both files.

   | Setting | Change it to |
   | --- | --- |
   | `modname` | `"<YourMod>"`, exactly as the folder is named |
   | `filespath` | `[[.\mods\<YourMod>\]]`. While you develop, the DLL is loaded from the `zone` folder inside it |
   | `workshopid` | Your mod's Workshop ID. The published mod loads the DLL from that Workshop folder, so set it and link again before players use it |
   | `SAVE_PATH` in `leveling.lua`, `DEFAULT_SAVE_PATH` in `custom_menus.lua` | `[[.\players\311210\<YourWorkshopID>\<YourMod>_leveling.txt]]`. Use a folder no other mod uses, or the mods will share one save. It is created if it does not exist |

   If you rename the save file, also change the name in `Engine.ReadLocalFile("cp_test_leveling.txt")` in `custom_menus.lua`. Changing the save path later starts players on a new save.
4. Delete `zone/workshop.json` from your mod. It holds this template's Workshop ID.
5. Copy the `source_data` and `texture_assets` folders into your Black Ops 3 root folder. They hold the weapons and icon for the test core, and linking fails without them.
6. Build `T7Overcharged.dll`, which is not included in the repository. You need Visual Studio 2022 or newer with the C++ desktop workload.
   1. In the `T7Overcharged-build` folder, run `tools\premake5 vs2022`.
   2. Open `build\T7Overcharged.sln` and build it as Release, x64.
   3. Copy `build\bin\x64\Release\T7Overcharged.dll` into `mods\<YourMod>\zone`.
7. Open the mod tools, select core_mod under your mod, and link it.

If you link from the command line, run `gdtdb.exe /update` in the `gdtdb` folder first so the new weapons are found.

### Adding a custom cyber core

Each row in `ui/leveling/custom_cores.csv` is one ability. A new name in the `core` column adds a new core, with its own tab in the purchase menu. The included Test Core has a working Speed Boost and six placeholders you can replace or delete.

| Column | What it does |
| --- | --- |
| `ability` | Unique script name for the ability |
| `id` | Unique number from 1001 to 9999. Purchases are saved under it, so never change or reuse one after release |
| `core`, `core_name` | The core's unique name, and the text shown to players |
| `slot` | Place in the tree: `root`, `L1`, `L2`, `L3`, `R1`, `R2` or `R3` |
| `name`, `desc`, `upgrade_desc` | Text shown in the menus. Do not use commas |
| `icon` | Image name |
| `weapon`, `weapon_pro` | Gadget weapons for the ability and its upgrade, without the `_cp` ending. Leave empty for a placeholder |
| `preview` | Name of the 3D model shown in the purchase menu, such as `p7_core_t7_cp_hud_ability_icon_overdrive`. A model of your own also needs an `xmodel,` line in `zone_source/core_mod.zone` |
| `core_icon`, `core_desc` | Shown in the loadout. Only read from the core's first row |
| `outline` | Button colour: `control`, `martial`, `chaos`, or red green blue from 0 to 255, such as `170 80 255`. Only read from the core's first row |

To make an ability work:

1. Create its two gadget weapons. `source_data/cp_custom_cores.gdt` has examples to copy. Their asset names must end in `_cp`.
2. Add both weapons to `zone_source/core_mod.zone`, with the `_cp` ending.
3. Add what the ability does to `ability_on()` and `ability_off()` in `scripts/cp/cp_custom_cores.gsc`.

The ability wheel has six buttons, so a core's seventh ability can be bought but not selected. Challenge id 9001 is used to save the equipped custom core, so do not use it in `challenges.csv`.

## Acknowledgments

- Scroptss for his T7Overcharged port for the [2026 September patch.](https://github.com/Scroptss/T7Overcharged)
- JxstNoTex for the original T7Overcharged.
- The D3V Team (DTZxPorter, SE2Dev, Nukem) for the La3k mod.



