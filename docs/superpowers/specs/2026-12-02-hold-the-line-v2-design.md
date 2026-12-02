# Hold the Line v2: Multi-Lane Tower Defense with Upgrade Paths — Design

Date: 2026-12-02. Replaces the Spin TD direction of
`2026-12-02-hold-the-line-td-design.md`. Release 1 of that design shipped
as 1.1.29–1.1.31; this design builds on its engine.

## Why

Rose, after playing release 1: "i just want more complexity, and the slot
machine can go, i'd rather have the upgrade system and multitude of towers
that can do different things inside the build itself". She also asked for "a
multi lane bloons TD style game rather than spin td".

Depth now comes from **how you build each tower**, not from luck.

## Decisions Rose made

- **Bloons TD style, not Spin TD.** No slot machine, no tower items, no
  random tower picks. Every tower is available from the start.
- **Four upgrade paths per tower, five tiers each.**
- **All 24 towers in one release.**
- **Free placement** (shipped in 1.1.31): pick from the build bar, click the
  grass.
- **Accepted proposals:**
  - Four maps with several lanes each, chosen with difficulty at the start.
  - Waves split across the lanes; flyers fly straight at the hall.
  - Each map has its own tile set.
  - Waves start when you press **Start Wave**, with an auto-start toggle.
  - No gold for starting early.
- **Still true from before:**
  - Nothing carries over between runs except best wave per map and
    difficulty.
  - 20 lives.
  - Normal/Hard/Nightmare.
  - 60 waves with a boss every 10, then endless.

## Goals

- Every tower can be built into clearly different jobs. Two players using
  the same tower should be able to end up with different towers.
- Every wave trait has several answers spread over different towers and
  paths. No single tower is mandatory.
- Challenge at every point. Normal is winnable by a sensible bot; Nightmare
  beats it.

## Non-goals

- Active (click-to-use) tower abilities. Every upgrade is passive. They
  could come later.
- Hero units, meta progression, more than four maps.

## Anti-goals

- **Number-only paths.** Every path has a theme and at least one tier that
  changes *what the tower does*, not just how much. Tier 5 always does.
- **One best build.** The crosspath rule (below) makes each top tower a
  trade-off.
- **Unreadable panels.** The upgrade panel must show every path, what the
  next tier does, and why a tier is locked. The text check must pass.
- **Late-game stutter.** Each tick stays ≤ 6 ms with 250 foes, 40 towers and
  their summons.

## Constraints

Same as before:
- the CLAUDE.md rules (no auto-updaters, art stays out of the repo, fetch
  and rebase before pushing)
- Lua 5.1, the WoW mock and text checks
- sprites only from `R.units` / `R.missiles`

## Approach

Keep the release 1 engine and change what sits on it.
- `TD/Sim.lua`: multi-path roads, flyer routes, Start Wave, paths and tiers
  on towers, traits, summons, auras.
- `TD/Data.lua` holds maps and waves; tower definitions move to a new
  `TD/Towers.lua` (24 towers × 4 paths × 5 tiers is large).
- `build/ui_td.lua`: map and difficulty setup, a four-column upgrade panel.

The engine choice made earlier (Survivors engine, not Core) still holds.

## The rules

### Maps

Each map lists its roads and its hall. Roads are polylines in tiles on the
20×11 field.

| Map | Tiles | Lanes | Shape |
|---|---|---|---|
| The Long Road | summer | 1 | One long winding road. Easiest; for learning towers. |
| Two Fronts | winter | 2 | Roads from the left and right edges join halfway, then one road runs to the hall. |
| Crossroads | wasteland | 3 | Three lanes cross at one spot in the middle; a tower there covers all three. |
| Siege | swamp | 4 | Four short lanes from all four sides into the hall at the centre. |

- **Ground waves** split evenly over a map's lanes, round-robin per spawn.
  A boss picks the longest lane.
- **Flyers** spawn at the field edge and fly straight at the hall. They
  ignore roads, blockers, mines and runes.
- **Tiles:** each map needs grass and dirt tile indices found for its tile
  set; summer's are 356–359 and 345–347/336. The other sets lay out
  differently, so their indices must be looked up from the sheet.
- **Placement** rules from 1.1.31 apply to every road of the map.

### Waves

