# Tides Aloft: Survivors — design

**Status:** for approval · 2026-12-01 (updated: losing a run loses its items)

## What it is and why

A *Vampire Survivors*-style arena mode inside the Tides Aloft addon, using
Warcraft II's heroes, enemies, spells and sounds. You steer one hero; attacks
and spells fire on their own; fallen enemies drop experience; each level-up
offers a choice of new skills or upgrades; the waves get stronger until you
fall or survive to the end.

The point, in the player's words, is **unlocking things** — new heroes, new
skills and talents — and **depth**: talent builds, item choices, and heroes
that work with particular items. Runs are the engine for a long game of
progress between runs.

## The loop

1. **Town** (between runs)
   - Pick a hero (from those unlocked).
   - **Equip gear** from your stash into the hero's slots.
   - **Shop**: buy items with gold; **sell** stash items for gold.
   - **Talents**: spend gold on a permanent talent tree.
   - See **challenges** (what unlocks what, and progress).
2. **Arena run** — one map, escalating waves, boss fights, ends at death or
   when the final boss falls.
3. **Results** — gold earned, items found (go to the stash), challenges
   completed (unlocks announced). Back to town.

## Decided with the player

- One continuous **arena** per run (not a map of stages).
- **Gold carries over**; spent in a town **shop** before the next run.
- **Items found in a run are kept** in a stash you can browse, and **can be
  sold** for gold — **but only if you win**. Die, and the run's items are
  lost and only **a small share of its gold** comes home, so even a weak
  player keeps progressing, while winning is much faster and richer.
- Kept items are **gear you equip** before a run.
- Unlocks come from **both** sources: gold buys permanent **talents**;
  **challenges** unlock new **heroes and skills** (and new items in the loot
  pool).
- **Roguelite depth**: talent builds, item choices, hero/item synergies.
- **Custom art** is welcome for abilities and items.
- Must **play well in WoW** — the build approach was chosen for that.

## Approaches considered

1. **Reuse the strategy game's unit engine.** Quick to start, but its
   tile-by-tile movement, pathfinding and per-tile claims are built for ~100
   units; hundreds of swarming enemies would stall WoW's frame rate and move
   stiffly. Rejected.
2. **A new lightweight arena engine inside Tides Aloft (chosen).** Free
   (non-tile) movement, simple chase-and-separate enemies, a spatial grid for
   hits; reuses the addon's sprites, animations, sounds, window and monitor
   frame, menus, saves and the pause/resume at flight end. One install, one
   update.
3. **The same engine as a separate addon.** Cleaner separation, but two
   installs and assets shared across addons for no real gain. Rejected.

## Goals

- Swarms of **200–400 enemies** at a smooth frame rate in WoW.
- Runs of about **15 minutes** (final boss at 15:00), and a run can **pause at
  flight end and resume on the next flight** without loss.
- Builds that feel different: hero passives, skill evolutions, item effects
  that change *how* skills behave.
- A long unlock path: start with one hero per side and a small skill/item
  pool; most content is earned.
- Feels like Warcraft II: its sprites, sounds, unit voices, spell visuals,
  tilesets.

## Non-goals (for now)

- Multiplayer or co-op.
- New walking character sprites (all characters stay Warcraft II's own).
- A level editor, or more than a handful of arenas at first.
- Controller support.

## Anti-goals (a failure even if it works)

- **A grind wall**: progress must come every run; a lost run still brings home
  some gold and all its challenge progress.
- Anything that **breaks or slows the strategy game**: the mode loads its
  code but does no work unless it's running.
- **Shipping Blizzard's art**: the repository carries only original art; the
  converted WC2 files stay on each player's PC.
- Runs that **lose progress** at flight end.

## Constraints

- **WoW 1.x-era client Lua 5.1** (WoW: Forever): no `goto`, ~200 active locals
  per function (split files into scoped blocks/IIFEs as the existing code
  does), limited upvalues.
- **Frame budget**: the game shares WoW's single Lua thread. Simulation at a
  fixed tick (20 Hz, as the strategy game) with interpolated drawing; target
  under ~6 ms per frame at 300 enemies.
- **Textures**: pooled, reused sprite textures; no per-enemy frame creation
  during play. Enemies off-screen aren't drawn.
- **Saves** live in `TidesAloftDB` (SavedVariables, loaded at every login):
  keep the profile compact — stash capped (e.g. 60 items), items stored as
  short records.
- **Art**: characters and most effects come from the player's converted WC2
  art (`Art/`, private). New icons/effects are original pixel art made by a
  script in `build/` into `Media/Survivors/` (32-bit TGA, the proven format)
  and committed.

## The run

- **Controls**: WASD or arrow keys move the hero while the game window has
  focus; attacks and skills fire automatically. Esc pauses (menu: resume,
  abandon). Clicking a level-up choice or pressing 1–3 picks it.
- **Arena**: a large open field (e.g. 96×96 tiles) built from a WC2 tileset,
  with trees/rocks as obstacles at the edges and a few scattered inside;
  enemies spawn just off-screen around the hero.
- **Enemies**: the hero's opposite side plus neutrals and undead — peasants
  and peons early, then footmen/grunts, archers/axethrowers, knights/ogres,
  skeletons, daemons, catapults (slow, ranged), dragons and gryphons (flying,
  ignore obstacles). A wave table by minute sets kinds, counts and stat
  scaling. **Elites** (tinted, bigger health) drop chests.
- **Bosses**: at 5:00 and 10:00 (e.g. an ogre-mage or death knight with
  spells), and a final boss at 15:00 (e.g. a dragon lord / Deathwing-style
  boss). Killing the final boss ends the run in victory.
- **Experience**: enemies drop XP (gold-coin and gem-style pickups, original
  art); a magnet radius pulls them in. Level-ups pause the run and offer
  **3 choices**: a new skill, a skill upgrade, or a passive.
- **Slots**: up to 6 active skills and 6 passives per run (as in Vampire
  Survivors).
- **Evolutions**: a skill at max level plus a specific passive (or item)
  turns into an evolved version at the next chest.
- **Gold** drops during the run (and from bosses). **Win**: all of it comes
  home. **Die**: a small share comes home (builder's call: 25%, raised by a
  talent or two).
- **Items** drop from elites, chests and bosses. **Win**: they all go to the
  stash. **Die**: they're lost. (Gear you equipped before the run is never
  lost.)
