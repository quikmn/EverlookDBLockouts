-- Made by tools/make_dungeons.py from EverlookDB's data. By instance map ID:
--   at     the entrance outside: continent, x, y (yards)
--   wings  the wings that share this one map ID (one copy holds them all; whether the hourly limit does isn't known)
--   boss   encounter ID -> its wing, for bosses found in one wing only
local _, ns = ...
ns.Dungeons = {
	[33] = { at = { 0, -231, 1572 } }, -- Shadowfang Keep
	[34] = { at = { 0, -8762, 848 } }, -- Stormwind Stockades
	[36] = { at = { 0, -11208, 1681 } }, -- Deadmines
	[43] = { at = { 1, -751, -2209 } }, -- Wailing Caverns
	[47] = { at = { 1, -4459, -1660 } }, -- Razorfen Kraul
	[48] = { at = { 1, 4249, 748 } }, -- Blackfathom Deeps
	[70] = { at = { 0, -6060, -2955 } }, -- Uldaman
	[90] = { at = { 0, -5163, 932 } }, -- Gnomeregan
	[109] = { at = { 0, -10170, -3996 } }, -- Sunken Temple
	[129] = { at = { 1, -4663, -2536 } }, -- Razorfen Downs
	[189] = { at = { 0, 2892, -811 }, wings = { "Graveyard", "Armory", "Cathedral", "Library" }, boss = { [444] = "Graveyard", [446] = "Library", [447] = "Library", [448] = "Armory", [449] = "Cathedral", [450] = "Cathedral", [2779] = "Graveyard" } }, -- Scarlet Monastery - Graveyard
	[209] = { at = { 1, -6791, -2891 } }, -- Zul'Farrak
	[229] = { at = { 0, -7523, -1233 }, wings = { "Lower", "Upper" }, boss = { [267] = "Lower", [268] = "Lower", [269] = "Lower", [270] = "Lower", [271] = "Lower", [272] = "Lower", [273] = "Lower", [274] = "Lower", [275] = "Lower", [3062] = "Upper", [3063] = "Upper", [3068] = "Upper", [3069] = "Upper" } }, -- Lower Blackrock Spire
	[230] = { at = { 0, -7178, -929 } }, -- Blackrock Depths
	[249] = { at = { 1, -4753, -3752 } }, -- Onyxia's Lair
	[289] = { at = { 0, 1275, -2553 } }, -- Scholomance
	[309] = { at = { 0, -11916, -1225 } }, -- Zul'Gurub
	[329] = { at = { 0, 3392, -3378 }, wings = { "Main Gate", "Service Gate" } }, -- Stratholme (Main Gate)
	[349] = { at = { 1, -1433, 2925 } }, -- Maraudon
	[389] = { at = { 1, 1817, -4423 } }, -- Ragefire Chasm
	[409] = { at = { 0, -7511, -1037 } }, -- Molten Core
	[429] = { at = { 1, -3908, 1130 }, wings = { "East", "West", "North" }, boss = { [343] = "East", [344] = "East", [345] = "East", [346] = "East", [347] = "West", [348] = "West", [349] = "West", [350] = "West", [361] = "West", [362] = "North", [363] = "North", [364] = "North", [365] = "North", [366] = "North", [367] = "North", [368] = "North", [2792] = "East", [3759] = "West" } }, -- Dire Maul (East)
	[469] = { at = { 0, -7663, -1219 } }, -- Blackwing Lair
	[509] = { at = { 1, -8114, 1526 } }, -- Ahn'Qiraj Ruins
	[531] = { at = { 1, -8112, 1527 } }, -- Ahn'Qiraj Temple
	[2970] = { at = { 0, -12351, 849 } }, -- The Drowned City
	[2981] = { at = { 1, 5563, -4014 } }, -- Hyjal Summit
	[3001] = { at = { 1, -6115, -1250 } }, -- The Shaper's Terrace
}