- **Start Wave** (Space) sends the next wave. **Auto** (A) sends each wave
  as soon as the last one is fully spawned.
- Waves overlap if you start early, but there's no gold for it.
- **Gold:** each kill pays a bounty, and a wave pays a clear bonus when its
  last foe is gone (figures from release 1, retuned by the bot).
- 60 waves; bosses at 10–60 as in release 1. Endless follows wave 60, with
  bosses repeating and growing.

### Traits

Each trait appears from the wave shown; Hard brings each 5 waves earlier,
Nightmare 10.

| Trait | From wave | Effect | Answers (examples) |
|---|---|---|---|
| Fast | 6 | ×1.6 speed, ×0.7 health | slows, stuns, long range |
| Swarm | 4 | ×3 count, ×0.35 health | splash, cleave, multishot |
| Armored | 8 | +4 armor (Hard +6) | armor-piercing paths, Blacksmith aura, big hits |
| Flying | 13 | only air-capable towers hit | Archer, Guard, Inventor, Gryphon, Mage, Dragon paths |
| Healer | 16 | heals nearby foes 3% a second | burst, stuns, priority-target paths |
| Splitter | 18 | splits into 2 skeletons on death | splash, Temple, Death Knight |
| Invisible | 23 | untargetable unless detected | Zeppelin, Inventor and Mage detection paths, Church aura |
| Shielded | 28 | takes 50% for 3 s after being hit | many small hits, DoT |
| Regenerating | 33 | heals 2% a second | burn, poison, focus fire |

### Towers

- **Building:** pick from the build bar, click the grass.
- **Panel:** a selected tower shows four columns, one per path, each with
  its five tier pips and the next tier's button (name, cost, one-line
  effect; hover for the full text).
- **Crosspath rule:** one path may reach tier 5. A second path may reach
  tier 2. The other two paths lock once two paths have tiers. A path
  locks at tier 2 once another path is past tier 2.
- **Sell** returns 75% of everything spent.
- **Targeting** cycles First / Last / Strongest / Fastest / Flyers.

**Costs** (starting values; the bot tunes them): tier k of a path costs
about `base × {0.5, 0.9, 1.8, 4, 10}[k]`, where base is the tower's build
cost.

**Basic stats** (build cost, damage, speed, range) are the builder's call,
seeded from release 1 where a tower existed there. The 24 towers and their
paths are below. Each path line reads tier 1 → tier 5.

#### 1. Elven Archer — fast shots, hits air

- **Marksman:** +range → arrows pierce 2 → sees invisible → pierces armor → *Windrunner*: every 4th shot crits ×5.
- **Volley:** 2 arrows → 3 arrows → arrows split on hit → +attack speed → *Rain of Arrows*: every 8 s, 20 arrows on the densest spot in range.
- **Ranger:** +damage → +damage vs flyers ×1.5 → bleeds 3 s → +damage per bleed stack → *Shadowstalker*: kills under 10% health instantly (not bosses).
- **Scout:** +range → nearby towers +10% range → reveals invisible near it → nearby towers +10% speed → *Eagle Eye*: all towers within 4 tiles see invisible and hit air.

#### 2. Troll Axethrower — heavy axes, hits air

- **Berserker:** +damage → +speed below half lives → +damage per kill (decays) → +speed → *Berserker Rage*: every 10 s, triple speed for 4 s.
- **Ricochet:** axes bounce once → bounce twice → bounces seek the strongest → bounce 4 times → *Whirling Death*: axes return, hitting again on the way back.
- **Headhunter:** +bounty from its kills → +damage vs bosses → armor shred 2 → shred stacks to 6 → *Zul'jin's Fury*: hits on bosses deal 2% of their max health.
- **Shaman:** nearby towers +5% damage → slows hit foes 15% → poison 3 s → poison spreads on death → *Voodoo*: poisoned foes take +25% from all.

#### 3. Guard Tower — long range, steady, hits air

- **Sentry:** +range → +range → sees invisible → +range and speed → *Watchtower Network*: shares its targets with towers in range (they can hit what it sees).
- **Rapid Fire:** +speed → +speed → twin bolts → +speed → *Arrow Storm*: fires at 4 targets at once.
- **Heavy Bolts:** +damage → pierces armor 3 → +damage vs armored ×1.5 → knockback 0.3 tiles → *Ironwood*: every hit ignores all armor and stuns 0.2 s.
- **Fortified:** cheaper upgrades for towers in range (−5%) → −10% → its range +1 to nearby towers → +gold per wave (10) → *Keep*: towers in range +15% damage.

