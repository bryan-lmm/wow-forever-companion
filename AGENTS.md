# Instructions for AI assistants

This repository is a World of Warcraft: Forever addon (Lua 5.1, interface 16001). The person who sent you here usually wants it installed and set up
for **their** character. They may not be a programmer: do the work, then tell them in plain words what to click or type.

## Rules

1. Customize in `addon/ClaudeCompanion/Profile.lua` only. For lists that help everyone of a class, write a class pack (below). Change other files only for a bug or a feature the person asked for.
2. Never invent item ids, quest ids, drop chances or prices. Look them up (Wowhead's Forever section, Icy Veins, the game) and put the source in the text. If you cannot verify something, say so in the `hint` or `note`, or leave it out. Classic data is often wrong for Forever.
3. Never publish or commit the person's data: nothing from the `WTF` folder, no saved variables, screenshots, character names, gold or trades, and no filled `MarketData.lua`.
4. Do not copy loot tables or code from other addons. Do not add automation: no casting, buying, posting, ads or donation requests. Blizzard's add-on policy forbids it.
5. Run `python3 tests/smoke.py` after every change (needs `pip install lupa`). Fix every FAIL before you hand anything over.
6. Before you overwrite an installed copy, back it up outside the `AddOns` folder, and keep the person's `Profile.lua` and `MarketData.lua`.

## First: ask these, then start

Class and faction, main spec and role, second gear set if any, professions, usual raid hours, and the one thing they want most. Skip what they already said.
If they do not know something, leave the field out: the addon reads class, talents and professions from the game by itself.

## Install

The target is `<WoW>/_forever_/Interface/AddOns/ClaudeCompanion`. Usual places for `<WoW>`: `C:\Program Files (x86)\World of Warcraft` or `/Applications/World of Warcraft`.
Check that `_forever_` exists there. If not, ask the person where the game is; do not search the whole disk.

**A. You can reach the person's computer** (Grok Build in this folder, or Grok Bot with approved local commands). Windows PowerShell, from the repository root:

```powershell
$addons = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns'
$dst = Join-Path $addons 'ClaudeCompanion'
$keep = Join-Path $env:TEMP ('ClaudeCompanion_backup_' + (Get-Date -Format yyyyMMdd_HHmmss))
if (Test-Path $dst) { Copy-Item $dst $keep -Recurse }
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item 'addon\ClaudeCompanion\*' $dst -Recurse -Force
```

On an update, restore the person's `Profile.lua` and `MarketData.lua` from the backup right after the copy, unless you just edited them in the repository on purpose.

**B. You cannot** (cloud computer). Customize and test in your own workspace, then zip the folder `ClaudeCompanion` itself (the zip must open to `ClaudeCompanion/ClaudeCompanion_Forever.toc`),
attach it, and give the steps under "Install it by hand" in the README.

**Then tell the person:** quit the game fully and restart (new files are not seen by `/reload`; later edits need only `/reload`), switch the addon on in the AddOns list, open each profession
window and the bank once, and type `/fc show`. Ask what they see. If nothing shows: the folder is nested one level too deep, or "Load out of date AddOns" is needed.

## What is where

| File | Content |
|---|---|
| `Profile.lua` | The person's setup. The only file you normally edit |
| `Classes.lua` | Per class: talent trees, roles, rough stat weights, what it can wear. `ns.P` answers "which spec, which page" for all other files |
| `Class_Shaman.lua` | The class pack for shamans, and the example to copy |
| `Notes.lua` | Shared facts: goals, weeklies, runs and bosses, raid kits by role (`kit.lists`), dungeon tips |
| `Core.lua` | Character snapshot, slash commands, the shared look (`ns.Skin`) |
| `Goals.lua` | Goals page and the Now, Raids and Loot lists |
| `UI.lua` | Panel, minimap button, item scoring (`G.SpecRaw`), the one-thing-now line |
| `Ledger.lua` | Gold window: profits, stock, market, herbs, crafting, raid night, coach, `/farm` |
| `ScanLog.lua` | Auction Desk (`PLAYBOOK` = the built-in watch list) |
| `Cue.lua` | Combat cues, shaman only |
| `Plan.lua`, `ClockUI.lua` | Optional written market plan (`/plan`); format in Plan.lua |
| `MarketData.lua` | Price history, empty here; filled by `tools/gen_marketdata.js` |
| `Route.lua` | Unused leveling route code |

A new file must be listed in **both** `.toc` files.

## Profile.lua reference

All fields are optional. Money is in copper (1g = 10000). `ClaudeCompanionProfile = { ... }` with:

| Field | Meaning |
|---|---|
| `specs = { main = {...}, off = {...} }` | The gear sets, see below. No `off` = one set |
| `professions = { "Mining" }` | Overrides what the game says. `{}` = none |
| `craft = "Tailoring"` | Whose recipes the crafting page shows |
| `show = { herbs, lotus, craft, transmute, picture }` | true or false each; left out = follows the professions. `picture` = a Desk button that draws its data into a screenshot; read it with `tools/beacon.py` |
| `goals = { ... }`, `hideGoals = { "ID" }` | Own goals; ids of shared goals to hide |
| `mats = { ... }` | Shopping list: `{ goal = "MY-GOAL", q = questID, step = "text", gold = copper, items = { { itemID, "Name", count } } }` |
| `loot = { RUN = { ["Boss name"] = { { itemID, chance, "why" } } } }` | Drops to look for. Run ids and exact boss names: `runs` in Notes.lua. Unknown chance = 0 |
| `hints = { ["RAID-HS"] = { ["Boss"] = "text" } }` | Extra text per raid boss |
| `watch = { ... }` | Auction Desk items: `{ id, n, tier, buy, walk, size, sell, floor, peak, why }` |
| `evening = { 19.5, 23.75 }` | Busy hours of the realm on the player's clock |
| `farmLoops = { ["Zone"] = { { x, y }, ... } }` | Suggested loop in map percent |
| `wear = { armor = 4, shield = true, relic = 7, weapon = { ... } }` | Only if Classes.lua is wrong about what the class can use |

`watch` tiers: A = they flip it, B = they farm or make it, C = only watch. `buy` = buy at or under, `walk` = never chase above, `size` = full position, `sell` = fair evening price, `floor` = never sell under.
Give numbers only from real prices on their realm.

A spec: `{ name, short, role, weights, dps, rdps, set, kit, dual }` plus the lists under "Class packs" (`slots`, `consumables`, ...).
- `name` as in the talent window. It brings role and weights from Classes.lua. `role`: melee, ranged, caster, healer, tank.
- `weights = { ITEM_MOD_STRENGTH_SHORT = 2, ... }`: names as in Classes.lua. One point of the main stat (attack power, spell power or healing) = 1. `dps` = value of one weapon DPS (melee), `rdps` for ranged. Ratings: value of one rating point at level 60.
- `set = "shield"`: this set is recognised by the shield. Without it the player says `/fc set main` or `/fc set off`.
- `dual = true`: compares one-hand weapons for both hands.

Example, a warrior who also tanks:

```lua
ClaudeCompanionProfile = {
  specs = {
    main = { name = "Fury", dual = true },
    off = { name = "Protection", set = "shield" },
  },
  hideGoals = { "REP-WATCHERS" },
  evening = { 19, 23 },
}
```

## Class packs

Copy `Class_Shaman.lua` to `Class_Warrior.lua` (and so on), set `ClaudeCompanionClass.WARRIOR = { ... }` with the class token in capitals, and list the file after `Class_Shaman.lua` in both `.toc` files.
For one person the same spec fields can go into `Profile.lua` instead (`specs.main.slots = ...`); they win over the pack. Fields:

- `off = { "Protection" }`: specs to offer as second set when the profile names none. `hints`, `loot`, `goals`, `mats` as in the profile.
- `specs["Fury"].slots`: the best in slot list, one row per slot: `{ s = "Weapon", inv = { 16 }, prio = 1, bis = { item }, alts = { item }, note = "why" }`. An item is `{ itemID, "Name", "Boss, Place", "g", "BiS", "WI" }`: "g" group or "s" solo; rank BiS, Great, Good or Option; last field the sources (W Wowhead, I Icy Veins, M Method). Start the place with the exact boss name from `runs` in Notes.lua: the item then also shows up at that boss.
  `inv`: 1 head, 2 neck, 3 shoulder, 5 chest, 6 waist, 7 legs, 8 feet, 9 wrist, 10 hands, 11 and 12 rings, 13 and 14 trinkets, 15 back, 16 main hand, 17 off hand, 18 ranged or relic.
- `budget = { Weapon = { item } }`: raid-free pieces by slot. `chase = { bis = { note, items }, budget = { note, items } }`: the Loot tab, `{ itemID, "Name", "SLOT", "where", "why" }`.
- `consumables = { bis = { row }, budget = { row } }`: `{ cat = "Flask", ids = { itemID, equal alternatives }, want = 2, eff = "what it does", note, opt = true, farm = "where, if not sold" }`. Without it the role's list in Notes.lua is used. Put names of new items into `kit.names` in Notes.lua.
- `enchants`: `{ name, slot, inv, eid = enchant id, mats = { { itemID, count } }, budget = true | false | "only", note }`. `once` = crafted pieces to buy `{ itemID, "Name", "slot", "why" }`. `reals` = Undermine Reals purchases `{ itemID, "Name", cost }`.

## Goals

A goal: `{ id = "MY-NECK", t = "Title", short = "Neck", group = "GEAR", icon = itemID, extra = true, why = "one sentence", kind = ... }`.
Groups: RAIDS, GOLD, KEYS AND ATTUNEMENTS, GEAR, REPUTATION, CLASS, PROFESSIONS, EVENTS. `off = true` starts it switched off. In shared files `class = "MAGE"`, `faction = "Horde"` or `prof = "Alchemy"` limits who sees it.

- `kind = "steps"`: `steps = { { t, hint, mode = "g" for group, q = questID, item = itemID, recipeAny = { "Recipe name" } } }`. A step ticks when the quest is done, the item is owned or the recipe is known.
- no kind, but `q = { questID, ... }`, `names = { [questID] = "Title" }`, `hint = { [questID] = "text" }`, `mode = { [questID] = "g" }`: a quest chain.
- `kind = "rep"`: `rep = { name = "Argent Dawn", id = 529, at = "Honored" }`, `how = "text"`.
- `kind = "stock"`: `list = { { want = 5, items = { itemID }, names = { "Name" }, how = "text" } }`.
- `kind = "gold"`: `cost = copper`, `doneSkill = { "Riding", 150 }`. `kind = "event"`, `"weekly"`, `"raid"`, `"recipes"`: copy one from Notes.lua.

## Combat cues

In combat Forever hides buffs and cooldowns from addons, so `Cue.lua` lets the game's own aura frames show and hide the pictures. Read the comment at its top first. To make cues for another class, set `CLASS`,
`SHOCKS` (spells sharing a cooldown) and the rows of `CUES`: `spell` = what to press, `auras` = buff ids to watch, `stacks`, `cd` = the spell's cooldown, `missing = true` for a debuff to keep up, `file` = picture in `cue/`, `def` = default look and sound.
The sound logic around `bolt` and `free` is specific to those two shaman procs, so adapt it with care. Get buff ids from the game, and have the person test on a target dummy with `/cue test` and `/cue status`.

## Things that go wrong on this client

- Values can be "secret" in combat: comparing or adding them raises an error. Check `issecretvalue`, wrap reads in `pcall`, and do nothing heavy in combat (`ns.Busy()`, `ns.Defer(name, fn)`).
- Never call `SetRaidTarget` or change key bindings in combat. No per-frame redraws.
- There is no bare global `GetItemCount`; use `C_Item.GetItemCount`.
- Read `ClaudeCompanionDB.errorLog` in `WTF/Account/<account>/SavedVariables/ClaudeCompanion.lua` after `/fc save` when something fails. Ask before you read that file, and never copy it elsewhere.

## Market data

`node tools/gen_marketdata.js --house <number> --region us --faction horde --professions alchemy,tailoring` must run where umbralmarket.com is reachable, best on the player's own computer. Personal use only: once a day at most, and never commit the result.
In a clone, `git update-index --skip-worktree addon/ClaudeCompanion/MarketData.lua addon/ClaudeCompanion/Profile.lua` keeps both out of commits.

## When you are done

Tell the person: what you set up and what you guessed, where the lists come from, whether the smoke test passed, and the one thing to do next in game. The smoke test runs in a stand-in client, so say that it is untested in the real game until they have seen it.
