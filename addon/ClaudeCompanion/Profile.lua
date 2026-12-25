-- Profile.lua: YOUR setup. This is the only file you need to change, and the only one to keep when you update the addon.
--
-- Everything is optional. With an empty profile the addon reads your class, your talents and your professions from the game
-- and picks sensible defaults. Remove the two dashes in front of a line to switch it on, save, then type /reload in game.
-- The full list of fields with examples is in AGENTS.md, "Profile.lua reference".
ClaudeCompanionProfile = {

  -- GEAR SETS. "main" is what you play most, "off" a second set (say, healing). Leave out `off` for one set.
  -- A name from your talent window ("Fury", "Holy", "Frost") brings its own role and rough stat weights.
  -- role: "melee", "ranged", "caster", "healer" or "tank". It picks the raid kit and the default weights.
  -- specs = {
  --   main = { name = "Fury", role = "melee" },
  --   off  = { name = "Protection", role = "tank", set = "shield" },   -- set = "shield": known by the shield you wear
  -- },

  -- PROFESSIONS. Left out, they are read from the game. List them to override, {} for none.
  -- professions = { "Mining", "Blacksmithing" },
  -- craft = "Blacksmithing",                -- whose recipes the crafting page shows

  -- PAGES AND EXTRAS. Left out, each one follows your professions.
  -- show = { herbs = false, lotus = false, craft = true, transmute = false, picture = false },

  -- GOALS. Hide shared goals by id (the ids are in Notes.lua) and add your own (format in AGENTS.md, "Goals").
  -- hideGoals = { "GOLD-MOUNT", "REP-WATCHERS" },
  -- goals = {
  --   { id = "MY-NECK", t = "Mark of Fordring", kind = "steps", group = "GEAR", icon = 15411, extra = true,
  --     why = "Best neck for my spec.", steps = { { t = "In Dreams", q = 5944, hint = "Bring a group." } } },
  -- },

  -- LOOT you want, by run and boss (run ids and boss names are in Notes.lua, `runs`): { itemID, chance 0 to 1, "why" }
  -- loot = { LBRS = { ["Overlord Wyrmthalak"] = { { 22321, 0.15, "trinket" } } } },

  -- AUCTION DESK: items to look at on every auction house visit. Prices in copper: 1g = 10000, 1s = 100.
  -- watch = {
  --   { id = 13463, n = "Dreamfoil", tier = "B", sell = 4000, floor = 2500 },   -- you farm or make it
  --   { id = 13452, n = "Elixir of the Mongoose", tier = "A", buy = 18000, walk = 20000, size = 20, sell = 24000 },   -- you flip it
  -- },

  -- Your server's busy evening hours on your own clock, 24 hour with decimals: 19.5 is 7:30 PM.
  -- evening = { 19.5, 23.75 },

  -- Farm loops to follow until you have laps of your own, in map percent.
  -- farmLoops = { ["Winterspring"] = { { 45, 38 }, { 52, 40 }, { 58, 35 } } },
}