- **Run length**: ~15 minutes; a timer is always shown.

### Starting skill pool (illustrative, from WC2)

Sword sweep (melee arc), Arrows (nearest enemy), Thrown axes (bounce),
Fireball, Blizzard, Death coil, Whirlwind, Holy light (heal), Exorcism
(undead), Raise dead (skeleton allies), Cannon shot (splash), Flame shield
(orbiting fire), Runes (traps), Bloodlust (frenzy), Chain lightning (mage
attack). Passives map to WC2 stats and upgrades: armor, damage, attack speed,
move speed (haste), health regen, magnet, mana/cooldown, area, projectiles,
luck.

## Heroes

Each hero has stats, a starting skill and a **passive** that favours certain
skills or item types — the core of hero/item synergy. Starting heroes:
**Footman** (Human) and **Grunt** (Orc). Unlocks (by challenge): archer /
axethrower, knight / ogre, mage / death knight, paladin / ogre-mage,
dwarven demolition squad / goblin sappers, gryphon rider / dragon; later the
expansion's heroes (Alleria, Khadgar, Turalyon, Danath, Kurdan; Teron
Gorefiend, Dentarg, Grom Hellscream, Deathwing...). Hero portraits, sprites,
voices and attack sounds are the WC2 ones.

## Gear and items

- **Slots**: Weapon, Armor, Helm, two Trinkets, Relic (6).
- **Rarity**: common, uncommon, rare, epic, legendary. Higher rarities roll
  more random bonuses (affixes such as +damage, +area, +projectiles, +regen,
  −cooldown, +gold find).
- **Legendaries and set pieces** change *how* things work: fireballs split
  into three; death coil heals you; skeletons explode; whirlwind pulls
  enemies in; and so on. Some are tied to heroes (e.g. a staff that boosts a
  mage's fireballs). This is where the synergies live.
- **Stash** (capped), **compare** tooltips, **sell** for gold. The **shop**
  has a rotating stock that refreshes each run, rarer stock unlocked by
  talents.

## Talents

A permanent tree bought with gold, in three branches (e.g. **Might**,
**Arcane**, **Survival**), with nodes that raise base stats, open extra gear
or skill slots, improve shop stock and rarity, add rerolls/banishes for
level-up choices, and a few build-defining keystones. Refundable for a fee.

## Challenges (unlocks)

A list of goals, each unlocking a hero, a skill (added to the level-up pool)
or an item (added to the loot pool): e.g. *survive 10 minutes as the
footman* → knight; *kill 1,000 skeletons* → raise dead; *evolve a skill* →
new relic. Shown in town with progress bars; completion announced at the end
of a run.

## Fitting into Tides Aloft

- A **"Survivors"** entry on the main menu, alongside the campaigns and
  custom game; its own **town screen** in the same window and monitor frame,
  styled like the addon's menus.
- **Flight end**: the run pauses and is saved (hero, skills, timer, the enemies
  on screen in compact form); the next flight offers to resume.
- **Sounds**: WC2 unit and spell sounds through the addon's sound system and
  volume settings.
- The strategy game, campaigns and saves are untouched.

## Suggested build order (each step playable)

1. Arena engine: hero movement, a few enemy kinds, waves, XP, level-ups with
   six skills, death/end screen. Performance pass at 300 enemies.
2. Town, gold, stash, gear slots, item drops and rarities, shop and selling.
3. Talents, challenges and hero unlocks; more heroes and skills.
4. Evolutions, bosses, legendaries/sets, original icon and effect art.
5. Flight-end save/resume of a run in progress; balance passes.

## Left to the builder

Exact numbers (stats, scaling, drop rates, costs), the full item, skill and
challenge lists, the wave table, arena layout, the talent tree's exact nodes,
and screen layouts — following the decisions above and Warcraft II's look and
sounds.
