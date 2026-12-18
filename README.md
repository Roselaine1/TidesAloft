# Tides Aloft

Built for **World of Warcraft: Forever** (1.60.x, interface 16001). It also loads on modern retail, which uses the same addon API.

Play **your own copy of Warcraft II** (its real maps, units, buildings and terrain art) inside World of Warcraft. The game opens when you take a flight path and pauses when you land.

The addon contains no Warcraft II files. A one-time converter reads the game you own and generates the art and maps on your PC.

## Setup (one time)

1. **Install the addon with GitHub Desktop.** Launch Forever once first so `_forever_\Interface\AddOns` exists. In GitHub Desktop: **File > Clone repository**, pick `Roselaine1/TidesAloft`, and set **Local path** to
   `World of Warcraft\_forever_\Interface\AddOns\TidesAloft` (exactly that name).
   This is the Forever folder, not `_classic_era_` or `_retail_`.
   (Without GitHub Desktop: download `TidesAloft-v….zip` from the [latest release](https://github.com/Roselaine1/TidesAloft/releases/latest) and unzip it into that `AddOns` folder.)

2. **Install Python 3** if you don't have it: <https://www.python.org/downloads/>
   (on the installer's first screen, tick "Add python.exe to PATH").

3. **Run the converter on your Warcraft II folder.** The easiest way is to open the addon's `tools` folder and double-click **`Convert Warcraft II.bat`**. It finds a standard Warcraft II: Remastered install by itself, or asks you to paste the folder. (To find it, open the Battle.net app, select Warcraft II, click the gear icon, choose *Show in Explorer*, and copy the address bar.) The window stays open until you press Enter, so you can read the result.

   You can also run it from Command Prompt:

   ```
   py "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\TidesAloft\tools\war2convert.py" "C:\path\to\Warcraft II"
   ```

   It works with Warcraft II: Remastered, the Battle.net Edition (Battle.net or GOG) and the original DOS CD. It takes a few minutes (longer the first time, for the movies) and writes the `Art`, `Data`, `Sounds` and `Movies` folders inside the addon. Everything it reports is also saved to `tools\converter_log.txt`; send that file to whoever is helping you.

   **Sound, music and movies** need FFmpeg, so run this once first in Command Prompt: `py -m pip install imageio-ffmpeg`

   **Movies** are turned into flip-books WoW can show (WoW can't play video): 15 pictures a second with the original soundtrack, in the same picture format as the rest of the art. They take about 3 GB. To redo only the movies, double-click `Convert Warcraft II.bat` and choose *3*. After converting, restart WoW completely: WoW only finds new picture files when it starts.

4. Log in to WoW (or type `/reload`).

## Updating from an older version

**Playing on another PC without Warcraft II:** on the PC that has Warcraft II (after converting), double-click `tools\Copy to Another PC.bat`. It packs the addon *and* your converted files into `TidesAloft-portable.zip` on your Desktop and checks it. On the other PC, unzip that into `World of Warcraft\_forever_\Interface\AddOns\` (so you get `AddOns\TidesAloft\TidesAloft.toc`). Don't run the converter there; it isn't needed.

**Minimap button:** left-click opens or closes the game, right-click gives a menu (continue, options, full screen, open on flights, mute, hide the button), drag moves it around the minimap. `/tides minimap` brings it back if hidden. Tides Aloft is also in WoW's addon list next to the minimap.

**With GitHub Desktop (1.0 or later):** open GitHub Desktop, pick TidesAloft, click **Fetch origin**, then **Pull origin**, then `/reload` in game. Your converted files (`Art`, `Data`, `Sounds`, `Movies`) are never uploaded or touched by a pull.

**Switching an existing copy to GitHub Desktop:** close WoW and rename `AddOns\TidesAloft` to `TidesAloft.old`. Clone into `AddOns\TidesAloft` as in step 1, then move the `Art`, `Data`, `Sounds` and `Movies` folders from `TidesAloft.old` into the new `TidesAloft`, so you don't have to convert again. Delete `TidesAloft.old` once the game works.

**From 1.0 or later, without GitHub Desktop:** unzip the update over your `TidesAloft` folder and let it replace files. Your converted files are kept.

**From 0.8 or earlier to 1.0:** unzip the update over your `TidesAloft` folder, then run `Convert Warcraft II.bat` once more and choose *Convert again*. That adds the movies, the act title pictures and the campaign endings.

**From 0.3 or earlier:** delete the old folder, copy in the new one and run the converter again (step 3). Version 0.4 and later pull Warcraft II's own interface art from your files.

## Playing

- **Take a flight path.** The window opens on the Warcraft II main menu. Choose *Human Campaign*, *Orc Campaign*, *Beyond the Dark Portal* or *Custom Game*.
- **Land.** The window hides, and the game is saved and paused. It continues on your next flight. *Continue* on the main menu also brings it back, even after logging out.
- **Survivors and Hold the Line** pause and save the same way when the window closes (landing, Esc, logging out), and your next flight, `/tides` or the minimap button opens straight back into the run, paused. Without a reload it's exactly where you left it. After a reload or logout, Hold the Line resumes at the start of the wave you were on (towers, gold and lives as they were then), and Survivors resumes at the same minute with your level, skills, items, gold and kills, but with the field cleared (a warlord that was out comes back).
- **Save and load whenever you like.** *Menu (F10) → Save* keeps the game under a name of your choosing, in up to 10 slots (saving under an existing name asks first). *Menu → Load* or *Load Game* on the main menu brings any of them back, camera and all. Each slot shows its map and time played; *Delete* asks twice. These are separate from the automatic save on landing.
- **F11** (or *Options → Display*, or `/tides full`) switches to **full screen**: the game fills your WoW screen like the original, the monitor edges become the scroll edges, and the mouse is locked to the screen while it's up. F11 again goes back to the window.
- `/tides` opens or closes the window. `/tides auto` turns opening on flights on or off. `/tides scale auto|1|2|3|4|fill` sets the pixel scale, `/tides cursor` turns the Warcraft II mouse cursors on or off, `/tides perf` shows the frame rate and frame time, `/tides enemies` lists the enemy units still left in a game (handy when a "destroy everything" mission won't end), and `/tides reset` restores the default size.

**The monitor.** The game sits inside a retro CRT monitor. Drag it by the casing, resize it with the grip at the bottom-right of the casing, and press the power button to switch it off (the game pauses and the screen collapses to a line, like an old CRT). The LED is green while the game runs and amber when it's paused or in a menu. *Options → Monitor* picks beige, charcoal or black, or *Off* for a plain window. Scanlines and the power-off effect are optional too.

**Crisp pixels.** Units and tiles are drawn at a whole multiple of their original size on your screen's real pixels (2x on 1440p, 3x on 4K, 1x on 1080p), so they stay sharp at any resolution and UI scale. *Options → Pixel Scale* lets you pick 1x–4x, or *Fill* to stretch the game to the window (softer). Movement is smoothed between game steps, so it looks fluid at any refresh rate.

**The screen** is laid out like the original: the minimap, the selected unit's panel and the command buttons on the left, resources across the top, and the status line along the bottom. Hover a button to see its name, hotkey and cost on the status line. More map is shown as the window grows, just as Warcraft II showed more map at higher resolutions.

**Campaigns:** each act opens with its title card and (from Act II) its cinematic, and each mission with its briefing on the original background art, with narration and the story scrolling. Finishing a campaign plays its closing cinematic, then the ending scroll with the victory narration. The Warcraft II intro plays the first time you open the game; replay it from the minimap button's menu or with `/tides intro`. A click anywhere on the monitor, Esc, Space or Enter skips a movie. During a movie, the arrow keys, + and -, or the mouse wheel set its volume; *Options → Movie Volume* does the same. Movies play through WoW's Dialog channel, set to that volume only while the game window is open. *Menu (F10) → Scenario Objectives* shows your goals. After a mission you get the original results screen, with your rank and statistics. *Continue* moves on to the next mission. Completed missions are marked with a star in the mission list.

**Controls:** the classic Warcraft II controls.
- Left-click or drag to select (up to 9 units). Shift adds or removes units. Double-click or Ctrl-click a unit to select every unit of that type on screen.
- Right-click is the smart command: move, attack, mine, chop, drill oil, repair, board a transport, or set a building's rally point.
- Hotkeys are the highlighted letters. Esc or right-click cancels targeting or placement.
- F10 opens the game menu, which pauses the game. Ctrl+1–9 sets a control group, 1–9 recalls it, Space jumps to the selection. **Pause** (or **Alt+P**) pauses and resumes; while paused the clock shows *Paused* and the monitor LED turns amber. The minimap button's menu also has a Paused tick box.
- **Scrolling:** push the mouse against an edge of the screen, the panel side included, like the original (it speeds up the longer you hold it). Going past the edge onto the monitor casing keeps it scrolling. Buttons and the minimap at the edge take the mouse first, as in Warcraft II. Or use the arrow keys, turn on **WASD scrolling** in Options, roll the mouse wheel (Shift+wheel scrolls sideways), hold the middle mouse button and drag, turn on right-drag panning, or click and drag on the minimap. With WASD on, hold Shift to use W, A, S or D as command hotkeys.
- **Camera bookmarks:** Ctrl+F2/F3/F4 saves the view, F2/F3/F4 jumps back. Backspace jumps to the last "we're under attack" alert.
- **Options** (on the main menu or in the game menu): effects and music volume, edge/WASD/right-drag scrolling, scroll speed, health bars, Warcraft II cursors, pixel scale, monitor colour, scanlines, power effect, opening on flights, and Human or Orc menus.

**Volume:** Tides Aloft has its own effects and music volume. Effects play through WoW's Ambience channel and the music replaces WoW's zone music. The addon sets those two volumes only while the window is open, then puts your own settings back when you close it or log out.

If the mouse pointer turns into a black square over the window, your client didn't accept the Warcraft II cursor. Type `/tides cursor` to switch back to WoW's pointer.

## Survivors (new in 1.1)

*Survivors* on the main menu is a different way to play: one hero against ever larger waves, for fifteen minutes.

- **Pick a hero**: the Footman (starts with a sword, fights the Horde) or the Grunt (starts with throwing axes, fights the Alliance).
- **Click to move** (hold the button and your hero follows the cursor), **or use WASD or the arrow keys.** Your hero attacks on their own; your job is to keep moving and stay out of the crowd.
- **Space dashes** a few tiles (toward where you're steering, or the cursor), with a moment where nothing can hurt you. It recharges in 2.5 seconds.
- **Watch for red circles**: a circle fills up on the ground, then it blows. Ogres and knights wind up a heavy slam this way, and from 2:00 catapult barrages drop rings, marching lines and scattered blasts around you. Blasts hurt enemies too, so lead the crowd into them.
- Fallen enemies drop **experience orbs** (blue, green and purple for small, medium and large) and now and then a **gold pile**. Walk near them to pick them up. Very rarely a **magnet** drops: grab it and every orb and gold pile on the field flies to you.
- **Every level-up offers three cards**: a new skill, a skill upgrade or a passive. Press **1**, **2** or **3**, or click a card. Six skills (Sword, Throwing Axes, Arrows, Fireball, Death Coil, Whirlwind, up to level 8) and six passives (up to level 5) can be combined in one run.
- **A run is six rounds.** Each round is 2½ minutes of horde, then the round's **boss**: the horde scatters (it comes back next round), and the boss fights on a clear field. Bosses have real moves, each with a warning on the ground first: an ogre's charge and cracked-earth slam, a troll's bouncing axes and blink, a death knight's rot and coils, a goblin's bombardments and sappers, a daemon that appears beside you breathing fire, and a dragon that takes to the air and rings the field with lava. None can be kited forever, and after 90 seconds a boss enrages and hits harder the longer it lives. If you come out of the horde badly hurt, you get a few seconds' breather first. Beat round 6's boss to win.
- **Between rounds you camp** (time stands still): buy from a small camp shop with the run's gold, wear what you've found, take one **boon** (Leech, Haste, Crit, Mastery, Versatility, more health, an extra projectile, a reroll or banish, or a rank on your evolution), and choose the next field: Lordaeron Fields, Burning Steppes (cursed pools), Dun Algaz (catapult nests), Blackrock Spire (faster foes), Tirisfal Glades (fog shortens pickup range) or Zul'Dare (more foes fighting from range).
- **Esc** pauses: effects and music volume, your stats, Resume, or Abandon Run.
- Closing the window or landing freezes the run; it carries on when you open the window again. A /reload ends it for now.

**The town** (between runs; *Survivors* on the main menu opens it):

- **Equipment**: pick your hero (Footman or Grunt) and wear up to six pieces of gear: weapon, armor, helm, two trinkets and a relic. Click an item in your 60-slot stash to see what it does and how it compares with what you're wearing, then *Equip* or *Sell* it. Click a worn item to *Unequip* it.
- **Quicker gear handling**: right-click an item in the stash to wear it, right-click a worn slot to take it off, shift-click a stash item to sell it at once. **Sell junk** (top of the stash) sells everything below Epic: the first click shows how many and for how much, a second click within 4 seconds sells.
- **Shop**: six items to buy with your gold, restocked after every run.
- Items come in **common**, **uncommon** (green), **rare** (blue) and **epic** (purple) and **legendary** (orange, from Champion difficulty up), with up to four random bonuses: damage, armor, health, speed, faster cooldowns, pickup range, regeneration, area, an extra axe or arrow (epics), and more gold found.
- In a run, **elites** (bigger, tinted gold) show up at 1:00 and every 2½ minutes after. They drop a **chest** with an item.
- **Win** and everything comes home: all the gold and every item found (if your stash is full, the extras are sold for you). **Lose** (or abandon) and the run's items are lost, with only a quarter of its gold kept. Gear you wore into the run is never lost.
- Your gold, stash, gear and shop are saved with your other Tides Aloft settings.

**Heroes** (town → *Heroes*): each plays differently, with their own weapon, a passive that grows as they level, and their own **Space** ability:

| Hero | Weapon | Passive | Space |
|---|---|---|---|
| Danath (Footman) | Sword | Shield Wall: blocks a hit every 6 s, more armor as you level | Shield Charge: dash, stunning foes in the way |
| Grom Hellscream (Grunt) | Cleave | Bloodlust: kills speed up your attacks | Leap Smash: leap to the cursor and smash |
| Alleria (Elven Archer) | Arrows | Eagle Eye: arrows hit harder from far away | Tumble: roll and fire a volley back |
| Zul'jin (Troll Axethrower) | Throwing Axes | Ricochet: axes bounce more and harder; regenerates when hurt | Berserk: faster attacks and movement |
| Turalyon (Knight) | Lance | Momentum: keep moving to hit harder | Charge: a long charge through the crowd |
| Dentarg (Ogre) | Club | Ogre Hide: lots of health, more every level | Ground Slam: shockwave around you |
| Khadgar (Mage) | Chain Lightning | Arcane Power: spells grow with your level | Blink: teleport to the cursor |
| Teron Gorefiend (Death Knight) | Death Coil | Unholy: kills heal you and raise skeletons that fight for you | Death and Decay: rotting ground at the cursor |
| Uther Lightbringer (Paladin) | Holy Light | Devotion: +2 armor, every heal 50% stronger | Exorcism: a beam of holy light |
| Lothar (Regent Lord) | Sword | Commander: a footman joins you every 20 s | Rally: three footmen for 10 s |
| Kurdan and Sky'ree (Gryphon Rider) | Gryphon Hammer | Sky Rider: flies over cursed ground, faster | Dive: swoop and smash |
| Cho'gall (Ogre Mage) | Runes | Two Heads: spells come back 20% sooner | Bloodlust: faster attacks and movement |
| Korgath Bladefist (Blademaster) | Whirlwind | Bladefist: +15% crit chance | Bladestorm: three seconds of spinning steel |
| Deathwing (Black Dragon) | Dragon Breath | Aspect of Death: 15% less damage, flies over cursed ground | Cataclysm: fire all around you |
| Orgrim Doomhammer (Warchief) | Doomhammer: flies to a foe and comes back, hitting both ways | Doomhammer's Weight: hits stagger | Doom Strike: a huge throw to the edge and back, dragging foes |
| Gul'dan (Warlock) | Fel Beam: grows stronger the longer it holds one foe | Fel Corruption: beam kills explode | Summon Daemon |
| Kilrogg Deadeye (Bleeding Hollow) | Bloodseeker: cleavers that make foes bleed; bleeding foes drop healing blood | Foresight: more time to dodge, a sidestep every 10 s | Vision: foes slow down for 3 s |
| Ner'zhul (Elder Shaman) | Spirit Chains: tether foes and drag them together | Curse of the Shadow Council: stacking curses that spread | Shadow Council: three shades strike with your weapon |
| Zuluhed the Whacked (Dragonmaw) | Dragon Whelps that dive on foes | Dragonmaw Brood: whelps grow into drakes | Dragonmaw Net: hold foes still in a cone |
| Rend and Maim (Blackhand's Sons) | Blackrock Spears in a cross, from both brothers | Blackhand's Sons: your brother fights beside you and draws foes | Swap: trade places with your brother |
| Thoras Trollbane (King of Stromgarde) | Snares: bear traps in the foes' path | Trollbane: the first hit on each foe is triple | Pit: small foes fall in, big ones are stuck |
| Daelin Proudmoore (Lord Admiral) | Cannonade: shots land on marked spots a moment later | Sea Legs: a longer, quicker dash | Broadside: a warship sails past where you aim, firing at everything (grows with your main stat) |
| Antonidas (Archmage of Dalaran) | Arcane Orb: a slow orb that zaps foes near it | Archmage: spells grow with every different skill you have | Mass Teleport: foes nearby are flung far away |
| Magni Bronzebeard (King of Ironforge) | Anvils: they land and stay as rocks the horde must go around | Ironforge Smith: your gear counts for 10% more | Avatar: grow into stone and fling what you walk into |
| Gavinrad the Dire (Silver Hand) | Retribution: holy bolts at whoever hit you lately | Dire Resolve: damage taken bursts as a holy blast | Judgement: light falls on every elite and boss near you |
| Anasterian Sunstrider (King of Quel'Thalas) | Felo'melorn: lunge through the nearest foe | Mana Shield: soaks damage, recharges when unhurt | Ward of Quel'Thalas: a dome nothing can enter for 4 s |

The heroes tab splits them into **Alliance** and **Horde**, 13 a side, eight to a page (**Next >** for the rest). Everyone but Danath and Grom is unlocked by a challenge, and the later ones take many runs: win as Danath or Grom, win Veteran, Champion, Warlord and Doom, win with five heroes, reach level 40 and 60, slay 25,000 and 100,000 foes, and for the newest twelve: win Warlord as Grom, Champion as Teron, Warlord as Uther and Nightmare as Alleria, win Veteran as Danath, win Nightmare, slay 30 round bosses, slay the dragon 5 times, win Veteran with 4 Horde heroes, win with 6 heroes, find 250 items, bring home 100,000 gold. Every hero's weapon, passive and Space do something no other hero's does.

Abilities aim where you're walking with the keys, or at the mouse cursor. Hover over any skill, passive or your Space readout during a run, any item on the results screen, or any item in town, to see what it does.

**Crits** flash gold: a star bursts on the foe, it lights up, and the damage rises over it (bigger, with a "!", for a blow that takes half its health or more). **The damage meter** is a small *Damage* header at the top right showing your damage a second; click it (or press **M**) to drop it open. Open, it lists your damage a second over the last 10 seconds, split into sections (weapons and skills, spells, your hero's ability and passive, legendary items, talents), with each source's share of the run's damage. Hover over a row for its total, hits, crit rate and biggest hit.

**Skills**: besides each hero's weapon, level-ups offer Sword, Throwing Axes, Arrows, Fireball, Death Coil, Whirlwind, Gryphon Hammer, Dragon Breath, Ballista Bolt, Runes, Flame Shield, Polymorph, Goblin Sappers, Holy Light and Slow (plus Chain Lightning and Blizzard once unlocked). Passives now include Keen Eye (crits), Piercing Shots and Tome of Knowledge.

**Evolutions**: take a skill to its top level while holding the right passive and the next level-up offers its evolved form (orange card), which replaces it: Sword + Sharpened Steel → Runeblade, Axes + Bloodlust → Berserker Storm, Arrows + Rune of Reach → Ranger's Volley, Fireball + Haste → Firestorm, Death Coil + Regeneration → Soul Harvest, Chain Lightning + Keen Eye → Kirin Tor's Wrath, Blizzard + Thick Hide → Endless Winter, Whirlwind + Sharpened Steel → Maelstrom, Gryphon Hammer + Keen Eye → Stormhammer, Dragon Breath + Regeneration → Inferno, Flame Shield + Thick Hide → Ring of Fire, Runes + Rune of Reach → Rune Field.

**Legendary items** each carry an effect: Doomhammer (every 10th hit shakes the earth), Alleria's Longbow (+1 projectile), Cloak of Flames, Helm of Unholy Armor, Gnomish Battle Gyro, Dwarven Demolition Charge, Eye of Kilrogg and Skull of Gul'dan. Items can also roll crit chance and experience.

**Specs and talents** (town → *Talents*): every hero has **two specs** of their own, such as Lothar's *Commander* (his footmen are many, and they last) or *Champion* (he fights alone), or Khadgar's *Frost* and *Fire*. Click a spec to switch (free; each keeps its own picks). A spec gives a **Mastery** effect for nothing (it grows with your Mastery stat), and has a tree of five rows: stat talents in rows 1 and 3, a **fork** in rows 2 and 4 (one of two tweaks to your weapon, ability or allies), and in row 5 a **capstone** that changes how you play (one of two: a weapon that strikes twice, a banner your army rallies to, three guards that never leave, standing your ground, damage that heals, a nova every 20 kills, and more), plus Mastery training. You earn **talent points** for your whole profile: 3 to start, 1 for each hero's first win on each difficulty tier, and 1 per challenge, up to 61, and every hero can spend the whole pool in their own tree. A row opens once you have 3 points per row above it. Left-click adds a rank; right-click takes one back, for 50 gold the first time on each visit to the page. (Builds from the old shared tree were cleared; the points are all there to spend again.)

**Pet specs** (Lothar's Commander, Teron's Necromancer): allies have health and can be worn down, and the tree makes them tougher, stronger and more numerous.

**Profiles** (town → *Challenges*, bottom row): three separate Survivors profiles, each with its own gold, gear, talents, unlocks and saved run. **Profile N** moves to the next one; **Wipe profile** starts the one you're using over (it asks first, and keeps a backup of the old one). From chat: `/tides survprofile 2` switches, `/tides survreset` wipes (it asks you to confirm).

**Challenges** (town → *Challenges*): goals that count across all your runs, won or lost. They unlock the six heroes beyond the Footman and Grunt, the Chain Lightning and Blizzard skills, and two new items. Unlocks are announced on the results screen.

**Difficulty** (the arrows next to *Start Run*): six tiers. Each one keeps everything from the tiers below it and adds something new. Win a tier with any hero to open the next one. Harder tiers pay more gold and drop better chests; a tier two or more below your best win pays half.

| Tier | What's new | Gold |
|---|---|---|
| Normal | The arena as you know it | ×1 |
| Veteran | Elites come in packs of three, and every pack makes the horde faster | ×1.3 |
| Champion | Purple cursed ground drains your health; catapults fire more often; legendary items start to drop | ×1.6 |
| Warlord | A warlord (a big, slamming boss with a chest) joins every round's horde | ×2 |
| Nightmare | All healing is halved, and some of the dead explode a moment later | ×2.5 |
| Doom | The bosses learn new tricks (the ogre's charge bounces off the walls, the dragon's lava rings pulse twice) and are far tougher | ×3 |

Harder tiers make the bosses tougher too, more so the later the round.

## Hold the Line (tower defense)

Choose **Hold the Line** on the main menu (key **T**), pick a map and a difficulty, and hold the
Dark Portal for sixty waves. Every run starts fresh; the setup screen remembers your best wave on each map.

- **Maps:**
  - **The Long Road** (one winding lane, the easiest)
  - **Two Fronts** (two lanes that join)
  - **Crossroads** (three lanes that cross)
  - **Siege** (four short lanes from every side)

  Ground foes split over the lanes; **flyers ignore the roads and fly straight at the portal** (the
  faint blue dots), so keep something that hits flyers near it. A pulsing ring marks where each lane
  and each flight comes in, and arrows in the lane's colour show the way it runs. Patches of trees
  (rocks on the wasteland) fill the ground away from the roads; nothing is built on them. Critters
  wander the open ground.
- **24 towers**, all there from the start, in six tabs. Pick one from the build tray and click the ground beside a road.
- **Four upgrade paths per tower, five tiers each.** One path can go all the way to tier 5 and one
  other to tier 2; the other two then lock. Each tier changes what the tower does: a Mage can be a
  frost mage (Blizzard), a fire mage (Flamestrike), a polymorpher, or an arcane mage whose chain
  lightning jumps to eight foes and whose light lets nearby towers see invisible foes.
- **Support towers** (Church, Altar of Storms, Blacksmith, Lumber Mill, Ogre Mage) strengthen the towers
  around them. Two of the same aura don't stack; different ones do. **Economy towers and paths**
  (Gold Mine, Prospectors, Supply Drop and others) pay gold each wave.
- **Wave traits:**
  - from wave 4: swarm
  - from wave 6: fast
  - from wave 8: armored
  - from wave 16: healers
  - from wave 18: splitters
  - from wave 23: invisible (only towers that see invisible can hit them)
  - from wave 28: shielded
  - from wave 33: regenerating

  Hard brings them 5 waves sooner, Nightmare 10. Hover the next-wave text at the top to see what's coming.
- **Bosses** every ten waves; beat wave 60 and you can play on into **endless**.

| Key | Does |
|---|---|
| Space | start the next wave |
| A | auto: start each wave when the last is cleared |
| F | double speed |
| 1-6 | switch the build tray's tab: Ranged, Siege, Melee, Magic, Air, Support (no tower selected) |
| Click a card | pick that tower; its card on the right says what it does, and the field shows its reach and whether the spot is free |
| Click the grass | build it there (Shift-click to keep building) |
| Click a tower | select it |
| 1-4 | buy the next tier on that path (tower selected); each path card shows what you have, what's next and what it costs, and pointing at one shows the reach it would give |
| S | sell (75% back) |
| Tab | what it aims at |
| Right-click / Esc | stop placing, let go, then pause |

## What's in the game

- **All units and buildings for both races**: workers, melee, archers and rangers, knights, paladins, ogres and ogre-mages, mages and death knights, ballistas and catapults, sappers and dwarves, gnomish flyers and zeppelins, gryphons and dragons, and the full navy: tankers, destroyers, transports, battleships, juggernauts, submarines and turtles.
- **Oil**: shipyards, oil platforms, refineries and foundries. Shipyards, foundries and refineries stand in the water against the shore, as in Warcraft II.
- **Transports**: right-click a transport with land units selected (or right-click your units with the transport selected) and the transport sails to the nearest shore to pick them up while they walk to meet it. Right-click a shore with the loaded transport to land them there, or use *Unload*.
- **Upgrades and research**: weapons, armour, arrows, ship upgrades, ranger and berserker training, every spell, town hall → keep → castle, and watch tower → guard/cannon tower.
- **Spells**: healing, exorcism, holy vision, fireball, flame shield, slow, invisibility, polymorph, blizzard, eye of Kilrogg, bloodlust, runes, haste, death coil, unholy armour, raise dead, whirlwind and death and decay, plus the demolition squads.
- **Campaigns are played in order**, as in Warcraft II: *Human Campaign* (or Orc, or Beyond the Dark Portal) continues at the first mission you haven't won, each victory leads straight into the next mission, and *New Campaign* starts over from mission 1 (it asks first).
- **Computer players behave as the map says**: in campaigns, players the original map marks as passive (guard camps and garrisons) never send attacks; they fight whatever comes near them. A computer that starts with no town hall and no workers can't raise an army, so it is a garrison too (an oil tanker doesn't count as a worker: it builds nothing on land). Data converted before 0.8.2 doesn't carry the map's setting, and then this rule decides alone. Re-running the converter gives the exact settings. In custom games, the opponents you choose always play to win, with their first attack after about 4 minutes.
- **Demolition squads and goblin sappers** blow up like the original: everything within 3 tiles that isn't flying takes 400 damage (your own units too), and walls, rock and trees in that circle are cleared.
- **Gathering at Warcraft II's pace**: chopping a load of wood takes about 40 seconds, workers spend 5 seconds inside a gold mine, and they go *into* the town hall for 5 seconds to drop off their load, then come out on the side facing their work. A worker inside a town hall that's destroyed dies with it. Thin strips of forest can lose two trees per chop, because Warcraft II has no tile for a lone tree in a one-tile-thick strip. Workers sent to the same tree spread out to free trees nearby instead of queueing behind each other, and a builder whose site has your own units standing on it waits a moment for them to step aside.
- **Siege fire like the original**: catapults, ballistas, cannons, gryphon hammers and dragon breath land where the target stood when they fired, so units that keep moving dodge the full hit. The blast also hits the tiles next to it for about a quarter damage, and it hurts your own units too. Arrows and axes always hit.
- **Fog of war** on the map and the minimap (can be turned off in the menu).
- **Campaign missions** with their own victory and defeat conditions, briefings, narration and objectives. Rescuable units are included.
- **Computer opponents** that expand their tech tree, upgrade, mix armies and go naval on island maps.
- **Destruction like the original**: buildings, wall sections, catapults and ballistas go up in an explosion. A destroyed building leaves smoking rubble that settles and clears after about 13 seconds, and ships sink before leaving wreckage.
- **The fallen stay on the field**: a unit that dies falls and lies there, then leaves a body that decays over about half a minute, as in Warcraft II (death knights can raise skeletons from them).
- **Groups line up like the original**: send several units to one spot and they stand shoulder to shoulder in a line across it, as they arrive, rather than in a clump.
- Burning damaged buildings, rubble, corpses, projectiles and explosions, unit voices, combat sounds, and music for each race.
- Save and continue across flights and logouts, plus 10 named save slots.
- **Walls** have 40 hit points and armor 20, as in Warcraft II: select units, press Attack and click a wall to knock it down (catapults and ballistas damage walls they land on). Below half they show as broken, and at 0 they leave rubble you can walk over. The computer breaks through walls that shut it out.
- **Fog of war** works like Warcraft II's: each unit sees the same shape it did there, sight follows every step, unexplored ground is black and ground out of sight is dimmed. *Options → Fog Style* picks *Classic* (hard rounded edges with evenly darkened ground, the default), *Smooth* (soft, wavy edges like Remastered) or *Dithered* (the DOS game's checkerboard of black pixels). Your units only pick fights with enemies you can see.
- **Custom games** with Warcraft II's settings: your race, starting resources (Map Default, Low, Medium, High), units (Map Default or One Peasant Only), 1–7 opponents, game type (Map Default, Free for All, Top vs Bottom, Left vs Right, where you share a side with the computers on your half), game speed and fog of war.

This is a re-creation of the game's rules from the Wargus scripts, so expect some differences from the original in balance and AI behaviour. Please report anything that looks wrong.

## Notes for WoW: Forever

- Forever runs on the modern addon API, with the same restrictions as Midnight. Tides Aloft uses only basic UI functions (frames, textures, the flight-path check), none of which those restrictions cover, and it reads no combat data.
- If the addon list says "out of date" after a Forever patch, tick "Load out of date AddOns", or add the new number to the `## Interface:` line in `TidesAloft.toc` (type `/dump select(4, GetBuildInfo())` in game to see it).

## If something looks wrong

Type `/console scriptErrors 1`, reproduce the problem, and copy the error text. Most problems come from data converted by an older version (run the converter again) or an old WoW session (`/reload`).

## Credits & license

The file formats, tile tables and unit stats come from the
[Wargus](https://github.com/Wargus/wargus) project (GPL-2, © the Stratagus Project). Tides Aloft is released under the GPL-2 as well.
Warcraft II is © Blizzard Entertainment. Use the converter only on a copy you own, and don't redistribute the generated `Art`/`Data` folders.

## Tests and code checks (developers)

`pip install lupa`, then `python3 tests/run.py` plays the game headless in a fake WoW client (Lua 5.1, like the game): every lore campaign map for a minute, moving, fighting, training and paths, every Survivors hero, and every tower defence map. It needs none of your Warcraft II files (it uses the lore maps and rules in the repo). Every push runs it, plus `.github/workflows/checks.yml`: `python3 tests/checks/lua51_check.py .` (nothing newer than Lua 5.1), `luacheck .` (unused variables and functions; settings in `.luacheckrc`) and `python3 tests/checks/dead_exports.py . tests` (functions shared between files that nothing calls). The check scripts are copies: the one copy lives in StealthCombatUI's `shared/` folder, and `shared/sync.py` updates them here. `Campaigns.lua` and `AIScripts.lua` are generated from Wargus; after regenerating them, `python3 tools/trim_generated.py Campaigns.lua AIScripts.lua` drops the API names each mission doesn't use (a test runs every mission's conditions to prove none went missing).
