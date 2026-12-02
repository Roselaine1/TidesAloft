# Hold the Line: Tower Defense Mode — Design

Date: 2026-12-02. A third game mode for Tides Aloft, beside the campaigns and Survivors.

## Why

Rose asked for "a tower defense idea as the next game mode", modelled on the
Dota 2 custom game **Spin TD**. Key features of Spin TD:
- Waves walk a lap around a square block and into the base.
- Towers are built on fixed spots, with no mazing.
- Each tower has its own role, and towers are upgraded.
- A slot machine in the middle pays out gold, an item or nothing. Items go
  into towers and make or break a run.

Rose wants "higher waves" and "a lot of variety of tower types". Replay value
must come from luck, not progression: "nothing carries over, fresh play each
time, the replayability comes from the spins, and the random choices of
towers."

## Decisions Rose made

- **Pure builder.** No hero; the player only builds, upgrades, spins and equips.
- **Modelled on Spin TD:**
  - square loop path
  - fixed tower spots
  - slot machine in the centre
  - items slotted into towers
- **More waves:** past Spin TD's ~50.
- **Lots of tower variety.**
- **Fresh every run.** Nothing carries over except a best-wave record. No town,
  no shared gold or unlocks with Survivors.
- **Tower picks as you go (option 2).** Start with 2 random basic lines, then a
  pick of 1 from 3 new lines every 5 waves.
- **Pure gamble spins.** Odds are shown on the machine. No pity counter, no
  bad-luck protection.
- **Accepted proposals:** 20 lives, timed waves with call-early, 2× speed,
  Normal/Hard/Nightmare picked at the start, one square map with a random tile
  theme, best wave saved per difficulty.
- **Approach 1:** built on the Survivors engine (see Approaches).

## Goals

- A complete run of 60 waves (about 35–45 minutes), then endless mode.
- About 24 tower lines from both factions, each with 3–4 levels. Some lines
  branch at the top.
- Wave variety: armored, fast, swarm, flying, healing, splitting, invisible
  and shielded units, with a boss every 10 waves.
- The slot machine and tower items are the main source of power swings.
- No two runs alike: random tower offers plus random spins.

## Non-goals

- Mazing or free building.
- Multiplayer.
- Meta progression, talents, a town or unlocks.
- Sharing gold, items or anything else with Survivors.
- More than one map layout in the first version. The tile theme varies.

## Anti-goals (it fails even if it works if…)

- A safe build is always correct. A run should hinge on what the picks and
  spins gave you.
- Picks offer no answer to flyers or invisible units before they arrive (see
  guarantees under Tower picks).
- Late waves stutter. Survivors' rule holds: no sim tick over 6 ms.
- It plays like Survivors with turrets. There is no hero and no auto-run; it
  is a builder's game.
- Text overlaps or spills out of panels. The text sweep check must pass.

## Constraints (from CLAUDE.md and the project)

- Lua 5.1 WoW addon, installable from a GitHub Desktop clone. Converted WC2
  art stays out of the repo.
- Nothing that runs on its own or runs downloaded code.
- Other chats push to this repo: fetch and rebase before every push.
- The UI is assembled from `build/ui_*.lua` parts by `assemble_ui.py` into
  `UI.lua`. Game rules live in their own folder.
- WC2 unit, building and icon sprites all exist in `R.units` / `R.icons`.
  This covers towers, barracks, aviary, roost, gold mine, goblin sappers,
  zeppelin and the rest.

## Approaches

1. **Survivors engine (chosen).** A new `TD/` rules folder runs its own
   fixed-step sim, reusing Survivors' building blocks:
   - sprite pools and drawing
   - missiles and splash
   - stone panels, text, tooltips and the pick-1-of-3 card screen
   - item rarities

   *Pros:* proven at 100+ units, 6 ms ticks, most UI already tested by Rose.
   *Cost:* tower and unit numbers are new, tuned for this mode, not the
   campaign's stats.
2. **Campaign engine (Core.lua).** Real buildings, real units and real
   pathfinding. *Rejected:* it is built for an RTS (fog, food, AI, full
   pathing per unit), slows down with large waves, and slots, spins and draft
   cards fight its rules.
3. **New engine from scratch.** *Rejected:* rebuilds what approach 1 has, for
   no gain.

## The game

### A run

1. Main menu → **Hold the Line** (new entry, hotkey **T**, under Survivors).
2. Setup screen: difficulty (Normal / Hard / Nightmare), best wave per
   difficulty, Start.
3. The run starts with 100 gold, 20 lives and 2 random basic tower lines.
   Wave 1 starts after 30 s of building time.
4. Waves arrive every 35 s (wave 1–10: 30 s). **Call next wave** starts it now
   and pays a bonus: 1 gold per remaining second. **2×** doubles sim speed.
