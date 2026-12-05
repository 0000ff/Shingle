
ShingleDB = {
["v"] = 1,
["opts"] = {
["trigger"] = "!craft",
["share"] = true,
["pos"] = {
"CENTER", -- [1]
"CENTER", -- [2]
-12.5, -- [3]
40, -- [4]
},
},
["chars"] = {
["Shadow Cabinet"] = {
["name"] = "Shadow Cabinet",
["class"] = "Mage",
["classFile"] = "MAGE",
["level"] = 60,
["race"] = "Troll",
["guild"] = "Cabal",
["updated"] = 1796400000,
["sign"] = {
["show"] = true,
["note"] = "Online most evenings (AEST). Mail me mats any time!",
["rule"] = {
["guild"] = "Your mats, free for guildies",
["public"] = "Free with your mats unless specified",
},
},
["profs"] = {
["Alchemy"] = {
["skill"] = 300,
["max"] = 300,
["scanned"] = 1796399000,
["recipes"] = {
[17635] = {
["n"] = "Flask of the Titans",
["item"] = 13510,
["d"] = 0,
["icon"] = 134821,
["cat"] = "Flasks",
["co"] = 2,
["grp"] = "tank",
["rg"] = {
{
8846, -- [1]
30, -- [2]
}, -- [1]
{
13423, -- [1]
10, -- [2]
}, -- [2]
{
13468, -- [1]
1, -- [2]
}, -- [3]
{
8925, -- [1]
1, -- [2]
}, -- [4]
},
},
[17571] = {
["n"] = "Elixir of the Mongoose",
["item"] = 13452,
["d"] = 1,
["grp"] = "phys",
},
[17187] = {
["n"] = "Transmute: Arcanite",
["item"] = 12360,
["d"] = 0,
},
[2330] = {
["n"] = "Minor Healing Potion",
["item"] = 118,
["d"] = 3,
},
},
},
["Herbalism"] = {
["skill"] = 290,
["max"] = 300,
},
["Engineering"] = {
["skill"] = 275,
["max"] = 300,
},
},
["cds"] = {
[17187] = {
["n"] = "Transmute: Arcanite",
["prof"] = "Alchemy",
["ready"] = 1796410920,
["len"] = 169200,
},
[11480] = {
["n"] = "Transmute: Mithril to Truesilver",
["prof"] = "Alchemy",
["ready"] = 1796399990,
["len"] = 3600,
},
},
["offers"] = {
[17635] = {
["star"] = true,
["g"] = "15",
["p"] = "25",
["mats"] = "own",
},
[17571] = {
["g"] = "free",
["gonly"] = true,
["star"] = true,
},
[17187] = {
["star"] = true,
["p"] = "tip",
},
},
},
["Triffid Md"] = {
["classFile"] = "PRIEST",
["guild"] = "Cabal",
["updated"] = 1796300000,
["sign"] = {
["show"] = false,
["rule"] = {
},
},
["profs"] = {
["Tailoring"] = {
["skill"] = 300,
},
},
["cds"] = {
},
["offers"] = {
},
},
},
["items"] = {
[13510] = {
["n"] = "Flask of the Titans",
["q"] = 1,
["icon"] = 134821,
["fx"] = {
"Requires Level 50", -- [1]
"Use: Raises maximum health by 1200 for 2 hours. Only one flask's effect can be active at a time.", -- [2]
},
},
[8846] = {
["n"] = "Gromsblood",
["q"] = 1,
},
[13423] = {
["n"] = "Stonescale Oil",
["q"] = 1,
},
[13468] = {
["n"] = "Black Lotus",
["q"] = 2,
},
[12360] = {
["n"] = "Arcanite Bar",
["q"] = 2,
["fx"] = {
"\"A bar of pure arcanite.\"", -- [1]
},
},
},
["spells"] = {
},
["guild"] = {
["Kael Dawn"] = {
["classFile"] = "PALADIN",
["guild"] = "Cabal",
["updated"] = 1796390000,
["seen"] = 1796395000,
["sign"] = {
["note"] = "Weapon \"crafter\" \\ smith",
["rule"] = {
["guild"] = "",
["public"] = "",
},
},
["profs"] = {
["Blacksmithing"] = {
["skill"] = 300,
["recipes"] = {
[16969] = {
["n"] = "Ornate Thorium Handaxe",
["item"] = 12776,
["d"] = 0,
},
},
},
},
["cds"] = {
},
["offers"] = {
[16969] = {
["g"] = "5",
},
},
},
},
}