#### 4. Cannon Tower — splash, ground only

- **Big Guns:** +splash → +damage → splash stuns 0.3 s → +splash → *Siege Cannon*: shells crater the road, 2 s burning patch.
- **Rapid Battery:** +speed → +speed → double shot → +speed → *Barrage*: 6-shell spread every 3 s.
- **Shrapnel:** shells burst into 3 fragments → 5 fragments → fragments pierce → fragments hit air → *Flak*: splash damages flyers fully.
- **Demolition:** +damage vs armored → armor shred on splash → +damage vs bosses → +splash on bosses → *Breaching Charge*: first hit on any foe removes all its armor.

#### 5. Ballista — piercing bolts in a line

- **Long Bolt:** +range → +pierce length → +damage per foe pierced → +range → *Spear of Light*: bolts cross the whole field.
- **Repeater:** +speed → +speed → twin bolts → triple bolts → *Scorpion*: rapid bolts, 5 a second.
- **Barbed:** bleed → slows 20% → bleed stacks → pins (stops) the first foe 1 s → *Harpoon*: drags the strongest foe 1 tile back along the road.
- **Siege Engineer:** +damage vs armored → pierces armor → +damage vs bosses → bolts explode at the end → *Dwarven Engineering*: +50% damage, bolts ignore shields.

#### 6. Catapult — big slow splash, minimum range

- **Boulder:** +damage → +splash → stuns 0.5 s → +damage → *Earthshaker*: hits shake the road, slowing all in 3 tiles 40% for 3 s.
- **Fire Pots:** burn 3 s → burn patch on the road → burn stacks → +burn damage → *Napalm*: patches burn 6 s and spread.
- **Scatter Shot:** 3 smaller rocks → 5 rocks → rocks pierce 2 → +speed → *Hail of Stone*: 9 rocks.
- **Long Arm:** +range → no minimum range → +range → +damage vs bosses → *Trebuchet*: global range, aims at the strongest foe.

#### 7. Footman Barracks — footmen hold foes on the road

- **Shield Wall:** +footman health → +footman armor → +1 footman → footmen block 2 foes each → *Phalanx*: footmen can't be killed while another is standing.
- **Swordsmen:** +footman damage → cleave → +damage → +speed → *Champions*: footmen become knights (big damage, cleave).
- **Muster:** faster respawn → +1 footman → footmen heal over time → +1 footman → *Rally*: when a footman falls, two more appear for 5 s.
- **Militia Archers:** archers behind the line → 2 archers → archers see invisible → archers hit air → *Garrison*: 4 archers and 4 footmen.

#### 8. Knight — melee cleave beside the road

- **Paladin:** +damage → heals nearby blockers → holy damage vs undead ×2 (skeletons, Teron) → aura +10% damage → *Holy Avenger*: kills heal 1 life (max 1 per wave).
- **Charger:** +range → charges the first foe in range for ×3 damage every 6 s → charge knocks back 1 tile → charges every 3 s → *Cavalry*: charges pass through every foe in a line.
- **Champion:** +damage → +damage → crits 20% for ×3 → +crit → *Lothar's Blade*: every 5th hit deals ×10.
- **Guardian:** +armor-pierce → stuns 0.3 s → slows hit foes → +range → *Bulwark*: foes in reach move 50% slower.

#### 9. Ogre — heavy blows, stuns

- **Brute:** +damage → +damage → every 3rd hit stuns → stun 1 s → *Juggernaut*: hits splash 1 tile.
- **Ogre Mage:** bloodlust aura (+speed 10%) → +15% → aura +damage → aura range +1 → *Cho'gall's Blessing*: aura towers double speed for 5 s every 20 s.
- **Two Heads:** hits 2 foes → 3 foes → +speed → each head slows → *Twin Fury*: two attacks per swing.
- **Rune Caster:** lays a rune on the road every 8 s → runes burst wider → 2 runes → runes stun → *Runic Field*: a rune line across every lane in range.

#### 10. Dwarven Demolition Squad — charges on the road