5. Every 5 waves, before the next wave, a **tower pick** offers 3 new lines
   and the player takes 1. The wave timer pauses while the cards are up.
6. A leaking unit costs 1 life, a boss 5. At 0 lives the run ends.
7. Beating wave 60 shows a victory screen with the option to continue into
   **endless**. Endless waves keep growing until the base falls. The record is
   the highest wave cleared.

### Map

- One screen; no scrolling.
- The square loop sits in the play area above a bottom command panel. The
  layout matches the Survivors HUD footprint.
- Units enter at the top-left, walk one full lap clockwise round the inner
  block and exit into the base (Great Hall or Town Hall sprite) at the
  bottom-left.
- **About 30 tower spots:**
  - 24 around the inner block, facing the loop
  - 6 on the outer edge near the entrance and the base
  - each marked with a faint stone pad
- **Tile theme:** summer, winter, wasteland or swamp, picked at random each
  run. It is cosmetic only.

### Towers

- A spot holds one tower. Building costs the line's level-1 price.
- **Upgrading** costs the next level's price and adds 1 item slot. Levels are
  1–4, so slots run 1–4.
- **Selling** returns 75% of the gold spent on the tower. Its items go back to
  the bench.
- **Targeting:** each tower has a mode — First (default), Strongest, Fastest
  or Flying-first. The player cycles it from the tower panel.
- Tower lines span both factions; the run has no faction.
- Draw tower sprites from `R.units`. Level-ups switch the sprite where WC2 has
  one (archer→ranger, guard→super, catapult→super) and otherwise add a gold
  rank pip.

**Tower roster.** "Air" means the tower can hit flyers. All numbers are
starting values for tuning.

| # | Line (L1 → top) | Role | Air | Notes |
|---|---|---|---|---|
| 1 | Elven Archer → Ranger | single, fast | yes | ×1.5 damage vs flyers |
| 2 | Troll Axethrower → Berserker | single, bounces | yes | axes hit 1 extra foe at L3 |
| 3 | Watch Tower → Guard Tower *or* Cannon Tower | single, long range (Guard) / splash, no air (Cannon) | Guard yes | basic; branches at L2 |
| 4 | Gnomish Inventor → Flying Machine | single, hits air only, fast | yes | the cheap anti-air line |
| 5 | Ballista | heavy pierce, line | no | bolt passes through foes in a line |
| 6 | Catapult | big splash, slow | no | minimum range |
| 7 | Footman Barracks | blockers | no | sends footmen that stand on the path and hold foes; respawn |
| 8 | Knight → Paladin | melee cleave | no | Paladin heals nearby footmen and skeletons |
| 9 | Ogre → Ogre Mage | melee stun | no | every 4th hit stuns |
| 10 | Dwarven Demolition Squad | burst trap | no | charges blow up on the path; recharge |
| 11 | Goblin Sappers | mines | no | lays mines on the path between waves |
| 12 | Mage | slow → Blizzard | yes | top branch: Blizzard (area slow + damage) or Polymorph (turns a non-boss into a critter, long cooldown) |
| 13 | Ogre Mage Runes | trap field | no | runes on the path that burst when stepped on |
| 14 | Death Knight | Death and Decay | no | damage-over-time area; L4 raises skeletons from kills |
| 15 | Dragon Roost | fire breath, burn | yes | cone plus burn damage over time |
| 16 | Gryphon Aviary | flying hunters | yes | gryphon riders patrol; strongest vs air |
| 17 | Zeppelin Post | detection | — | reveals invisible units in range; L3+ marks them (+20% damage taken) |
| 18 | Church | support | — | +damage aura; L4 heals nearby blockers |
| 19 | Altar of Storms | support | — | Bloodlust aura (+attack speed) |
| 20 | Blacksmith | support | — | +armor-piercing aura (ignores armor) |
| 21 | Lumber Mill | support | — | +range aura; upgrades nearby cost 10% less |
| 22 | Temple of the Damned | summoner | no | raises skeletons that walk the path backwards into foes |
| 23 | Gold Mine | economy | — | +gold at the end of each wave; scales with level |
| 24 | Refinery | economy | — | interest: % of banked gold each wave, capped |

**Basic lines:** Archer, Axethrower, Watch Tower and Footman Barracks. The run
starts with 2 of these 4.

### Tower picks

- Every 5 waves (after waves 5, 10, … including endless), show 3 cards of
  lines the player doesn't own, and the player takes 1.
- Use the Survivors level-up card style: icon, name, role, one-line text.
- There is **no reroll**, which keeps the luck pure.
- **Guarantees,** so the anti-goal can't happen:
  - The first flyer wave is wave 13. The pick after wave 10 always includes at
    least one Air line if the player owns none.
  - The first invisible wave is wave 23. The pick after wave 20 always
    includes the Zeppelin Post if the player has no detection.
