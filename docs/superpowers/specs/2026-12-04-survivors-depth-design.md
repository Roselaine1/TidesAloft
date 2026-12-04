# Survivors: Depth — design

Rose, 2026-12-04. Three stages, each released and playable before the next.

## Why

Survivors is fun, but it's thin and repetitive. Every good build is the same:
cooldowns, crit, move speed and Holy Light. Rose wants a game with real depth,
not a minigame: builds that differ, gear worth chasing, runs with decisions
between fights, and bosses that are real threats. The four favourite picks stay
overpowered; the goal is more ways to feel that strong, not fewer.

## Goals

- **Stats:** WoW-style main and secondary stats, a character sheet, item
  levels by difficulty.
- **Runs:** six rounds, each ending in a boss with real moves, with a camp
  between rounds.
- **Specs:** 2–3 specs per hero, each with its own talent tree, real forks, and
  capstones that change how the hero plays. This includes pet specs.
- **Evolutions:** they feel great and help a build that's behind catch up,
  without making the run trivial.

## Non-goals

- No nerfs to the four favourites (cooldowns, crit, speed, Holy Light).
- No diminishing returns on stats.
- Endless mode is not in these three stages (it's a possible extra after round 6).

## Anti-goals (it fails if...)

- ...one build still wins everything.
- ...off-stat gear is junk.
- ...a boss can be kited forever without a hit.
- ...a boss fight becomes the horde, the boss and a timer at once.
- ...an early evolution ends the challenge for the rest of the run.

## Constraints

- From CLAUDE.md: no automatic updater, nothing that runs on its own, no
  downloaded code. Rose updates with GitHub Desktop. Fetch before pushing,
  never force-push. Converted Warcraft II art stays out of the repo.
- Rose tests in game. Claude makes sure the code works with the test suite.
- Lua 5.1 (WoW). The sim stays frame-free and testable, like today.

## Approaches

| Decision | Picked | Considered | Why |
|---|---|---|---|
| Stats | WoW-style main + secondary + extra stats | Show today's hidden stats on a sheet | Rose's pick; gives gear real choices and specs Mastery |
| Off-stat gear | Counts for everything but the main stat | Main-stat-only gear | Rose: a player at a wall can patch the build with anyone's loot |
| Gear growth | Item levels by difficulty | Flat (rarity only) | Rose's pick: climbing tiers is how you gear up |
| Run shape | 6 rounds with camps (Rose chose 6) | One long fight; endless | Decisions between fights, room for builds to grow |
| Specs | WoW-style spec trees per hero | Shared playstyle paths only | Rose's pick: meaningful forks, playstyle capstones |
| Old progress | Fresh start, old profile archived | Convert saves in place; keep "Classic" beside it | Rose's pick: clean balance, safety copy if anything breaks |

## Stage 1: Stats and gear

### Stats

**Main stats.** Each hero scales with one; the table lives in `Data.lua`
(`H.main`). Every hero also gets Stamina.

| Stat | Heroes (examples) | Does |
|---|---|---|
| Strength | footman, grunt, knight, ogre, Lothar, Korgath, Uther | +1% damage per 10 points, on all damage; +1 armor per 50 |
| Agility | archer, axethrower, Kurdan | same damage rule; +0.1% crit per 10 |
| Intellect | mage, death knight, Cho'gall, Deathwing | same damage rule; −0.1% cooldown per 10 |
| Stamina | everyone | +1 max health per point |

**Secondary stats** are ratings. 10 rating = 1%, with no diminishing returns:

| Stat | Does |
|---|---|
| Crit | crit chance (crit damage still from talents) |
| Haste | shorter cooldowns (this replaces today's `cdr`); the 30% floor stays |
| Mastery | per spec (stage 3). Until then: +1% damage per 10 |
| Versatility | +1% damage dealt and −0.5% damage taken per 10 |

**Extra stats** (they roll on gear only):

| Stat | Does |
|---|---|
| Speed | move speed (today's `speed`) |
| Leech | heals for a share of damage dealt (10 rating = 0.1%), capped at 3 HP/s |
| Avoidance | less damage from marked blasts, barrages and cursed ground |

The other stats (area, extra projectile, pickup range, gold, XP) stay as
"utility" affixes.

### Where stats come from

- **Levels in a run:** +3 main stat and +4 Stamina per level, automatically.
- **Level-up picks:** today's passives become stat picks: Sharpened Steel
  becomes Main, Haste becomes Speed, Bloodlust becomes Haste rating, Keen Eye
  becomes Crit, Thick Hide becomes Armor, Regeneration stays. Each gives a
  fixed rating per rank.
- **Gear:** see below.
- **Talents:** until stage 3, the shared tree's stat nodes give stat ratings.
  In stage 3 it's replaced by each hero's own trees.

### Gear

- **Each item has:** a slot, a base (as today), a **main stat** (Strength,
  Agility or Intellect; trinkets and relics have none), **Stamina**, **item
  level**, rarity, 0–4 secondary/extra/utility affixes, and on Legendaries an
  effect.
- **Item level** comes from where it dropped: Normal 10, Veteran 20, Champion
  30, Warlord 40, Nightmare 50, Doom 60. With rounds (stage 2), each round
  adds +1. Rarity adds a step (Uncommon +2 … Legendary +8).
- **Stat budget** per item = item level × rarity multiplier × slot weight. The
  main stat and Stamina take a fixed share; affixes share the rest.
- **Off-stat gear:** the main stat does nothing on a hero who doesn't use it;
  everything else counts.
- **Shop:** stock comes at the item level of the highest tier you've won.

### The character sheet

A town panel lists every stat with its plain effect ("Crit 240: 24% chance"),
and where it comes from (base, gear, talents). In runs, the pause screen shows a
compact version.

### Evolutions

- **They open from round 3** (in stage 1, before rounds exist: from level 20).
- **Their power** = the higher of (their base × the main stat multiplier) and a
  **floor** tied to the run's depth: round, or minute in stage 1. The floor is
  set where a healthy build should be. Ahead, stats carry it; behind, the floor
  catches you up.
- **Evolution ranks:** an evolved skill reappears in level-up offers with
  ranks 2–5 (+20% each).

### Fresh start and the archive

- On the first load of stage 1, `TidesAloftDB.surv` is copied whole to
  `TidesAloftDB.survArchive` (once; never overwritten), then the profile
  starts fresh.
- Kept: every unlocked hero. Reset: gold, gear,
  stash, talents, tier wins, stats.
- A hidden `/tides survrestore` puts the archive back (for if something
  breaks). It's an addon slash command, not a script.

## Stage 2: Rounds and bosses

### The run

- **Six rounds.** Each is about 5 minutes of horde, then the round's boss.
- **During the boss:** no new waves, and foes on the field scatter and thin
  out. Wave strength is frozen until the next round. The boss brings only its
  own adds.
- **Enrage:** 90 s after the boss lands, it goes faster and harder. It's never
  an instant kill.
- **Breather:** if the hero arrives at the boss under 40% health, or with kills
  well under par, the field clears and there are 4 s of calm before the boss.
- **Winning:** beat round 6's boss. Losing: die any time, and gold is kept as
  today (by tier, and by the round reached).
- **Item level:** loot from round r drops at the tier's level + r.

### Tiers in a run of rounds *(Claude's calls)*

- Tier multipliers (foe health, spawns, damage, gold) stay as they are.
- Warlord's mini-boss every 3 minutes becomes one warlord elite per round.
- Nightmare's halved healing and exploding dead stay.
- Doom's final boss becomes an empowered round-6 boss with one extra move.

### Camps (between rounds)

- **Spend gold:** a small shop (3 items at the run's item level, one reroll).
- **Swap gear found this run:** gear found during the run can be equipped at
  camp.
- **A boon:** one of three run-long boons (for example +10% Leech, an extra
  level-up reroll, +1 projectile, or a free evolution rank).
- **The next arena:** pick one of two: different ground tint, foe mix and one
  hazard (cursed pools, catapult nests, fog...).

### Bosses

Every attack has a clear ground warning. Each boss has a gap-closer and a
ranged threat. Harder tiers add moves, not just health.

| Round | Boss (WC2 sprite) | Moves |
|---|---|---|
| 1 | Ogre Warchief (ogre) | telegraphed line charge; slams leave cracked ground that hurts for 20 s |
| 2 | Troll Shadow Hunter (axethrower) | fans of axes that bounce off arena walls; vanishes and reappears behind you when you close in |
| 3 | Death Knight (death knight) | decay pools that follow your path; raises skeletons from your kills; homing coils |
| 4 | Goblin Siege Master (goblin sappers) | bombardment patterns (lines, crosses, closing rings); sapper rushes aimed where you're going |
| 5 | Daemon (daemon) | teleports beside you; fire cones; flies over foes |
| 6 | Dragon (dragon) | phase 1 breath sweeps; phase 2 flies off and dives; phase 3 (half health) lava rings shrink the arena |

Doom examples: the Ogre's charge bounces off walls; the Dragon's lava rings
pulse twice.

## Stage 3: Spec trees

- **Specs:** 2–3 per hero, picked in town. For example:
  - Lothar: Commander (pets), Champion (duelist)
  - Khadgar: Frost (control, shatter), Fire (spreading burns)
  - Teron Gorefiend: Necromancer (pets), Reaper (lifesteal)
- **Each spec has:** its own Mastery effect, a signature tweak to the hero's
  weapon, passive or ability, and a tree.
- **Tree shape:** 5 rows. Rows 1 and 3 are stat nodes (ranks); rows 2 and 4
  are forks (pick one of two); row 5 is a choice of two capstones that change
  how the hero plays. Example capstones for Commander:
  - *Banner of Lordaeron:* plant a banner; your army fights twice as hard near
    it
  - *March of the Alliance:* footmen follow in formation and charge where you
    dash
- **Pet specs** get pet nodes: pet health and damage, count, lifetime, pets
  that explode or heal you, pets that inherit a share of your stats.
- **Pets that last:** allies gain health and can be hit (today they're
  untouchable and short-lived), so pet stats matter.
- **Points:** see "Points" below.

### Points (Rose's call)

- **One pool of points.** It's earned as today (wins per tier and hero,
  challenges, finds), up to the cap.
- **Trees are unique to each hero.** The shared Might/Bulwark/Cunning tree is
  removed, and its stat nodes become the stat rows of each hero's spec trees.
- **Every hero can spend the whole pool in their own tree.** Each hero
  remembers their own spec and picks, as builds do today (`S.Build(P, hero)`).
  Switching specs is free in town.

## Left to the builder

- Exact numbers. They're tuned with the balance harness after each stage;
  every number lives in a data table so tuning is a one-line change.
- How boss moves are drawn (WC2 missiles, telegraphs as today).
- Save versioning (`P.v = 2`) and the archive's restore.
- Tests per stage:
  - stats math and a gear budget test
  - off-stat rules
  - the item level table
  - evolution floor and catch-up (a behind build ends within X% of a healthy
    one)
  - round flow (no waves during the boss, enrage, breather)
  - each boss move hits a standing hero and can be dodged by a scripted bot
  - camp choices
  - spec trees (forks are exclusive, capstones change behaviour)
  - archive and restore
  - old profiles load

## As built (stages 2 and 3, 2026-12-04)

Calls made while building, where the plan above left room or the tests disagreed with it:

- **Hordes are 2½ minutes, not 5.** At 5 minutes with the waves at half speed, heroes reached
  level 65–113 and the simple test bot won Normal with every hero. 2½ minutes keeps the tuned
  15-minute wave curve; with the boss and the camp a round takes about 4 minutes.
- **The horde waits out the boss.** When the boss lands the horde scatters off the field; it
  comes back from the edges when the next round starts, so the pressure builds across the run
  as it used to.
- **Boss strength:** a boss's health and hits grow by round; harder tiers add more, from none on
  round 1's boss to all of it on round 6's (Doom's round-6 boss is the wall). A boss hit is a
  flat part plus 8% of the hero's health. After the 90-second enrage, every 15 seconds it hits
  20% harder.
- **Warnings are sized for the slowest hero:** a warning circle on the hero can always be walked
  out of before it lands, without the dash.
- **Camp prices** are about a third of the town's, paid from the run's gold (less goes home).
  A found item you wear in camp still comes home once, with the rest of what you found.
- **Zul'Dare** allows three more foes fighting from range (one more wasn't noticeable).
- **Spec trees:** rows 1 and 3 hold four stat talents each, rows 2 and 4 a fork of 5 ranks, and
  row 5 two capstones and Mastery training, which takes whatever ranks the rest leaves so every
  tree holds exactly the 61-point pool. Fourteen capstones are shared out between the specs (a
  second strike of the weapon, a nova every 20 kills, a rallying banner, three guards, allies
  that explode, damage that heals, standing your ground, momentum, shatter, a duelist's focus,
  a storm every third strike, rising once a round, a faster ability at a price, a burning aura).
- **Old builds:** builds from the shared tree don't map onto the new trees, so they're cleared;
  the points stay, all free to spend.