- **Big Charges:** +blast damage → +radius → blast stuns → +damage → *Mountain Breaker*: one huge charge every 15 s, ×10 damage.
- **Quick Fuse:** +recharge speed → 2 charges at once → +recharge → 3 charges → *Chain Blast*: charges set each other off along the road.
- **Shaped Charge:** +damage vs armored → removes armor → +damage vs bosses → bosses can't be shielded → *Bunker Buster*: 10% of a boss's max health per blast.
- **Prospectors:** kills pay +1 gold → +2 → digs 20 gold per wave → +40 → *Mother Lode*: +100 gold per wave.

#### 11. Goblin Sappers — mines between waves

- **Minefield:** +mines per wave → +mines → mines re-arm once → +mines → *No Man's Land*: mines re-arm forever.
- **Volatile:** +blast → +radius → blasts burn → +damage → *Big Boom*: mines deal ×4 and leave a crater that slows.
- **Smart Mines:** mines wait for the strongest → mines see invisible → mines target bosses for ×2 → +damage → *Goblin Ingenuity*: one mine per boss deals 15% of its max health.
- **Shrapnel Mines:** fragments → fragments slow → fragments pierce → fragments hit air → *Sky Mines*: floating mines hit flyers.

#### 12. Mage — bolts, slows, hits air

- **Frost:** slow 30% → 40% → freezes 0.5 s every 5th hit → slow spreads → *Blizzard*: an area slow and damage over its whole range.
- **Fire:** fireball splash → burn → +splash → +burn → *Flamestrike*: a pillar every 4 s, big burst plus burning ground.
- **Polymorph:** every 10 s turns a foe into a critter (not bosses) → every 7 s → 2 foes → critters drop bounty ×2 → *Mass Polymorph*: 5 foes every 7 s.
- **Arcane:** sees invisible → nearby towers see invisible → +damage → chain lightning to 3 → *Khadgar's Arcana*: chains to 8 and reveals invisible within 5 tiles.

#### 13. Ogre Mage — magic support and runes

- **Bloodlust:** +10% speed aura → +20% → aura +range → aura also +10% damage → *Blood Frenzy*: towers in range +50% speed for 6 s every 20 s.
- **Runes:** rune on the road every 6 s → 2 runes → runes stun → runes burn → *Rune Lattice*: runes everywhere in range.
- **Eye of Kilrogg:** reveals invisible in range → +range → shows the next wave's invisible spawns → nearby towers +range → *All-Seeing*: invisible is revealed map-wide.
- **Gul'dan's Pact:** −1 life once to gain +10% damage to all towers (one-time) → +15% → +20% → +25% → *Demonic Pact*: all towers +40% damage, costs 3 lives.

#### 14. Death Knight — death and decay, raises dead

- **Decay:** +pool damage → +pool size → +pool duration → 2 pools → *Death and Decay*: a permanent pool under its range.
- **Unholy:** raises a skeleton from kills (max 3) → max 5 → skeletons bigger → skeletons explode on death → *Army of the Dead*: max 12.
- **Death Coil:** bolt that hits air → +damage vs living ×1.5 → +range → +speed → *Teron's Coil*: coils chain to 3.
- **Unholy Armor:** nearby blockers +armor → blockers don't die for 3 s → +range → also +damage → *Unholy Ward*: blockers in range are immune.

#### 15. Dragon Roost — fire breath, burns, hits air

- **Breath:** wider cone → +damage → burn → +cone length → *Inferno*: breath leaves the road burning.
- **Dragon:** a dragon flies a patrol over its range → +damage → hunts flyers ×2 → 2 dragons → *Deathwing's Brood*: 3 dragons.
- **Ember:** burn spreads to neighbours → burn stacks → +burn → burn ignores shields → *Firestorm*: burning foes explode on death.
- **Scale:** +damage vs armored → melts armor 2 → melts 4 → +range → *Black Dragon*: breath removes all armor and halves healing.

#### 16. Gryphon Aviary — storm hammers, hits air

- **Hammer:** +damage → hammers bounce once → bounce twice → +speed → *Thunder Hammer*: hammers chain lightning to 4.
- **Gryphon Rider:** a rider patrols its range → 2 riders → riders see invisible → +speed → *Wildhammer Squadron*: 4 riders.
- **Sky Hunter:** ×2 vs flyers → ×3 vs flyers → +range vs flyers → stuns flyers → *Kurdran's Eyrie*: flyers in range take +50% from all towers.
- **Storm:** hits slow 15% → shocks nearby foes → +shock radius → +damage → *Stormcaller*: a lightning strike every 3 s on the strongest foe anywhere.