- If fewer than 3 unowned lines remain, offer what remains. If none remain,
  offer gold: 50 × wave / 5.

### Waves

**Units.** Foes are WC2 units of both factions, plus critters.

| Kind | HP | Speed | Notes |
|---|---|---|---|
| Peasant/Peon | low | normal | |
| Footman/Grunt | medium | normal | armor 2 |
| Knight/Ogre | high | fast | armor 4 |
| Catapult/Ballista | very high | slow | armor 6 |
| Skeleton | low | fast | swarms of 3× count |
| Gryphon/Dragon | — | — | flying |
| Balloon/Zeppelin | low | fast | flying |
| Death Knight/Mage | — | — | casters, carry traits |

**Traits,** added from the wave listed, more often on higher difficulties:

| Trait | Effect |
|---|---|
| Armored (from wave 8) | +4 armor; armor reduces each hit, minimum 1 |
| Fast (from wave 6) | ×1.6 speed, ×0.7 HP |
| Swarm (from wave 4) | ×3 count, ×0.35 HP |
| Flying (from wave 13) | ignores blockers, mines and runes; only Air towers hit it |
| Healer (from wave 16) | a Paladin/Ogre Mage in the wave heals nearby foes every 3 s |
| Splitter (from wave 18) | on death splits into 2 skeletons |
| Invisible (from wave 23) | untargetable unless inside a Zeppelin Post's range |
| Shielded (from wave 28) | the first 3 s after taking damage, it takes 50% |
| Regenerating (from wave 33) | heals 2% max HP per second |

**Bosses** (every 10th wave, 1 boss plus escorts, costs 5 lives):

| Wave | Boss | Trait |
|---|---|---|
| 10 | Grom Hellscream | Fast |
| 20 | Zul'jin | Regenerating |
| 30 | Teron Gorefiend | Splitter, raises 6 skeletons on death |
| 40 | Cho'gall | Shielded, heals escorts |
| 50 | Deathwing | Flying, splits into 3 dragons at half health |
| 60 | Uther Lightbringer and Turalyon together | two bosses; Uther heals Turalyon |

Endless repeats the boss list with growing HP.

**Scaling:** wave HP = base × 1.12^(wave−1) (Normal). Endless adds ×1.15 per
wave past 60.

**Difficulty:**

| Difficulty | HP | Traits | Bosses |
|---|---|---|---|
| Normal | ×1 | from the listed wave | |
| Hard | ×1.5 | 5 waves earlier, 2 per wave from wave 30 | |
| Nightmare | ×2.2 | 10 waves earlier, 2 per wave from wave 20 | at half health they gain a second trait |

**Bounty and gold:**
- Each kill pays a bounty: 1 + floor(wave/5).
- Clearing a wave pays 10 + 2 × wave.
- Starting gold is 100 on every difficulty.

### The slot machine

- A goblin (Goblin Alchemist sprite) stands on the inner block. Clicking it
  opens the spin panel.
- **Small spin** costs 20 gold. Odds shown on the panel:
  - 50% nothing
  - 30% gold: 10–60, average about 30
  - 20% item: rarity 60/30/10 common/uncommon/rare
- **Big spin** costs 100 gold. Odds shown:
  - 45% nothing
  - 20% gold: 50–300
  - 35% item: rarity 0/35/40/20/5 for common/uncommon/rare/epic/legendary
- **Pure gamble:** no pity, no streak correction. Each spin is an independent
  roll.
- The machine animates for about 1 s (three reels of WC2 icons). The panel
  shows the result and the last 5 results.
- Spins are allowed at any time, during waves too.

### Timing details (builder calls, recorded)

- Waves overlap: the next wave arrives on its timer even if the last is still
  walking.
- While pick cards are up, the whole sim pauses.
- Boss sprites:
  - Grom: beast-cry
  - Zul'jin: sharp-axe
  - Teron: evil-knight
  - Cho'gall: double-head
  - Deathwing: dragon, scaled up
  - Uther: man-of-light
  - Turalyon: knight-rider
- The final boss pair is Alliance so that bosses come from both factions.

### Tower items

- They use Survivors' five rarities and colours, but a separate tower-only
  affix pool:
  - +damage %, +attack speed %, +range, +splash radius
  - +crit chance, slow on hit, armor shred on hit
  - +gold per kill, +damage vs flyers, +damage vs bosses
- Rarity sets the affix count, the same as Survivors: common has its base
  stat only, legendary has 4 affixes plus a unique effect.
- **Legendary uniques** (one per item), e.g.:
  - Doomhammer: every 10th attack chains lightning to 3 foes
  - Gorehowl: kills explode
  - Alleria's Bow: +1 target
  - Eye of Dalaran: sees invisible
  - Gnomish Flying Machine: hits flyers (lets a ground tower hit air)
  - Skull of Gul'dan: attacks slow 30%
  - Orb of Frost: freezes for 1 s every 5 s
  - Lothar's Banner: +10% damage aura
