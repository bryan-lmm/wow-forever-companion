-- Class_Shaman.lua: the class pack for shamans, and the worked example for every other class.
-- Only shamans see it. To make one for your class copy this file to Class_<Class>.lua, name it in both .toc files under
-- this one, and replace what is inside. Every field may be left out. AGENTS.md, "Class packs", explains each of them.
--   off      specs to offer as the second gear set when Profile.lua names none
--   hints    what each raid boss holds for the class, added to the shared text: [goal id] = { [boss] = text }
--   specs    per spec: slots (best in slot list), budget (raid-free extras by slot), consumables, enchants, once (crafted
--            pieces to buy once), reals (Undermine Reals purchases), chase (the short list on the Loot tab)
--   goals    goals only this class has            mats   materials those goals need
-- Lists follow Wowhead (W), Icy Veins (I) and Method (M) as of December 2026. "dps" on consumables comes from a simulation
-- of one geared Enhancement set and is there to rank them, not as a promise.
ClaudeCompanionClass = ClaudeCompanionClass or {}
ClaudeCompanionClass.SHAMAN = {
  off = { "Restoration", "Enhancement" },
  goals = {
    {
      id = "SET-T1", t = "Tier 1: The Spiritcaller's Rage", short = "Tier 1", lt = "Tier 1 set", cat = "ARMOR SET", group = "CLASS", icon = 280957,
      color = { 0, 0.44, 0.87 }, class = "SHAMAN",
      why = "The Shaman melee Tier 1. Each piece is a quest from Loren Ravenlock: a raid token (shamans need the Harbinger one) plus items from a dungeon. The guides wear five pieces, all but the head for Alliance; for Horde Icy Veins keeps the Crown for its hit.",
      value = 1,
      valueWhy = "Five pieces are best in slot in both guides. Two pieces: 1% attack and cast speed. Four: +36 attack power against elementals. Five: Stormstrike comes back half a second sooner.",
      hint = {
        [98969] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. Onyxia token and The Eyes of the Spire.",
        [98981] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. Kathris token and The Weight of the World.",
        [99015] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. The token is behind the brooch door. Spiritcaller Grips: 1% hit, which Horde is short on.",
        [99019] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. The fifth piece: Stormstrike cooldown half a second shorter. Spiritcaller Armor: 1% crit.",
        [99027] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. The token is behind the brooch door. Spiritcaller Leggings: 1% crit.",
        [99036] = "Loren Ravenlock, Mount Hyjal 68.5, 47.8. No brooch needed. Bring the token first, then take the quest; the two Scholomance items probably only drop with the quest. Spiritcaller Treads: 1% crit.",
      },
      q = { 98969, 98981, 99036, 99015, 99027, 99019 },
      names = {
        [98969] = "Head: Spiritcaller Crown", [98981] = "Shoulders: Spiritcaller Spaulders", [99015] = "Hands: Blood Pact",
        [99019] = "Chest: Heart of Flesh, Heart of Stone", [99027] = "Legs: A Kingly Tribute", [99036] = "Feet: The Path of Frost",
      },
      mode = { [99015] = "g", [99019] = "g", [99027] = "g", [99036] = "g" },
      tips = {
        "Tokens are shared with the healer and caster sets: one token, your choice of set.",
        "Feet is the one piece that needs no brooch: Tracker Stillwind, then one Scholomance run.",
      },
      gives = { [98969] = 280957, [98981] = 280956, [99015] = 280952, [99019] = 280955, [99027] = 280954, [99036] = 280953 },
      pieces = {
        { 279042, "Corrupted Boots of the Harbinger", 3, "Tracker Stillwind, Hyjal Summit" },
        { 285960, "Everfrost Sample", 3, "Ras Frostwhisper, Scholomance" },
        { 285962, "Gandling's Signet Ring", 3, "Darkmaster Gandling, Scholomance" },
        { 279036, "Corrupted Gloves of the Harbinger", 4, "Ravus and Darlissa, Barrow Deeps" },
        { 285949, "Blood of Immol'thar", 4, "Immol'thar, Dire Maul West" },
        { 279039, "Corrupted Leggings of the Harbinger", 5, "Sonya Darkhallow, Barrow Deeps" },
        { 285953, "Crown Jewels of Eldre'Thalas", 5, "Gordok tribute, Dire Maul North" },
        { 279026, "Corrupted Chestguard of the Harbinger", 6, "The Wild King, Hyjal Summit" },
        { 285951, "Direhorn Matriarch's Heart", 6, "Shaper's Terrace" }, { 285952, "Stone Heart of the Watcher", 6, "Nanaya, Shaper's Terrace" },
      },
    },
    {
      id = "SET-T05", t = "Tier 0.5 (Five Thunders)", group = "CLASS", icon = 227021, class = "SHAMAN", faction = "Horde", stage = true, value = 2,
      valueWhy = "Until Tier 1 replaces it, the best set outside the raids for six slots.",
      hint = {
        [84160] = "Mokvar, Orgrimmar.",
        [84208] = "Mokvar, Orgrimmar 35, 38: he takes your Coif and Vest of Elements. Guides also list a Hallowed Brazier (120g), a Flask of Supreme Power, 40 Blackrock Bracers and 20 Bloodkelp; the quest data lists only the two pieces. Ask Mokvar what he wants before you buy anything.",
      },
      q = { 84160, 84176, 84192, 84208 },
      names = { [84160] = "An Earnest Proposition", [84176] = "Just Compensation", [84192] = "Anthion's Parting Words", [84208] = "Saving the Best for Last" },
      mode = { [84176] = "g", [84192] = "g", [84208] = "g" }, minLevel = 58,
      pieces = {
        { 16671, "Bindings of Elements", 1, "BoE" }, { 16672, "Gauntlets of Elements", 2, "Emberseer UBRS" }, { 16673, "Cord of Elements", 2, "BoE" },
        { 16668, "Kilt of Elements", 3, "Baron Strat UD" }, { 16669, "Pauldrons of Elements", 3, "Gyth UBRS" },
        { 16670, "Boots of Elements", 3, "Omokk LBRS" }, { 16666, "Vest of Elements", 4, "Drakkisath UBRS" },
        { 16667, "Coif of Elements", 4, "Gandling Scholo" },
      },
      rep = { id = 529, why = "stage 4", at = "Honored", name = "Argent Dawn" },
    },
    {
      id = "CLS-SKYFURY", t = "Skyfury Helm (shaman quest)", short = "Skyfury", lt = "Skyfury Helm", cat = "SHAMAN CLASS QUEST", group = "CLASS",
      icon = 20134, item = 20134, color = { 0, 0.44, 0.87 }, class = "SHAMAN", faction = "Horde", extra = true,
      why = "Shaman only. Skyfury Helm on Forever: +18 Strength, +18 Stamina, 1.5% crit. Or take the Skyfury Gauntlets for 1% hit and 1% crit.",
      hint = {
        [7667] = "Sagorne Creststrider, Orgrimmar 39, 36: 1 Azerothian Diamond and 1 Pristine Black Diamond (auction house, thorium veins, Plaguelands elites)",
        [8258] = "Needs level 60. Do NOT take the level 58 version of this quest: it gives a caster helm and locks this one. Scholomance: plant the Divination Scryer in the Great Ossuary basement, kill Death Knight Darkreaver, bring his head to Sagorne",
      },
      q = { 7667, 8258 }, names = { [7667] = "Material Assistance", [8258] = "The Darkreaver Menace (the level 60 one)" }, mode = { [8258] = "g" },
    },
  },
  hints = {
    ["RAID-BD"] = {
      Amethrax = "Ring of Violet Diamonds, the best Enhancement ring (about 6%). Vambraces of Echoing Stone.",
      Chillhowl = "Snowrunners and Legguards of Bitter Cold.",
      ["Del'lynar Songwood"] = "Bracers of Elsewhere, Flickerstep Treads. Circlet of Preserved Moments for Resto.",
      ["Elder Tangleclaw"] = "Blackmaw Chopper (2H axe) and Warbelt of the Wildlord. Hands of the Ancestors for Resto.",
      ["Khalith the Dreadspinner"] = "Gallowsbough, the best Resto staff in the guides.",
      ["Ravus and Darlissa"] = "Locket of Forbidden Love, the best Enhancement neck (about 3%).",
      Umbrinoth = "Umbrinoth's Heart for Resto, Legionmaster's Handgrips.",
      ["Well of Sorrow"] = "Breastplate of the Drowned Moon, Riptide Pendant, Hexcalibur.",
    },
    ["RAID-HS"] = {
      ["Anara Chillwind"] = "Prism of Duality, a trinket with 1.2% hit (about 15%). Moonsplitter Cord, the best waist. Ring of Last Light.",
      ["Ancient of Decay"] = "Wyr'raendor, the best Enhancement weapon in both guides (about 11%). Seed of Unreason.",
      Bandalar = "Starbreaker Gauntlets and Stormroot Bindings.",
      ["Council of Thorns"] = "Leggings of Ancient Council, Bracers of Natural Order. Footpads of the Sisterhood for Resto.",
      ["Elder Minderel"] = "Wildfang Chainmail. Shroud of Vitality for Resto.",
      ["Gharalis the Abyssal"] = "Abysswalker Greathammer (about 17%) and Leggings of Borrowed Flesh.",
      ["Kathris the Haunted"] = "Shackles of Lost Sisters for Resto.", ["Nythus the Dreambound"] = "Boots of Emerald Lightning.",
      ["Old Gloomlurker"] = "Gloomrunner's Ring (hit) and Belt of Faded Steps. Gloomhide Chestguard is the Resto chest in the guides.",
      ["Sylvestris Dusksong"] = "Kindred Bands, the best Enhancement wrist (about 4%). Cuirass of the Broken Oath, Skywarden Pendant. Belt of Restorative Gales for Resto.",
      ["The Wild King"] = "Thaloruun (best Enhancement head), Worldspine Maul, Band of Fallen Ambition. Final Bloom Spaulders for Resto.",
      ["Time-Lost Battalion"] = "Astral Veil, the best Enhancement cloak (about 10%). Legionstriders. Astraea's Promise for Resto.",
      ["Tracker Stillwind"] = "Cloak of the Unerring.",
    },
  },
  mats = {
    {
      q = 84208, goal = "SET-T05", gold = 120,
      items = { { 13512, "Flask of Supreme Power", 1 }, { false, "Blackrock Bracer", 40 }, { false, "Bloodkelp", 20 } },
      step = "stage 4 (ask Mokvar first)",
    },
    {
      q = 7667, goal = "CLS-SKYFURY", items = { { 12800, "Azerothian Diamond", 1 }, { 18335, "Pristine Black Diamond", 1 } },
      step = "Material Assistance",
    },
  },
  specs = {
    Enhancement = {
      budget = {
        Feet = { { 14616, "Bloodmail Boots", "Scholomance", "g", "Good", "" } },
        Hands = { { 14615, "Bloodmail Gauntlets", "Scholomance", "g", "Good", "" } },
        Legs = {
          { 252486, "Ironfeather Leggings", "crafted, auction house", "s", "Good", "" },
          { 14612, "Bloodmail Legguards", "Scholomance", "g", "Good", "" },
        },
        Ring = { { 17713, "Blackstone Ring", "Princess Theradras, Maraudon", "g", "Good", "" } },
        Weapon = {
          { 19323, "The Unstoppable Force", "Frostwolf Exalted", "s", "Good", "M" },
          { 13285, "The Blackrock Slicer", "Lower Blackrock Spire", "g", "Good", "" },
        },
      },
      chase = {
        bis = {
          note = "Roughly in order of gain. Hover an item to compare it with what you wear.",
          items = {
            {
              278217, "Wyr'raendor", "2H AXE", "Ancient of Decay, Hyjal Summit (about 11%)",
              "Best weapon in both guides: speed 3.70, +29 Strength, a nature proc.",
            },
            {
              22321, "Heart of Wyrmthalak", "TRINKET", "Overlord Wyrmthalak, Lower Blackrock Spire (about 15%)",
              "Best trinket in both guides; drops outside the raids.",
            },
            { 280953, "Spiritcaller Treads", "FEET", "Tier 1: Tracker Stillwind token and two Scholomance items", "No brooch needed. 1% crit." },
            { 280952, "Spiritcaller Grips", "HANDS", "Tier 1: Ravus and Darlissa token and Blood of Immol'thar", "1% hit, which Horde is short on." },
            { 280954, "Spiritcaller Leggings", "LEGS", "Tier 1: Sonya Darkhallow token and the Crown Jewels (Dire Maul North tribute)" },
            {
              280955, "Spiritcaller Armor", "CHEST", "Tier 1: The Wild King token and two Shaper's Terrace hearts",
              "The fifth piece: Stormstrike half a second sooner.",
            },
            { 278921, "Ring of Violet Diamonds", "RING", "Amethrax, Barrow Deeps (about 6%)", "Both guides." },
            { 278304, "Prism of Duality", "TRINKET", "Anara Chillwind, Hyjal Summit (about 15%)", "1.2% hit." },
            { 279498, "Locket of Forbidden Love", "NECK", "Ravus and Darlissa, Barrow Deeps (about 3%)" },
            { 278539, "Astral Veil", "BACK", "Time-Lost Battalion, Hyjal Summit (about 10%)" },
            { 278308, "Moonsplitter Cord", "WAIST", "Anara Chillwind, Hyjal Summit (about 6%)" },
            { 278499, "Kindred Bands", "WRIST", "Sylvestris Dusksong, Hyjal Summit (about 4%)" },
            {
              278488, "Thaloruun, Crown of the Wild King", "HEAD", "The Wild King, Hyjal Summit",
              "Icy Veins keeps the Spiritcaller Crown for Horde hit.",
            },
            { 280212, "Band of Fallen Ambition", "RING", "The Wild King, Hyjal Summit (about 4%)" },
            {
              227024, "Chain of The Five Thunders", "CHEST", "Tier 0.5 last stage, Mokvar in Orgrimmar",
              "Until the Tier 1 chest. It asks for the Coif and Vest of Elements.",
            },
          },
        },
        budget = {
          note = "What you can get without a raid drop. Hover an item to compare it with what you wear.",
          items = {
            {
              22321, "Heart of Wyrmthalak", "TRINKET", "Overlord Wyrmthalak, Lower Blackrock Spire (about 15%)",
              "Best trinket in both guides, raid or not.",
            },
            {
              227024, "Chain of The Five Thunders", "CHEST", "Tier 0.5 last stage, Mokvar in Orgrimmar", "It asks for the Coif and Vest of Elements.",
            },
            { 272406, "Channeler's Ring", "RING", "Pix Xizzix, Booty Bay: 75 Reals" },
            { 17713, "Blackstone Ring", "RING", "Princess Theradras, Maraudon" },
            { 22403, "Nacreous Shell Necklace", "NECK", "Cannon Master Willey, Stratholme live side" },
            { 13285, "The Blackrock Slicer", "2H AXE", "Lower Blackrock Spire" },
            { 19323, "The Unstoppable Force", "2H MACE", "Frostwolf Clan Exalted, Alterac Valley", "A long grind." },
            { 252486, "Ironfeather Leggings", "LEGS", "Crafted, about 50g on the auction house" },
            { 19325, "Don Julio's Band", "RING", "Frostwolf Clan Exalted, Alterac Valley" },
          },
        },
      },
      consumables = {
        bis = {
          {
            cat = "Flask", note = "The strongest single item in the kit. Stays through death.", dps = 43, eff = "+150 spell damage, 2 hours",
            ids = { 13512 }, want = 2,
          },
          {
            cat = "Food",
            note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. One is dropped when you die. Bat Hachee, Pulled Raptor and Pamplona are the same buff, so the row takes the cheapest.",
            dps = 12, eff = "+20 Intellect, 15 minutes", ids = { 250067, 250075, 250066 }, want = 10,
          },
          {
            cat = "Crit elixir", note = "Beat Elixir of the Grizzly by 8 DPS in the sim, at a third of the price.", dps = 26,
            eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4,
          },
          {
            cat = "Strength elixir", note = "Juju Power (30 Strength) is about 2 DPS better if you have some. It replaces this.", dps = 10,
            eff = "+25 Strength, 1 hour", ids = { 9206 }, want = 4,
          },
          { cat = "Spell elixir", dps = 10, eff = "+35 spell damage, 1 hour", ids = { 13454 }, want = 4 },
          { cat = "Nature elixir", dps = 8, eff = "+55 nature damage, 1 hour", ids = { 250343 }, want = 4 },
          { cat = "Mana elixir", dps = 8, eff = "20 mana per 5 seconds, 1 hour", ids = { 250341 }, want = 4 },
          { cat = "Attack power", note = "Stacks with the elixirs.", dps = 6, eff = "+35 attack power, 30 minutes", ids = { 12820 }, want = 7 },
          {
            cat = "Weapon oil", note = "The guides pick it. In the sim it ties with Wizard Oil (2 a night), so buy whichever is cheaper.", dps = 7,
            eff = "shadow bolt chance, 30 minutes", ids = { 3824 }, want = 7,
          },
          {
            cat = "Armor elixir", note = "Adds no damage. It keeps you alive.", dps = 0, eff = "+400 health, +500 armor, 1 hour", ids = { 250329 },
            want = 4,
          },
          { cat = "Mana potion", note = "One per fight.", eff = "1,350 to 2,250 mana", ids = { 13444 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
          {
            cat = "Rune", note = "Its cooldown is separate from potions, so you can use both. It costs you health.", eff = "900 to 1,500 mana",
            ids = { 20520, 12662 }, opt = true, want = 6,
          },
          {
            cat = "Blasted Lands", note = "Stacks with everything else.", dps = 10, eff = "+25 Strength, 1 hour",
            farm = "Blasted Lands hand-in, not on the auction house. Lasts 1 hour with a 1 hour cooldown.", ids = { 8410 }, opt = true, want = 3,
          },
        },
        budget = {
          {
            cat = "Food",
            note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. One is dropped when you die. The best value in the kit.",
            dps = 12, eff = "+20 Intellect, 15 minutes", ids = { 250067, 250075, 250066 }, want = 10,
          },
          { cat = "Crit elixir", dps = 26, eff = "+25 Agility, 2% crit, 1 hour", ids = { 13452 }, want = 4 },
          {
            cat = "Strength elixir", note = "Elixir of Ogre Strength does a third of this for 3s.", dps = 9, eff = "+25 Strength, 1 hour",
            ids = { 9206 }, want = 4,
          },
          {
            cat = "Spell elixir", note = "Greater Arcane Elixir is about 4 DPS better.", dps = 6, eff = "+20 spell damage, 1 hour", ids = { 9155 },
            want = 4,
          },
          { cat = "Mana elixir", eff = "6 mana per 5 seconds, 1 hour", ids = { 250340 }, want = 4 },
          { cat = "Weapon oil", note = "One bottle has 5 charges.", dps = 5, eff = "10 mana per 5 seconds, 30 minutes", ids = { 20747 }, want = 2 },
          { cat = "Mana potion", eff = "900 to 1,500 mana", ids = { 13443 }, want = 6 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      enchants = {
        { note = "Both guides", slot = "Weapon", inv = 16, budget = true, eid = 1900, mats = { { 14344, 4 }, { 12811, 2 } }, name = "Crusader" },
        {
          note = "Both guides. In Classic a Dire Maul libram quest gives it; the Forever source is not checked", slot = "Head", inv = 1,
          budget = false, eid = 2543, mats = {}, name = "Arcanum of Rapidity",
        },
        {
          note = "Both guides", slot = "Neck", inv = 2, budget = true, eid = 856,
          mats = { { 11175, 4 }, { 11178, 2 }, { 11176, 10 }, { 249410, 4 }, { 249425, 4 } }, name = "Strength",
        },
        {
          note = "Both guides", slot = "Cloak", inv = 15, budget = true, eid = 7667, mats = { { 16203, 3 }, { 16204, 9 }, { 7078, 1 } },
          name = "Agility",
        },
        {
          note = "Both guides. Major Intellect did well in the sim for a quarter of the price", slot = "Chest", inv = 5, budget = false, eid = 1891,
          mats = { { 14344, 4 }, { 16204, 15 }, { 16203, 10 } }, name = "Greater Stats",
        },
        {
          note = "The cheap one: strong in the sim", slot = "Chest", inv = 5, budget = "only", eid = 1893, mats = { { 16203, 3 }, { 14343, 1 } },
          name = "Major Intellect",
        },
        {
          note = "Both guides", slot = "Bracers", inv = 9, budget = true, eid = 1885, mats = { { 16204, 6 }, { 16203, 6 } },
          name = "Superior Strength",
        },
        {
          note = "Icy Veins and the sim. Wowhead says Superior Strength, which costs over 100 times as much", slot = "Gloves", inv = 10, budget = true,
          eid = 931, mats = { { 11178, 1 }, { 8153, 1 } }, name = "Minor Haste",
        },
        {
          note = "Both guides. In Classic a Dire Maul libram quest gives it; the Forever source is not checked", slot = "Legs", inv = 7,
          budget = false, eid = 2543, mats = {}, name = "Arcanum of Rapidity",
        },
        { note = "Both guides", slot = "Boots", inv = 8, budget = true, eid = 1887, mats = { { 16203, 8 } }, name = "Greater Agility" },
      },
      reals = { { 272411, "Arcanoweave Cloak", 75 }, { 272406, "Channeler's Ring", 75 }, { 272432, "Totem of the Maelstrom", 50 } },
      slots = {
        {
          s = "Weapon",
          note = "Wowhead: Wyr'raendor is the clear winner on speed (3.70 after the Dec 14 buff). The other three raid two-handers share one tier and are not ranked.",
          inv = { 16 }, bis = { { 278217, "Wyr'raendor", "Ancient of Decay, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 278427, "Worldspine Maul", "The Wild King, Hyjal Summit", "g", "Great", "WI" },
            { 280206, "Abysswalker Greathammer", "Gharalis, Hyjal Summit", "g", "Great", "WI" },
            { 278669, "Blackmaw Chopper", "Elder Tangleclaw, Barrow Deeps", "g", "Great", "WI" },
            { 19323, "The Unstoppable Force", "Frostwolf Exalted", "s", "Good", "M" },
            { 280056, "Flameslash Crescent", "Impaan Blackmaw Hold", "g", "Option", "M" },
          },
          prio = 1,
        },
        {
          s = "Head", note = "Both guides pick Thaloruun. Icy Veins keeps the Spiritcaller Crown for Horde, to reach the hit cap.", inv = { 1 },
          bis = { { 278488, "Thaloruun, Crown of the Wild King", "The Wild King, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 280957, "Spiritcaller Crown", "Tier 1, Onyxia token", "g", "Great", "I" },
            { 227021, "Face of The Five Thunders", "T0.5 stage 4", "g", "Good", "M" },
          },
          prio = 9,
        },
        {
          s = "Neck", note = "Icy Veins picks the Locket. Before the raids Wowhead picked Nacreous Shell Necklace and the others Mark of Fordring.",
          inv = { 2 }, bis = { { 279498, "Locket of Forbidden Love", "Ravus and Darlissa, Barrow Deeps", "g", "BiS", "I" } },
          alts = {
            { 22403, "Nacreous Shell Necklace", "Willey Strat Live", "g", "Great", "W" },
            { 278271, "Seed of Unreason", "Ancient of Decay, Hyjal Summit", "g", "Good", "" },
            { 22150, "Beads of Ogre Might", "quest 8949", "g", "Option", "" },
          },
          prio = 10,
        },
        {
          s = "Shoulders", note = "Both guides: Tier 1.", inv = { 3 },
          bis = { { 280956, "Spiritcaller Spaulders", "Tier 1, Kathris token", "g", "BiS", "WI" } },
          alts = { { 227003, "Pauldrons of The Five Thunders", "T0.5 stage 3", "g", "Good", "M" } }, prio = 12,
        },
        {
          s = "Back", note = "Both guides pick Astral Veil. Arcanoweave Cloak is the best one outside the raids.", inv = { 15 },
          bis = { { 278539, "Astral Veil", "Time-Lost Battalion, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 272411, "Arcanoweave Cloak", "Pix 75 Reals", "g", "Great", "WIM" },
            { 278412, "Cloak of the Unerring", "Tracker Stillwind, Hyjal Summit", "g", "Good", "" },
          },
          prio = 8,
        },
        {
          s = "Chest", note = "Both guides: Tier 1. Chain of The Five Thunders is the best chest outside the raids.", inv = { 5 },
          bis = { { 280955, "Spiritcaller Armor", "Tier 1, The Wild King token", "g", "BiS", "WI" } },
          alts = {
            { 227024, "Chain of The Five Thunders", "T0.5 stage 4", "g", "Great", "M" },
            { 278544, "Wildfang Chainmail", "Elder Minderel, Hyjal Summit", "g", "Option", "" },
            { 278275, "Cuirass of the Broken Oath", "Sylvestris Dusksong, Hyjal Summit", "g", "Option", "" },
          },
          prio = 5,
        },
        {
          s = "Wrist", note = "Both guides pick Kindred Bands; Wowhead also lists Vambraces of Echoing Stone.", inv = { 9 },
          bis = { { 278499, "Kindred Bands", "Sylvestris Dusksong, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 279494, "Vambraces of Echoing Stone", "Amethrax, Barrow Deeps", "g", "Great", "W" },
            { 227017, "Bands of The Five Thunders", "T0.5 stage 1", "s", "Good", "M" },
          },
          prio = 11,
        },
        {
          s = "Hands", note = "Tier 1. The Grips carry 1% hit, which Horde is short on.", inv = { 10 },
          bis = { { 280952, "Spiritcaller Grips", "Tier 1, Ravus and Darlissa token", "g", "BiS", "I" } },
          alts = {
            { 278496, "Starbreaker Gauntlets", "Bandalar, Hyjal Summit", "g", "Good", "" },
            { 227006, "Gauntlets of The Five Thunders", "T0.5 stage 2", "g", "Good", "M" },
          },
          prio = 3,
        },
        {
          s = "Waist", note = "Both guides pick Moonsplitter Cord (leather).", inv = { 6 },
          bis = { { 278308, "Moonsplitter Cord", "Anara Chillwind, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 279497, "Warbelt of the Wildlord", "Elder Tangleclaw, Barrow Deeps", "g", "Good", "" },
            { 227018, "Girdle of The Five Thunders", "T0.5 stage 2", "g", "Good", "M" },
          },
          prio = 13,
        },
        {
          s = "Legs", note = "Tier 1.", inv = { 7 }, bis = { { 280954, "Spiritcaller Leggings", "Tier 1, Sonya Darkhallow token", "g", "BiS", "I" } },
          alts = {
            { 278436, "Leggings of Borrowed Flesh", "Gharalis, Hyjal Summit", "g", "Good", "" },
            { 227020, "Legplates of The Five Thunders", "T0.5 stage 3", "g", "Good", "M" },
            { 278309, "Starfall Leggings", "Anara Chillwind, Hyjal Summit", "g", "Option", "" },
          },
          prio = 6,
        },
        {
          s = "Feet", note = "Both guides: Tier 1. The one Tier 1 piece that needs no brooch.", inv = { 8 },
          bis = { { 280953, "Spiritcaller Treads", "Tier 1, Tracker Stillwind token", "g", "BiS", "WI" } },
          alts = {
            { 278266, "Legionstriders", "Time-Lost Battalion, Hyjal Summit", "g", "Good", "" },
            { 227023, "Treads of The Five Thunders", "T0.5 stage 3", "g", "Good", "M" },
          },
          prio = 2,
        },
        {
          s = "Ring", note = "Both guides pick Ring of Violet Diamonds. Second ring: Wowhead Band of Fallen Ambition, Icy Veins Ring of Last Light.",
          inv = { 11, 12 },
          bis = {
            { 278921, "Ring of Violet Diamonds", "Amethrax, Barrow Deeps", "g", "BiS", "WI" },
            { 280212, "Band of Fallen Ambition", "The Wild King, Hyjal Summit", "g", "BiS", "W" },
          },
          alts = {
            { 278311, "Ring of Last Light", "Anara Chillwind, Hyjal Summit", "g", "Great", "I" },
            { 278426, "Gloomrunner's Ring", "Old Gloomlurker, Hyjal Summit", "g", "Good", "" },
            { 19325, "Don Julio's Band", "Frostwolf Exalted", "s", "Good", "M" }, { 272406, "Channeler's Ring", "Pix 75", "g", "Good", "M" },
          },
          prio = 7,
        },
        {
          s = "Trinket", note = "Both guides: Heart of Wyrmthalak and Prism of Duality. The Heart drops in Lower Blackrock Spire.", inv = { 13, 14 },
          bis = {
            { 22321, "Heart of Wyrmthalak", "Wyrmthalak LBRS", "g", "BiS", "WI" },
            { 278304, "Prism of Duality", "Anara Chillwind, Hyjal Summit", "g", "BiS", "WI" },
          },
          alts = { { 13965, "Blackhand's Breadth", "quest 4974", "g", "Great", "M" }, { 11815, "Hand of Justice", "Emperor BRD", "g", "Good", "M" } },
          prio = 4,
        },
        {
          s = "Totem", note = "Icy Veins: avoid Totem of Elders, it is bugged with Trial by Fire.", inv = { 18 },
          bis = { { 272432, "Totem of the Maelstrom", "Pix 50", "g", "BiS", "WI" } },
          alts = { { 22395, "Totem of Rage", "Magmus BRD", "g", "Good", "M" } }, prio = 14,
        },
      },
    },
    Restoration = {
      chase = {
        bis = {
          note = "The healing lists wear no Tier 1. The legendary staff Taldramir starts from Nythus and is a raid-wide project.",
          items = {
            {
              278664, "Gallowsbough", "STAFF", "Khalith the Dreadspinner, Barrow Deeps",
              "+184 healing, +32 Intellect, 1.5% crit. The healing weapon in both guides.",
            },
            { 11819, "Second Wind", "TRINKET", "Golem Lord Argelmach, Blackrock Depths (about 23%)", "No raid needed." },
            { 272439, "Serenity Field", "TRINKET", "Pix Xizzix, Booty Bay: 125 Reals", "No raid needed." },
            { 278947, "Hands of the Ancestors", "HANDS", "Elder Tangleclaw, Barrow Deeps" },
            { 278913, "Umbrinoth's Heart", "NECK", "Umbrinoth, Barrow Deeps" },
            { 278422, "Gloomhide Chestguard", "CHEST", "Old Gloomlurker, Hyjal Summit" },
            { 278272, "Belt of Restorative Gales", "WAIST", "Sylvestris Dusksong, Hyjal Summit" },
            { 278505, "Shackles of Lost Sisters", "WRIST", "Kathris the Haunted, Hyjal Summit" },
            { 278940, "Circlet of Preserved Moments", "HEAD", "Del'lynar Songwood, Barrow Deeps" },
            { 278481, "Final Bloom Spaulders", "SHOULDERS", "The Wild King, Hyjal Summit" },
            { 278317, "Shroud of Vitality", "BACK", "Elder Minderel, Hyjal Summit" },
            { 278522, "Footpads of the Sisterhood", "FEET", "Council of Thorns, Hyjal Summit" },
            { 278498, "Astraea's Promise", "RING", "Time-Lost Battalion, Hyjal Summit" },
            { 278408, "Chaps of Faded Reverie", "LEGS", "Nythus the Dreambound, Hyjal Summit" },
            { 275983, "Warden's Signet of Resolve", "RING", "The Watchers, Exalted" },
          },
        },
        budget = {
          note = "What you can get without a raid drop.",
          items = {
            { 11819, "Second Wind", "TRINKET", "Golem Lord Argelmach, Blackrock Depths (about 23%)", "Best in slot in both guides, raid or not." },
            { 272439, "Serenity Field", "TRINKET", "Pix Xizzix, Booty Bay: 125 Reals", "Best in slot in both guides, raid or not." },
            { 13346, "Robes of the Exalted", "CHEST", "Baron Rivendare, Stratholme undead side" },
            { 18386, "Padre's Trousers", "LEGS", "Dire Maul West" },
            { 12554, "Hands of the Exalted Herald", "HANDS", "Emperor Thaurissan, Blackrock Depths" },
            { 260212, "Bad Hat", "HEAD", "Quest in Azshara" }, { 18723, "Animated Chain Necklace", "NECK", "Ramstein, Stratholme undead side" },
            { 13969, "Loomguard Armbraces", "WRIST", "Kirtonos, Scholomance" }, { 13282, "Ogreseer Tower Boots", "FEET", "Lower Blackrock Spire" },
            { 272413, "Drape of Recovery", "BACK", "Pix Xizzix, Booty Bay: Reals" },
            { 272407, "Blessed Band of Light", "RING", "Pix Xizzix, Booty Bay: Reals" },
            { 16058, "Fordring's Seal", "RING", "In Dreams, Tirion Fordring" },
            { 19047, "Wisdom of the Timbermaw", "WAIST", "Crafted, about 35g on the auction house" },
          },
        },
      },
      consumables = {
        bis = {
          {
            cat = "Flask",
            note = "Icy Veins lists Flask of Natural Aggression (2% crit in Hyjal and Barrow Deeps) for more healing if mana is never a problem. It costs more.",
            eff = "+2,000 mana, 2 hours", ids = { 13511 }, want = 2,
          },
          {
            cat = "Food", note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. One is dropped when you die.",
            eff = "+44 healing, 15 minutes", ids = { 249870 }, want = 10,
          },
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
            cat = "Armor elixir", note = "Adds no healing. It keeps you alive.", eff = "+400 health, +500 armor, 1 hour", ids = { 250329 }, opt = true,
            want = 4,
          },
          { cat = "Mana potion", note = "One per fight.", eff = "1,350 to 2,250 mana", ids = { 13444 }, want = 10 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
          {
            cat = "Rune", note = "Its cooldown is separate from potions, so you can use both. It costs you health.", eff = "900 to 1,500 mana",
            ids = { 20520, 12662 }, want = 8,
          },
          {
            cat = "Drink", note = "Alcohol stacks with the rest.", eff = "+25 Spirit, 15 minutes",
            farm = "Sold by Stomper Kreeg in Dire Maul North (Classic source, not checked on Forever).", ids = { 18284 }, opt = true, want = 10,
          },
          {
            cat = "Blasted Lands", note = "Stacks with everything else.", eff = "+25 Spirit, 1 hour",
            farm = "Blasted Lands hand-in, not on the auction house. Lasts 1 hour with a 1 hour cooldown.", ids = { 8424 }, opt = true, want = 3,
          },
        },
        budget = {
          {
            cat = "Food",
            note = "Sit and eat for 10 seconds. It lasts 15 minutes, so eat before each pull. One is dropped when you die. The best value in the kit.",
            eff = "+44 healing, 15 minutes", ids = { 249870 }, want = 10,
          },
          { cat = "Healing elixir", note = "Often cheaper than the plain Cleric's Elixir.", eff = "+40 healing, 1 hour", ids = { 250333 }, want = 4 },
          {
            cat = "Mana elixir", note = "Greater Mageblood gives 20 for about ten times the price.", eff = "6 mana per 5 seconds, 1 hour",
            ids = { 250340 }, want = 4,
          },
          {
            cat = "Crit elixir", note = "You only use its crit. It is a third of the price of the Whale or the Sages.", eff = "2% crit, 1 hour",
            ids = { 13452 }, want = 4,
          },
          {
            cat = "Weapon oil", note = "One bottle has 5 charges.", eff = "10 mana per 5 seconds, +20 healing, 30 minutes", ids = { 20747 }, want = 2,
          },
          { cat = "Mana potion", eff = "900 to 1,500 mana", ids = { 13443 }, want = 8 },
          {
            cat = "Healing potion", note = "One per fight; shares its cooldown with mana potions.", eff = "heals 1,050 to 1,750", ids = { 13446 },
            want = 5,
          },
        },
      },
      enchants = {
        {
          note = "Wowhead. Healing Power is the other choice", slot = "Weapon", inv = 16, budget = true, eid = 8216,
          mats = { { 10940, 10 }, { 11084, 4 }, { 11082, 4 }, { 249391, 4 }, { 249399, 4 } }, name = "Insight",
        },
        {
          note = "Wowhead", slot = "Shield", inv = 17, budget = true, eid = 7664, mats = { { 14344, 5 }, { 16204, 15 }, { 12938, 1 } },
          name = "Critical Strike",
        },
        {
          note = "Both guides. In Classic a Dire Maul libram quest gives it; the Forever source is not checked", slot = "Head", inv = 1,
          budget = false, eid = 2544, mats = {}, name = "Arcanum of Focus",
        },
        {
          note = "Both guides", slot = "Neck", inv = 2, budget = true, eid = 8219,
          mats = { { 11175, 3 }, { 11178, 2 }, { 11176, 4 }, { 249391, 4 }, { 249424, 4 } }, name = "Healing Power",
        },
        {
          note = "Wowhead", slot = "Cloak", inv = 15, budget = true, eid = 1888,
          mats = { { 16202, 1 }, { 7077, 1 }, { 7075, 1 }, { 7079, 1 }, { 7081, 1 }, { 7972, 1 } }, name = "Greater Resistance",
        },
        {
          note = "Wowhead. Icy Veins says Major Intellect", slot = "Chest", inv = 5, budget = false, eid = 1891,
          mats = { { 14344, 4 }, { 16204, 15 }, { 16203, 10 } }, name = "Greater Stats",
        },
        {
          note = "Icy Veins, and a quarter of the price of Greater Stats", slot = "Chest", inv = 5, budget = "only", eid = 1893,
          mats = { { 16203, 3 }, { 14343, 1 } }, name = "Major Intellect",
        },
        {
          note = "Both guides", slot = "Bracers", inv = 9, budget = false, eid = 2566,
          mats = { { 14344, 2 }, { 16204, 20 }, { 16203, 4 }, { 12803, 6 } }, name = "Healing Power",
        },
        {
          note = "Most of the effect for a few silver", slot = "Bracers", inv = 9, budget = "only", eid = 8209, mats = { { 11134, 2 } },
          name = "Lesser Healing Power",
        },
        {
          note = "Bought ready made; you put it on yourself", slot = "Gloves", inv = 10, budget = true, eid = 8492, mats = { { 252487, 1 } },
          name = "Mystic Rugged Armor Kit",
        },
        {
          note = "Both guides. In Classic a Dire Maul libram quest gives it; the Forever source is not checked", slot = "Legs", inv = 7,
          budget = false, eid = 2544, mats = {}, name = "Arcanum of Focus",
        },
        {
          note = "Wowhead", slot = "Boots", inv = 8, budget = true, eid = 8737, mats = { { 11178, 2 }, { 11176, 8 }, { 11175, 2 }, { 12361, 1 } },
          name = "Speed",
        },
      },
      once = {
        { 19047, "Wisdom of the Timbermaw", "waist", "Crafted cloth belt on the guides' lists." },
        { 18510, "Hide of the Wild", "back", "Crafted cloak." }, { 279262, "Evergreen Shield", "shield", "Crafted shield." },
        { 14139, "Mooncloth Shoulders", "shoulders", "Crafted. Tier 1 shoulders are on the Enhancement list only." },
        { 252561, "Living Crown", "head", "Crafted leather helm." },
      },
      reals = { { 272439, "Serenity Field", 125 } },
      slots = {
        {
          s = "Weapon", note = "Gallowsbough is a staff and takes both hands. Until it drops, a one hander and a shield.", inv = { 16 },
          bis = { { 278664, "Gallowsbough", "Khalith the Dreadspinner, Barrow Deeps", "g", "BiS", "WI" } },
          alts = {
            { 13360, "Gift of the Elven Magi", "Balnazzar, Stratholme live side", "g", "Great", "" },
            { 15805, "Penelope's Rose", "quest Kirtonos the Herald, Scholomance", "g", "Good", "" },
          },
          nogain = true,
        },
        {
          s = "Off hand", note = "Only while you use a one hander. The staff in the weapon row replaces it.", inv = { 17 },
          bis = { { 279262, "Evergreen Shield", "crafted, auction house", "s", "Great", "" } }, alts = {},
        },
        {
          s = "Head", inv = { 1 }, bis = { { 278940, "Circlet of Preserved Moments", "Del'lynar Songwood, Barrow Deeps", "g", "BiS", "WI" } },
          alts = { { 252561, "Living Crown", "crafted, auction house", "s", "Great", "" }, { 260212, "Bad Hat", "quest, Azshara", "s", "Good", "" } },
        },
        {
          s = "Neck", inv = { 2 }, bis = { { 278913, "Umbrinoth's Heart", "Umbrinoth, Barrow Deeps", "g", "BiS", "WI" } },
          alts = {
            { 18723, "Animated Chain Necklace", "Ramstein, Stratholme undead side", "g", "Good", "" },
            { 279833, "Courier's Clasp", "", "s", "Option", "" },
          },
        },
        {
          s = "Shoulders", inv = { 3 }, bis = { { 278481, "Final Bloom Spaulders", "The Wild King, Hyjal Summit", "g", "BiS", "WI" } },
          alts = { { 14139, "Mooncloth Shoulders", "crafted, auction house", "s", "Good", "" } },
        },
        {
          s = "Back", inv = { 15 }, bis = { { 278317, "Shroud of Vitality", "Elder Minderel, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 272413, "Drape of Recovery", "Reals at Pix Xizzix, Booty Bay", "g", "Great", "" },
            { 18510, "Hide of the Wild", "crafted, auction house", "s", "Great", "" },
          },
        },
        {
          s = "Chest", inv = { 5 }, bis = { { 278422, "Gloomhide Chestguard", "Old Gloomlurker, Hyjal Summit", "g", "BiS", "WI" } },
          alts = { { 13346, "Robes of the Exalted", "Baron Rivendare, Stratholme undead side", "g", "Great", "" } },
        },
        {
          s = "Wrist", inv = { 9 }, bis = { { 278505, "Shackles of Lost Sisters", "Kathris the Haunted, Hyjal Summit", "g", "BiS", "WI" } },
          alts = { { 13969, "Loomguard Armbraces", "Kirtonos, Scholomance", "g", "Good", "" } },
        },
        {
          s = "Hands", inv = { 10 }, bis = { { 278947, "Hands of the Ancestors", "Elder Tangleclaw, Barrow Deeps", "g", "BiS", "WI" } },
          alts = { { 12554, "Hands of the Exalted Herald", "Emperor Thaurissan, Blackrock Depths", "g", "Good", "" } },
        },
        {
          s = "Waist", inv = { 6 }, bis = { { 278272, "Belt of Restorative Gales", "Sylvestris Dusksong, Hyjal Summit", "g", "BiS", "WI" } },
          alts = { { 19047, "Wisdom of the Timbermaw", "crafted, auction house", "s", "Good", "" } },
        },
        {
          s = "Legs", inv = { 7 }, bis = { { 278408, "Chaps of Faded Reverie", "Nythus the Dreambound, Hyjal Summit", "g", "BiS", "WI" } },
          alts = {
            { 18386, "Padre's Trousers", "Dire Maul West", "g", "Good", "" },
            { 278309, "Starfall Leggings", "Anara Chillwind, Hyjal Summit", "g", "Option", "" },
          },
        },
        {
          s = "Feet", inv = { 8 }, bis = { { 278522, "Footpads of the Sisterhood", "Council of Thorns, Hyjal Summit", "g", "BiS", "WI" } },
          alts = { { 13282, "Ogreseer Tower Boots", "Lower Blackrock Spire", "g", "Good", "" } },
        },
        {
          s = "Ring", inv = { 11, 12 },
          bis = {
            { 278498, "Astraea's Promise", "Time-Lost Battalion, Hyjal Summit", "g", "BiS", "WI" },
            { 275983, "Warden's Signet of Resolve", "The Watchers, Exalted", "g", "BiS", "W" },
          },
          alts = {
            { 272407, "Blessed Band of Light", "Reals at Pix Xizzix, Booty Bay", "g", "Great", "" },
            { 16058, "Fordring's Seal", "quest In Dreams", "g", "Good", "" },
            { 275974, "Tracker's Signet of Resolve", "The Watchers, Honored", "g", "Good", "" },
          },
        },
        {
          s = "Trinket", note = "Both can be had without a raid.", inv = { 13, 14 },
          bis = {
            { 272439, "Serenity Field", "125 Reals at Pix Xizzix, Booty Bay", "g", "BiS", "WI" },
            { 11819, "Second Wind", "Golem Lord Argelmach, Blackrock Depths (about 23%)", "g", "BiS", "WI" },
          },
          alts = {},
        },
        {
          s = "Totem", inv = { 18 }, bis = { { 249398, "Polished Driftwood Icon", "made by an enchanter", "s", "BiS", "W" } },
          alts = { { 278963, "Totem of Elders", "", "s", "Option", "" } },
        },
      },
    },
  },
}
