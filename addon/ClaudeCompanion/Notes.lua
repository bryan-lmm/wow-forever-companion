-- Notes.lua: what the addon knows about the game, the same for everybody: raids, keys, reputations, raid kits by role.
-- Nothing in here is about one player. Your class, spec, professions and own goals go in Profile.lua; lists for one class
-- go in Class_*.lua. Facts were collected in December 2026 from Wowhead, Icy Veins and play; what is unsure says so.
-- Formats are explained in AGENTS.md. Dates are Unix time (UTC).
ClaudeCompanionNotes = {
  v = 1,
  generated = 0,

  -- drop level curve for rating per percent, see G.ratingFactor in UI.lua
  gear = { curve = { { 20, 0.17 }, { 40, 0.57 }, { 60, 1 } }, items = {} },

  -- shown when you enter the zone or the dungeon
  zones = {
    ["Eastern Plaguelands"] = "Equip the Argent Dawn Commission while you kill undead here.",
    ["Western Plaguelands"] = "Equip the Argent Dawn Commission while you kill undead here.",
    Winterspring = "Keep the Winterfall Firewater the furbolgs drop: it is an attack power buff.",
  },
  dungeons = {
    ["Barrow Deeps"] = {
      tips = {
        "10 players. The first five bosses each drop one brooch shard a week; all five must go to the same player.",
        "The last four bosses need a Brooch of the Wardens in the raid. One brooch opens the door for everyone (Icy Veins, December 2026).",
        "The first five bosses give 700 Watchers reputation each.",
      },
      wings = { "Barrow Deeps" },
    },
    ["Blackrock Depths"] = { tips = { "Fire protection potion for Lord Incendius and Ambassador Flamelash." }, wings = { "Blackrock Depths" } },
    ["Blackrock Spire"] = {
      tips = {
        "Lower: Overlord Wyrmthalak drops the Gemstone of Bloodaxe; Highlord Omokk drops the Gemstone of Spirestone.",
        "Upper needs the Seal of Ascension on one group member.",
      },
      wings = { "Lower Blackrock Spire", "Upper Blackrock Spire" },
    },
    ["Dire Maul"] = {
      tips = { "The Tier 1 quests of most classes want something from here: check yours before you go. North: the Gordok tribute." },
      wings = { "Dire Maul: East", "Dire Maul: West", "Dire Maul: North" },
    },
    ["Hyjal Summit"] = {
      tips = {
        "20 players. Natural flasks work here. Every boss gives 250 Guardians of Hyjal reputation.",
        "The Gods of the Summit: step into the Verdant Labyrinth and the Undergrove. It wants the areas explored, not only the bosses killed.",
      },
      wings = { "Hyjal Summit" },
    },
    Scholomance = { tips = { "Needs the Skeleton Key on one group member." }, wings = { "Scholomance" } },
    ["Shaper's Terrace"] = { tips = { "Bosses drop Undermine Reals." }, wings = { "Shaper's Terrace" } },
    Stratholme = { tips = { "Magistrate Barthilas drops the Key to the City." }, wings = { "Stratholme: Living", "Stratholme: Undead" } },
  },

  -- the raid and dungeon list. b = bosses in order, i = drops: { itemID, chance 0 to 1, "why you want it" }, q = quests.
  -- Loot tables are empty on purpose (the sources do not allow copies). Add the few drops you care about, in Profile.lua
  -- (`loot`), or let the Loot tab follow the lists of your class pack.
  runs = {
    ALCAZ_PRISON = {
      n = "Alcaz Prison", s = "Alcaz", cat = "DUNGEON", q = {},
      b = {
        { n = "Tidemistress Ca'zass", i = {} }, { n = "Overseer Wrex", i = {} }, { n = "Katerina the Cleaner", i = {} }, { n = "Blazeroar", i = {} },
        { n = "The Questioner", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "48-53", zone = "Dustwallow Marsh",
    },
    BARROW_DEEPS = {
      n = "Barrow Deeps", s = "Barrow Deeps", cat = "RAID", q = {},
      b = {
        { n = "Chillhowl", i = {} }, { n = "Khalith the Dreadspinner", i = {} }, { n = "Amethrax", i = {} }, { n = "Ravus and Darlissa", i = {} },
        { n = "Elder Tangleclaw", i = {} }, { n = "Well of Sorrow", i = {} }, { n = "Del'lynar Songwood", i = {} }, { n = "Sonya Darkhallow", i = {} },
        { n = "Umbrinoth", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "60-60", zone = "Mount Hyjal",
    },
    BLACKMAW_HOLD = {
      n = "Blackmaw Hold", s = "Blackmaw", cat = "DUNGEON", q = {},
      b = {
        { n = "Impaan the Imprisoner", i = {} }, { n = "Bonesnout the Unbroken", i = {} }, { n = "Moontouched Wanderer", i = {} },
        { n = "Gortek the Apprentice", i = {} }, { n = "Tunnelweb Matriarch", i = {} }, { n = "Mopes", i = {} }, { n = "Withermaw", i = {} },
        { n = "Elder Shaman Bloodmane", i = {} }, { n = "Blackmaw Behemoth", i = {} }, { n = "Unbound Spirit", i = {} },
        { n = "Varrox Bleakhoof", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "55-60", reals = 7, zone = "Azshara",
    },
    BRD = {
      n = "Blackrock Depths", s = "BRD", cat = "DUNGEON", q = {},
      b = {
        { n = "Lord Roccor", i = {} }, { n = "High Interrogator Gerstahn", i = {} }, { n = "Houndmaster Grebmar", i = {} },
        { n = "Ring of Law", i = {} }, { n = "Bael'Gar", i = {} }, { n = "Lord Incendius", i = {} }, { n = "Fineous Darkvire", i = {} },
        { n = "Warder Stilgiss", i = {} }, { n = "Verek", i = {} }, { n = "Secret Safe", i = {} }, { n = "Pyromancer Loregrain", i = {} },
        { n = "General Angerforge", i = {} }, { n = "Golem Lord Argelmach", i = {} }, { n = "The Seven", i = {} },
        { n = "Hurley Blackbreath", i = {} }, { n = "Ribbly Screwspigot", i = {} }, { n = "Plugger Spazzring", i = {} }, { n = "Phalanx", i = {} },
        { n = "Ambassador Flamelash", i = {} }, { n = "Magmus", i = {} }, { n = "Emperor Dagran Thaurissan", i = {} },
        { n = "Princess Moira Bronzebeard", i = {} }, { n = "Panzor the Invincible", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "52-60", reals = 11, zone = "Burning Steppes",
    },
    CITY_OF_DALARAN = {
      n = "City of Dalaran", s = "Dalaran", cat = "DUNGEON", q = {}, b = { { n = "Shade of the Archmage", i = {} } }, lvl = "28-33",
      zone = "Alterac Mountains",
    },
    DM_EAST = {
      n = "Dire Maul: East", s = "DM East", cat = "DUNGEON", q = {},
      b = {
        { n = "Pusillin", i = {} }, { n = "Zevrim Thornhoof", i = {} }, { n = "Hydrospawn", i = {} }, { n = "Lethtendris", i = {} },
        { n = "Alzzin the Wildshaper", i = {} }, { n = "Isalien", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "55-60", reals = 5, zone = "Feralas",
    },
    DM_NORTH = {
      n = "Dire Maul: North", s = "DM North", cat = "DUNGEON", q = {},
      b = {
        { n = "Guard Mol'dar", i = {} }, { n = "Stomper Kreeg", i = {} }, { n = "Guard Fengus", i = {} }, { n = "Guard Slip'kik", i = {} },
        { n = "Captain Kromcrush", i = {} }, { n = "Cho'Rush the Observer", i = {} }, { n = "King Gordok", i = {} }, { n = "Gordok Tribute", i = {} },
      },
      lvl = "57-60", reals = 3, zone = "Feralas",
    },
    DM_WEST = {
      n = "Dire Maul: West", s = "DM West", cat = "DUNGEON", q = {},
      b = {
        { n = "Tendris Warpwood", i = {} }, { n = "Illyanna Ravenoak", i = {} }, { n = "Magister Kalendris", i = {} }, { n = "Immol'thar", i = {} },
        { n = "Prince Tortheldrin", i = {} }, { n = "Lord Hel'nurath", i = {} }, { n = "Tsu'zee", i = {} },
      },
      lvl = "57-60", reals = 5, zone = "Feralas",
    },
    HALL_OF_THANES = { n = "Hall of Thanes", s = "Thanes", cat = "DUNGEON", q = {}, b = { { n = "Durgen Dirgehammer", i = {} } }, lvl = "13-18", zone = "Ironforge" },
    HYJAL_SUMMIT = {
      n = "Hyjal Summit", s = "Hyjal Summit", cat = "RAID", q = {},
      b = {
        { n = "Bandalar", i = {} }, { n = "Old Gloomlurker", i = {} }, { n = "Time-Lost Battalion", i = {} }, { n = "Sylvestris Dusksong", i = {} },
        { n = "Anara Chillwind", i = {} }, { n = "Elder Minderel", i = {} }, { n = "Tracker Stillwind", i = {} }, { n = "Ancient of Decay", i = {} },
        { n = "Gharalis the Abyssal", i = {} }, { n = "Kathris the Haunted", i = {} }, { n = "Council of Thorns", i = {} },
        { n = "Nythus the Dreambound", i = {} }, { n = "The Wild King", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "60-60", zone = "Mount Hyjal",
    },
    KROLDOK_STRONGHOLD = {
      n = "Krol'dok Stronghold", s = "Krol'dok", cat = "DUNGEON", q = {},
      b = {
        { n = "Twilight Commander Zarmok", i = {} }, { n = "Tunk", i = {} }, { n = "Zalfan Moonshadow", i = {} }, { n = "Nar'gurk", i = {} },
        { n = "Overlord Mugg", i = {} },
      },
      lvl = "40-45", zone = "Riverglades",
    },
    LBRS = {
      n = "Lower Blackrock Spire", s = "LBRS", cat = "DUNGEON", q = {},
      b = {
        { n = "Highlord Omokk", i = {} }, { n = "Shadow Hunter Vosh'gajin", i = {} }, { n = "War Master Voone", i = {} },
        { n = "Mother Smolderweb", i = {} }, { n = "Urok Doomhowl", i = {} }, { n = "Quartermaster Zigris", i = {} }, { n = "Halycon", i = {} },
        { n = "Gizrul the Slavener", i = {} }, { n = "Overlord Wyrmthalak", i = {} }, { n = "Mor Grayhoof", i = {} },
        { n = "Spirestone Butcher", i = {} }, { n = "Spirestone Battle Lord", i = {} }, { n = "Spirestone Lord Magus", i = {} },
        { n = "Bannok Grimaxe", i = {} }, { n = "Crystal Fang", i = {} }, { n = "Ghok Bashguud", i = {} }, { n = "Burning Felguard", i = {} },
        { n = "Trash Drops", i = {} },
      },
      lvl = "55-60", reals = 10, zone = "Burning Steppes",
    },
    ONYXIA = { n = "Onyxia's Lair", s = "Onyxia", cat = "RAID", q = {}, b = { { n = "Onyxia", i = {} } }, lvl = "60-60", zone = "Dustwallow Marsh" },
    RUINS_OF_LORDAERON = {
      n = "Ruins of Lordaeron", s = "Lordaeron", cat = "DUNGEON", q = {}, b = { { n = "Witherfang", i = {} }, { n = "The Baron", i = {} } },
      lvl = "15-20", zone = "Tirisfal Glades",
    },
    SCHOLOMANCE = {
      n = "Scholomance", s = "Scholo", cat = "DUNGEON", q = {},
      b = {
        { n = "Kirtonos the Herald", i = {} }, { n = "Blood Steward of Kirtonos", i = {} }, { n = "Jandice Barov", i = {} },
        { n = "Rattlegore", i = {} }, { n = "Marduk Blackpool", i = {} }, { n = "Vectus", i = {} }, { n = "Ras Frostwhisper", i = {} },
        { n = "Instructor Malicia", i = {} }, { n = "Doctor Theolen Krastinov", i = {} }, { n = "Lorekeeper Polkelt", i = {} },
        { n = "The Ravenian", i = {} }, { n = "Lord Alexei Barov", i = {} }, { n = "Lady Illucia Barov", i = {} },
        { n = "Darkmaster Gandling", i = {} }, { n = "Death Knight Darkreaver", i = {} }, { n = "Kormok", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "58-60", reals = 13, zone = "Western Plaguelands",
    },
    SHAPERS_TERRACE = {
      n = "Shaper's Terrace", s = "Shaper's", cat = "DUNGEON", q = {},
      b = {
        { n = "Titanosaur", i = {} }, { n = "Izha'Rel and Tor'Rel", i = {} }, { n = "Direhorn Matriarch", i = {} }, { n = "Thunderhoof", i = {} },
        { n = "Venomridge", i = {} }, { n = "Bolt", i = {} }, { n = "Cinder", i = {} }, { n = "Snowtalon", i = {} }, { n = "Vitrix", i = {} },
        { n = "Nanaya", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "58-60", reals = 6, zone = "Un'Goro Crater",
    },
    STRAT_LIVE = {
      n = "Stratholme: Live", s = "Strat Live", cat = "DUNGEON", q = {},
      b = {
        { n = "The Unforgiven", i = {} }, { n = "Timmy the Cruel", i = {} }, { n = "Malor the Zealous", i = {} },
        { n = "Cannon Master Willey", i = {} }, { n = "Archivist Galford", i = {} }, { n = "Balnazzar", i = {} }, { n = "Jarien and Sothos", i = {} },
        { n = "Hearthsinger Forresten", i = {} }, { n = "Skul", i = {} }, { n = "Trash Drops", i = {} },
      },
      lvl = "58-60", reals = 8, zone = "Eastern Plaguelands",
    },
    STRAT_UNDEAD = {
      n = "Stratholme: Undead", s = "Strat UD", cat = "DUNGEON", q = {},
      b = {
        { n = "Magistrate Barthilas", i = {} }, { n = "Nerub'enkan", i = {} }, { n = "Baroness Anastari", i = {} },
        { n = "Maleki the Pallid", i = {} }, { n = "Ramstein the Gorger", i = {} }, { n = "Baron Rivendare", i = {} },
        { n = "Postmaster Malown", i = {} }, { n = "Stonespine", i = {} },
      },
      lvl = "58-60", reals = 7, zone = "Eastern Plaguelands",
    },
    THE_DROWNED_CITY = {
      n = "The Drowned City", s = "Drowned City", cat = "DUNGEON", q = {}, b = { { n = "Deathless Marrow", i = {} } }, lvl = "35-40",
      zone = "Stranglethorn Vale",
    },
    UBRS = {
      n = "Upper Blackrock Spire", s = "UBRS", cat = "DUNGEON", q = {},
      b = {
        { n = "Pyroguard Emberseer", i = {} }, { n = "Solakar Flamewreath", i = {} }, { n = "Jed Runewatcher", i = {} },
        { n = "Goraluk Anvilcrack", i = {} }, { n = "Warchief Rend Blackhand", i = {} }, { n = "Gyth", i = {} }, { n = "The Beast", i = {} },
        { n = "General Drakkisath", i = {} }, { n = "Lord Valthalak", i = {} },
      },
      lvl = "55-60", reals = 6, zone = "Burning Steppes",
    },
    order = {
      "HYJAL_SUMMIT", "BARROW_DEEPS", "LBRS", "UBRS", "BRD", "SCHOLOMANCE", "STRAT_LIVE", "STRAT_UNDEAD", "DM_EAST", "DM_WEST", "DM_NORTH",
      "BLACKMAW_HOLD", "SHAPERS_TERRACE", "THE_DROWNED_CITY", "HALL_OF_THANES", "KROLDOK_STRONGHOLD", "ALCAZ_PRISON", "RUINS_OF_LORDAERON",
      "CITY_OF_DALARAN", "ONYXIA",
    },
  },

  -- names for items your client has not loaded yet
  names = {
    [11819] = "Second Wind", [22321] = "Heart of Wyrmthalak", [227024] = "Chain of The Five Thunders", [249399] = "Frilled Lichen",
    [266151] = "Twisted Bough of the World Tree", [266153] = "Taldramir, the Whispering Wood", [266217] = "Seed of the World Tree",
    [267079] = "Staff of the Mountain", [269027] = "Sonya's Darkened Glaive", [274274] = "Flask of Natural Aggression",
    [277136] = "Brooch of the Wardens", [277154] = "Corrupted Gemstone", [277172] = "Corrupted Chillhowl Shard",
    [277174] = "Corrupted Dreadspinner Shard", [277175] = "Corrupted Tangleclaw Shard", [277178] = "Corrupted Sorrowful Shard",
    [277179] = "Corrupted Amethrax Shard", [278217] = "Wyr'raendor", [278266] = "Legionstriders", [278271] = "Seed of Unreason",
    [278272] = "Belt of Restorative Gales", [278275] = "Cuirass of the Broken Oath", [278304] = "Prism of Duality", [278308] = "Moonsplitter Cord",
    [278309] = "Starfall Leggings", [278311] = "Ring of Last Light", [278317] = "Shroud of Vitality", [278408] = "Chaps of Faded Reverie",
    [278412] = "Cloak of the Unerring", [278422] = "Gloomhide Chestguard", [278426] = "Gloomrunner's Ring", [278427] = "Worldspine Maul",
    [278436] = "Leggings of Borrowed Flesh", [278481] = "Final Bloom Spaulders", [278488] = "Thaloruun", [278496] = "Starbreaker Gauntlets",
    [278498] = "Astraea's Promise", [278499] = "Kindred Bands", [278505] = "Shackles of Lost Sisters", [278522] = "Footpads of the Sisterhood",
    [278539] = "Astral Veil", [278544] = "Wildfang Chainmail", [278664] = "Gallowsbough", [278669] = "Blackmaw Chopper",
    [278913] = "Umbrinoth's Heart", [278921] = "Ring of Violet Diamonds", [278940] = "Circlet of Preserved Moments",
    [278947] = "Hands of the Ancestors", [278963] = "Totem of Elders", [279026] = "Corrupted Chestguard of the Harbinger",
    [279036] = "Corrupted Gloves of the Harbinger", [279039] = "Corrupted Leggings of the Harbinger", [279042] = "Corrupted Boots of the Harbinger",
    [279494] = "Vambraces of Echoing Stone", [279497] = "Warbelt of the Wildlord", [279498] = "Locket of Forbidden Love",
    [280206] = "Abysswalker Greathammer", [280212] = "Band of Fallen Ambition", [280952] = "Spiritcaller Grips", [280953] = "Spiritcaller Treads",
    [280954] = "Spiritcaller Leggings", [280955] = "Spiritcaller Armor", [280956] = "Spiritcaller Spaulders", [280957] = "Spiritcaller Crown",
    [285949] = "Blood of Immol'thar", [285951] = "Direhorn Matriarch's Heart", [285952] = "Stone Heart of the Watcher",
    [285953] = "Crown Jewels of Eldre'Thalas", [285960] = "Everfrost Sample", [285962] = "Gandling's Signet Ring", [294110] = "Big Bauble Bag",
  },

  weekly = {
    goals = {
      {
        id = "WK-INDEMAND", t = "Weekly gold quest", short = "Weekly gold", kind = "weekly", cat = "EVERY WEEK", group = "EVENTS", icon = 271994,
        color = { 1, 0.82, 0.1 }, extra = true,
        why = "The level 60 weekly from Pix Xizzix in Booty Bay. Each week it asks for one item from the last boss of three dungeons, and it rotates between four versions. The quest leaves your log at the weekly reset (Tuesday), so finish it before then.",
        tips = {
          "Wowhead Forever: about half of satchels hold the 10g treasure, so think of it as 10g most weeks with a chance at 100g.",
          "The item drops for everyone in the group who has the quest, so share it before the last boss.",
          "UBRS needs the Seal of Ascension, or someone in the group who has one.",
        },
        giver = "Pix Xizzix, the Undermine Trader in Booty Bay (28.5, 75.8)",
        opts = {
          {
            t = "In Demand - Blackrock Legal Records", q = 96075,
            items = {
              {
                272017, "Nefarion's Remit", "General Drakkisath", "last boss of Upper Blackrock Spire", "UBRS",
                "Needs the Seal of Ascension, or someone in your group with one.",
              },
              { 272018, "Overseer's License", "Overlord Wyrmthalak", "last boss of Lower Blackrock Spire", "LBRS" },
              { 272019, "Bronzebeard Wedding Contract", "Emperor Dagran Thaurissan", "last boss of Blackrock Depths", "BRD" },
            },
            where = "UBRS, LBRS, BRD",
          },
          {
            t = "In Demand - Ancient Elven Curiosities", q = 96076,
            items = {
              { 272020, "Felvine Seed", "Alzzin the Wildshaper", "Dire Maul East", "DM_EAST" },
              { 272021, "Ancient Memento", "Prince Tortheldrin", "Dire Maul West", "DM_WEST" },
              { 272022, "Earthstone Diamond Pinky Ring", "King Gordok", "Dire Maul North", "DM_NORTH" },
            },
            where = "all of Dire Maul",
          },
          {
            t = "In Demand - Plague Records", q = 96087,
            items = {
              { 272023, "Headmaster's Records", "Darkmaster Gandling", "Scholomance", "SCHOLOMANCE" },
              { 272024, "Grain Shipment Records", "Baron Rivendare", "Stratholme undead side", "STRAT_UNDEAD" },
              { 272025, "Dathrohan's Correspondence", "Grand Crusader Saidan Dathrohan", "Stratholme living side", "STRAT_LIVE" },
            },
            where = "Scholo, both Strat wings",
          },
          {
            t = "In Demand - Titan Relics", q = 96088,
            items = {
              { 272026, "Ysera's Tear", "Shade of Eranikus", "Sunken Temple" },
              { 272027, "Mark of Xavius", "Varrox Bleakhoof", "Blackmaw Hold", "BLACKMAW_HOLD" },
              { 272028, "Freya's Sigil", "Nanaya", "Shaper's Terrace", "SHAPERS_TERRACE" },
            },
            where = "Sunken Temple, Blackmaw, Shaper's",
          },
        },
        reward = "Undermine Satchel: a treasure that sells for 10g, 20g, 40g or 100g (about half get 10g) plus trade goods",
      },
      {
        id = "WK-HONOR", t = "Field of Honor (PvP weekly)", short = "Field of Honor", kind = "weekly", cat = "EVERY WEEK", group = "EVENTS",
        icon = 18839, color = { 0.85, 0.3, 0.3 }, off = true, extra = true, chain = true,
        why = "The PvP weekly chain: one new step a week, and missed weeks stay open, so you can catch up. Weeks 4, 7 and 10 give an account Legacy Point.",
        steps = {
          { t = "Week 1: win 10 duels", q = 96912, mode = "s" }, { t = "Week 2: complete 3 Warsong Gulch battles", q = 96913 },
          { t = "Week 3: kill 25 enemy players in Warsong Gulch", q = 96914 },
          { t = "Week 4: complete 3 Arathi Basin battles", hint = "Also 1 Legacy Point.", q = 96915 },
          { t = "Week 5: kill 25 enemy players in Arathi Basin", q = 96916 }, { t = "Week 6: complete 3 Darkspear Islands battles", q = 96917 },
        },
        giver = "Wizzik Dustfizz, Gadgetzan (51.8, 27.2)", reward = "300 Honor and 500 Rank Points each; weeks 4, 7 and 10 also give 1 Legacy Point",
        start = 1793718000,
      },
    },
  },

  -- the goals page. class, faction and prof limit a goal to those who can do it; off = true starts it switched off.
  endgame = {
    built = 0,
    sources = {},
    slots = {},
    mats = {
      {
        q = 96266, goal = "KEY-BROOCH", gold = 200,
        items = { { 12360, "Arcanite Bar", 2 }, { 16203, "Greater Eternal Essence", 1 }, { 277153, "Intricate Filigree", 1 } },
        step = "the brooch quest",
      },
    },
    goals = {
      {
        id = "RAID-HS", t = "Hyjal Summit", short = "Hyjal Summit", kind = "raid", cat = "20 PLAYER RAID", group = "RAIDS", icon = 278217,
        color = { 0.35, 0.8, 0.5 }, extra = true,
        why = "Your Hyjal Summit lockout for this week: which bosses are dead and what the others hold for you. It resets with the weekly reset on Tuesday.",
        note = "20 players. Every boss gives 250 Guardians of Hyjal reputation. Entrance: Mount Hyjal 85, 33.",
        steps = {
          { t = "Bandalar", hint = "Jereman gives The Gods of the Summit after this kill." }, { t = "Old Gloomlurker" },
          { t = "Time-Lost Battalion", also = { "Vaelorian" } }, { t = "Sylvestris Dusksong" },
          { t = "Anara Chillwind", also = { "Priestess of the Eclipse" } }, { t = "Elder Minderel", also = { "The Restoration of Ala'ro" } },
          { t = "Tracker Stillwind", hint = "Tier 1 boots token." }, { t = "Ancient of Decay" }, { t = "Gharalis the Abyssal" },
          { t = "Kathris the Haunted", hint = "Tier 1 shoulders token." },
          { t = "Council of Thorns", also = { "Elder Sendariel", "Baelin Ashleaf", "Lady Starsong", "Mave Whisperwind" } },
          {
            t = "Nythus the Dreambound",
            hint = "The Twisted Bough of the World Tree starts the healer legendary. Jereman beside Nythus gives The Wild King Must Die.",
          },
          { t = "The Wild King", hint = "Tier 1 chest token.", also = { "Valdrus Blackthorne", "Wild King" } },
        },
        tips = {
          "A boss ticks itself when the game reports the kill or your raid lockout lists it. If one is missed, click it on the Raids tab of the small panel.",
        },
        raid = "Hyjal Summit", run = "HYJAL_SUMMIT",
      },

      {
        id = "RAID-BD", t = "Barrow Deeps", short = "Barrow Deeps", kind = "raid", cat = "10 PLAYER RAID", group = "RAIDS", icon = 278669,
        color = { 0.62, 0.5, 0.95 }, extra = true,
        why = "Your Barrow Deeps lockout for this week. Entrances: Mount Hyjal 70, 62, Winterspring 49.8, 47.2, and one inside Blackmaw Hold.",
        note = "10 players. The first five bosses give 700 Watchers reputation and one brooch shard each. The last four need a Brooch of the Wardens in the raid.",
        steps = {
          { t = "Chillhowl", hint = "Brooch shard, +700 Watchers." }, { t = "Khalith the Dreadspinner", hint = "Brooch shard, +700 Watchers." },
          { t = "Amethrax", hint = "Brooch shard, +700 Watchers." }, { t = "Elder Tangleclaw", hint = "Brooch shard, +700 Watchers." },
          { t = "Well of Sorrow", hint = "Brooch shard, +700 Watchers." },
          { t = "Ravus and Darlissa", hint = "Tier 1 gloves token.", also = { "Ravus", "Darlissa" }, gate = "behind the brooch door" },
          { t = "Del'lynar Songwood", gate = "behind the brooch door" },
          { t = "Sonya Darkhallow", hint = "Tier 1 legs token. Her glaive starts the Quel'Shalla chain.", gate = "behind the brooch door" },
          {
            t = "Umbrinoth", hint = "Optional. Wowhead: resurrect Sonya after her kill and she opens the way.", gate = "optional, after Sonya",
            opt = true,
          },
        },
        tips = {
          "One brooch opens the door for the whole raid (Icy Veins, December 2026), so the last four bosses do not need your own brooch.",
          "A boss ticks itself when the game reports the kill or your raid lockout lists it. If one is missed, click it on the Raids tab of the small panel.",
        },
        raid = "Barrow Deeps", run = "BARROW_DEEPS",
      },

      {
        id = "Q-SUMMIT", t = "Hyjal Summit quests", short = "Summit quests", cat = "RAID QUEST CHAIN", group = "RAIDS", icon = 294110, item = 294110,
        color = { 0.35, 0.8, 0.5 }, extra = true,
        why = "Three quests inside Hyjal Summit that end with the Big Bauble Bag (a 22 slot bag, by one report) and give 600 Guardians of Hyjal reputation on the way.",
        hint = {
          [93314] = "From Jereman inside the raid, after Bandalar. Explore the Verdant Labyrinth (Ancient of Decay, Time-Lost Battalion and Sylvestris side), the Undergrove (Old Gloomlurker, Gharalis and Kathris side) and the Southern Peaks. It wants the areas walked into, not only the bosses killed. Guardians of Hyjal +200.",
          [99600] = "From Jereman inside the raid: explore the Rootspire. Guardians of Hyjal +200.",
          [99602] = "From Jereman, who stands beside Nythus: kill The Wild King. Reward: the Big Bauble Bag and Guardians of Hyjal +200.",
        },
        q = { 93314, 99600, 99602 },
        names = { [93314] = "The Gods of the Summit", [99600] = "The Darkness Below", [99602] = "The Wild King Must Die" },
        mode = { [93314] = "g", [99600] = "g", [99602] = "g" },
      },

      {
        id = "Q-HYJAL", t = "Mount Hyjal: Guardians quests", short = "Hyjal quests", lt = "Guardians quests", cat = "QUEST CHAIN", group = "RAIDS",
        icon = 267079, color = { 0.45, 0.75, 0.55 }, extra = true,
        why = "The Mount Hyjal quests that still pay: 650 Guardians of Hyjal reputation in all.",
        hint = {
          [92169] = "Use the Staff of the Mountain on 10 members of the Blackthorne Pact on the Summit of Eternity to strip their wards, then kill them. Hand in to Tiala Whitemane, Mount Hyjal 68.9, 50.6. Guardians of Hyjal +150.",
          [92833] = "From Tiala: use the staff on Ve'han Talongrasp (level 60 elite, Mount Hyjal 74, 34) and kill him. Guardians of Hyjal +150, Cenarion Circle +150.",
          [93521] = "A bookshelf at Mount Hyjal 77, 35 gives Ve'han's Research Notes; bring them to Tiala. Guardians of Hyjal +50.",
          [93848] = "From Tiala to Ketharas, Mount Hyjal 73, 82. Guardians of Hyjal +150.",
          [99670] = "From Tiala to Jereman at the Cradle of Tranquility, Mount Hyjal 41, 45. Guardians of Hyjal +150.",
        },
        q = { 92169, 92833, 93848, 99670, 93521 },
        names = {
          [92169] = "Paying Back the Pact", [92833] = "Ve'han's Fall", [93521] = "Challenger of the Gods", [93848] = "Work Well Done",
          [99670] = "Return to Jereman",
        },
        mode = { [92169] = "b", [92833] = "g" },
      },

      {
        id = "KEY-BROOCH", t = "Brooch of the Wardens", short = "Brooch", kind = "steps", cat = "RAID KEY", group = "RAIDS", icon = 277136,
        item = 277136, color = { 0.62, 0.5, 0.95 }, extra = true,
        why = "Opens the last bosses of Barrow Deeps. One brooch opens the door for the whole raid (Icy Veins, December 2026; no Blizzard statement), so ask your raid before you pay for your own. Switch this goal off in the library if your raid has one.",
        steps = {
          {
            t = "Corrupted Chillhowl Shard", item = 277172, hint = "One per boss per week, bind on pickup, and all five must go to the same player.",
            mode = "g", orItem = { 277154, 277136 }, orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Corrupted Dreadspinner Shard (Khalith)", item = 277174,
            hint = "One per boss per week, bind on pickup, and all five must go to the same player.", mode = "g", orItem = { 277154, 277136 },
            orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Corrupted Amethrax Shard", item = 277179, hint = "One per boss per week, bind on pickup, and all five must go to the same player.",
            mode = "g", orItem = { 277154, 277136 }, orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Corrupted Tangleclaw Shard", item = 277175, hint = "One per boss per week, bind on pickup, and all five must go to the same player.",
            mode = "g", orItem = { 277154, 277136 }, orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Corrupted Sorrowful Shard (Well of Sorrow)", item = 277178,
            hint = "One per boss per week, bind on pickup, and all five must go to the same player.", mode = "g", orItem = { 277154, 277136 },
            orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Combine the five shards into the Corrupted Gemstone", item = 277154, hint = "The gemstone cannot be traded.", orItem = { 277136 },
            orQ = { 96265, 96266, 97252 },
          },
          {
            t = "Secret of the Barrow Deeps: gemstone to Thera Duskwhisper", hint = "Winterspring 52.9, 40.4. Needs The Watchers Honored.", q = 96265,
            orItem = { 277136 }, orQ = { 96266, 97252 },
          },
          {
            t = "Secret of the Barrow Deeps: 2 Arcanite Bars, 1 Greater Eternal Essence, 1 Intricate Filigree",
            hint = "Nelanna Keeneye (Winterspring 53.0, 40.3) sells the Filigree at Honored for 200g.", q = 96266, orItem = { 277136 },
            orQ = { 97252 },
          },
          {
            t = "Brooch of the Wardens", item = 277136, hint = "Opens the door to Ravus and Darlissa, Del'lynar Songwood and Sonya Darkhallow.",
            q = 97252,
          },
        },
        tips = { "All five shards must go to the same player, one of each boss per week." },
      },

      {
        id = "REP-WATCHERS", t = "The Watchers", short = "Watchers", kind = "rep", cat = "REPUTATION", group = "RAIDS", icon = 275972,
        color = { 0.5, 0.8, 0.6 }, extra = true,
        why = "A ring at every standing: Honored a Tracker's Signet, Revered a Watcher's Signet, Exalted a Warden's Signet. The brooch quest needs Honored",
        how = "Only Barrow Deeps gives it: 700 for each of the first five bosses, about 3,500 a week. Trash stops at Friendly. Quartermaster Nelanna Keeneye, Winterspring 53.0, 40.3",
        nowMode = "g", rep = { id = 2819, at = "Exalted", name = "The Watchers" },
      },

      {
        id = "REP-GUARDIANS", t = "Guardians of Hyjal", short = "Guardians", kind = "rep", cat = "REPUTATION", group = "RAIDS", icon = 294110,
        color = { 0.35, 0.8, 0.5 }, extra = true,
        why = "Friendly opens A Useful Concoction, the Natural flask recipe quest for alchemists. Revered sells the Rousing Seed Pod, Exalted the tabard",
        how = "Hyjal Summit bosses give 250 each, 3,250 for a full clear, all the way to Exalted. The quests give 1,250 in all. Trash stops at Friendly. Quartermaster Rhylin Stonethorn",
        nowMode = "g", rep = { id = 2765, at = "Revered", name = "Guardians of Hyjal" },
      },

      {
        id = "KEY-SEAL", t = "Seal of Ascension", icon = 12344, item = 12344, value = 3,
        valueWhy = "Your own way into Upper Blackrock Spire. The three gemstones drop from Highlord Omokk (Spirestone), War Master Voone (Smolderthorn) and Overlord Wyrmthalak (Bloodaxe) in Lower Blackrock Spire.",
        hint = {
          [4742] = "LBRS: loot an Unadorned Seal (trash), talk to Vaelan inside. Then the 3 gemstones",
          [4743] = "Forge the seal on Emberstrife, Dustwallow 57,88, back to Vaelan",
        },
        q = { 4742, 4743 }, names = { [4742] = "Seal of Ascension", [4743] = "Seal of Ascension" }, mode = { [4742] = "g", [4743] = "g" },
        parts = {
          { 12336, "Gemstone of Spirestone", "Omokk" }, { 12335, "Gemstone of Smolderthorn", "Voone" },
          { 12337, "Gemstone of Bloodaxe", "Wyrmthalak" },
        },
        seal = 12219,
      },

      {
        id = "CUR-REALS", t = "Undermine Reals", icon = 226404, value = 4,
        valueWhy = "What Pix Xizzix sells for Undermine Reals. The class pack or your profile says which pieces to save for.", buy = {}, cap = 165,
        citem = 226404, currency = 3469, vendor = "Pix Xizzix, Booty Bay 28.4, 75.8",
      },

      {
        id = "GEAR-ENCH", t = "Enchants", short = "Enchants", kind = "enchants", cat = "ENCHANTS", group = "GEAR", icon = 16207,
        color = { 0.7, 0.5, 1 }, why = "The enchants listed for your spec.", value = 5,
        valueWhy = "Cheap and permanent. Do it on pieces you will keep.", list = {},
        tips = { "The page sees whether a slot is enchanted.", "Enchant the pieces you will keep; a slot loses its tick when you swap in a new item." },
      },

      {
        id = "CONS", t = "Raid consumables", short = "Potions", kind = "stock", cat = "CONSUMABLES", group = "GEAR", icon = 13512,
        color = { 0.4, 0.85, 0.75 }, why = "One raid night of consumables for your spec.", value = 6,
        valueWhy = "Matters on raid night, not before. Stock up last.", list = {},
        tips = { "The amounts are a guess at one raid night.", "Counts your bags and bank." },
      },

      {
        id = "KEY-SCHOLO", t = "Skeleton Key", icon = 13704, item = 13704, faction = "Horde", value = 7, valueWhy = "Your own way into Scholomance.",
        hint = {
          [838] = "Apothecary Dithers, the Bulwark", [964] = "Skeletal Fragments in Andorhal", [5096] = "The Bulwark, Tirisfal",
          [5098] = "Mark the four towers of Andorhal", [5511] = "Back to the Bulwark for the key", [5514] = "Gadgetzan: Krinkle Goodsteel, gold fee",
          [5802] = "Un'Goro, Fire Plume Ridge: 2 Thorium Bars", [5804] = "Araj the Summoner, Andorhal (level 61 elite, group)",
        },
        q = { 5096, 5098, 838, 964, 5514, 5802, 5804, 5511 },
        names = {
          [838] = "Scholomance", [964] = "Skeletal Fragments", [5096] = "Scarlet Diversions", [5098] = "All Along the Watchtowers",
          [5511] = "The Key to Scholomance", [5514] = "Mold Rhymes With...", [5802] = "Fire Plume Forged", [5804] = "Araj's Scarab",
        },
        mode = { [5804] = "g" },
      },

      {
        id = "ATT-ONY", t = "Onyxia attunement", icon = 16309, item = 16309, faction = "Horde", value = 8,
        valueWhy = "Onyxia's Lair needs it. Barrow Deeps and Hyjal Summit need no attunement.",
        hint = {
          [4903] = "LBRS: kill Omokk, Voone, Wyrmthalak, loot the Blackrock Documents. Hand in at Kargath",
          [4941] = "Goretooth in Kargath, then Eitrigg and Thrall in Orgrimmar",
          [4974] = "UBRS: kill Rend Blackhand. Reward: pick Blackhand's Breadth (one-time choice)", [6566] = "Thrall, Orgrimmar",
          [6567] = "Find Rexxar, he walks Desolace", [6568] = "Myranda the Hag, Western Plaguelands 51,78", [6569] = "UBRS: 20 Black Dragonspawn Eyes",
          [6570] = "Emberstrife, Wyrmbog, Dustwallow 57,88", [6582] = "Dragon: Scryer, Winterspring (level 60 elite, bring a group)",
          [6583] = "Dragon: Somnus, Swamp of Sorrows (level 60 elite)", [6584] = "Dragon: Chronalis, Tanaris (level 60 elite)",
          [6585] = "Dragon: Axtroz, Wetlands (level 60 elite)", [6601] = "Rexxar, Desolace",
          [6602] = "UBRS: kill General Drakkisath, hand in to Rexxar",
        },
        q = { 4903, 4941, 4974, 6566, 6567, 6568, 6569, 6570, 6582, 6583, 6584, 6585, 6601, 6602 },
        names = {
          [4903] = "Warlord's Command", [4941] = "Eitrigg's Wisdom", [4974] = "For The Horde!", [6566] = "What the Wind Carries",
          [6567] = "The Champion of the Horde", [6568] = "The Testament of Rexxar", [6569] = "Oculus Illusions", [6570] = "Emberstrife",
          [6582] = "The Test of Skulls, Scryer", [6583] = "The Test of Skulls, Somnus", [6584] = "The Test of Skulls, Chronalis",
          [6585] = "The Test of Skulls, Axtroz", [6601] = "Ascension...", [6602] = "Blood of the Black Dragon Champion",
        },
        mode = { [4903] = "g", [4974] = "g", [6569] = "g", [6582] = "g", [6583] = "g", [6584] = "g", [6585] = "g", [6602] = "g" },
      },

      {
        id = "KEY-CRESCENT", t = "Crescent Key", short = "Crescent", cat = "DUNGEON KEY", group = "KEYS AND ATTUNEMENTS", icon = 18249, item = 18249,
        color = { 0.6, 0.75, 0.95 }, why = "Opens the Dire Maul North and West doors. Tier 0.5 stage 3 needs it.", value = 9,
        valueWhy = "Tier 0.5 stage 3 needs it.",
        hint = {
          [7441] = "Dire Maul East: talk to Pusillin at the entrance and chase him until he fights, then loot the key (how it works in Classic; not checked on Forever)",
        },
        q = { 7441 }, names = { [7441] = "Pusillin and the Elder Azj'Tordin" }, mode = { [7441] = "g" }, gates = "Tier 0.5 stage 3",
      },

      {
        id = "REP-AD", t = "Argent Dawn", kind = "rep", icon = 12846, why = "Honored is required for Tier 0.5 stage 4", value = 10,
        valueWhy = "Gates Tier 0.5 stage 4, and it comes along with Scholomance and Stratholme runs.",
        how = "Take the Argent Dawn Commission (Horde: the Bulwark; Alliance: Chillwind Camp). Solo: undead in the Plaguelands for scourgestones. Group: Scholomance and Stratholme",
        nowMode = "b", rep = { id = 529, at = "Honored", name = "Argent Dawn" },
      },

      {
        id = "ALCH-NATURAL", t = "Natural flask recipe", short = "Natural flask", kind = "steps", cat = "ALCHEMY RECIPE", group = "PROFESSIONS",
        icon = 274274, color = { 0.55, 0.9, 0.55 }, prof = "Alchemy", extra = true,
        why = "Flasks that work only in Mount Hyjal and the two raids: Accuracy 2% hit, Aggression 2% crit, Precision 2% less dodged and parried, Swiftness 2% haste. Each needs a Death Lotus, an Imbued Vial and Hyjal herbs.",
        steps = {
          {
            t = "A Useful Concoction",
            hint = "Aisarra Nightmeadow, Mount Hyjal 71.0, 51.2 (coordinates from a guide site). Needs Guardians of Hyjal Friendly and Alchemy 300. Gives one of the four Natural flask recipes. Open your Alchemy window afterwards so this ticks.",
            recipeAny = { "Flask of Natural Accuracy", "Flask of Natural Aggression", "Flask of Natural Precision", "Flask of Natural Swiftness" },
          },
        },
        tips = { "The crafting page shows what each recipe earns once market data is loaded." }, urgency = 1.8,
      },

      {
        id = "GOLD-MOUNT", t = "Epic mount", short = "Mount", kind = "gold", cat = "GOLD", group = "GOLD", icon = 18796, color = { 1, 0.85, 0.3 },
        extra = true, why = "Faster travel between everything else. The Now tab and the bar under the small panel show how far you are.",
        how = "900 gold with the reputation discount of your city, 1,000 without. Guides disagree on whether the mount itself is included, so ask the riding trainer before you spend. It ticks itself when your Riding skill reads 150",
        cost = 9000000, doneSkill = { "Riding", 150 }, stepTitle = "Save 900 gold for epic riding",
      },

      {
        id = "REP-DSL", t = "Durotar Supply and Logistics", short = "Supply", lt = "Durotar Supply", kind = "rep", cat = "REPUTATION",
        group = "PROFESSIONS", icon = 248549, color = { 0.8, 0.6, 0.3 }, faction = "Horde", extra = true,
        why = "Honored opens the new crafting recipes, paid with Merchant's Favor",
        how = "Camp outside Crossroads, The Barrens 42, 34. Your first filled Waylaid Crate gives 2,000 reputation and 50 Favor. After that: Craftsman's Writs (75 to 200 each, each writ once a day), and from Friendly a Forged Delivery Receipt (15 Favor) on an empty crate gives 50",
        nowMode = "s", rep = { at = "Honored", name = "Durotar Supply and Logistics" },
      },

      {
        id = "PROF-ALCH", t = "Alchemy: raid recipes", short = "Alchemy", lt = "Alchemy recipes", kind = "recipes", cat = "PROFESSION",
        group = "PROFESSIONS", icon = 250387, color = { 0.55, 0.9, 0.55 }, faction = "Horde", prof = "Alchemy", extra = true,
        why = "Recipes for raid elixirs, so you can make your own. Elixirs come from Waylaid Crates (Merchant's Favor), the flask recipe from Pix Xizzix.",
        list = {
          { 250387, "Elixir of the Grizzly", 300, 240, "+25 Strength and 2% crit (3 Gromsblood, Blindweed)" },
          { 250365, "Elixir of the Phalanx", 250, 180, "+400 health and 500 armor" },
          { 250377, "Greater Mageblood Elixir", 175, 120, "20 mana per 5 seconds" },
          {
            13521, "Flask of Supreme Power", 300, 50, "+150 spell damage, stays through death",
            "Recipe: Flask of Supreme Power costs 50 Reals at Pix Xizzix, Booty Bay 28.4, 75.8. Needs Alchemy 300",
          },
        },
        tips = {
          "Open your Alchemy window once after learning a recipe so it gets ticked here.",
          "26 more recipes are sold there too. Add the ones you want to `list` in Notes.lua.",
        },
        levelHow = "The new recipes need 275 to 300", max = 300, money = "Merchant's Favor",
        needRep = { at = "Honored", name = "Durotar Supply and Logistics" }, skill = "Alchemy",
        vendor = "Durotar Supply and Logistics camp, outside Crossroads 42, 34",
      },

      {
        id = "EVT-DMF", t = "Darkmoon Faire", short = "Darkmoon", kind = "event", cat = "MONTHLY EVENT", group = "EVENTS", icon = 19491,
        color = { 0.75, 0.4, 0.9 }, extra = true,
        why = "Open one week a month: Monday to Sunday after the first Friday. Darkmoon decks are not in Forever yet.",
        steps = {
          { t = "Hand in the Free Ticket Voucher", hint = "Gelvas Grimegate at the Faire, Mulgore 37.3, 37.7", q = 7926 },
          {
            t = "Take Sayge's +10% damage fortune",
            hint = "Sayge, Mulgore 36.9, 38.4: answer 1 (Slay the Man), then 1 (Execute your friend painfully). Lasts 2 hours, new one every 2 hours. Does not work in raids on Forever",
            buff = "Sayge's Dark Fortune of Damage",
          },
          {
            t = "Buy the Darkmoon Storage Box (14 slot bag)", item = 19291,
            hint = "50 tickets. Each level 40+ turn-in pays 20: 8 Dense Grinding Stone (Kerri Hicks 37.8, 38.9), 8 Rugged Armor Kit (Chronos 37.2, 37.7), 6 Thorium Widget (Rinling 37.1, 37.2), 10 Evil Bat Eye or 10 Glowing Scorpid Blood (Yebb 37.5, 39.6). The auction house sells them",
            q = 7934,
          },
        },
        tips = {
          "Ticket turn-ins also give 100 Faire reputation each, until 5,999 of 6,000 Friendly. The reputation itself gives nothing.",
          "The coordinates here are for the Mulgore site. In Elwynn the Faire stands south of Goldshire, 42, 70.",
          "The bag's item number is from Classic and not confirmed for Forever.",
        },
        windows = {
          { close = 1797235200, open = 1796619600, where = "Mulgore, southwest of Thunder Bluff 37, 38" },
          { close = 1799654400, open = 1799038800, where = "Elwynn Forest, south of Goldshire 42, 70" },
          { close = 1802678400, open = 1802062800, where = "Mulgore, southwest of Thunder Bluff 37, 38" },
          { close = 1805097600, open = 1804482000, where = "Elwynn Forest, south of Goldshire 42, 70" },
          { close = 1807516800, open = 1806901200, where = "Mulgore, southwest of Thunder Bluff 37, 38" },
        },
      },

      {
        id = "NECK-FORDRING", t = "Mark of Fordring (In Dreams)", short = "Fordring", lt = "Mark of Fordring", cat = "QUEST CHAIN", group = "GEAR",
        icon = 15411, item = 15411, color = { 0.85, 0.85, 0.6 }, off = true, extra = true,
        why = "A neck that several melee guides rate highly. A long chain from Tirion Fordring in the Eastern Plaguelands 5, 36, ending with an escort in Hearthglen. Switch it on if you want this neck",
        hint = {
          [5542] = "Tirion Fordring, Eastern Plaguelands 5, 36. In Classic he gives the first three quests together (not checked on Forever)",
          [5543] = "Tirion Fordring, Eastern Plaguelands 5, 36", [5544] = "Tirion Fordring, Eastern Plaguelands 5, 36",
          [5944] = "Highlord Taelan Fordring, Hearthglen, Western Plaguelands 42, 15: escort him out. Elites all the way, bring a group. Hand in to Tirion Fordring",
        },
        q = { 5542, 5543, 5544, 5742, 5781, 5845, 5846, 5848, 5861, 5862, 5944 },
        names = {
          [5542] = "Demon Dogs", [5543] = "Blood Tinged Skies", [5544] = "Carrion Grubbage", [5742] = "Redemption", [5781] = "Of Forgotten Memories",
          [5845] = "Of Lost Honor", [5846] = "Of Love and Family", [5848] = "Of Love and Family", [5861] = "Find Myranda",
          [5862] = "Scarlet Subterfuge", [5944] = "In Dreams",
        },
        mode = { [5848] = "g", [5862] = "g", [5944] = "g" },
      },

      {
        id = "TOOL-COMMISSION", t = "Argent Dawn Commission", short = "Commission", cat = "REPUTATION TOOL", group = "REPUTATION", icon = 12846,
        color = { 0.9, 0.88, 0.7 }, faction = "Horde", off = true, extra = true,
        why = "Lets undead drop scourgestones, the solo way to Argent Dawn Honored.",
        hint = {
          [5405] = "Argent Officer Garush at the Bulwark, Tirisfal Glades 83, 68. Wear the trinket and undead drop scourgestones for reputation (how it works in Classic; not checked on Forever)",
        },
        q = { 5405 }, names = { [5405] = "Argent Dawn Commission" }, mode = {},
      },

      {
        id = "DMF-AMULET", t = "Amulet of the Darkmoon", short = "Amulet", kind = "stock", cat = "DARKMOON PRIZE", group = "EVENTS", icon = 19491,
        item = 19491, color = { 0.75, 0.4, 0.9 }, off = true, extra = true,
        why = "1,200 tickets buy the Amulet of the Darkmoon: +10 Strength, +19 Agility, +10 Stamina. A long project over many Faires.",
        list = {
          {
            how = "20 tickets per level 40+ turn-in at the Faire, one week a month. The ticket item number is from Classic.",
            names = { "Darkmoon Faire Prize Ticket" }, items = { 19182 }, want = 1200,
          },
        },
      },

      {
        id = "REP-FROSTWOLF", t = "Frostwolf Clan", kind = "rep", icon = 19323, faction = "Horde", off = true, extra = true,
        why = "Exalted sells The Unstoppable Force and Don Julio's Band, good fallbacks behind raid drops",
        how = "Alterac Valley, you can queue alone", nowMode = "s", rep = { id = 729, at = "Exalted", name = "Frostwolf Clan" },
      },

      {
        id = "REP-TIMBERMAW", t = "Timbermaw Hold", short = "Timbermaw", kind = "rep", cat = "REPUTATION", group = "REPUTATION", icon = 19050,
        color = { 0.6, 0.5, 0.35 }, off = true, extra = true,
        why = "Crafted pieces such as the Timbermaw Tunic and Mantle of the Timbermaw come from here; which standing their patterns need on Forever is not checked",
        how = "Deadwood furbolgs in Felwood, Winterfall in Winterspring, and their feather and bead hand-ins", nowMode = "s",
        rep = { id = 576, at = "Honored", name = "Timbermaw Hold" },
      },

      {
        id = "REP-WARSONG", t = "Warsong Outriders", short = "Warsong", kind = "rep", cat = "REPUTATION", group = "REPUTATION", icon = 19505,
        color = { 0.8, 0.3, 0.3 }, faction = "Horde", off = true, extra = true, why = "Exalted sells wristguards and leg pieces for most classes",
        how = "Warsong Gulch, you can queue alone", nowMode = "s", rep = { id = 889, at = "Exalted", name = "Warsong Outriders" },
      },

      {
        id = "KEY-STRAT", t = "Key to the City", short = "Strat key", kind = "steps", cat = "DUNGEON KEY", group = "KEYS AND ATTUNEMENTS",
        icon = 12382, item = 12382, color = { 0.6, 0.6, 0.7 }, off = true, extra = true,
        why = "Opens the side gate of Stratholme, the short way to the undead side. Optional.",
        steps = {
          {
            t = "Loot the Key to the City", item = 12382,
            hint = "Magistrate Barthilas, Stratholme undead side (Classic source; not checked on Forever)", mode = "g",
          },
        },
      },

      {
        id = "LEG-TALDRAMIR", t = "Taldramir, the healer legendary", short = "Taldramir", lt = "Taldramir", kind = "steps", cat = "LEGENDARY",
        group = "RAIDS", icon = 266153, item = 266153, color = { 1, 0.5, 0 }, off = true, extra = true,
        why = "A raid-wide project for a healer. Off by default. Steps are from the Wowhead walkthrough of December 2026 and partly datamined.",
        steps = {
          { t = "Twisted Bough of the World Tree", item = 266151, hint = "Drops from Nythus the Dreambound in Hyjal Summit. Equip it.", mode = "g" },
          {
            t = "Seed of the World Tree", item = 266217,
            hint = "Saturated Power from Noruu by the Mount Hyjal inn (68.7, 48.0): fetch the seed from the lake under Nordrassil, about 74.4, 36.4. Bring water breathing.",
          },
          {
            t = "Moonglade Barrow Dens quests",
            hint = "Communing with Dreamers (Elaren Stargrove), Undying Leaves (Zavirax, 25 leaves from Hyjal Summit), The Book Thief, Make a Deal. Then a solo encounter, Archimonde's Fall. Datamined on Wowhead; not all confirmed.",
          },
          {
            t = "Six ritual vessels, one from each 300 skill crafter",
            hint = "The Alchemy one needs 12 Black Lotus and 32 Dreamfoil plus a rare reagent. Starts at the Durotar Supply and Logistics camp at the Crossroads.",
            mode = "g",
          },
          {
            t = "Kill The Wild King, then awaken Taldramir", item = 266153,
            hint = "Two-hand staff, +38 Intellect, +176 healing; heals can leave a wisp that heals 720 over 18 seconds.", mode = "g",
          },
        },
      },

      {
        id = "Q-GLAIVE", t = "Quel'Shalla (Sonya's glaive)", short = "Quel'Shalla", lt = "Quel'Shalla", cat = "SECRET QUEST CHAIN", group = "RAIDS",
        icon = 269027, color = { 0.62, 0.5, 0.95 }, off = true, extra = true,
        why = "A one-hand sword with attack power and crit. Off by default: check that your class can wield it.",
        hint = {
          [97269] = "Lorekeeper Lydros in the Dire Maul library.",
          [97272] = "Back to Maerion. Then kill Sonya, resurrect her, and kill Umbrinoth's minions with the glaive equipped until it charges (Wowhead).",
          [97273] = "Sonya Darkhallow drops Sonya's Darkened Glaive. Equip it and talk to Maerion Thaelemaches, Mount Hyjal 63.3, 25.8.",
        },
        q = { 97273, 97269, 97272 }, names = { [97269] = "To Lorekeeper Lydros", [97272] = "Back to Maerion", [97273] = "The Darkened Glaive" },
        mode = { [97273] = "g" },
      },
    },
  },

  -- consumables for one raid night by role, used when neither your profile nor a class pack has a list for your spec
  kit = {
    names = {
      [3824] = "Shadow Oil", [3825] = "Elixir of Fortitude", [8410] = "R.O.I.D.S.", [8424] = "Gizzard Gum", [9155] = "Arcane Elixir",
      [9206] = "Elixir of Greater Strength", [12460] = "Juju Might", [12662] = "Demonic Rune", [12820] = "Winterfall Firewater",
      [13443] = "Superior Mana Potion", [13444] = "Major Mana Potion", [13445] = "Elixir of Superior Defense", [13446] = "Major Healing Potion",
      [13452] = "Elixir of the Mongoose", [13454] = "Greater Arcane Elixir", [13510] = "Flask of the Titans", [13511] = "Flask of Distilled Wisdom",
      [13512] = "Flask of Supreme Power", [13928] = "Grilled Squid", [13931] = "Nightfin Soup", [18262] = "Elemental Sharpening Stone",
      [18284] = "Kreeg's Stout Beatdown", [20452] = "Smoked Desert Dumplings", [20520] = "Dark Rune", [20747] = "Lesser Mana Oil",
      [20749] = "Brilliant Wizard Oil", [249870] = "Sage's Tea", [250066] = "Soaring Pamplona", [250067] = "Bat Hachee",
      [250075] = "Prehistoric Pulled Raptor", [250329] = "Elixir of the Phalanx", [250333] = "Greater Cleric's Elixir", [250338] = "Elixir of Sages",
      [250340] = "Lesser Mageblood Elixir", [250341] = "Greater Mageblood Elixir", [250343] = "Elixir of Nature Power",
      [250348] = "Elixir of the Whale",
    },
    asof = "",
    lists = {
      caster = {
        bis = {
          { cat = "Flask", note = "Stays through death.", eff = "+150 spell damage, 2 hours", ids = { 13512 }, want = 1 },
          { cat = "Spell elixir", eff = "+35 spell damage, 1 hour", ids = { 13454 }, want = 4 },
          { cat = "Mana elixir", eff = "20 mana per 5 seconds, 1 hour", ids = { 250341 }, want = 4 },
          {
            cat = "Weapon oil", note = "One bottle has several charges. Classic effect, check the tooltip.", eff = "spell damage and crit, 30 minutes",
            ids = { 20749 }, want = 2,
          },
          {
            cat = "Food",
            note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. The three are the same buff, so the row takes the cheapest.",
            eff = "+20 Intellect, 15 minutes", ids = { 250067, 250075, 250066 }, want = 10,
          },
          { cat = "Mana potion", note = "One per fight.", eff = "1,350 to 2,250 mana", ids = { 13444 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
          {
            cat = "Rune", note = "Its cooldown is separate from potions. It costs you health.", eff = "900 to 1,500 mana", ids = { 20520, 12662 },
            opt = true, want = 6,
          },
          {
            cat = "Armor elixir", note = "Adds no damage. It keeps you alive.", eff = "+400 health, +500 armor, 1 hour", ids = { 250329 }, opt = true,
            want = 4,
          },
        },
        budget = {
          { cat = "Spell elixir", eff = "+20 spell damage, 1 hour", ids = { 9155 }, want = 4 },
          { cat = "Mana elixir", eff = "6 mana per 5 seconds, 1 hour", ids = { 250340 }, want = 4 },
          {
            cat = "Food",
            note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. The three are the same buff, so the row takes the cheapest.",
            eff = "+20 Intellect, 15 minutes", ids = { 250067, 250075, 250066 }, want = 10,
          },
          { cat = "Mana potion", eff = "900 to 1,500 mana", ids = { 13443 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      healer = {
        bis = {
          { cat = "Flask", note = "Stays through death.", eff = "+2,000 mana, 2 hours", ids = { 13511 }, want = 1 },
          { cat = "Healing elixir", eff = "+40 healing, 1 hour", ids = { 250333 }, want = 4 },
          { cat = "Mana elixir", eff = "20 mana per 5 seconds, 1 hour", ids = { 250341 }, want = 4 },
          {
            cat = "Crit elixir", note = "The Whale and the Sages do the same, so the row takes the cheaper one.", eff = "+25 Spirit, 2% crit, 1 hour",
            ids = { 250348, 250338 }, want = 4,
          },
          {
            cat = "Weapon oil", note = "One bottle has 5 charges.", eff = "10 mana per 5 seconds, +20 healing, 30 minutes", ids = { 20747 }, want = 2,
          },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull.", eff = "+44 healing, 15 minutes",
            ids = { 249870 }, want = 10,
          },
          { cat = "Mana potion", note = "One per fight.", eff = "1,350 to 2,250 mana", ids = { 13444 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
          {
            cat = "Rune", note = "Its cooldown is separate from potions. It costs you health.", eff = "900 to 1,500 mana", ids = { 20520, 12662 },
            opt = true, want = 6,
          },
        },
        budget = {
          { cat = "Healing elixir", eff = "+40 healing, 1 hour", ids = { 250333 }, want = 4 },
          { cat = "Mana elixir", eff = "6 mana per 5 seconds, 1 hour", ids = { 250340 }, want = 4 },
          {
            cat = "Weapon oil", note = "One bottle has 5 charges.", eff = "10 mana per 5 seconds, +20 healing, 30 minutes", ids = { 20747 }, want = 2,
          },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull.", eff = "+44 healing, 15 minutes",
            ids = { 249870 }, want = 10,
          },
          { cat = "Mana potion", eff = "900 to 1,500 mana", ids = { 13443 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      melee = {
        bis = {
          { cat = "Crit elixir", eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          { cat = "Strength elixir", eff = "+25 Strength, 1 hour", ids = { 9206 }, want = 4 },
          {
            cat = "Attack power",
            note = "Winterfall Firewater lasts 30 minutes; Juju Might is the other one of its kind. Classic effect, check the tooltip.",
            eff = "attack power", ids = { 12820, 12460 }, want = 7,
          },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Strength food", ids = { 20452 }, want = 10,
          },
          {
            cat = "Weapon stone", note = "For blades and axes. Classic effect, check the tooltip.", eff = "+2% crit on the weapon, 30 minutes",
            ids = { 18262 }, want = 4,
          },
          {
            cat = "Armor elixir", note = "Adds no damage. It keeps you alive.", eff = "+400 health, +500 armor, 1 hour", ids = { 250329 }, opt = true,
            want = 4,
          },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
        budget = {
          { cat = "Crit elixir", eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          { cat = "Strength elixir", eff = "+25 Strength, 1 hour", ids = { 9206 }, want = 4 },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Strength food", ids = { 20452 }, want = 10,
          },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      ranged = {
        bis = {
          { cat = "Crit elixir", eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Agility food", ids = { 13928 }, want = 10,
          },
          {
            cat = "Attack power",
            note = "Winterfall Firewater lasts 30 minutes; Juju Might is the other one of its kind. Classic effect, check the tooltip.",
            eff = "attack power", ids = { 12820, 12460 }, want = 7,
          },
          { cat = "Mana elixir", eff = "20 mana per 5 seconds, 1 hour", ids = { 250341 }, want = 4 },
          { cat = "Mana potion", note = "One per fight.", eff = "1,350 to 2,250 mana", ids = { 13444 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
          {
            cat = "Rune", note = "Its cooldown is separate from potions. It costs you health.", eff = "900 to 1,500 mana", ids = { 20520, 12662 },
            opt = true, want = 6,
          },
        },
        budget = {
          { cat = "Crit elixir", eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Agility food", ids = { 13928 }, want = 10,
          },
          { cat = "Mana elixir", eff = "6 mana per 5 seconds, 1 hour", ids = { 250340 }, want = 4 },
          { cat = "Mana potion", eff = "900 to 1,500 mana", ids = { 13443 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      tank = {
        bis = {
          { cat = "Flask", note = "Stays through death. Classic effect, check the tooltip.", eff = "+health, 2 hours", ids = { 13510 }, want = 1 },
          { cat = "Armor elixir", eff = "+400 health, +500 armor, 1 hour", ids = { 250329 }, want = 4 },
          { cat = "Defense elixir", note = "Classic effect, check the tooltip.", eff = "+armor, 1 hour", ids = { 13445 }, want = 4 },
          { cat = "Health elixir", note = "Classic effect, check the tooltip.", eff = "+health, 1 hour", ids = { 3825 }, want = 4 },
          { cat = "Crit elixir", eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          { cat = "Strength elixir", eff = "+25 Strength, 1 hour", ids = { 9206 }, want = 4 },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Strength food", ids = { 20452 }, want = 10,
          },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
        budget = {
          { cat = "Armor elixir", eff = "+400 health, +500 armor, 1 hour", ids = { 250329 }, want = 4 },
          { cat = "Health elixir", note = "Classic effect, check the tooltip.", eff = "+health, 1 hour", ids = { 3825 }, want = 4 },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. Classic effect, check the tooltip.",
            eff = "+Strength food", ids = { 20452 }, want = 10,
          },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
    },
    stack = "Take one flask, one food and one elixir of each kind. Which of them stack on Forever is not fully known: watch your buffs. Mongoose, Grizzly, Sages and the Whale share the 2% crit, so only one of them counts.",
  },
}