#### 17. Gnomish Inventor — flying machines, anti-air

- **Flying Machine:** fast shots at flyers → +damage → +speed → +range → *Gnomish Air Fleet*: 3 machines fire independently.
- **Ground Gunner:** can hit ground → +damage → pierce 2 → +speed → *Steam Tank*: heavy shots that pierce armor.
- **Spotter:** sees invisible → reveals in a wide range → nearby towers see invisible → nearby towers hit air → *Goblin Radar*: map-wide reveal for 5 s every 15 s.
- **Salvage:** sells return 85% → 90% → +25 gold per wave → +50 → *Gnomish Bank*: +5% interest on banked gold each wave, capped at 200.

#### 18. Zeppelin Post — detection and marking

- **Lookout:** reveals invisible in range → +range → +range → reveals in all lanes it overlooks → *Sky Watch*: reveal map-wide.
- **Spotlight:** marked foes take +10% → +15% → +20% → marks 3 at once → *Target Painting*: every foe in range is marked.
- **Bombardier:** drops a bomb every 5 s → +damage → 2 bombs → bombs splash → *Carpet Bombing*: a line of 8 bombs along a lane.
- **Supply Drop:** +gold per wave 20 → nearby towers +5% speed → +gold 40 → +10% → *Supply Line*: towers in range +20% speed, +60 gold per wave.

#### 19. Church — holy support

- **Healing:** blockers in range heal → +heal → +1 life per 10 waves held → +2 → *Sanctuary*: blockers in range can't die.
- **Exorcism:** smites undead (skeletons, Teron) ×3 → +damage → reveals invisible in range → smites demons/bosses ×1.5 → *Exorcism*: a holy wave every 8 s across its range.
- **Inspiration:** towers in range +5% damage → +10% → +range → +15% → *Crusade*: +25% damage and +10% speed in range.
- **Blessing:** towers in range ignore 1 armor → 2 → 3 → shields broken → *Divine Light*: towers in range ignore all armor and shields.

#### 20. Altar of Storms — Horde magic support

- **Haste:** towers in range +5% speed → +10% → +15% → +range → *Unholy Frenzy*: +30% speed in range.
- **Runic Power:** towers in range +10% splash → +20% → splash slows → +range → *Storm Runes*: splash in range stuns 0.2 s.
- **Death Pact:** towers in range +damage per kill nearby (decays) → +stack → +duration → +range → *Blood Pact*: +40% damage for 10 s after a boss dies.
- **Dark Ritual:** kills in range +1 gold → +2 → +3 → +range → *Gul'dan's Altar*: every 100th kill in range gives 1 life.

#### 21. Blacksmith — armor and weapons

- **Armor-Piercing:** towers in range ignore 1 armor → 2 → 3 → 5 → *Mithril*: towers in range ignore all armor.
- **Sharpened:** towers in range +5% damage → +10% → +15% → +range → *Master Smith*: +25% damage in range.
- **Forge:** upgrades in range cost 5% less → 10% → 15% → 20% → *Guild*: upgrades in range cost 30% less.
- **Barding:** blockers in range +armor → +health → +armor → respawn faster → *Plate*: blockers in range take half damage.

#### 22. Lumber Mill — range and economy

- **Longbows:** towers in range +0.3 range → +0.6 → +0.9 → +1.2 → *Elven Craft*: +2 range in range.
- **Logging:** +20 gold per wave → +40 → +60 → +100 → *Timber Empire*: +200 gold per wave.
- **Scaffolding:** towers in range build 10% cheaper → 15% → sell for 90% → 100% → *Master Builder*: towers in range build 25% cheaper.
- **Stakes:** road stakes in range slow 10% → 20% → stakes damage → stakes slow 30% → *Palisade*: stakes stop the first foe for 2 s every 6 s.

#### 23. Temple of the Damned — skeletons that walk the road backwards