- **Bench:** found items go to a bench of 10 slots. Beyond 10, the item is
  sold automatically for its value.
- **Equipping:** drag or click an item from the bench onto a tower's slot.
  Items move freely between towers at any time.
- Items can be sold from the bench for 50% of their spin value.
- Some combinations are out of bounds:
  - Support and economy towers take only items whose affixes apply to them
    (aura range, gold).
  - The panel greys out items that would do nothing.

### Screen

- **Top bar:** wave N/60 (or N in endless), next wave timer, lives (heart
  icon), gold, Call wave [Space], 2× [F], menu [F10].
- **Play area:** the loop, the pads, the towers, the foes with health bars,
  the goblin, the base.
- **Bottom panel,** depending on what's selected:
  - *Empty pad:* buttons for each owned line, with icon, price and hotkey.
    Hover shows the line's stats.
  - *Tower:* name, level, damage, speed, range (also drawn as a circle on the
    map), targeting mode, item slots, Upgrade (price), Sell (refund).
  - *Nothing:* the bench of items, plus the next wave's preview: unit icon,
    count and traits.
- **Hover tooltips** everywhere, using the Survivors tooltip: towers, items,
  traits, wave preview, slot machine odds.
- **Pick cards** every 5 waves.
- **Results:** wave reached, kills, gold earned, spins (hit rate), best wave
  for this difficulty, Play Again / Menu.
- **Keys:** Esc closes panels, then opens the menu. Number keys build the
  pad's lines. U upgrades, S sells, Tab cycles targeting.

### What's saved

- Only `TidesAloftDB.td.best[difficulty] = highest wave cleared`.
- An in-progress run is not saved. Closing the window or reloading ends it.
  This matches Survivors.

## Architecture

- **New rules folder `TD/`.** Loaded after Survivors in the toc; namespace
  `ns.TD`.
  - `Data.lua`: tower lines, units, traits, bosses, difficulty, items' affixes
    and uniques.
  - `Sim.lua`: run state, path, spawning, movement, targeting, attacks,
    damage, traits, waves, lives, economy, picks.
  - `Spin.lua`: the slot machine and tower items.
- **New UI part `build/ui_td.lua`.** Screens: setup, play (field, HUD, bottom
  panel, spin panel, pick cards), results. Add it to `assemble_ui.py` after
  `town`.
- **Reuse.** Shared helpers already exported through `ns.SURVUI`:
  - StonePanel, SlotBorder, SetSlot, IconIdx, Line, Clock, RARE

  Also move these into `ns.SURVUI` (or a new shared table) rather than
  copying them:
  - the sprite pool (`NewPool/Use/Finish/Place`)
  - `DrawEnt`-style unit drawing
  - `DrawMissile`
  - `Bar`
  - the tooltip (`BuildTip/ShowTip/Hover`)
  - the card builder

  Survivors must look and behave identically after the move.
- **Sim:**
  - Fixed 0.05 s steps; 2× runs two steps per frame.
  - Units follow the path as a distance along a polyline, so there's no
    pathfinding.
  - Blockers hold a unit's distance in place while they fight it.
- **Performance budget:** 200 foes, 30 towers, 100 missiles, each tick
  ≤ 6 ms in the mock test, as in Survivors.

## Testing

- Sim tests for each mechanic:
  - path, leaks and lives
  - targeting modes
  - each trait and each tower line's special
  - picks and their guarantees
  - spin odds (statistical, fixed seed)
  - item effects, sell and refund, endless scaling, best-wave save
- A scripted bot that builds and upgrades sensibly with fixed seeds:
  - Normal: a good bot clears wave 60 on most seeds.
  - Nightmare: the bot falls before wave 60 on all seeds.
  - Hard: in between.
- UI tests, plus the text sweep and `text_overlap.py` over every TD screen
  state:
  - every tower panel
  - every item tooltip, including legendaries
  - pick cards for every line
  - spin results
- Rose tests in game; per her instruction, I don't playtest beyond the
  automated checks.

## Release plan (builder's call, proposed)

1. **Core:** map, path, waves 1–60 with the base units and bosses, the 4 basic
   lines plus 8 more, picks with guarantees, lives, HUD, results, best wave.
2. **Spins and items:** slot machine, bench, tower items, uniques.
3. **Full roster and traits:** remaining lines, branches, all traits,
   difficulty, endless, 2×, call-early.
4. **Balance pass** with the bot.

## Left to the builder

- Exact numbers (damage, speed, range, prices, HP) within the shape above.
- The exact path geometry and pad positions.
- Which WC2 sprite stands for each tower level.
- Sound choices from existing WC2 sounds.
- How the reel animation looks, within the 1 s budget.
