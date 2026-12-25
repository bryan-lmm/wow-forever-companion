# Claude Companion for WoW Forever

An in-game companion for level 60 on World of Warcraft: Forever. It works for every class, spec and profession, and it is
built to be customized by an AI assistant: you tell Grok (or any coding assistant) who you play, and it sets the addon up.

![The panel and the raid night page, as a shaman sees them (rendered in a test client)](docs/preview.jpg)

## What you get

- **One thing to do now.** The panel (minimap star) picks the most useful next step: a quest to hand in, raid buffs that are missing, a sale to make.
- **Raids.** Your weekly Hyjal Summit and Barrow Deeps lockouts, boss by boss, that tick themselves.
- **Goals.** Keys, attunements, reputations, weeklies and your own goals, each with its next step. Goals that need another class, faction or profession are left out.
- **Raid night.** A consumable list for your role with what you still need, best or budget, and buy now or wait.
- **Auction Desk.** At the auction house it checks a short list of items and says buy, sell or hold. It never buys, posts or cancels anything.
- **Gold.** Your sales and purchases, profit, price charts, and a page for your crafting profession.
- **Farming laps.** `/farm` times your herb routes and learns which zone pays best for you.
- **For shamans:** Tier 1 and Tier 0.5 goals, best in slot lists for Enhancement and Restoration, and combat cues (a big picture and sound for Lightning Bolt at 5 stacks, Clearcasting and Flame Shock).

Every class works from the start with your talents, rough stat weights, a raid kit and shared goals. Only shamans have ready-made best in slot
lists and combat cues so far. Your assistant can write the lists for your class; that takes it one prompt, see below.

## Install it with Grok

Copy this prompt and fill in the brackets:

> Read README.md and AGENTS.md in https://github.com/bryan-lmm/wow-forever-companion and install this WoW Forever addon for me.
> I play a [level 60 Horde Fury Warrior], and my second set is [Protection, or none]. My professions are [Mining and Blacksmithing].
> I raid at [8 PM to 11 PM] and I care most about [getting raid ready / making gold / one item I want].
> Set up Profile.lua for me, make a best in slot list for my spec with sources, run the tests, and tell me what to type in game.

**Grok Build (runs on your computer, the easy way).** Install it from a terminal, download this repository, and start it in the folder:

1. Windows PowerShell: `irm https://x.ai/cli/unified/install.ps1 | iex`   Mac: `curl -fsSL https://x.ai/cli/unified/install.sh | bash`
2. `git clone https://github.com/bryan-lmm/wow-forever-companion` (or green **Code** button, **Download ZIP**, then unpack it)
3. `cd wow-forever-companion` and then `grok`. It reads AGENTS.md by itself. Paste the prompt.

**Grok Bot (the app).** Paste the prompt in a chat. A Bot works on its own cloud computer. It can only copy files into your game folder if you
allow it to run commands on your computer and approve them. If you would rather not, ask it for a zip and follow the next section.

## Install it by hand

1. Download this repository (green **Code** button, **Download ZIP**) and unpack it.
2. Copy the folder `addon/ClaudeCompanion` into your game's add-on folder, usually
   `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
   On a Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`
   You should end up with `...\AddOns\ClaudeCompanion\ClaudeCompanion_Forever.toc`.
3. Quit the game completely and start it again. `/reload` is not enough the first time.
4. In the character list click **AddOns** and make sure Claude Companion is on.
5. In game, open each of your professions once, open your bank once, and click the star at the minimap.

Optional helpers, all from the usual add-on sites: **Auctionator** (more prices), **TomTom** (an arrow to the next step).

## Make it yours

Everything personal lives in one file, `addon/ClaudeCompanion/Profile.lua`. It starts empty, and the addon then reads your class, talents and
professions from the game. Good things to ask your assistant for:

- "Make a best in slot and budget list for my spec from current guides, and name the sources."
- "Add a goal for [the item, recipe or reputation I want]."
- "Watch these items at the auction house and tell me under what price to buy: [items]."
- "I heal on Tuesdays. Add my healing set as the second set."
- "Turn off everything about herbs."
- "Make combat cues for my class like the shaman ones."

After a change type `/reload` in game. When you update to a newer version, keep your Profile.lua and MarketData.lua.

## Market prices (optional)

The Market, Herbs and crafting pages can show 30 days of price history. The data comes from [Umbral Market](https://umbralmarket.com/forever)
and is meant for personal use, so it is not in this repository: you download it for yourself. You need [Node.js](https://nodejs.org):

```
node tools/gen_marketdata.js --house <your auction house number> --faction horde --professions alchemy
```

The house number is the one Umbral Market uses for your realm. Guild mates on the same realm share it, so ask one who already has it, or let your
assistant look it up on the site. Without this step the addon uses what it sees when you visit the auction house, and Auctionator if you have it.

## Commands

| Command | What it does |
|---|---|
| `/fc show` | Show or hide the panel (or click the minimap star) |
| `/fc now`, `/fc raids`, `/fc loot`, `/fc gold` | Open that view |
| `/kit`, `/kit budget`, `/kit tonight` | Raid consumables; budget list; everything still missing becomes "buy" |
| `/desk`, `/desk pause` | Auction Desk |
| `/farm` | Farming laps |
| `/cue` | Combat cues (shaman so far) |
| `/coach` | Raid coach: combat log, buffs, your last raid |
| `/fc set main` or `off` | Say which gear set you have on, if the addon cannot tell |
| `/fc help` | Everything else |

## Good to know

- **Tested so far:** the original has been played on a Horde shaman. This version has been loaded as all nine classes in a simulated client, not yet in
  the real game on other classes. If something breaks, `/fc save` and look for `errorLog` in the saved file, or open an issue.
- Drop chances, quest details and "best in slot" come from guides of December 2026. Unsure facts say so. Forever changes often, so have them checked.
- Stat weights for most specs are rough starting points. For real ones, simulate your character and put the result in Profile.lua.
- It plays nothing for you: no automated casting, buying or posting. Your data stays in your own `WTF` folder. Nothing is sent anywhere.

## License and credits

Code and artwork: MIT, see [LICENSE](LICENSE). Fonts and sources: see [CREDITS.md](CREDITS.md). A fan project, not affiliated with or endorsed by
Blizzard Entertainment, Anthropic or xAI. World of Warcraft is a trademark of Blizzard Entertainment.