- **Raise Dead:** a skeleton every 6 s walks back along the road, hitting foes → every 4 s → skeletons tougher → 2 at a time → *Legion*: a skeleton army every 15 s.
- **Death Coil:** coils at foes, hits air → +damage → +speed → chains 2 → *Necromancer*: coils raise skeletons from kills.
- **Unholy Armor:** skeletons immune for 2 s → +armor → explode on death → explosion slows → *Bone Shield*: skeleton explosions stun.
- **Cursed:** foes in range take +5% → +10% → healers in range stop healing → regeneration stops → *Curse of the Damned*: foes in range take +25% and can't heal.

#### 24. Gold Mine — economy

- **Deep Shafts:** +gold per wave 30 → 60 → 100 → 160 → *Mother Lode*: +300 per wave.
- **Interest:** 2% interest on banked gold per wave (cap 50) → 3% (cap 100) → 4% (cap 200) → 5% (cap 300) → *Treasury*: 8% (cap 600).
- **Peon Labour:** kills anywhere pay +1 → +1 more → +bounty ×1.2 → ×1.4 → *Gold Rush*: bounty ×2 for one wave, every 5 waves.
- **Investment:** sells return 85% → 90% → 95% → 100% → *Free Market*: upgrades everywhere cost 10% less.

### Effects the engine needs

All of the above are built from a fixed set of effects, so 480 upgrades
don't mean 480 pieces of code:

- **Stats:**
  - damage, speed, range, splash, pierce (targets per projectile)
  - multishot, bounce/chain, crit
  - armor-pierce and shred, bonus versus (armored, flying, bosses, undead,
    living)
  - knockback, stun, slow, freeze, burn, bleed, poison (stacking DoT,
    optional spread)
  - mark (+damage taken), execute threshold
- **What a tower can do:** detection (self, aura, map-wide), hits air,
  hits ground, minimum range.
- **Placed on the road:** mines, runes, charges, stakes, ground patches.
- **Summons:**
  - blockers (footmen, archers, knights)
  - skeletons walking backwards
  - patrolling flyers (dragon, gryphon, machines)
  - polymorph
- **Auras:** speed, damage, range, armor-pierce, detection, upgrade/build
  discount, sell rate, gold.
- **Economy:** per-wave gold, interest with cap, bounty multipliers.
- **Periodic and capstone effects:** every N seconds do X; every Nth hit do
  X.

Each upgrade is data: `{name, cost, text, effects = {...}}`. The sim
applies the effects in one place (`TD.TowerStats` folds the path tiers and
the auras around the tower).

### Screens

- **Setup:**
  - Four map cards with a mini picture of the roads (lines drawn in the
    card), the lane count, and the best wave per difficulty.
  - The difficulty row and Start, Back.
- **Field:**
  - Roads from the map, its tile set.
  - Flyers' straight paths faint.
  - Start Wave [Space], Auto [A], 2× [F], Menu [Esc].
- **Tower panel:**
  - Name, sell, targeting.
  - Four columns, one per path: path name, five pips, the next tier's
    button (name and cost), locked text when locked.
  - Hover a button for the full effect text.
- **Build bar:** all 24 towers on three rows of 8 smaller icons, with price
  and hotkeys.
- **Results:** waves held, kills, best for the map and difficulty.

## Testing

- Rules tests:
  - each effect kind works and stacks correctly
  - the crosspath rule
  - each map's roads and lane splitting
  - flyers' routes, each trait, Start Wave and Auto
- **Data test:** every tower has 4 paths × 5 tiers. Each tier has a name,
  a cost, text and effects. Every effect is a known kind. Tier text fits
  the panel.
- **Bot:**
  - Picks random sensible builds over seeds.
  - Normal is winnable on most map and seed pairs; Nightmare never.
  - No single tower's builds win alone more than the rest.
  - Each tick ≤ 6 ms in the busiest late wave.
- **Text sweep:** every tower's panel at several path states, every tier
  tooltip, all map cards. `text_overlap.py` must report 0 problems.

## Release

One release with all 24 towers, as Rose asked. The builder works in
stages, but nothing ships until the whole set works and is tuned. Release
1's random picks, its slot-machine plan and the Watch Tower's two-branch
choice are removed. The Guard Tower and Cannon Tower become separate towers
here.

## Left to the builder

- Base stats and costs, tuned by the bot.
- Exact road shapes.
- The tile indices for winter, wasteland and swamp.
- Which sprite shows each tier, where WC2 has one.
- Sounds.
